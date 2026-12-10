-- Tests pgTap — Lot 4 : paiements SasPay idempotents et vérifiés côté serveur.
--
-- À exécuter en préproduction après la migration `saspay_idempotent` :
--   psql "$DATABASE_URL" -f supabase/tests/03_saspay_idempotent_test.sql
-- Les tests créent leurs propres lignes (préfixe « test-lot4 ») et les
-- suppriment à la fin : aucun impact sur des données réelles.

begin;
select plan(11);

-- Contexte : un client, un dépanneur, une mission terminée.
insert into public.profiles (id, role, name, phone, email)
values
  ('00000000-0000-4000-8000-000000000010', 'client', 'Test Client', '+22670000010', 'test-client@example.invalid'),
  ('00000000-0000-4000-8000-000000000011', 'technician', 'Test Tech', '+22670000011', 'test-tech@example.invalid')
on conflict (id) do nothing;

-- technician_private référence technicians : la ligne technique doit exister.
insert into public.technicians (id, name, verified)
values ('00000000-0000-4000-8000-000000000011', 'Test Tech', true)
on conflict (id) do nothing;

insert into public.technician_private (id) values ('00000000-0000-4000-8000-000000000011')
on conflict (id) do nothing;

insert into public.missions (id, client_id, technician_id, status, agreed_price, payment_status)
values (
  '00000000-0000-4000-8000-000000000020',
  '00000000-0000-4000-8000-000000000010',
  '00000000-0000-4000-8000-000000000011',
  'completed', 5000, 'pending'
)
on conflict (id) do nothing;

insert into public.payments (id, uid, type, mission_id, amount, status, source)
values (
  '00000000-0000-4000-8000-000000000030',
  '00000000-0000-4000-8000-000000000010',
  'mission_full',
  '00000000-0000-4000-8000-000000000020',
  5000, 'PENDING', 'app'
)
on conflict (id) do nothing;

-- 1-2. Un montant différent du montant demandé est refusé (sous-paiement).
select throws_ok(
  $$select public.apply_payment_success(
      '00000000-0000-4000-8000-000000000030', 'SUCCESS', 4000, 'ref', 'tx-partiel')$$,
  'P0001',
  null,
  'Un encaissement partiel ne valide pas le paiement'
);

-- 3. Un montant supérieur est refusé aussi (devise ou double paiement).
select throws_ok(
  $$select public.apply_payment_success(
      '00000000-0000-4000-8000-000000000030', 'SUCCESS', 10000, 'ref', 'tx-double')$$,
  'P0001',
  null,
  'Un montant supérieur au montant demandé est refusé'
);

-- 4. Le bon montant valide.
select lives_ok(
  $$select public.apply_payment_success(
      '00000000-0000-4000-8000-000000000030', 'SUCCESS', 5000, 'ref-ok', 'tx-ok')$$,
  'Montant exact : paiement appliqué'
);

select is(
  (select status from public.payments where id = '00000000-0000-4000-8000-000000000030'),
  'SUCCESS',
  'Le paiement passe en SUCCESS'
);

select is(
  (select provider_amount from public.payments where id = '00000000-0000-4000-8000-000000000030'),
  5000,
  'Le montant vérifié est enregistré'
);

-- 5. Rejouer la confirmation ne change rien (idempotence).
select lives_ok(
  $$select public.apply_payment_success(
      '00000000-0000-4000-8000-000000000030', 'SUCCESS', 5000, 'ref-ok', 'tx-ok')$$,
  'Rejouer apply_payment_success est sans effet'
);

select is(
  (select count(*)::int from public.financial_ledger
    where payment_id = '00000000-0000-4000-8000-000000000030'),
  1,
  'Une seule écriture comptable malgré le rejeu'
);

-- 6. Une transaction SasPay déjà utilisée ne peut pas servir deux paiements.
insert into public.payments (id, uid, type, mission_id, amount, status, source)
values (
  '00000000-0000-4000-8000-000000000031',
  '00000000-0000-4000-8000-000000000010',
  'mission_full',
  '00000000-0000-4000-8000-000000000020',
  5000, 'PENDING', 'app'
)
on conflict (id) do nothing;

select throws_ok(
  $$select public.apply_payment_success(
      '00000000-0000-4000-8000-000000000031', 'SUCCESS', 5000, 'ref', 'tx-ok')$$,
  'P0001',
  null,
  'Une transaction SasPay ne peut pas confirmer deux paiements'
);

-- 7. Un paiement SUCCESS ne peut pas repasser en arrière.
select throws_ok(
  $$update public.payments set status = 'FAILED'
     where id = '00000000-0000-4000-8000-000000000030'$$,
  'P0001',
  null,
  'Un paiement confirmé ne peut pas redevenir FAILED'
);

-- 8. Les événements SasPay sont uniques par (type, transaction).
insert into public.saspay_events (event_type, saspay_payment_id, event_key, signature_ok)
values ('transaction.success', 'tx-ok', 'transaction.success:tx-ok', true)
on conflict (event_key) do nothing;

select throws_ok(
  $$insert into public.saspay_events (event_type, saspay_payment_id, event_key, signature_ok)
    values ('transaction.success', 'tx-ok', 'transaction.success:tx-ok', true)$$,
  '23505',
  null,
  'Un événement rejoué est refusé par l''index unique'
);

-- 9. Les packs numériques ne peuvent plus être achetés depuis l'application.
select throws_ok(
  $$insert into public.payments (uid, type, amount, source)
    values ('00000000-0000-4000-8000-000000000011', 'subscription', 5000, 'app')$$,
  'P0001',
  null,
  'Aucun paiement de pack numérique depuis l''application mobile'
);

select lives_ok(
  $$insert into public.payments (uid, type, amount, source)
    values ('00000000-0000-4000-8000-000000000011', 'subscription', 5000, 'web_portal')$$,
  'Le portail web peut vendre un pack numérique'
);

select * from finish();

rollback;
