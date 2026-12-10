-- Go Dépanne — tests SQL de confidentialité (lot 2)
--
-- À exécuter sur une base de test (supabase db reset + supabase test db, ou psql
-- sur la base de préproduction). Chaque test lève une exception en cas d'échec.
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/02_privacy_storage_geo_test.sql
--
-- Ne jamais exécuter sur la production : le script crée puis annule des données.

begin;

create extension if not exists pgtap;

select plan(14);

-- ---------------------------------------------------------------------------
-- Jeu de données : deux clients, deux dépanneurs, deux missions
-- ---------------------------------------------------------------------------
insert into auth.users (id, instance_id, email, encrypted_password, email_confirmed_at,
                        raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values
  ('11111111-1111-1111-1111-111111111111', '00000000-0000-0000-0000-000000000000',
   'client-a@test.bf', crypt('Motdepasse1', gen_salt('bf')), now(),
   '{"provider":"email","providers":["email"]}', '{"role":"client"}', now(), now()),
  ('22222222-2222-2222-2222-222222222222', '00000000-0000-0000-0000-000000000000',
   'client-b@test.bf', crypt('Motdepasse1', gen_salt('bf')), now(),
   '{"provider":"email","providers":["email"]}', '{"role":"client"}', now(), now()),
  ('33333333-3333-3333-3333-333333333333', '00000000-0000-0000-0000-000000000000',
   'tech-a@test.bf', crypt('Motdepasse1', gen_salt('bf')), now(),
   '{"provider":"email","providers":["email"]}', '{"role":"technician"}', now(), now()),
  ('44444444-4444-4444-4444-444444444444', '00000000-0000-0000-0000-000000000000',
   'tech-b@test.bf', crypt('Motdepasse1', gen_salt('bf')), now(),
   '{"provider":"email","providers":["email"]}', '{"role":"technician"}', now(), now())
on conflict (id) do nothing;

insert into public.profiles (id, name, role, email, phone, blocked)
values
  ('11111111-1111-1111-1111-111111111111', 'Client A', 'client', 'client-a@test.bf', '+22670110001', false),
  ('22222222-2222-2222-2222-222222222222', 'Client B', 'client', 'client-b@test.bf', '+22670110002', false),
  ('33333333-3333-3333-3333-333333333333', 'Tech A', 'technician', 'tech-a@test.bf', '+22670110003', false),
  ('44444444-4444-4444-4444-444444444444', 'Tech B', 'technician', 'tech-b@test.bf', '+22670110004', false)
on conflict (id) do update set blocked = false;

insert into public.technicians (id, name, services, verified, available, verification_status)
values
  ('33333333-3333-3333-3333-333333333333', 'Tech A', array['electricite'], true, true, 'approved'),
  ('44444444-4444-4444-4444-444444444444', 'Tech B', array['electricite'], true, true, 'approved')
on conflict (id) do update set verified = true, available = true;

insert into public.missions (id, client_id, client_name, service_type, description, address,
                             city, lat, lng, indicative_price, status, technician_id)
values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '11111111-1111-1111-1111-111111111111',
   'Client A', 'electricite', 'Le disjoncteur saute sans arrêt.', 'Rue 12.34, Gounghin',
   'Ouagadougou', 12.3714277, -1.5196603, 5000, 'pending', null),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', '22222222-2222-2222-2222-222222222222',
   'Client B', 'electricite', 'Prise qui chauffe dans la cuisine.', 'Avenue 5, Zone du Bois',
   'Ouagadougou', 12.3900000, -1.4800000, 7000, 'pending', null)
on conflict (id) do nothing;

-- Photos : une par mission, dans le bucket privé
insert into storage.objects (id, bucket_id, name, owner, metadata)
values
  (gen_random_uuid(), 'issues', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/issue_1.jpg',
   '11111111-1111-1111-1111-111111111111', '{"mimetype":"image/jpeg"}'),
  (gen_random_uuid(), 'issues', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb/issue_1.jpg',
   '22222222-2222-2222-2222-222222222222', '{"mimetype":"image/jpeg"}')
on conflict do nothing;

-- Pièces KYC : une par dépanneur
insert into storage.objects (id, bucket_id, name, owner, metadata)
values
  (gen_random_uuid(), 'kyc', '33333333-3333-3333-3333-333333333333/front_1.jpg',
   '33333333-3333-3333-3333-333333333333', '{"mimetype":"image/jpeg"}'),
  (gen_random_uuid(), 'kyc', '44444444-4444-4444-4444-444444444444/front_1.jpg',
   '44444444-4444-4444-4444-444444444444', '{"mimetype":"image/jpeg"}')
on conflict do nothing;

-- ---------------------------------------------------------------------------
-- 1. Bucket privé
-- ---------------------------------------------------------------------------
select is(
  (select public from storage.buckets where id = 'issues'),
  false,
  'le bucket issues doit être privé'
);

-- ---------------------------------------------------------------------------
-- 2. KYC : A ne lit jamais les fichiers de B
-- ---------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims = '{"sub":"33333333-3333-3333-3333-333333333333","role":"authenticated"}';

select is(
  (select count(*)::int from storage.objects
    where bucket_id = 'kyc'
      and (storage.foldername(name))[1] = '44444444-4444-4444-4444-444444444444'),
  0,
  'le dépanneur A ne lit aucune pièce KYC du dépanneur B'
);

select is(
  (select count(*)::int from storage.objects
    where bucket_id = 'kyc'
      and (storage.foldername(name))[1] = '33333333-3333-3333-3333-333333333333'),
  1,
  'le dépanneur A lit sa propre pièce KYC'
);

-- ---------------------------------------------------------------------------
-- 3. Photos de panne : le client B ne voit pas la photo du client A
-- ---------------------------------------------------------------------------
set local request.jwt.claims = '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}';

select is(
  (select count(*)::int from storage.objects
    where bucket_id = 'issues'
      and name like 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/%'),
  0,
  'le client B ne voit pas la photo de la mission du client A'
);

select is(
  (select count(*)::int from storage.objects
    where bucket_id = 'issues'
      and name like 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb/%'),
  1,
  'le client B voit la photo de sa propre mission'
);

-- ---------------------------------------------------------------------------
-- 4. Dépanneur non affecté : aucune coordonnée exacte, aucune adresse
-- ---------------------------------------------------------------------------
set local request.jwt.claims = '{"sub":"33333333-3333-3333-3333-333333333333","role":"authenticated"}';

select is(
  (select count(*)::int from public.missions where status = 'pending'),
  0,
  'un dépanneur non affecté ne lit plus la table missions (il passe par la vue)'
);

select is(
  (select round(lat::numeric, 4) from public.open_missions_view
    where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'),
  12.3702::numeric,
  'la vue de diffusion ne renvoie que la latitude arrondie (~500 m)'
);

select is(
  (select address_approx from public.open_missions_view
    where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'),
  null,
  'la vue de diffusion ne renvoie pas l''adresse exacte'
);

select is(
  (select can_see_exact_address('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa')),
  false,
  'un dépanneur non affecté ne peut pas voir l''adresse exacte'
);

-- ---------------------------------------------------------------------------
-- 5. Dépanneur affecté : adresse exacte pendant la mission, plus après
-- ---------------------------------------------------------------------------
update public.missions
   set technician_id = '33333333-3333-3333-3333-333333333333', status = 'accepted'
 where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';

select is(
  (select can_see_exact_address('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa')),
  true,
  'le dépanneur affecté voit l''adresse exacte pendant la mission'
);

update public.missions
   set status = 'completed'
 where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';

select is(
  (select can_see_exact_address('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa')),
  false,
  'l''adresse exacte est révoquée après clôture'
);

update public.missions
   set status = 'cancelled'
 where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';

select is(
  (select address_revoked_at is not null from public.missions
    where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'),
  true,
  'l''annulation horodate la révocation de l''adresse'
);

-- ---------------------------------------------------------------------------
-- 6. Mission tierce : le dépanneur B ne lit rien de la mission du client A
-- ---------------------------------------------------------------------------
set local request.jwt.claims = '{"sub":"44444444-4444-4444-4444-444444444444","role":"authenticated"}';

select is(
  (select count(*)::int from public.missions
    where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'),
  0,
  'le dépanneur B ne lit pas la mission d''un autre dépanneur'
);

select is(
  (select count(*)::int from public.my_missions_view
    where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'),
  0,
  'la vue personnelle ne fuit pas la mission d''autrui'
);

-- ---------------------------------------------------------------------------
-- 7. Quota de photos (3 par mission) et type MIME contrôlés côté serveur
-- ---------------------------------------------------------------------------
reset role;
set local role service_role;

select throws_ok(
  $$ insert into storage.objects (id, bucket_id, name, metadata)
     values (gen_random_uuid(), 'issues', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb/issue_4.jpg',
             '{"mimetype":"image/jpeg"}') $$,
  'P0001',
  null,
  'le serveur refuse une quatrième photo pour la même mission'
);

select throws_ok(
  $$ insert into storage.objects (id, bucket_id, name, metadata)
     values (gen_random_uuid(), 'issues', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb/issue_x.svg',
             '{"mimetype":"image/svg+xml"}') $$,
  'P0001',
  null,
  'le serveur refuse un SVG même renommé'
);

select * from finish();

rollback;
