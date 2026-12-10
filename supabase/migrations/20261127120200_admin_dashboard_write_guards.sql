-- GO DÉPANNE — Migration 3/3 : garde-fous d'écriture des tables sensibles.
-- Le RLS reste la première barrière ; ces triggers empêchent une écriture
-- directe (PostgREST) sur les tables qui ne doivent être modifiées que par
-- les Edge Functions (service_role) ou les RPC SECURITY DEFINER.
-- Aucune politique RLS n'est touchée, aucune donnée n'est modifiée.
begin;

grant update on public.settings to authenticated;
revoke delete, insert on public.settings from authenticated;

create or replace function public.guard_admin_only_tables()
returns trigger language plpgsql set search_path to 'public'
as $$
begin
  if current_user in ('postgres', 'supabase_admin', 'service_role') then
    return coalesce(new, old);
  end if;
  if tg_table_name = 'settings' then
    if not public.is_admin() then
      raise exception 'Réglages modifiables uniquement par un administrateur.';
    end if;
    return coalesce(new, old);
  end if;
  raise exception 'Écriture directe interdite sur %.', tg_table_name;
end;
$$;

drop trigger if exists settings_guard on public.settings;
create trigger settings_guard before insert or update or delete on public.settings
  for each row execute function public.guard_admin_only_tables();

drop trigger if exists admin_allowlist_guard on public.admin_allowlist;
create trigger admin_allowlist_guard before insert or update or delete on public.admin_allowlist
  for each row execute function public.guard_admin_only_tables();

drop trigger if exists admin_actions_guard on public.admin_actions;
create trigger admin_actions_guard before insert or update or delete on public.admin_actions
  for each row execute function public.guard_admin_only_tables();

drop trigger if exists mission_events_guard on public.mission_events;
create trigger mission_events_guard before insert or update or delete on public.mission_events
  for each row execute function public.guard_admin_only_tables();

drop trigger if exists stats_guard on public.stats;
create trigger stats_guard before insert or update or delete on public.stats
  for each row execute function public.guard_admin_only_tables();

drop trigger if exists payments_write_guard on public.payments;
create trigger payments_write_guard before insert or update or delete on public.payments
  for each row execute function public.guard_admin_only_tables();

-- Journalisation des vérifications de paiement demandées depuis le tableau de
-- bord : n'applique JAMAIS de statut, enregistre seulement la demande.
create or replace function public.log_payment_check(p_payment uuid)
returns void language plpgsql security definer set search_path to 'public'
as $$
declare
  v_status text;
begin
  if not public.is_admin() then
    raise exception 'Réservé à l''administration.';
  end if;
  select status into v_status from public.payments where id = p_payment;
  if not found then
    raise exception 'Transaction introuvable.';
  end if;
  perform public._admin_journal(auth.uid(), 'payment.verify_requested', 'payment', p_payment::text,
    jsonb_build_object('statusAtRequest', v_status));
end;
$$;

revoke all on function public.log_payment_check(uuid) from public, anon;
grant execute on function public.log_payment_check(uuid) to authenticated;

commit;
notify pgrst, 'reload schema';
