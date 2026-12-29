-- =====================================================================
-- GO DÉPANNE — Mode maintenance contrôlé par l'administration.
--
-- Principe de sécurité (défense en profondeur, tout côté serveur) :
--   1. `app_settings` : ligne unique, lecture pour tous les authentifiés,
--      AUCUNE écriture directe (ni politique RLS d'écriture, ni droits) ;
--   2. le seul point d'entrée est `set_maintenance()` (SECURITY DEFINER),
--      qui exige `is_admin()` ET une session `aal2` (double authentification
--      vérifiée sur le claim `aal` du JWT, pas seulement dans l'interface) ;
--   3. chaque changement est inscrit dans `admin_actions` (journal immuable) ;
--   4. un déclencheur interdit la suppression et toute ligne autre que `app`.
-- =====================================================================

create table if not exists public.app_settings (
  id                   text primary key default 'app' check (id = 'app'),
  maintenance_enabled  boolean     not null default false,
  maintenance_message  text        not null default '',
  updated_by           uuid,
  updated_at           timestamptz not null default now()
);

alter table public.app_settings enable row level security;

-- Lecture : tous les comptes authentifiés (nécessaire pour afficher l'écran).
drop policy if exists app_settings_read on public.app_settings;
create policy app_settings_read on public.app_settings
  for select to authenticated
  using (true);

-- Aucune politique d'écriture et aucun droit : la modification passe
-- exclusivement par set_maintenance().
revoke insert, update, delete on public.app_settings from anon, authenticated;

-- Garde-fou : ligne unique `app`, jamais supprimée, jamais écrite en direct.
create or replace function public.guard_app_settings()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if current_user in ('postgres', 'supabase_admin', 'service_role') then
    return coalesce(new, old);
  end if;
  if tg_op = 'DELETE' then
    raise exception 'Les réglages de l''application ne peuvent pas être supprimés.';
  end if;
  if new.id <> 'app' then
    raise exception 'Une seule ligne de réglages (id ''app'') est autorisée.';
  end if;
  raise exception 'Modifiez les réglages via set_maintenance().';
end;
$$;

drop trigger if exists app_settings_guard on public.app_settings;
create trigger app_settings_guard
  before insert or update or delete on public.app_settings
  for each row execute function public.guard_app_settings();

-- Niveau d'assurance réel de la session (claim `aal` du JWT).
create or replace function public.session_is_mfa()
returns boolean
language sql
stable
set search_path = public
as $$
  select coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2';
$$;

revoke all on function public.session_is_mfa() from public, anon;
grant execute on function public.session_is_mfa() to authenticated;

-- Unique point d'entrée : administration + double authentification, et
-- journalisation systématique dans admin_actions.
create or replace function public.set_maintenance(p_enabled boolean, p_message text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'Réservé à l''administration.';
  end if;
  if not public.session_is_mfa() then
    raise exception 'Double authentification requise pour cette action.';
  end if;
  if p_enabled is null then
    raise exception 'État de maintenance manquant.';
  end if;
  p_message := coalesce(left(trim(coalesce(p_message, '')), 280), '');

  update public.app_settings
     set maintenance_enabled = p_enabled,
         maintenance_message = p_message,
         updated_by          = auth.uid(),
         updated_at          = now()
   where id = 'app';
  if not found then
    insert into public.app_settings (id, maintenance_enabled, maintenance_message, updated_by)
    values ('app', p_enabled, p_message, auth.uid());
  end if;

  insert into public.admin_actions
    (actor_id, actor_email, action, target_type, target_id, payload, note)
  values (
    auth.uid(),
    auth.jwt() ->> 'email',
    case when p_enabled then 'maintenance_on' else 'maintenance_off' end,
    'app_settings',
    'app',
    jsonb_build_object('maintenance_enabled', p_enabled, 'message', p_message),
    'Mode maintenance'
  );

  return jsonb_build_object(
    'maintenance_enabled', p_enabled,
    'maintenance_message', p_message
  );
end;
$$;

revoke all on function public.set_maintenance(boolean, text) from public, anon;
grant execute on function public.set_maintenance(boolean, text) to authenticated;

-- Ligne unique initiale : maintenance inactive.
insert into public.app_settings (id) values ('app') on conflict (id) do nothing;
