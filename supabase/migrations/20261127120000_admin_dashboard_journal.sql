-- =====================================================================
-- GO DÉPANNE — Tableau de bord administrateur
-- Migration 1/2 : journal des actions admin, historique des missions,
--                 agrégats réels et RPC d'administration.
-- ADDITIVE UNIQUEMENT :
--   * aucune table existante n'est recréée ni supprimée
--   * aucune politique RLS n'est désactivée
--   * aucune donnée n'est modifiée (hors `stats`, réaligné explicitement)
-- Compatible avec l'application Flutter : uniquement des ajouts.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. JOURNAL DES ACTIONS ADMINISTRATIVES
-- ---------------------------------------------------------------------
create table if not exists public.admin_actions (
  id          bigint generated always as identity primary key,
  actor_id    uuid,
  actor_email text,
  action      text not null,
  target_type text,
  target_id   text,
  payload     jsonb not null default '{}'::jsonb,
  note        text,
  created_at  timestamptz not null default now()
);

comment on table public.admin_actions is
  'Journal append-only des actions administratives (KYC, réglages, rôles, suspensions, paiements vérifiés).';

create index if not exists admin_actions_created_idx on public.admin_actions (created_at desc);
create index if not exists admin_actions_action_idx  on public.admin_actions (action);
create index if not exists admin_actions_target_idx  on public.admin_actions (target_type, target_id);

alter table public.admin_actions enable row level security;

drop policy if exists admin_actions_read on public.admin_actions;
create policy admin_actions_read on public.admin_actions
  for select to authenticated
  using (public.is_admin());

-- Aucune politique d'écriture : seul le propriétaire (fonctions SECURITY
-- DEFINER ci-dessous) écrit. RLS reste actif et n'est jamais désactivé.

-- Immutabilité : un journal ne se modifie pas.
create or replace function public.prevent_audit_mutation()
returns trigger
language plpgsql
as $$
begin
  raise exception 'Le journal d''administration est immuable.';
end;
$$;

drop trigger if exists admin_actions_immutable on public.admin_actions;
create trigger admin_actions_immutable
  before update or delete on public.admin_actions
  for each row execute function public.prevent_audit_mutation();

-- Écriture interne (propriétaire uniquement, jamais exposée à authenticated)
create or replace function public._admin_journal(
  p_actor uuid,
  p_action text,
  p_target_type text default null,
  p_target_id text default null,
  p_payload jsonb default '{}'::jsonb,
  p_note text default null
) returns bigint
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_email text;
  v_id bigint;
begin
  select email into v_email from public.profiles where id = p_actor;
  insert into public.admin_actions (actor_id, actor_email, action, target_type, target_id, payload, note)
  values (p_actor, v_email, left(p_action, 80), p_target_type, p_target_id,
          coalesce(p_payload, '{}'::jsonb), left(p_note, 500))
  returning id into v_id;
  return v_id;
end;
$$;

revoke all on function public._admin_journal(uuid, text, text, text, jsonb, text) from public, anon, authenticated;

-- Journalisation explicite d'un constat par un administrateur
create or replace function public.log_admin_action(
  p_action text,
  p_target_type text default null,
  p_target_id text default null,
  p_payload jsonb default '{}'::jsonb,
  p_note text default null
) returns bigint
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_id bigint;
begin
  if not public.is_admin() then
    raise exception 'Réservé à l''administration.';
  end if;
  if p_action is null or length(trim(p_action)) < 3 then
    raise exception 'Action invalide.';
  end if;
  v_id := public._admin_journal(auth.uid(), p_action, p_target_type, p_target_id, p_payload, p_note);
  return v_id;
end;
$$;

-- Journalisation automatique : toute décision KYC (y compris depuis l'app mobile)
create or replace function public.journal_kyc_decision()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $$
begin
  perform public._admin_journal(
    new.admin_id,
    'kyc.' || new.action,
    'technician',
    new.technician_id::text,
    jsonb_build_object('decision', new.action, 'note', new.note, 'reviewId', new.id),
    new.note
  );
  return new;
end;
$$;

do $$
begin
  if exists (select 1 from information_schema.columns
             where table_schema='public' and table_name='kyc_reviews' and column_name='admin_id') then
    drop trigger if exists kyc_reviews_journal on public.kyc_reviews;
    create trigger kyc_reviews_journal
      after insert on public.kyc_reviews
      for each row execute function public.journal_kyc_decision();
  end if;
end $$;

-- Journalisation automatique : tout changement de réglage de monétisation
create or replace function public.journal_settings_change()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $$
begin
  if to_jsonb(old) - 'updated_at' is distinct from to_jsonb(new) - 'updated_at' then
    perform public._admin_journal(
      auth.uid(),
      'settings.update',
      'settings',
      new.id,
      jsonb_build_object('before', to_jsonb(old) - 'updated_at', 'after', to_jsonb(new) - 'updated_at'),
      null
    );
  end if;
  return new;
end;
$$;

drop trigger if exists settings_journal on public.settings;
create trigger settings_journal
  after update on public.settings
  for each row execute function public.journal_settings_change();

-- ---------------------------------------------------------------------
-- 2. HISTORIQUE DES MISSIONS (exigence D : « historique des changements »)
--    `missions.updated_at` est écrasé à chaque écriture : il fallait un
--    journal réel, sinon l'interface ne pourrait pas l'afficher honnêtement.
-- ---------------------------------------------------------------------
create table if not exists public.mission_events (
  id         bigint generated always as identity primary key,
  mission_id uuid not null references public.missions(id) on delete cascade,
  event      text not null,
  from_value text,
  to_value   text,
  actor_id   uuid,
  note       text,
  created_at timestamptz not null default now()
);

comment on table public.mission_events is
  'Historique append-only des missions : création, statut, paiement, commission, assignation.';

create index if not exists mission_events_mission_idx on public.mission_events (mission_id, created_at);

alter table public.mission_events enable row level security;

drop policy if exists mission_events_read on public.mission_events;
create policy mission_events_read on public.mission_events
  for select to authenticated
  using (
    public.is_admin()
    or exists (
      select 1 from public.missions m
      where m.id = mission_events.mission_id
        and (m.client_id = auth.uid() or m.technician_id = auth.uid())
    )
  );

-- Écriture par trigger uniquement (aucune politique d'INSERT pour authenticated).

create or replace function public.track_mission_events()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $$
begin
  if tg_op = 'INSERT' then
    insert into public.mission_events (mission_id, event, to_value, actor_id)
    values (new.id, 'created', new.status, new.client_id);
    return new;
  end if;

  if new.status is distinct from old.status then
    insert into public.mission_events (mission_id, event, from_value, to_value, actor_id, note)
    values (new.id, 'status', old.status, new.status, auth.uid(), left(new.cancel_reason, 300));
  end if;
  if new.payment_status is distinct from old.payment_status then
    insert into public.mission_events (mission_id, event, from_value, to_value, actor_id)
    values (new.id, 'payment_status', old.payment_status, new.payment_status, auth.uid());
  end if;
  if new.technician_id is distinct from old.technician_id then
    insert into public.mission_events (mission_id, event, from_value, to_value, actor_id)
    values (new.id, 'assignment', old.technician_id::text, new.technician_id::text, auth.uid());
  end if;
  if new.agreed_price is distinct from old.agreed_price then
    insert into public.mission_events (mission_id, event, from_value, to_value, actor_id)
    values (new.id, 'agreed_price', old.agreed_price::text, new.agreed_price::text, auth.uid());
  end if;
  if new.commission_amount is distinct from old.commission_amount then
    insert into public.mission_events (mission_id, event, from_value, to_value, actor_id)
    values (new.id, 'commission', old.commission_amount::text, new.commission_amount::text, auth.uid());
  end if;
  if new.commission_paid is distinct from old.commission_paid then
    insert into public.mission_events (mission_id, event, from_value, to_value, actor_id)
    values (new.id, 'commission_paid', old.commission_paid::text, new.commission_paid::text, auth.uid());
  end if;
  return new;
end;
$$;

drop trigger if exists mission_events_track on public.missions;
create trigger mission_events_track
  after insert or update on public.missions
  for each row execute function public.track_mission_events();

-- ---------------------------------------------------------------------
-- 3. AGRÉGATS RÉELS (SECURITY INVOKER : les chiffres restent soumis au RLS)
-- ---------------------------------------------------------------------
create or replace function public.admin_dashboard_stats()
returns jsonb
language sql
stable
security invoker
set search_path to 'public'
as $$
  with p as (
    select
      count(*)                                                                   as users_total,
      count(*) filter (where role = 'client')                                     as clients,
      count(*) filter (where role = 'technician')                                 as technicians_total,
      count(*) filter (where role = 'admin')                                      as admins,
      count(*) filter (where blocked)                                             as blocked
    from public.profiles
    where deleted_at is null
  ),
  t as (
    select
      count(*)                                                                    as total,
      count(*) filter (where verified)                                            as verified,
      count(*) filter (where available and verified)                              as available,
      count(*) filter (where verification_status in ('pending', 'under_review'))   as kyc_waiting,
      count(*) filter (where verification_status = 'incomplete')                   as kyc_incomplete,
      count(*) filter (where premium_until > now())                               as premium_active,
      count(*) filter (where featured_until > now())                              as featured_active
    from public.technicians
  ),
  m as (
    select
      count(*)                                                                                  as total,
      count(*) filter (where status in ('pending', 'accepted', 'en_route', 'in_progress'))       as in_progress,
      count(*) filter (where status = 'completed')                                              as completed,
      count(*) filter (where status = 'cancelled')                                              as cancelled,
      count(*) filter (where status = 'refused')                                                as refused,
      coalesce(sum(agreed_price) filter (where status = 'completed'), 0)                         as volume_completed,
      coalesce(sum(commission_amount) filter (where status = 'completed'), 0)                    as commission_generated,
      coalesce(sum(commission_amount) filter (where status = 'completed' and commission_paid), 0) as commission_collected,
      count(*) filter (where payment_status = 'cash')                                            as cash_missions,
      count(*) filter (where payment_status = 'paid')                                            as paid_missions,
      count(*) filter (where payment_status = 'unpaid')                                          as unpaid_missions
    from public.missions
  ),
  pay as (
    select
      count(*)                                                                     as total,
      count(*) filter (where upper(status) = 'PENDING')                             as pending,
      count(*) filter (where upper(status) = 'SUCCESS')                             as success,
      count(*) filter (where upper(status) = 'FAILED')                             as failed,
      count(*) filter (where upper(status) = 'CANCELLED')                          as cancelled,
      coalesce(sum(amount) filter (where upper(status) = 'SUCCESS'), 0)             as volume_success,
      coalesce(sum(amount) filter (where upper(status) = 'SUCCESS' and type = 'mission_full'), 0) as revenue_missions,
      coalesce(sum(amount) filter (where upper(status) = 'SUCCESS' and type = 'commission'), 0)   as revenue_commission,
      coalesce(sum(amount) filter (where upper(status) = 'SUCCESS' and type in ('subscription', 'boost')), 0) as revenue_paid_services,
      count(*) filter (where upper(status) = 'PENDING' and type in ('subscription', 'boost'))     as paid_services_pending
    from public.payments
  ),
  d as (
    select
      coalesce(sum(commission_due), 0) as commission_due_total,
      coalesce(sum(total_earnings), 0) as technician_earnings_total
    from public.technician_private
  ),
  e as (
    select
      count(*) filter (where kind = 'subscription' and status = 'active' and expires_at > now()) as subs_active,
      count(*) filter (where kind = 'subscription' and (status <> 'active' or expires_at <= now())) as subs_expired,
      count(*) filter (where kind = 'boost' and status = 'active' and expires_at > now())        as boosts_active,
      count(*) filter (where kind = 'subscription')                                             as subs_total,
      count(*) filter (where kind = 'boost')                                                    as boosts_total,
      coalesce(sum(amount) filter (where kind in ('subscription', 'boost')), 0)                  as paid_services_volume
    from public.technician_entitlements
  ),
  l as (
    select
      count(*)                                                   as entries,
      coalesce(sum(gross_amount), 0)                              as gross_total,
      coalesce(sum(commission_delta), 0)                           as commission_total,
      coalesce(sum(net_amount), 0)                                 as net_total
    from public.financial_ledger
  )
  select jsonb_build_object(
    'generatedAt', now(),
    'users',       (select to_jsonb(p)   from p),
    'technicians', (select to_jsonb(t)   from t),
    'missions',    (select to_jsonb(m)   from m),
    'payments',    (select to_jsonb(pay) from pay),
    'commissions', (select to_jsonb(d)   from d),
    'entitlements',(select to_jsonb(e)   from e),
    'ledger',      (select to_jsonb(l)   from l)
  );
$$;

-- Réalignement explicite du compteur dénormalisé `stats` (constat d'audit S7)
create or replace function public.admin_refresh_stats()
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_users bigint; v_missions bigint; v_rev bigint; v_tech bigint;
  v_before jsonb;
begin
  if not public.is_admin() then
    raise exception 'Réservé à l''administration.';
  end if;
  select to_jsonb(s) into v_before from public.stats s where s.id = 'global';
  select count(*) into v_users from public.profiles where deleted_at is null;
  select count(*) into v_missions from public.missions;
  select coalesce(sum(amount), 0) into v_rev from public.payments where upper(status) = 'SUCCESS';
  select count(*) into v_tech from public.technicians where verified and available;

  update public.stats
     set users_count = v_users, missions_count = v_missions, revenue_xof = v_rev, active_technicians = v_tech
   where id = 'global';

  perform public._admin_journal(
    auth.uid(), 'stats.refresh', 'stats', 'global',
    jsonb_build_object('before', v_before,
                       'after', (select to_jsonb(s) from public.stats s where s.id = 'global'))
  );

  return (select to_jsonb(s) from public.stats s where s.id = 'global');
end;
$$;

-- ---------------------------------------------------------------------
-- 4. RPC D'ADMINISTRATION (chacune journalisée, chacune bornée)
-- ---------------------------------------------------------------------

-- 4.1 Réglages de monétisation (liste blanche + bornes identiques aux CHECK)
create or replace function public.admin_update_monetization(p_changes jsonb, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_cur public.settings;
  v_new public.settings;
  v_key text;
begin
  if not public.is_admin() then
    raise exception 'Réservé à l''administration.';
  end if;
  if p_changes is null or jsonb_typeof(p_changes) <> 'object' or p_changes = '{}'::jsonb then
    raise exception 'Aucune modification fournie.';
  end if;

  select * into v_cur from public.settings where id = 'monetization' for update;
  if not found then
    raise exception 'Réglages introuvables.';
  end if;
  v_new := v_cur;

  for v_key in select jsonb_object_keys(p_changes) loop
    if v_key not in (
      'commission_rate', 'premium_commission_rate', 'premium_price', 'boost_price',
      'premium_days', 'boost_days', 'debt_limit', 'premium_enabled', 'boost_enabled',
      'allow_partial_commission_settlement', 'premium_benefits', 'boost_benefits'
    ) then
      raise exception 'Réglage non modifiable : %', v_key;
    end if;
  end loop;

  if p_changes ? 'commission_rate' then
    v_new.commission_rate := (p_changes ->> 'commission_rate')::numeric;
  end if;
  if p_changes ? 'premium_commission_rate' then
    v_new.premium_commission_rate := (p_changes ->> 'premium_commission_rate')::numeric;
  end if;
  if p_changes ? 'premium_price' then
    v_new.premium_price := (p_changes ->> 'premium_price')::integer;
  end if;
  if p_changes ? 'boost_price' then
    v_new.boost_price := (p_changes ->> 'boost_price')::integer;
  end if;
  if p_changes ? 'premium_days' then
    v_new.premium_days := (p_changes ->> 'premium_days')::integer;
  end if;
  if p_changes ? 'boost_days' then
    v_new.boost_days := (p_changes ->> 'boost_days')::integer;
  end if;
  if p_changes ? 'debt_limit' then
    v_new.debt_limit := (p_changes ->> 'debt_limit')::integer;
  end if;
  if p_changes ? 'premium_enabled' then
    v_new.premium_enabled := (p_changes ->> 'premium_enabled')::boolean;
  end if;
  if p_changes ? 'boost_enabled' then
    v_new.boost_enabled := (p_changes ->> 'boost_enabled')::boolean;
  end if;
  if p_changes ? 'allow_partial_commission_settlement' then
    v_new.allow_partial_commission_settlement := (p_changes ->> 'allow_partial_commission_settlement')::boolean;
  end if;
  if p_changes ? 'premium_benefits' then
    v_new.premium_benefits := (p_changes -> 'premium_benefits')::jsonb;
  end if;
  if p_changes ? 'boost_benefits' then
    v_new.boost_benefits := (p_changes -> 'boost_benefits')::jsonb;
  end if;

  -- Bornes explicites (les CHECK existants restent la dernière ligne de défense)
  if v_new.commission_rate < 0 or v_new.commission_rate > 0.30 then
    raise exception 'Taux de commission hors bornes (0 à 30 %%).';
  end if;
  if v_new.premium_commission_rate < 0 or v_new.premium_commission_rate > v_new.commission_rate then
    raise exception 'Le taux Premium doit rester inférieur ou égal au taux standard.';
  end if;
  if v_new.premium_price < 100 or v_new.boost_price < 100 then
    raise exception 'Prix minimum : 100 FCFA.';
  end if;
  if v_new.premium_days < 1 or v_new.boost_days < 1 then
    raise exception 'Durée minimum : 1 jour.';
  end if;
  if v_new.debt_limit < 0 then
    raise exception 'Plafond de dette invalide.';
  end if;

  if v_new is distinct from v_cur then
    -- Le trigger settings_journal enregistre le avant/après horodaté.
    update public.settings
       set commission_rate = v_new.commission_rate,
           premium_commission_rate = v_new.premium_commission_rate,
           premium_price = v_new.premium_price,
           boost_price = v_new.boost_price,
           premium_days = v_new.premium_days,
           boost_days = v_new.boost_days,
           debt_limit = v_new.debt_limit,
           premium_enabled = v_new.premium_enabled,
           boost_enabled = v_new.boost_enabled,
           allow_partial_commission_settlement = v_new.allow_partial_commission_settlement,
           premium_benefits = v_new.premium_benefits,
           boost_benefits = v_new.boost_benefits
     where id = 'monetization';

    if p_note is not null and length(trim(p_note)) > 0 then
      perform public._admin_journal(auth.uid(), 'settings.note', 'settings', 'monetization',
                                    '{}'::jsonb, p_note);
    end if;
  end if;

  return (select to_jsonb(s) from public.settings s where s.id = 'monetization');
end;
$$;

-- 4.2 Version des CGU (exigence : réglage réellement configurable)
create or replace function public.admin_set_cgu_version(p_version text, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_old text;
begin
  if not public.is_admin() then
    raise exception 'Réservé à l''administration.';
  end if;
  if p_version is null or length(trim(p_version)) < 4 then
    raise exception 'Version de CGU invalide.';
  end if;
  select cgu_version into v_old from public.settings where id = 'monetization' for update;
  update public.settings set cgu_version = trim(p_version), cgu_updated_at = now() where id = 'monetization';
  perform public._admin_journal(auth.uid(), 'settings.cgu_version', 'settings', 'monetization',
                                jsonb_build_object('before', v_old, 'after', trim(p_version)), p_note);
  return jsonb_build_object('ok', true, 'cgu_version', trim(p_version));
end;
$$;

-- 4.3 Suspension / réactivation d'un compte (jamais sur soi-même)
create or replace function public.admin_suspend_user(p_uid uuid, p_blocked boolean, p_reason text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_profile public.profiles;
begin
  if not public.is_admin() then
    raise exception 'Réservé à l''administration.';
  end if;
  if p_uid is null or p_uid = auth.uid() then
    raise exception 'Compte invalide.';
  end if;
  if p_blocked and (p_reason is null or length(trim(p_reason)) < 5) then
    raise exception 'Motif de suspension obligatoire (5 caractères minimum).';
  end if;

  select * into v_profile from public.profiles where id = p_uid for update;
  if not found then
    raise exception 'Compte introuvable.';
  end if;

  -- `profiles.blocked` est protégé par guard_profile : on écrit en SECURITY DEFINER.
  update public.profiles set blocked = coalesce(p_blocked, false) where id = p_uid;

  if coalesce(p_blocked, false) then
    update public.technicians set available = false where id = p_uid;
    perform public.notify_user(p_uid, 'Compte suspendu',
      coalesce(nullif(trim(p_reason), ''), 'Votre compte a été suspendu par l''administration.'), null);
  else
    perform public.notify_user(p_uid, 'Compte réactivé',
      'Votre compte Go Dépanne est de nouveau actif.', null);
  end if;

  perform public._admin_journal(
    auth.uid(),
    case when coalesce(p_blocked, false) then 'user.suspend' else 'user.reactivate' end,
    'profile', p_uid::text,
    jsonb_build_object('blockedBefore', v_profile.blocked, 'blockedAfter', coalesce(p_blocked, false)),
    p_reason
  );

  return jsonb_build_object('ok', true, 'uid', p_uid, 'blocked', coalesce(p_blocked, false));
end;
$$;

-- 4.4 Changement de rôle « métier » (client <-> technicien).
--     Le rôle `admin` passe exclusivement par admin_grant_admin / admin_revoke_admin.
create or replace function public.admin_set_role(p_uid uuid, p_role text, p_reason text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_profile public.profiles;
  v_due integer := 0;
  v_active integer := 0;
begin
  if not public.is_admin() then
    raise exception 'Réservé à l''administration.';
  end if;
  if p_uid is null or p_uid = auth.uid() then
    raise exception 'Compte invalide.';
  end if;
  if p_role not in ('client', 'technician') then
    raise exception 'Rôle non autorisé ici. Les administrateurs se gèrent via admin_grant_admin.';
  end if;

  select * into v_profile from public.profiles where id = p_uid for update;
  if not found then
    raise exception 'Compte introuvable.';
  end if;
  if v_profile.role = 'admin' then
    raise exception 'Retirez d''abord le rôle administrateur.';
  end if;
  if v_profile.role = p_role then
    return jsonb_build_object('ok', true, 'unchanged', true);
  end if;

  if p_role = 'technician' then
    insert into public.technicians (id, name, services, city, indicative_price, available, verified, verification_status)
    values (p_uid, v_profile.name, array['autres']::text[],
            coalesce(v_profile.city, 'Ouagadougou'), 5000, false, false, 'not_submitted')
    on conflict (id) do nothing;
    insert into public.technician_private (id) values (p_uid) on conflict (id) do nothing;
  else
    select coalesce(commission_due, 0) into v_due from public.technician_private where id = p_uid;
    select count(*) into v_active from public.missions
     where technician_id = p_uid and status in ('pending', 'accepted', 'en_route', 'in_progress');
    if coalesce(v_due, 0) > 0 then
      raise exception 'Commission due non soldée (%).', v_due;
    end if;
    if v_active > 0 then
      raise exception 'Missions en cours (%). Terminez-les avant de changer le rôle.', v_active;
    end if;
    update public.technicians set available = false where id = p_uid;
  end if;

  update public.profiles set role = p_role where id = p_uid;

  perform public._admin_journal(auth.uid(), 'user.role', 'profile', p_uid::text,
    jsonb_build_object('before', v_profile.role, 'after', p_role), p_reason);

  return jsonb_build_object('ok', true, 'uid', p_uid, 'role', p_role);
end;
$$;

-- 4.5 Gestion des administrateurs autorisés (anti-auto-promotion, anti-verrouillage)
create or replace function public.admin_list_admins()
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $$
declare
  v_result jsonb;
begin
  if not public.is_admin() then
    raise exception 'Réservé à l''administration.';
  end if;
  select coalesce(jsonb_agg(row_to_json(x)::jsonb order by x.email), '[]'::jsonb) into v_result
  from (
    select a.email,
           true as in_allowlist,
           (p.id is not null) as has_account,
           p.id as profile_id,
           coalesce(p.role, 'client') as role,
           p.created_at,
           (a.email = (select email from public.profiles where id = auth.uid())) as is_self
    from public.admin_allowlist a
    left join public.profiles p on lower(p.email) = lower(a.email)
  ) x;
  return v_result;
end;
$$;

create or replace function public.admin_grant_admin(p_email text, p_reason text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_email text := lower(trim(coalesce(p_email, '')));
  v_self text;
  v_uid uuid;
begin
  if not public.is_admin() then
    raise exception 'Réservé à l''administration.';
  end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'Adresse e-mail invalide.';
  end if;
  select lower(email) into v_self from public.profiles where id = auth.uid();

  insert into public.admin_allowlist (email) values (v_email) on conflict (email) do nothing;
  select id into v_uid from public.profiles where lower(email) = v_email;
  if v_uid is not null then
    update public.profiles set role = 'admin' where id = v_uid;
  end if;

  perform public._admin_journal(auth.uid(), 'admin.grant', 'admin_allowlist', v_email,
    jsonb_build_object('profileLinked', v_uid is not null), p_reason);

  return jsonb_build_object('ok', true, 'email', v_email, 'linked', v_uid is not null);
end;
$$;

create or replace function public.admin_revoke_admin(p_email text, p_reason text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_email text := lower(trim(coalesce(p_email, '')));
  v_uid uuid;
  v_self uuid := auth.uid();
  v_remaining integer;
begin
  if not public.is_admin() then
    raise exception 'Réservé à l''administration.';
  end if;
  if v_email = '' then
    raise exception 'Adresse e-mail invalide.';
  end if;

  select id into v_uid from public.profiles where lower(email) = v_email;
  if v_uid is not null and v_uid = v_self then
    raise exception 'Impossible de se retirer soi-même ses propres droits.';
  end if;

  delete from public.admin_allowlist where lower(email) = v_email;
  if v_uid is not null then
    update public.profiles set role = 'client' where id = v_uid and role = 'admin';
    -- Un ancien admin technicien retrouve son rôle métier d'origine s'il existe encore.
    update public.profiles p set role = 'technician'
     where p.id = v_uid and p.role = 'client'
       and exists (select 1 from public.technicians t where t.id = v_uid);
  end if;

  select count(*) into v_remaining from public.profiles where role = 'admin';
  if v_remaining = 0 then
    raise exception 'Opération refusée : il doit rester au moins un administrateur.';
  end if;

  perform public._admin_journal(auth.uid(), 'admin.revoke', 'admin_allowlist', v_email, '{}'::jsonb, p_reason);
  return jsonb_build_object('ok', true, 'email', v_email);
end;
$$;

-- 4.6 Lecture des transactions vérifiées (historique des confirmations)
create or replace function public.admin_payment_detail(p_payment uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $$
declare
  v_pay public.payments;
  v_result jsonb;
begin
  if not public.is_admin() then
    raise exception 'Réservé à l''administration.';
  end if;
  select * into v_pay from public.payments where id = p_payment;
  if not found then
    raise exception 'Transaction introuvable.';
  end if;

  select jsonb_build_object(
    'payment', to_jsonb(v_pay),
    'user', (select jsonb_build_object('id', p.id, 'name', p.name, 'role', p.role, 'blocked', p.blocked)
             from public.profiles p where p.id = v_pay.uid),
    'mission', (select jsonb_build_object('id', m.id, 'status', m.status, 'payment_status', m.payment_status,
                                          'agreed_price', m.agreed_price, 'commission_amount', m.commission_amount,
                                          'client_name', m.client_name, 'technician_name', m.technician_name)
                from public.missions m where m.id = v_pay.mission_id),
    'ledger', coalesce((select jsonb_agg(to_jsonb(l) order by l.created_at)
                        from public.financial_ledger l where l.payment_id = v_pay.id), '[]'::jsonb),
    'entitlement', (select to_jsonb(e) from public.technician_entitlements e where e.payment_id = v_pay.id limit 1),
    'verifications', coalesce((select jsonb_agg(jsonb_build_object(
                                  'at', a.created_at, 'action', a.action, 'note', a.note,
                                  'actor', a.actor_email, 'payload', a.payload) order by a.created_at)
                               from public.admin_actions a
                              where a.target_type = 'payment' and a.target_id = v_pay.id::text), '[]'::jsonb)
  ) into v_result;
  return v_result;
end;
$$;

-- ---------------------------------------------------------------------
-- 5. Privilèges d'exécution des nouvelles fonctions
-- ---------------------------------------------------------------------
revoke all on function public.log_admin_action(text, text, text, jsonb, text) from public, anon;
revoke all on function public.admin_dashboard_stats() from public, anon;
revoke all on function public.admin_refresh_stats() from public, anon;
revoke all on function public.admin_update_monetization(jsonb, text) from public, anon;
revoke all on function public.admin_set_cgu_version(text, text) from public, anon;
revoke all on function public.admin_suspend_user(uuid, boolean, text) from public, anon;
revoke all on function public.admin_set_role(uuid, text, text) from public, anon;
revoke all on function public.admin_list_admins() from public, anon;
revoke all on function public.admin_grant_admin(text, text) from public, anon;
revoke all on function public.admin_revoke_admin(text, text) from public, anon;
revoke all on function public.admin_payment_detail(uuid) from public, anon;

grant execute on function public.log_admin_action(text, text, text, jsonb, text) to authenticated;
grant execute on function public.admin_dashboard_stats() to authenticated;
grant execute on function public.admin_refresh_stats() to authenticated;
grant execute on function public.admin_update_monetization(jsonb, text) to authenticated;
grant execute on function public.admin_set_cgu_version(text, text) to authenticated;
grant execute on function public.admin_suspend_user(uuid, boolean, text) to authenticated;
grant execute on function public.admin_set_role(uuid, text, text) to authenticated;
grant execute on function public.admin_list_admins() to authenticated;
grant execute on function public.admin_grant_admin(text, text) to authenticated;
grant execute on function public.admin_revoke_admin(text, text) to authenticated;
grant execute on function public.admin_payment_detail(uuid) to authenticated;

-- Le journal ne s'édite pas : on retire même les privilèges superflus.
revoke all on public.admin_actions from anon, authenticated;
grant select on public.admin_actions to authenticated;

revoke all on public.mission_events from anon, authenticated;
grant select on public.mission_events to authenticated;

alter table public.admin_actions replica identity full;
alter table public.mission_events replica identity full;

notify pgrst, 'reload schema';
