-- Go Dépanne — Lot 4 : paiements SasPay idempotents et vérifiés côté serveur.
--
-- Problèmes corrigés :
--  1. un webhook rejoué pouvait retraiter un paiement (aucun journal d'événements) ;
--  2. `apply_payment_success` faisait confiance au montant transmis sans le comparer
--     au montant réellement demandé à SasPay ;
--  3. aucun garde-fou contre deux encaissements successifs sur la même mission ;
--  4. les packs numériques pouvaient encore être achetés depuis l'application
--     mobile (retiré de l'application ; service interdit côté serveur).
--
-- Aucune donnée n'est supprimée : on ajoute des colonnes, un journal et des
-- contraintes. Les paiements existants restent lisibles tels quels.

-- ---------------------------------------------------------------------------
-- 1. Journal des événements SasPay (idempotence et traçabilité)
-- ---------------------------------------------------------------------------
create table if not exists public.saspay_events (
  id uuid primary key default gen_random_uuid(),
  event_type text not null,
  saspay_payment_id text,
  event_key text not null,
  payload jsonb,
  signature_ok boolean not null default false,
  status text not null default 'received'
    check (status in ('received', 'verified', 'applied', 'ignored', 'failed')),
  error text,
  payment_id uuid references public.payments(id) on delete set null,
  received_at timestamptz not null default now(),
  processed_at timestamptz
);

-- Deux livraisons du même événement (même type + même transaction) ne peuvent
-- pas coexister : c'est la garantie d'idempotence du webhook.
create unique index if not exists saspay_events_key
  on public.saspay_events (event_key);

create index if not exists saspay_events_problem
  on public.saspay_events (received_at desc)
  where status in ('failed', 'ignored');

alter table public.saspay_events enable row level security;

drop policy if exists saspay_events_admin_read on public.saspay_events;
create policy saspay_events_admin_read on public.saspay_events
for select to authenticated using (public.is_admin());

revoke all on public.saspay_events from anon, authenticated;
grant select on public.saspay_events to authenticated;
grant all on public.saspay_events to service_role;

-- ---------------------------------------------------------------------------
-- 2. Traçabilité des paiements
-- ---------------------------------------------------------------------------
alter table public.payments
  add column if not exists provider_amount integer,
  add column if not exists provider_status text,
  add column if not exists verified_source text,
  add column if not exists webhook_event_key text;

comment on column public.payments.provider_amount is
  'Montant réellement confirmé par SasPay, en XOF entier. Renseigné à la vérification.';

-- Un paiement SUCCESS ne doit jamais repasser à un autre état : cette contrainte
-- bloque les régressions d'état (webhook en retard, code fautif, requête manuelle).
-- Le passage FAILED → SUCCESS reste possible (webhook arrivé après un échec
-- déclaré côté application), mais seulement avec un montant vérifié : c'est
-- `apply_payment_success` qui l'impose.
create or replace function public.guard_payment_status()
returns trigger
language plpgsql
as $$
begin
  if old.status = 'SUCCESS' and new.status <> 'SUCCESS' then
    raise exception 'Un paiement confirmé ne peut pas changer d''état (%).', old.id;
  end if;
  return new;
end;
$$;

drop trigger if exists payments_status_guard on public.payments;
create trigger payments_status_guard
before update on public.payments
for each row execute function public.guard_payment_status();

-- ---------------------------------------------------------------------------
-- 3. apply_payment_success : montant vérifié obligatoire, idempotente
-- ---------------------------------------------------------------------------
create or replace function public.apply_payment_success(
  p_payment_id uuid,
  p_status text,
  p_amount integer,
  p_reference text,
  p_saspay_id text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_pay public.payments;
  v_mission public.missions;
  v_tech public.technicians;
  v_tech_id uuid;
  v_new_balance integer := 0;
  v_remaining integer := 0;
  v_settled_ids uuid[] := array[]::uuid[];
  v_row record;
  v_start timestamptz;
  v_end timestamptz;
  v_source text;
begin
  -- Seul le serveur (service_role) peut confirmer un encaissement.
  if coalesce(auth.role(), '') <> 'service_role'
     and current_user not in ('postgres', 'supabase_admin', 'service_role') then
    raise exception 'Réservé au serveur.';
  end if;

  -- Verrou : deux webhooks simultanés traitent le même paiement l'un après l'autre.
  select * into v_pay from public.payments where id = p_payment_id for update;
  if not found then raise exception 'Paiement introuvable.'; end if;

  if v_pay.status = 'SUCCESS' then
    return jsonb_build_object('ok', true, 'already', true);
  end if;

  if upper(coalesce(p_status, '')) <> 'SUCCESS' then
    raise exception 'Statut de paiement invalide.';
  end if;

  -- Le montant vérifié doit correspondre exactement au montant demandé : ni
  -- inférieur (sous-paiement), ni supérieur (double paiement ou erreur de devise).
  if coalesce(p_amount, 0) <> v_pay.amount then
    raise exception 'Le montant confirmé (%) ne correspond pas au montant demandé (%).',
      coalesce(p_amount, 0), v_pay.amount;
  end if;

  -- Un paiement ne peut pas être rapproché d'une transaction SasPay déjà utilisée
  -- par un autre paiement.
  if p_saspay_id is not null and exists (
    select 1 from public.payments
    where saspay_payment_id = p_saspay_id and id <> p_payment_id
  ) then
    raise exception 'Transaction SasPay déjà rattachée à un autre paiement.';
  end if;

  update public.payments set
    status = 'SUCCESS',
    reference = coalesce(p_reference, reference),
    saspay_payment_id = coalesce(p_saspay_id, saspay_payment_id),
    provider_amount = p_amount,
    provider_status = 'SUCCESS',
    verified_source = 'saspay',
    verified_at = now()
  where id = p_payment_id;

  if v_pay.mission_id is not null then
    select * into v_mission from public.missions where id = v_pay.mission_id for update;
  end if;

  v_tech_id := case
    when v_pay.type in ('subscription', 'boost') then v_pay.uid
    when v_pay.type = 'commission' and v_pay.mission_id is null then v_pay.uid
    else v_mission.technician_id
  end;

  if v_pay.type = 'mission_full' and v_mission.id is not null then
    -- Double encaissement interdit : la mission est déjà réglée.
    if v_mission.payment_status in ('paid', 'cash') then
      raise exception 'Cette intervention est déjà réglée.';
    end if;

    update public.missions set
      payment_status = 'paid',
      payment_method = 'saspay',
      commission_amount = v_pay.commission_amount,
      commission_paid = true,
      payout_status = 'pending',
      updated_at = now()
    where id = v_mission.id;

    if v_tech_id is not null then
      update public.technician_private
      set total_earnings = total_earnings + coalesce(v_pay.technician_net, 0), updated_at = now()
      where id = v_tech_id
      returning commission_due into v_new_balance;
    end if;

    insert into public.financial_ledger (
      event_type, technician_id, client_id, mission_id, payment_id,
      gross_amount, commission_delta, net_amount, balance_after, actor_id, note
    ) values (
      'mission_saspay_paid', v_tech_id, v_mission.client_id, v_mission.id, v_pay.id,
      v_pay.amount, 0, coalesce(v_pay.technician_net, 0), v_new_balance, v_pay.uid,
      'Paiement intervention confirmé via SasPay'
    );

    update public.stats set revenue_xof = revenue_xof + coalesce(v_pay.commission_amount, 0) where id = 'global';
    perform public.notify_user(v_tech_id, 'Intervention payée', 'Le paiement client via SasPay est confirmé.', v_mission.id);

  elsif v_pay.type = 'commission' then
    if v_tech_id is not null then
      update public.technician_private
      set commission_due = greatest(0, commission_due - v_pay.amount), updated_at = now()
      where id = v_tech_id
      returning commission_due into v_new_balance;
    end if;

    if v_mission.id is not null then
      update public.missions set commission_paid = true, updated_at = now() where id = v_mission.id;
      v_settled_ids := array[v_mission.id];
    elsif v_tech_id is not null then
      select coalesce(sum(coalesce(commission_amount, 0)), 0)
      into v_remaining
      from public.missions
      where technician_id = v_tech_id
        and status = 'completed'
        and payment_status = 'cash'
        and commission_paid = false;

      v_remaining := greatest(0, v_remaining - v_new_balance);
      for v_row in
        select id, commission_amount from public.missions
        where technician_id = v_tech_id
          and status = 'completed'
          and payment_status = 'cash'
          and commission_paid = false
        order by created_at asc
        for update
      loop
        exit when v_remaining <= 0;
        if coalesce(v_row.commission_amount, 0) <= v_remaining then
          update public.missions set commission_paid = true, updated_at = now() where id = v_row.id;
          v_settled_ids := array_append(v_settled_ids, v_row.id);
          v_remaining := v_remaining - coalesce(v_row.commission_amount, 0);
        else
          exit;
        end if;
      end loop;
    end if;

    update public.payments set settled_mission_ids = v_settled_ids where id = p_payment_id;

    insert into public.financial_ledger (
      event_type, technician_id, mission_id, payment_id,
      gross_amount, commission_delta, net_amount, balance_after, actor_id, note, metadata
    ) values (
      'commission_settled', v_tech_id, v_pay.mission_id, v_pay.id,
      v_pay.amount, -v_pay.amount, 0, v_new_balance, v_pay.uid,
      'Règlement de commission confirmé via SasPay',
      jsonb_build_object('settledMissionIds', v_settled_ids)
    );

    update public.stats set revenue_xof = revenue_xof + v_pay.amount where id = 'global';
    perform public.notify_user(v_tech_id, 'Commission réglée', 'Paiement de ' || v_pay.amount || ' F CFA confirmé.', v_pay.mission_id);

  elsif v_pay.type in ('subscription', 'boost') then
    select * into v_tech from public.technicians where id = v_pay.uid for update;
    v_source := case when v_pay.source = 'web_portal' then 'saspay_web' else 'saspay_direct' end;

    if v_pay.type = 'subscription' then
      v_start := greatest(coalesce(v_tech.premium_until, now()), now());
      v_end := v_start + make_interval(days => coalesce(v_pay.days, 30));
      update public.technicians set premium_until = v_end, updated_at = now() where id = v_pay.uid;
      update public.technician_private set commission_rate = coalesce(v_pay.premium_rate, commission_rate), updated_at = now() where id = v_pay.uid;
    else
      v_start := greatest(coalesce(v_tech.featured_until, now()), now());
      v_end := v_start + make_interval(days => coalesce(v_pay.days, 7));
      update public.technicians set featured_until = v_end, updated_at = now() where id = v_pay.uid;
    end if;

    insert into public.technician_entitlements (
      technician_id, kind, source, payment_id, amount, days, starts_at, expires_at, status
    ) values (
      v_pay.uid, v_pay.type, v_source, v_pay.id, v_pay.amount, coalesce(v_pay.days, 7), v_start, v_end, 'active'
    );

    insert into public.financial_ledger (
      event_type, technician_id, payment_id, gross_amount, net_amount, actor_id, note
    ) values (
      case when v_pay.type = 'subscription' then 'premium_purchased' else 'boost_purchased' end,
      v_pay.uid, v_pay.id, v_pay.amount, 0, v_pay.uid,
      case when v_pay.type = 'subscription' then 'Activation Premium (' || coalesce(v_pay.days, 30) || ' j)' else 'Activation Mise en avant (' || coalesce(v_pay.days, 7) || ' j)' end
    );

    update public.stats set revenue_xof = revenue_xof + v_pay.amount where id = 'global';
    perform public.notify_user(
      v_pay.uid,
      case when v_pay.type = 'subscription' then 'Pack Premium actif' else 'Mise en avant active' end,
      'Actif jusqu''au ' || to_char(v_end at time zone 'Africa/Ouagadougou', 'DD/MM/YYYY HH24:MI') || '.',
      null
    );
  end if;

  return jsonb_build_object('ok', true, 'paymentId', p_payment_id);
end;
$$;

revoke all on function public.apply_payment_success(uuid, text, integer, text, text) from public, anon, authenticated;
grant execute on function public.apply_payment_success(uuid, text, integer, text, text) to service_role;

-- ---------------------------------------------------------------------------
-- 4. Les packs numériques ne sont plus vendus depuis l'application mobile
-- ---------------------------------------------------------------------------
create or replace function public.guard_digital_payment_source()
returns trigger
language plpgsql
as $$
begin
  if new.type in ('subscription', 'boost') and new.source is distinct from 'web_portal' then
    raise exception 'Les packs numériques sont vendus uniquement depuis l''espace web professionnel.';
  end if;
  return new;
end;
$$;

drop trigger if exists payments_digital_source_guard on public.payments;
create trigger payments_digital_source_guard
before insert on public.payments
for each row execute function public.guard_digital_payment_source();

-- Les paiements numériques encore en attente et créés depuis le mobile sont clos :
-- ils ne peuvent plus aboutir avec le nouveau garde-fou.
update public.payments
   set status = 'FAILED',
       error = 'Offre numérique retirée de l''application mobile (lot 4).'
 where type in ('subscription', 'boost')
   and status = 'PENDING'
   and coalesce(source, 'app') <> 'web_portal';

notify pgrst, 'reload schema';
