-- Go Dépanne — Lot 3 : livraison des notifications push.
--
-- * `device_tokens` gagne la plateforme, le modèle, l'empreinte d'application et
--   une date d'invalidation (jeton mort côté FCM) au lieu d'une suppression sèche ;
-- * journal `push_attempts` (une ligne par appareil et par envoi) ;
-- * `ops_alerts` pour les alertes d'exploitation (échecs push, paiements) ;
-- * file `push_outbox` alimentée par trigger à chaque ligne insérée dans
--   `notifications`, dépilée par la fonction Edge `dispatch-push` via cron :
--   aucune notification ne dépend plus d'un webhook configuré à la main.

alter table public.device_tokens
  add column if not exists platform text,
  add column if not exists device_model text,
  add column if not exists app_version text,
  add column if not exists invalid_at timestamptz,
  add column if not exists created_at timestamptz not null default now();

update public.device_tokens set platform = 'android' where platform is null;

alter table public.device_tokens
  drop constraint if exists device_tokens_platform_check;
alter table public.device_tokens
  add constraint device_tokens_platform_check check (platform in ('android', 'ios'));

create index if not exists device_tokens_active
  on public.device_tokens (user_id)
  where invalid_at is null;

-- Un appareil réinstallé obtient un nouveau jeton : l'ancien ne doit plus servir.
create or replace function public.reactivate_device_token()
returns trigger
language plpgsql
as $$
begin
  new.invalid_at := null;
  new.updated_at := now();
  return new;
end;
$$;

-- Insertion uniquement : un UPDATE doit pouvoir invalider un jeton
-- (`invalid_at`) sans qu'un trigger le réactive aussitôt.
drop trigger if exists device_tokens_reactivate on public.device_tokens;
create trigger device_tokens_reactivate
before insert on public.device_tokens
for each row execute function public.reactivate_device_token();

-- ---------------------------------------------------------------------------
-- Journal des envois
-- ---------------------------------------------------------------------------
create table if not exists public.push_attempts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.profiles(id) on delete cascade,
  mission_id uuid,
  token_suffix text,
  platform text,
  outcome text not null check (outcome in ('sent', 'drop', 'retry', 'failed')),
  error text,
  created_at timestamptz not null default now()
);

create index if not exists push_attempts_recent on public.push_attempts (created_at desc);
create index if not exists push_attempts_failures
  on public.push_attempts (created_at desc)
  where outcome in ('failed', 'retry');

alter table public.push_attempts enable row level security;

drop policy if exists push_attempts_admin_read on public.push_attempts;
create policy push_attempts_admin_read on public.push_attempts
for select to authenticated using (public.is_admin());

revoke all on public.push_attempts from anon;
grant select on public.push_attempts to authenticated;
grant insert on public.push_attempts to service_role;

-- ---------------------------------------------------------------------------
-- Alertes d'exploitation
-- ---------------------------------------------------------------------------
create table if not exists public.ops_alerts (
  id uuid primary key default gen_random_uuid(),
  source text not null,
  message text not null,
  acknowledged_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists ops_alerts_open on public.ops_alerts (created_at desc)
  where acknowledged_at is null;

alter table public.ops_alerts enable row level security;

drop policy if exists ops_alerts_admin_read on public.ops_alerts;
create policy ops_alerts_admin_read on public.ops_alerts
for select to authenticated using (public.is_admin());

revoke all on public.ops_alerts from anon;
grant select on public.ops_alerts to authenticated;
grant insert on public.ops_alerts to service_role;

-- ---------------------------------------------------------------------------
-- File d'envoi : une ligne par notification à pousser
-- ---------------------------------------------------------------------------
create table if not exists public.push_outbox (
  id uuid primary key default gen_random_uuid(),
  notification_id uuid not null references public.notifications(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  mission_id uuid,
  attempt_count integer not null default 0,
  next_attempt_at timestamptz not null default now(),
  processed_at timestamptz,
  last_error text,
  created_at timestamptz not null default now(),
  unique (notification_id)
);

create index if not exists push_outbox_pending
  on public.push_outbox (next_attempt_at)
  where processed_at is null;

alter table public.push_outbox enable row level security;

drop policy if exists push_outbox_admin_read on public.push_outbox;
create policy push_outbox_admin_read on public.push_outbox
for select to authenticated using (public.is_admin());

revoke all on public.push_outbox from anon, authenticated;
grant select on public.push_outbox to authenticated;
grant all on public.push_outbox to service_role;

-- Toute notification insérée est mise en file pour un envoi push.
create or replace function public.enqueue_push()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.push_outbox (notification_id, user_id, mission_id)
  values (new.id, new.user_id, new.mission_id)
  on conflict (notification_id) do nothing;
  return new;
end;
$$;

drop trigger if exists notifications_enqueue_push on public.notifications;
create trigger notifications_enqueue_push
after insert on public.notifications
for each row execute function public.enqueue_push();

-- Repli : les notifications déjà présentes et jamais poussées entrent en file.
insert into public.push_outbox (notification_id, user_id, mission_id)
select n.id, n.user_id, n.mission_id
from public.notifications n
where not exists (select 1 from public.push_outbox o where o.notification_id = n.id)
on conflict (notification_id) do nothing;

-- ---------------------------------------------------------------------------
-- RPC appelée par la fonction Edge : réserve un lot d'envois et le referme
-- ---------------------------------------------------------------------------
create or replace function public.claim_push_batch(p_limit integer default 50)
returns table (
  outbox_id uuid,
  notification_id uuid,
  user_id uuid,
  mission_id uuid,
  title text,
  body text
)
language plpgsql
security definer
set search_path = public
as $$
begin
  return query
  with batch as (
    select o.id
    from public.push_outbox o
    where o.processed_at is null
      and o.next_attempt_at <= now()
      and o.attempt_count < 5
    order by o.next_attempt_at
    limit least(greatest(p_limit, 1), 200)
    for update skip locked
  ), reserved as (
    update public.push_outbox o
       set attempt_count = o.attempt_count + 1
      from batch
     where o.id = batch.id
     returning o.id, o.notification_id, o.user_id, o.mission_id
  )
  select r.id, r.notification_id, r.user_id, r.mission_id, n.title, n.body
  from reserved r
  join public.notifications n on n.id = r.notification_id;
end;
$$;

revoke all on function public.claim_push_batch(integer) from public, anon, authenticated;
grant execute on function public.claim_push_batch(integer) to service_role;

create or replace function public.close_push_batch(
  p_outbox_ids uuid[],
  p_error text default null
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer;
begin
  if p_error is null then
    update public.push_outbox
       set processed_at = now(), last_error = null
     where id = any(p_outbox_ids);
  else
    -- Les entrées ayant épuisé leurs essais sont abandonnées (5 tentatives),
    -- les autres reviennent dans 5 minutes : le compteur est incrémenté par
    -- claim_push_batch, pas ici.
    update public.push_outbox
       set last_error = left(p_error, 300),
           processed_at = case when attempt_count >= 5 then now() else null end,
           next_attempt_at = case when attempt_count >= 5 then next_attempt_at
                                  else now() + interval '5 minutes' end
     where id = any(p_outbox_ids);
  end if;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

revoke all on function public.close_push_batch(uuid[], text) from public, anon, authenticated;
grant execute on function public.close_push_batch(uuid[], text) to service_role;

notify pgrst, 'reload schema';
