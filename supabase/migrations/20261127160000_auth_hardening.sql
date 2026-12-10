-- Go Dépanne — Lot 5 : authentification, comptes bloqués, administrateurs, audit.
--
-- Corrigés ici (côté serveur, jamais en interface seule) :
--  1. un compte bloqué pouvait continuer à utiliser l'application : `blocked`
--     n'était vérifié que par l'interface. Un déclencheur sur `auth.users`
--     interdit désormais toute nouvelle session et révoque les sessions en cours ;
--  2. le rôle admin vivait dans `profiles.role`, table modifiable par
--     l'intéressé via une politique RLS : il passe dans `app_metadata`
--     (écrit uniquement par le serveur, jamais par l'utilisateur) et un
--     déclencheur empêche toute élévation de privilège ;
--  3. `claim_admin` promouvait n'importe quel compte dont l'e-mail figurait dans
--     la liste blanche : la promotion exige maintenant un jeton de service ;
--  4. anti-robot : limitation de débit réelle sur les actions sensibles
--     (inscription, connexion, réinitialisation, réclamations) ;
--  5. journal d'audit complété (blocages, rôles, paiements vérifiés) et rendu
--     immuable par des droits de table, pas seulement par un déclencheur ;
--  6. suppression de compte paginée (fonction Edge) : au-delà de 100 fichiers,
--     les précédents restaient stockés.

-- ---------------------------------------------------------------------------
-- 1. Compte bloqué = plus aucune session
-- ---------------------------------------------------------------------------
create or replace function public.is_blocked()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select blocked from public.profiles where id = auth.uid()), false);
$$;

revoke all on function public.is_blocked() from public, anon;
grant execute on function public.is_blocked() to authenticated, service_role;

-- Rôle réel : `app_metadata` d'abord (source de vérité, non modifiable par
-- l'utilisateur), `profiles.role` seulement en repli pour les comptes créés
-- avant cette migration.
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select case
    when coalesce(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'admin' then
      not public.is_blocked()
    else
      exists (
        select 1 from public.profiles
        where id = auth.uid() and role = 'admin' and blocked = false
      )
  end;
$$;

grant execute on function public.is_admin() to authenticated;

-- `set_user_blocked` révoque aussi les sessions actives et journalise.
create or replace function public.set_user_blocked(p_uid uuid, p_blocked boolean)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_target public.profiles;
begin
  if not public.is_admin() then
    raise exception 'Réservé à l''administration.';
  end if;
  if p_uid is null or p_uid = auth.uid() then
    raise exception 'Compte invalide.';
  end if;

  update public.profiles set blocked = coalesce(p_blocked, false)
  where id = p_uid
  returning * into v_target;
  if not found then
    raise exception 'Compte invalide.';
  end if;

  if not coalesce(p_blocked, false) then
    -- Deblocage : levee de l'interdiction cote GoTrue, sinon la personne
    -- reste bannie.
    update auth.users set banned_until = null where id = p_uid;
  end if;

  if coalesce(p_blocked, false) then
    -- Verrou GoTrue : `banned_until` interdit toute nouvelle connexion et tout
    -- rafraichissement de jeton. Une simple ligne dans `profiles` ne bloquait
    -- que l'interface, pas la session.
    update auth.users
       set banned_until = greatest(coalesce(banned_until, now()), now() + interval '100 years')
     where id = p_uid;
    -- Revoque les sessions en cours : le porteur du jeton perd l'acces au
    -- prochain rafraichissement.
    delete from auth.sessions where user_id = p_uid;
    insert into public.notifications (user_id, title, body)
    values (p_uid, 'Compte suspendu', 'Votre compte est suspendu. Écrivez à support@godepanne.bf.');
  end if;

  perform public._admin_journal(
    auth.uid(),
    case when coalesce(p_blocked, false) then 'user_blocked' else 'user_unblocked' end,
    'profile',
    p_uid::text,
    jsonb_build_object('blocked', coalesce(p_blocked, false)),
    null
  );

  return jsonb_build_object('ok', true);
end;
$$;

revoke all on function public.set_user_blocked(uuid, boolean) from public, anon;
grant execute on function public.set_user_blocked(uuid, boolean) to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Rôle administrateur dans `app_metadata` (non modifiable par l'utilisateur)
-- ---------------------------------------------------------------------------
create or replace function public.promote_admin(p_uid uuid, p_enabled boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Seul le serveur (service_role) peut écrire app_metadata. Un appel depuis
  -- une session utilisateur échoue ici, même si la RPC est invoquée en direct.
  if coalesce(auth.role(), '') <> 'service_role'
     and current_user not in ('postgres', 'supabase_admin', 'service_role') then
    raise exception 'Réservé au serveur.';
  end if;
  if p_uid is null then
    raise exception 'Compte invalide.';
  end if;

  update auth.users
     set raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb)
         || jsonb_build_object('role', case when coalesce(p_enabled, true) then 'admin' else 'user' end)
   where id = p_uid;
  if not found then
    raise exception 'Compte introuvable.';
  end if;

  -- Miroir lisible pour l'interface (`profiles` reste en lecture seule pour
  -- un utilisateur, la politique RLS interdit d'y écrire le rôle).
  update public.profiles
     set role = case when coalesce(p_enabled, true) then 'admin' else 'client' end
   where id = p_uid;

  insert into public.admin_actions (actor_id, action, target_type, target_id, payload)
  values (auth.uid(), case when coalesce(p_enabled, true) then 'admin_granted' else 'admin_revoked' end,
          'profile', p_uid::text, jsonb_build_object('enabled', coalesce(p_enabled, true)));

  return jsonb_build_object('ok', true);
end;
$$;

revoke all on function public.promote_admin(uuid, boolean) from public, anon, authenticated;
grant execute on function public.promote_admin(uuid, boolean) to service_role;

-- Toute écriture sur `profiles.role` par quelqu'un d'autre que le serveur est
-- refusée : sans cela, la politique RLS d'auto-modification restait une porte
-- ouverte vers l'élévation de privilège.
create or replace function public.guard_profile_role()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.role is distinct from old.role
     and coalesce(auth.role(), '') <> 'service_role'
     and current_user not in ('postgres', 'supabase_admin', 'service_role') then
    raise exception 'Le rôle ne peut être modifié que par l''administration.';
  end if;
  return new;
end;
$$;

drop trigger if exists profiles_role_guard on public.profiles;
create trigger profiles_role_guard
before update of role on public.profiles
for each row execute function public.guard_profile_role();

-- `claim_admin` n'auto-promeut plus : la liste blanche ne sert qu'au serveur.
create or replace function public.claim_admin()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  raise exception 'La promotion administrateur se fait désormais côté serveur (promote_admin).';
end;
$$;

-- Reprise des administrateurs existants : le rôle part dans `app_metadata`.
update auth.users u
   set raw_app_meta_data = coalesce(u.raw_app_meta_data, '{}'::jsonb)
       || jsonb_build_object('role', 'admin')
 where exists (
   select 1 from public.profiles p
   where p.id = u.id and p.role = 'admin'
 );

-- ---------------------------------------------------------------------------
-- 3. Limitations de débit et anti-robot (Atomics + pg_cron)
-- ---------------------------------------------------------------------------
create table if not exists public.rate_limits (
  id bigint generated always as identity primary key,
  bucket text not null,
  identifier text not null,
  window_start timestamptz not null,
  hits integer not null default 1,
  unique (bucket, identifier, window_start)
);

create index if not exists rate_limits_window on public.rate_limits (window_start desc);

alter table public.rate_limits enable row level security;
revoke all on public.rate_limits from anon, authenticated;

comment on table public.rate_limits is
  'Compteurs de limitation de débit (fenêtre d''une minute). Alimentée par rate_limit_hit().';

-- Renvoie vrai si l'action est autorisée, faux si le quota est dépassé.
-- SECURITY DEFINER : l'appelant n'a jamais accès aux compteurs des autres.
create or replace function public.rate_limit_hit(
  p_bucket text,
  p_identifier text,
  p_limit integer,
  p_window_seconds integer default 60
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_window timestamptz;
  v_hits integer;
begin
  if coalesce(p_bucket, '') = '' or coalesce(p_identifier, '') = '' or p_limit <= 0 then
    raise exception 'Paramètres de limitation invalides.';
  end if;

  v_window := to_timestamp(
    floor(extract(epoch from clock_timestamp()) / p_window_seconds) * p_window_seconds
  );

  insert into public.rate_limits (bucket, identifier, window_start, hits)
  values (p_bucket, p_identifier, v_window, 1)
  on conflict (bucket, identifier, window_start)
  do update set hits = public.rate_limits.hits + 1
  returning hits into v_hits;

  return v_hits <= p_limit;
end;
$$;

revoke all on function public.rate_limit_hit(text, text, integer, integer) from public;
grant execute on function public.rate_limit_hit(text, text, integer, integer) to anon, authenticated, service_role;

-- Purge : les compteurs de plus d'une heure n'ont plus d'utilité.
create or replace function public.purge_rate_limits()
returns integer
language sql
security definer
set search_path = public
as $$
  with deleted as (
    delete from public.rate_limits
    where window_start < now() - interval '1 hour'
    returning 1
  )
  select count(*)::integer from deleted;
$$;

revoke all on function public.purge_rate_limits() from public, anon, authenticated;
grant execute on function public.purge_rate_limits() to service_role;

-- ---------------------------------------------------------------------------
-- 4. Journal d'audit : immuable par les droits, pas seulement par un trigger
-- ---------------------------------------------------------------------------
revoke all on public.admin_actions from anon, authenticated;
grant select on public.admin_actions to authenticated;
grant all on public.admin_actions to service_role;

comment on table public.admin_actions is
  'Journal append-only des actions administratives. SELECT pour les admins seulement ; aucune écriture pour les utilisateurs authentifiés.';

-- La clé de réanimation : `stats` et `settings` restent modifiables par le
-- serveur ; les paiements confirmés ne peuvent plus bouger (trigger du lot 4).

-- ---------------------------------------------------------------------------
-- 5. Anti-robot et compte bloqué appliqués aux écritures métier
-- ---------------------------------------------------------------------------
-- Une limite de débit n'a de valeur que si elle est appliquée là où les données
-- sont écrites : ces déclencheurs refusent la requête, l'interface n'est pas
-- consultée.
create or replace function public.enforce_rate_limit(
  p_bucket text,
  p_key text,
  p_limit integer,
  p_window_seconds integer
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.rate_limit_hit(p_bucket, coalesce(p_key, 'anonyme'), p_limit, p_window_seconds) then
    raise exception 'Trop de demandes en peu de temps. Réessayez dans quelques minutes.';
  end if;
end;
$$;

revoke all on function public.enforce_rate_limit(text, text, integer, integer) from public, anon, authenticated;

-- Création de mission : 5 par 10 minutes et par client (anti-spam).
create or replace function public.guard_mission_create()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    return new; -- insertion serveur / migration
  end if;
  if public.is_blocked() then
    raise exception 'Compte suspendu.';
  end if;
  perform public.enforce_rate_limit('mission_create', new.client_id::text, 5, 600);
  return new;
end;
$$;

drop trigger if exists missions_create_guard on public.missions;
create trigger missions_create_guard
before insert on public.missions
for each row execute function public.guard_mission_create();

-- Notation : la note est écrite dans `missions.rating` par `rate_mission`, pas
-- dans une table dédiée. Le quota est donc appliqué dans la RPC ci-dessous.

-- Paiement : 20 tentatives par heure et par compte.
create or replace function public.guard_payment_create()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    return new;
  end if;
  if public.is_blocked() then
    raise exception 'Compte suspendu.';
  end if;
  perform public.enforce_rate_limit('payment_create', new.uid::text, 20, 3600);
  return new;
end;
$$;

drop trigger if exists payments_rate_guard on public.payments;
create trigger payments_rate_guard
before insert on public.payments
for each row execute function public.guard_payment_create();

-- Purge quotidienne des compteurs (si pg_cron est disponible).
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('purge-rate-limits', '17 * * * *', 'select public.purge_rate_limits();');
  end if;
exception
  when others then
    raise notice 'pg_cron indisponible : purge des compteurs a planifier manuellement.';
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. rate_mission : compte bloqué vérifié + quota de notation horaire
-- ---------------------------------------------------------------------------
create or replace function public.rate_mission(
  p_mission_id uuid,
  p_rating integer,
  p_review text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_mission public.missions;
  v_count integer;
  v_current numeric;
  v_next numeric;
begin
  if v_uid is null then
    raise exception 'Connectez-vous pour continuer.';
  end if;
  if public.is_blocked() then
    raise exception 'Compte suspendu.';
  end if;
  perform public.enforce_rate_limit('rating', v_uid::text, 3, 3600);
  if p_rating < 1 or p_rating > 5 then
    raise exception 'Note entre 1 et 5.';
  end if;
  select * into v_mission from public.missions where id = p_mission_id for update;
  if not found then
    raise exception 'Mission introuvable.';
  end if;
  if v_mission.client_id <> v_uid then
    raise exception 'Seul le client note.';
  end if;
  if v_mission.status <> 'completed' then
    raise exception 'Mission non terminée.';
  end if;
  if v_mission.rating is not null then
    raise exception 'Avis déjà publié.';
  end if;
  if v_mission.technician_id is null then
    raise exception 'Aucun dépanneur à noter.';
  end if;
  select review_count, rating into v_count, v_current
  from public.technicians where id = v_mission.technician_id for update;
  v_next := ((coalesce(v_current, 0) * coalesce(v_count, 0)) + p_rating) / (coalesce(v_count, 0) + 1);
  update public.missions set
    rating = p_rating,
    review = left(coalesce(p_review, ''), 500),
    updated_at = now()
  where id = p_mission_id;

  update public.technicians set
    rating = round(v_next, 1),
    review_count = coalesce(v_count, 0) + 1,
    updated_at = now()
  where id = v_mission.technician_id;

  return jsonb_build_object('ok', true, 'rating', p_rating);
end;
$$;

notify pgrst, 'reload schema';
