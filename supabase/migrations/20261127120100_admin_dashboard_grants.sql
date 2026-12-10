-- =====================================================================
-- GO DÉPANNE — Tableau de bord administrateur
-- Migration 2/2 : durcissement des privilèges de table.
--
-- Objectif : supprimer les privilèges NON UTILISÉS par l'application
-- Flutter et par le portail web, sans jamais retirer ceux qu'ils
-- utilisent réellement (inventaire `grep .insert/.update/.delete/.upsert`
-- sur lib/ — voir docs/AUDIT_TABLEAU_ADMIN.md §7).
--
-- Aucune politique RLS n'est désactivée. Aucune donnée n'est touchée.
-- Le RLS reste la seule source de vérité d'accès ; ce durcissement
-- retire en plus TRUNCATE (qui, lui, ignore le RLS) et les écritures
-- qu'aucune politique n'autorise.
-- =====================================================================

begin;

-- 1. TRUNCATE n'est soumis à AUCUNE politique RLS. On le retire partout.
revoke truncate on all tables in schema public from anon, authenticated;

-- 2. Tables financières / d'audit : lecture seule pour les rôles clients.
--    (payments est déjà SELECT only ; on réaffirme par sécurité.)
revoke insert, update, delete, references, trigger on public.financial_ledger from authenticated;
revoke insert, update, delete, references, trigger on public.kyc_reviews       from authenticated;
revoke insert, update, delete, references, trigger on public.mission_disputes  from authenticated;
revoke insert, update, delete, references, trigger on public.technician_entitlements from authenticated;
revoke insert, update, delete, references, trigger on public.payments          from authenticated;
revoke insert, update, delete, references, trigger on public.stats             from authenticated;
revoke insert, update, delete, references, trigger on public.admin_allowlist   from authenticated;

grant select on public.financial_ledger      to authenticated;
grant select on public.kyc_reviews           to authenticated;
grant select on public.mission_disputes      to authenticated;
grant select on public.technician_entitlements to authenticated;
grant select on public.payments              to authenticated;
grant select on public.stats                 to authenticated;

-- `admin_allowlist` reste illisible côté client : tout passe par les RPC
-- admin_list_admins / admin_grant_admin / admin_revoke_admin.

-- 3. Tables de contenu : on retire DELETE là où aucune politique ne l'ouvre.
revoke delete, references, trigger on public.messages             from authenticated;
revoke delete, references, trigger on public.notifications        from authenticated;
revoke delete, references, trigger on public.profiles             from authenticated;
revoke delete, references, trigger on public.technicians          from authenticated;
revoke delete, references, trigger on public.technician_private   from authenticated;
revoke delete, references, trigger on public.missions             from authenticated;
revoke delete, references, trigger on public.technician_locations from authenticated;
revoke insert, delete, references, trigger on public.settings      from authenticated;

-- 4. Réaffirmation explicite de ce que l'application utilise vraiment.
grant select, insert, update on public.profiles             to authenticated;
grant select, insert, update on public.technicians          to authenticated;
grant select, insert, update on public.technician_private   to authenticated;
grant select, insert, update on public.technician_locations to authenticated;
grant select, insert, update on public.missions             to authenticated;
grant select, insert          on public.messages            to authenticated;
grant select, update          on public.notifications       to authenticated;
grant select, update          on public.settings            to authenticated;
grant select, insert, update, delete on public.device_tokens to authenticated;

-- 5. `claim_admin` n'est plus exposée à `anon` (déjà retiré en 20261113120000,
--    réaffirmé ici après les `GRANT ALL ... TO authenticated` historiques).
revoke all on function public.claim_admin() from anon, public;
grant execute on function public.claim_admin() to authenticated;

-- 6. Vérification interne du durcissement : la migration échoue si un
--    privilège interdit subsiste.
do $$
declare
  v_bad text;
begin
  select string_agg(table_name || ':' || grantee || ':' || privilege_type, ', ')
    into v_bad
  from information_schema.role_table_grants
  where table_schema = 'public'
    and grantee in ('anon', 'authenticated')
    and (
      privilege_type = 'TRUNCATE'
      or (privilege_type in ('INSERT', 'UPDATE', 'DELETE') and table_name in (
            'financial_ledger', 'kyc_reviews', 'mission_disputes',
            'technician_entitlements', 'payments', 'stats', 'admin_allowlist',
            'admin_actions', 'mission_events'))
    );
  if v_bad is not null then
    raise exception 'Durcissement incomplet : %', v_bad;
  end if;
end $$;

commit;

notify pgrst, 'reload schema';
