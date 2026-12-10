-- Garde explicite sur les agrégats : le tableau de bord ne renvoie rien
-- à un compte non administrateur, tout en gardant SECURITY INVOKER
-- (les chiffres restent filtrés par le RLS).
-- Corps complet : voir l'historique des migrations Supabase
-- (nom de migration : admin_stats_require_admin).
create or replace function public.admin_dashboard_stats()
returns jsonb
language plpgsql
stable
security invoker
set search_path to 'public'
as $$
declare
  v_result jsonb;
begin
  if not public.is_admin() then
    raise exception 'Réservé à l''administration.';
  end if;

  with p as (
    select count(*) as users_total,
           count(*) filter (where role = 'client') as clients,
           count(*) filter (where role = 'technician') as technicians_total,
           count(*) filter (where role = 'admin') as admins,
           count(*) filter (where blocked) as blocked
    from public.profiles where deleted_at is null
  ),
  t as (
    select count(*) as total,
           count(*) filter (where verified) as verified,
           count(*) filter (where available and verified) as available,
           count(*) filter (where verification_status in ('pending','under_review')) as kyc_waiting,
           count(*) filter (where verification_status = 'incomplete') as kyc_incomplete,
           count(*) filter (where premium_until > now()) as premium_active,
           count(*) filter (where featured_until > now()) as featured_active
    from public.technicians
  ),
  m as (
    select count(*) as total,
           count(*) filter (where status in ('pending','accepted','en_route','in_progress')) as in_progress,
           count(*) filter (where status = 'completed') as completed,
           count(*) filter (where status = 'cancelled') as cancelled,
           count(*) filter (where status = 'refused') as refused,
           coalesce(sum(agreed_price) filter (where status = 'completed'), 0) as volume_completed,
           coalesce(sum(commission_amount) filter (where status = 'completed'), 0) as commission_generated,
           coalesce(sum(commission_amount) filter (where status = 'completed' and commission_paid), 0) as commission_collected,
           count(*) filter (where payment_status = 'cash') as cash_missions,
           count(*) filter (where payment_status = 'paid') as paid_missions,
           count(*) filter (where payment_status = 'unpaid') as unpaid_missions
    from public.missions
  ),
  pay as (
    select count(*) as total,
           count(*) filter (where upper(status) = 'PENDING') as pending,
           count(*) filter (where upper(status) = 'SUCCESS') as success,
           count(*) filter (where upper(status) = 'FAILED') as failed,
           count(*) filter (where upper(status) = 'CANCELLED') as cancelled,
           coalesce(sum(amount) filter (where upper(status) = 'SUCCESS'), 0) as volume_success,
           coalesce(sum(amount) filter (where upper(status) = 'SUCCESS' and type = 'mission_full'), 0) as revenue_missions,
           coalesce(sum(amount) filter (where upper(status) = 'SUCCESS' and type = 'commission'), 0) as revenue_commission,
           coalesce(sum(amount) filter (where upper(status) = 'SUCCESS' and type in ('subscription','boost')), 0) as revenue_paid_services,
           count(*) filter (where upper(status) = 'PENDING' and type in ('subscription','boost')) as paid_services_pending
    from public.payments
  ),
  d as (
    select coalesce(sum(commission_due), 0) as commission_due_total,
           coalesce(sum(total_earnings), 0) as technician_earnings_total
    from public.technician_private
  ),
  e as (
    select count(*) filter (where kind = 'subscription' and status = 'active' and expires_at > now()) as subs_active,
           count(*) filter (where kind = 'subscription' and (status <> 'active' or expires_at <= now())) as subs_expired,
           count(*) filter (where kind = 'boost' and status = 'active' and expires_at > now()) as boosts_active,
           count(*) filter (where kind = 'subscription') as subs_total,
           count(*) filter (where kind = 'boost') as boosts_total,
           coalesce(sum(amount), 0) as paid_services_volume
    from public.technician_entitlements
  ),
  l as (
    select count(*) as entries,
           coalesce(sum(gross_amount), 0) as gross_total,
           coalesce(sum(commission_delta), 0) as commission_total,
           coalesce(sum(net_amount), 0) as net_total
    from public.financial_ledger
  )
  select jsonb_build_object(
    'generatedAt', now(),
    'users',        (select to_jsonb(x) from p x),
    'technicians',  (select to_jsonb(x) from t x),
    'missions',     (select to_jsonb(x) from m x),
    'payments',     (select to_jsonb(x) from pay x),
    'commissions',  (select to_jsonb(x) from d x),
    'entitlements', (select to_jsonb(x) from e x),
    'ledger',       (select to_jsonb(x) from l x)
  ) into v_result;

  return v_result;
end;
$$;

revoke all on function public.admin_dashboard_stats() from public, anon;
grant execute on function public.admin_dashboard_stats() to authenticated;
