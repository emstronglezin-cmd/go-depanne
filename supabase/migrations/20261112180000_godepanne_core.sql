-- Go Dépanne : schéma PostgreSQL qui remplace Firestore.
-- Les demandes et interventions restent dans missions, comme dans l'application.
-- Les conversations restent les messages d'une mission : pas de table redondante.

create or replace function public.distance_km(
  lat1 double precision,
  lng1 double precision,
  lat2 double precision,
  lng2 double precision
) returns double precision
language sql
immutable
as $$
  select case
    when lat1 is null or lng1 is null or lat2 is null or lng2 is null then null
    else 6371 * 2 * atan2(
      sqrt(
        power(sin(radians(lat2 - lat1) / 2), 2)
        + cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lng2 - lng1) / 2), 2)
      ),
      sqrt(greatest(0, 1 - (
        power(sin(radians(lat2 - lat1) / 2), 2)
        + cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lng2 - lng1) / 2), 2)
      )))
    )
  end;
$$;

create table public.profiles (
  id uuid primary key,
  name text not null check (char_length(name) between 2 and 80),
  role text not null check (role in ('client', 'technician', 'admin')),
  email text,
  phone text,
  photo_url text,
  city text not null default 'Ouagadougou',
  blocked boolean not null default false,
  push_token text,
  lat double precision,
  lng double precision,
  created_at timestamptz not null default now(),
  last_seen timestamptz not null default now(),
  deleted_at timestamptz
);

create table public.technicians (
  id uuid primary key references public.profiles(id) on delete cascade,
  name text not null,
  services text[] not null default array['autres']::text[],
  bio text not null default '',
  photo_url text,
  city text not null default 'Ouagadougou',
  rating numeric(3,1) not null default 0,
  review_count integer not null default 0,
  indicative_price integer not null default 5000 check (indicative_price between 1000 and 200000),
  available boolean not null default false,
  verified boolean not null default false,
  verification_status text not null default 'pending' check (verification_status in ('pending', 'approved', 'rejected')),
  rejection_note text,
  zone_radius_km numeric not null default 15 check (zone_radius_km > 0 and zone_radius_km <= 80),
  lat double precision,
  lng double precision,
  location extensions.geography(Point, 4326),
  premium_until timestamptz,
  featured_until timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.technician_private (
  id uuid primary key references public.technicians(id) on delete cascade,
  total_earnings integer not null default 0,
  commission_due integer not null default 0,
  commission_rate numeric not null default 0.10,
  payout_phone text,
  payout_network text,
  id_document_path text,
  updated_at timestamptz not null default now()
);

create table public.technician_locations (
  technician_id uuid primary key references public.technicians(id) on delete cascade,
  lat double precision not null,
  lng double precision not null,
  location extensions.geography(Point, 4326),
  updated_at timestamptz not null default now()
);

create table public.missions (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references public.profiles(id),
  client_name text not null,
  technician_id uuid references public.profiles(id),
  technician_name text,
  service_type text not null check (service_type in ('electricite', 'plomberie', 'mecanique', 'climatisation', 'informatique', 'autres')),
  description text not null check (char_length(description) between 8 and 800),
  address text not null default '',
  city text not null default 'Ouagadougou',
  lat double precision not null,
  lng double precision not null,
  location extensions.geography(Point, 4326),
  photo_url text,
  indicative_price integer not null check (indicative_price between 1000 and 200000),
  agreed_price integer,
  status text not null default 'pending' check (status in ('pending', 'accepted', 'en_route', 'in_progress', 'completed', 'cancelled', 'refused')),
  payment_status text not null default 'unpaid' check (payment_status in ('unpaid', 'pending', 'paid', 'cash', 'failed')),
  payment_method text not null default 'none',
  commission_amount integer not null default 0,
  commission_paid boolean not null default false,
  client_phone text,
  technician_phone text,
  rating integer check (rating is null or rating between 1 and 5),
  review text,
  cancel_reason text,
  payout_status text not null default 'none',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.messages (
  id uuid primary key default gen_random_uuid(),
  mission_id uuid not null references public.missions(id) on delete cascade,
  sender_id text not null,
  body text not null check (char_length(body) between 1 and 2000),
  type text not null default 'text' check (type in ('text', 'system')),
  created_at timestamptz not null default now()
);

create table public.payments (
  id uuid primary key default gen_random_uuid(),
  uid uuid not null references public.profiles(id),
  type text not null check (type in ('mission_full', 'commission', 'subscription', 'boost')),
  mission_id uuid references public.missions(id),
  amount integer not null check (amount >= 0),
  currency text not null default 'XOF',
  commission_amount integer not null default 0,
  technician_net integer not null default 0,
  premium_rate numeric,
  days integer,
  status text not null default 'PENDING',
  method text,
  saspay_payment_id text,
  saspay_session_id text,
  checkout_url text,
  instructions text,
  reference text,
  error text,
  created_at timestamptz not null default now(),
  verified_at timestamptz
);

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  title text not null,
  body text not null,
  mission_id uuid,
  read_at timestamptz,
  created_at timestamptz not null default now()
);

create table public.settings (
  id text primary key,
  commission_rate numeric not null default 0.10,
  premium_commission_rate numeric not null default 0.07,
  premium_price integer not null default 5000,
  boost_price integer not null default 2000,
  boost_days integer not null default 7,
  premium_days integer not null default 30,
  debt_limit integer not null default 15000,
  allow_in_app_digital_saspay boolean not null default false,
  updated_at timestamptz not null default now()
);

create table public.stats (
  id text primary key,
  missions_count integer not null default 0,
  users_count integer not null default 0,
  revenue_xof integer not null default 0,
  active_technicians integer not null default 0
);

create table public.admin_allowlist (
  email text primary key
);

insert into public.settings (id) values ('monetization');
insert into public.stats (id) values ('global');

create index profiles_role_idx on public.profiles (role);
create index technicians_available_idx on public.technicians (verified, available);
create index technicians_location_idx on public.technicians using gist (location);
create index missions_client_created_idx on public.missions (client_id, created_at desc);
create index missions_tech_created_idx on public.missions (technician_id, created_at desc);
create index missions_status_created_idx on public.missions (status, created_at desc);
create index missions_location_idx on public.missions using gist (location);
create index messages_mission_created_idx on public.messages (mission_id, created_at);
create index notifications_user_created_idx on public.notifications (user_id, created_at desc);
create index payments_uid_idx on public.payments (uid, created_at desc);
create unique index payments_saspay_id_idx on public.payments (saspay_payment_id) where saspay_payment_id is not null;
create index payments_session_idx on public.payments (saspay_session_id) where saspay_session_id is not null;

create or replace function public.sync_geography()
returns trigger
language plpgsql
as $$
begin
  if new.lat is null or new.lng is null then
    new.location := null;
  else
    new.location := extensions.ST_SetSRID(extensions.ST_MakePoint(new.lng, new.lat), 4326)::extensions.geography;
  end if;
  return new;
end;
$$;

create trigger technicians_geo before insert or update of lat, lng on public.technicians
for each row execute function public.sync_geography();
create trigger missions_geo before insert or update of lat, lng on public.missions
for each row execute function public.sync_geography();
create trigger technician_locations_geo before insert or update of lat, lng on public.technician_locations
for each row execute function public.sync_geography();

create or replace function public.touch_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create trigger technicians_touch before update on public.technicians
for each row execute function public.touch_updated_at();
create trigger technician_private_touch before update on public.technician_private
for each row execute function public.touch_updated_at();
create trigger missions_touch before update on public.missions
for each row execute function public.touch_updated_at();
create trigger technician_locations_touch before update on public.technician_locations
for each row execute function public.touch_updated_at();

create or replace function public.guard_profile()
returns trigger
language plpgsql
as $$
begin
  if current_user in ('postgres', 'supabase_admin', 'service_role') then
    return new;
  end if;
  if tg_op = 'INSERT' then
    if new.id is distinct from auth.uid() then
      raise exception 'Profil invalide.';
    end if;
    if new.role not in ('client', 'technician') or new.blocked is true then
      raise exception 'Profil invalide.';
    end if;
    new.email := coalesce(nullif(auth.jwt() ->> 'email', ''), new.email);
    return new;
  end if;
  if new.role is distinct from old.role
     or new.blocked is distinct from old.blocked
     or new.created_at is distinct from old.created_at
     or new.id is distinct from old.id then
    raise exception 'Modification non autorisée.';
  end if;
  return new;
end;
$$;

create trigger profiles_guard before insert or update on public.profiles
for each row execute function public.guard_profile();

create or replace function public.guard_technician()
returns trigger
language plpgsql
as $$
begin
  if current_user in ('postgres', 'supabase_admin', 'service_role') then
    return new;
  end if;
  if tg_op = 'INSERT' then
    if new.id is distinct from auth.uid()
       or new.verified is true
       or new.verification_status is distinct from 'pending'
       or new.rating <> 0
       or new.review_count <> 0
       or new.premium_until is not null
       or new.featured_until is not null then
      raise exception 'Dossier dépanneur invalide.';
    end if;
    return new;
  end if;
  if new.verified is distinct from old.verified
     or new.verification_status is distinct from old.verification_status
     or new.rating is distinct from old.rating
     or new.review_count is distinct from old.review_count
     or new.premium_until is distinct from old.premium_until
     or new.featured_until is distinct from old.featured_until
     or new.id is distinct from old.id then
    raise exception 'Modification non autorisée.';
  end if;
  return new;
end;
$$;

create trigger technicians_guard before insert or update on public.technicians
for each row execute function public.guard_technician();

create or replace function public.guard_private()
returns trigger
language plpgsql
as $$
begin
  if current_user in ('postgres', 'supabase_admin', 'service_role') then
    return new;
  end if;
  if tg_op = 'UPDATE' and (
    new.total_earnings is distinct from old.total_earnings
    or new.commission_due is distinct from old.commission_due
    or new.commission_rate is distinct from old.commission_rate
    or new.id is distinct from old.id
  ) then
    raise exception 'Modification non autorisée.';
  end if;
  return new;
end;
$$;

create trigger technician_private_guard before insert or update on public.technician_private
for each row execute function public.guard_private();

create or replace function public.guard_mission()
returns trigger
language plpgsql
as $$
begin
  if current_user in ('postgres', 'supabase_admin', 'service_role') then
    return new;
  end if;
  if tg_op = 'INSERT' then
    if new.client_id is distinct from auth.uid()
       or new.status is distinct from 'pending'
       or new.payment_status is distinct from 'unpaid'
       or new.payment_method is distinct from 'none'
       or new.commission_paid is true
       or new.payout_status is distinct from 'none'
       or new.rating is not null then
      raise exception 'Demande invalide.';
    end if;
    return new;
  end if;
  if auth.uid() is distinct from old.client_id then
    raise exception 'Modification non autorisée.';
  end if;
  if new.status is distinct from old.status
     or new.payment_status is distinct from old.payment_status
     or new.payment_method is distinct from old.payment_method
     or new.commission_amount is distinct from old.commission_amount
     or new.commission_paid is distinct from old.commission_paid
     or new.agreed_price is distinct from old.agreed_price
     or new.technician_id is distinct from old.technician_id
     or new.rating is distinct from old.rating
     or new.client_id is distinct from old.client_id
     or new.indicative_price is distinct from old.indicative_price
     or new.client_phone is distinct from old.client_phone
     or new.technician_phone is distinct from old.technician_phone
     or new.payout_status is distinct from old.payout_status
     or new.review is distinct from old.review then
    raise exception 'Modification non autorisée.';
  end if;
  return new;
end;
$$;

create trigger missions_guard before insert or update on public.missions
for each row execute function public.guard_mission();

create or replace function public.on_profile_created()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.stats set users_count = users_count + 1 where id = 'global';
  return new;
end;
$$;

create trigger profiles_stats after insert on public.profiles
for each row execute function public.on_profile_created();

create or replace function public.on_technician_created()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.technician_private (id) values (new.id) on conflict (id) do nothing;
  return new;
end;
$$;

create trigger technicians_private after insert on public.technicians
for each row execute function public.on_technician_created();

create or replace function public.refresh_active_technicians()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.stats set active_technicians = (
    select count(*)::integer from public.technicians
    where verified = true and available = true
  ) where id = 'global';
  return new;
end;
$$;

create trigger technicians_active after insert or update of verified, available or delete on public.technicians
for each row execute function public.refresh_active_technicians();

create or replace function public.notify_user(
  p_user uuid,
  p_title text,
  p_body text,
  p_mission uuid
) returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_user is null then
    return;
  end if;
  insert into public.notifications (user_id, title, body, mission_id)
  values (p_user, left(p_title, 120), left(coalesce(p_body, ''), 500), p_mission);
end;
$$;

create or replace function public.on_mission_created()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  rec record;
  km double precision;
begin
  update public.stats set missions_count = missions_count + 1 where id = 'global';
  for rec in
    select t.id, t.services, t.lat, t.lng, t.zone_radius_km
    from public.technicians t
    join public.profiles p on p.id = t.id
    where t.verified = true and t.available = true and p.blocked = false
    limit 40
  loop
    if new.technician_id is not null and rec.id <> new.technician_id then
      continue;
    end if;
    if not (new.service_type = any(rec.services)) then
      continue;
    end if;
    if new.technician_id is null and rec.lat is not null and rec.lng is not null then
      km := public.distance_km(rec.lat, rec.lng, new.lat, new.lng);
      if km > coalesce(rec.zone_radius_km, 15) then
        continue;
      end if;
    end if;
    perform public.notify_user(
      rec.id,
      'Nouvelle demande',
      coalesce(new.description, 'Une intervention vous attend.'),
      new.id
    );
  end loop;
  return new;
end;
$$;

create trigger missions_notify after insert on public.missions
for each row execute function public.on_mission_created();

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'admin' and blocked = false
  );
$$;

create or replace function public.commission_of(amount integer, rate numeric)
returns integer
language sql
immutable
as $$
  select case
    when coalesce(amount, 0) <= 0 or coalesce(rate, 0) <= 0 then 0
    else round(amount * rate)::integer
  end;
$$;

create or replace function public.respond_to_mission(
  p_mission_id uuid,
  p_accept boolean,
  p_agreed_price integer default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_user public.profiles;
  v_tech public.technicians;
  v_private public.technician_private;
  v_mission public.missions;
  v_client public.profiles;
  v_settings public.settings;
  v_price integer;
  v_km double precision;
begin
  if v_uid is null then
    raise exception 'Connectez-vous pour continuer.';
  end if;
  select * into v_user from public.profiles where id = v_uid;
  if not found then
    raise exception 'Profil incomplet.';
  end if;
  if v_user.blocked then
    raise exception 'Compte suspendu.';
  end if;
  if v_user.role <> 'technician' then
    raise exception 'Réservé aux dépanneurs.';
  end if;
  select * into v_tech from public.technicians where id = v_uid;
  if not found or v_tech.verified is not true then
    raise exception 'Votre dossier doit être validé avant d''accepter une mission.';
  end if;
  select * into v_private from public.technician_private where id = v_uid;
  select * into v_settings from public.settings where id = 'monetization';
  if coalesce(v_private.commission_due, 0) > v_settings.debt_limit then
    raise exception 'Réglez d''abord la commission due.';
  end if;
  select * into v_mission from public.missions where id = p_mission_id for update;
  if not found then
    raise exception 'Mission introuvable.';
  end if;
  if v_mission.status <> 'pending' then
    raise exception 'Cette demande n''est plus disponible.';
  end if;
  if v_mission.technician_id is not null and v_mission.technician_id <> v_uid then
    raise exception 'Cette demande est adressée à un autre dépanneur.';
  end if;
  if not coalesce(p_accept, false) then
    if v_mission.technician_id = v_uid then
      update public.missions
      set status = 'refused', updated_at = now()
      where id = p_mission_id;
    end if;
    return jsonb_build_object('ok', true, 'status', 'refused');
  end if;
  if v_mission.technician_id is null and v_mission.lat is not null and v_tech.lat is not null then
    v_km := public.distance_km(v_tech.lat, v_tech.lng, v_mission.lat, v_mission.lng);
    if v_km > coalesce(v_tech.zone_radius_km, 15) then
      raise exception 'Cette demande est hors de votre zone.';
    end if;
  end if;
  v_price := greatest(100, coalesce(p_agreed_price, v_mission.indicative_price, 0));
  select * into v_client from public.profiles where id = v_mission.client_id;
  update public.missions set
    status = 'accepted',
    technician_id = v_uid,
    technician_name = coalesce(v_tech.name, v_user.name),
    technician_phone = v_user.phone,
    client_phone = v_client.phone,
    agreed_price = v_price,
    updated_at = now()
  where id = p_mission_id;
  insert into public.messages (mission_id, sender_id, body, type)
  values (
    p_mission_id,
    'system',
    coalesce(v_tech.name, 'Le dépanneur') || ' a accepté. Prix confirmé : ' || v_price || ' F CFA.',
    'system'
  );
  perform public.notify_user(
    v_mission.client_id,
    'Demande acceptée',
    coalesce(v_tech.name, 'Un dépanneur') || ' arrive pour vous.',
    p_mission_id
  );
  return jsonb_build_object('ok', true, 'status', 'accepted');
end;
$$;

create or replace function public.update_mission_status(
  p_mission_id uuid,
  p_status text,
  p_reason text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_user public.profiles;
  v_mission public.missions;
  v_tech public.technicians;
  v_settings public.settings;
  v_rate numeric;
  v_price integer;
  v_commission integer;
begin
  if v_uid is null then
    raise exception 'Connectez-vous pour continuer.';
  end if;
  select * into v_user from public.profiles where id = v_uid;
  if not found or v_user.blocked then
    raise exception 'Compte suspendu.';
  end if;
  if p_status not in ('en_route', 'in_progress', 'completed', 'cancelled') then
    raise exception 'Changement de statut impossible.';
  end if;
  select * into v_mission from public.missions where id = p_mission_id for update;
  if not found then
    raise exception 'Mission introuvable.';
  end if;
  if p_status = 'cancelled' then
    if v_user.role <> 'admin' and v_mission.client_id <> v_uid then
      raise exception 'Seul le client peut annuler.';
    end if;
    if v_user.role <> 'admin' and v_mission.status not in ('pending', 'accepted') then
      raise exception 'Cette demande ne peut plus être annulée.';
    end if;
  elsif v_user.role <> 'admin' then
    if v_mission.technician_id is distinct from v_uid then
      raise exception 'Mission non assignée.';
    end if;
    if not (
      (v_mission.status = 'accepted' and p_status = 'en_route')
      or (v_mission.status = 'en_route' and p_status = 'in_progress')
      or (v_mission.status = 'in_progress' and p_status = 'completed')
    ) then
      raise exception 'Changement de statut impossible.';
    end if;
  end if;
  select * into v_settings from public.settings where id = 'monetization';
  v_price := coalesce(v_mission.agreed_price, v_mission.indicative_price, 0);
  v_rate := v_settings.commission_rate;
  if v_mission.technician_id is not null then
    select * into v_tech from public.technicians where id = v_mission.technician_id;
    if v_tech.premium_until is not null and v_tech.premium_until > now() then
      v_rate := v_settings.premium_commission_rate;
    end if;
  end if;
  v_commission := case
    when p_status = 'completed' then public.commission_of(v_price, v_rate)
    else coalesce(v_mission.commission_amount, 0)
  end;
  update public.missions set
    status = p_status,
    cancel_reason = nullif(left(coalesce(p_reason, ''), 300), ''),
    commission_amount = v_commission,
    updated_at = now()
  where id = p_mission_id;
  if p_status = 'completed' then
    perform public.notify_user(
      v_mission.client_id,
      'Intervention terminée',
      'Vous pouvez payer et laisser un avis.',
      p_mission_id
    );
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.declare_cash_payment(p_mission_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_user public.profiles;
  v_mission public.missions;
  v_tech public.technicians;
  v_settings public.settings;
  v_rate numeric;
  v_price integer;
  v_commission integer;
begin
  if v_uid is null then
    raise exception 'Connectez-vous pour continuer.';
  end if;
  select * into v_user from public.profiles where id = v_uid;
  if not found or v_user.blocked then
    raise exception 'Compte suspendu.';
  end if;
  select * into v_mission from public.missions where id = p_mission_id for update;
  if not found then
    raise exception 'Mission introuvable.';
  end if;
  if v_mission.client_id <> v_uid and v_mission.technician_id is distinct from v_uid then
    raise exception 'Cette mission ne vous concerne pas.';
  end if;
  if v_mission.status <> 'completed' then
    raise exception 'Terminez d''abord l''intervention.';
  end if;
  if v_mission.payment_status in ('paid', 'cash') then
    raise exception 'Le paiement est déjà enregistré.';
  end if;
  select * into v_settings from public.settings where id = 'monetization';
  v_price := coalesce(v_mission.agreed_price, v_mission.indicative_price, 0);
  v_rate := v_settings.commission_rate;
  if v_mission.technician_id is not null then
    select * into v_tech from public.technicians where id = v_mission.technician_id;
    if v_tech.premium_until is not null and v_tech.premium_until > now() then
      v_rate := v_settings.premium_commission_rate;
    end if;
  end if;
  v_commission := public.commission_of(v_price, v_rate);
  update public.missions set
    payment_status = 'cash',
    payment_method = 'cash',
    commission_amount = v_commission,
    commission_paid = false,
    updated_at = now()
  where id = p_mission_id;
  if v_mission.technician_id is not null then
    update public.technician_private set
      total_earnings = total_earnings + v_price,
      commission_due = commission_due + v_commission,
      updated_at = now()
    where id = v_mission.technician_id;
  end if;
  return jsonb_build_object('ok', true, 'commission', v_commission);
end;
$$;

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
    rating = round(v_next * 10) / 10,
    review_count = coalesce(v_count, 0) + 1
  where id = v_mission.technician_id;
  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.validate_technician(
  p_uid uuid,
  p_approved boolean,
  p_note text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'Connectez-vous pour continuer.';
  end if;
  if not public.is_admin() then
    raise exception 'Réservé à l''administration.';
  end if;
  if p_uid is null then
    raise exception 'Dépanneur manquant.';
  end if;
  update public.technicians set
    verified = coalesce(p_approved, false),
    verification_status = case when p_approved then 'approved' else 'rejected' end,
    rejection_note = case when p_approved then null else left(coalesce(p_note, ''), 500) end,
    updated_at = now()
  where id = p_uid;
  if not found then
    raise exception 'Dépanneur manquant.';
  end if;
  perform public.notify_user(
    p_uid,
    case when p_approved then 'Dossier validé' else 'Dossier à corriger' end,
    case when p_approved then 'Vous pouvez activer votre disponibilité.' else 'Ouvrez l''application pour le motif.' end,
    null
  );
  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.set_user_blocked(p_uid uuid, p_blocked boolean)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'Réservé à l''administration.';
  end if;
  if p_uid is null or p_uid = auth.uid() then
    raise exception 'Compte invalide.';
  end if;
  update public.profiles set blocked = coalesce(p_blocked, false) where id = p_uid;
  if not found then
    raise exception 'Compte invalide.';
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.claim_admin()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_email text := lower(coalesce(auth.jwt() ->> 'email', ''));
begin
  if auth.uid() is null then
    raise exception 'Connectez-vous pour continuer.';
  end if;
  if v_email = '' or not exists (select 1 from public.admin_allowlist where email = v_email) then
    raise exception 'Cet e-mail n''est pas autorisé à devenir administrateur.';
  end if;
  update public.profiles set role = 'admin' where id = auth.uid();
  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.apply_payment_success(
  p_payment_id uuid,
  p_status text,
  p_amount integer,
  p_reference text,
  p_saspay_id text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_pay public.payments;
  v_mission public.missions;
  v_tech uuid;
begin
  if coalesce(auth.role(), '') <> 'service_role'
     and current_user not in ('postgres', 'supabase_admin', 'service_role') then
    raise exception 'Réservé au serveur.';
  end if;
  select * into v_pay from public.payments where id = p_payment_id for update;
  if not found then
    raise exception 'Paiement introuvable.';
  end if;
  if v_pay.status = 'SUCCESS' then
    return jsonb_build_object('ok', true, 'already', true);
  end if;
  if upper(coalesce(p_status, '')) <> 'SUCCESS' or coalesce(p_amount, 0) < v_pay.amount then
    raise exception 'Le montant confirmé ne correspond pas.';
  end if;
  update public.payments set
    status = 'SUCCESS',
    reference = p_reference,
    saspay_payment_id = coalesce(p_saspay_id, saspay_payment_id),
    verified_at = now()
  where id = p_payment_id;
  if v_pay.mission_id is not null then
    select * into v_mission from public.missions where id = v_pay.mission_id for update;
  end if;
  v_tech := case
    when v_pay.type in ('subscription', 'boost') then v_pay.uid
    else v_mission.technician_id
  end;
  if v_pay.type = 'mission_full' and v_mission.id is not null then
    update public.missions set
      payment_status = 'paid',
      payment_method = 'saspay',
      commission_amount = v_pay.commission_amount,
      commission_paid = true,
      payout_status = 'pending',
      updated_at = now()
    where id = v_mission.id;
    if v_tech is not null then
      update public.technician_private
      set total_earnings = total_earnings + coalesce(v_pay.technician_net, 0)
      where id = v_tech;
    end if;
    update public.stats set revenue_xof = revenue_xof + coalesce(v_pay.commission_amount, 0) where id = 'global';
  elsif v_pay.type = 'commission' and v_mission.id is not null then
    update public.missions set commission_paid = true, updated_at = now() where id = v_mission.id;
    if v_tech is not null then
      update public.technician_private
      set commission_due = greatest(0, commission_due - v_pay.amount)
      where id = v_tech;
    end if;
    update public.stats set revenue_xof = revenue_xof + v_pay.amount where id = 'global';
  elsif v_pay.type = 'subscription' then
    update public.technicians set
      premium_until = now() + make_interval(days => coalesce(v_pay.days, 30)),
      updated_at = now()
    where id = v_pay.uid;
    update public.technician_private
    set commission_rate = coalesce(v_pay.premium_rate, commission_rate)
    where id = v_pay.uid;
    update public.stats set revenue_xof = revenue_xof + v_pay.amount where id = 'global';
  elsif v_pay.type = 'boost' then
    update public.technicians set
      featured_until = now() + make_interval(days => coalesce(v_pay.days, 7)),
      updated_at = now()
    where id = v_pay.uid;
    update public.stats set revenue_xof = revenue_xof + v_pay.amount where id = 'global';
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

alter table public.profiles enable row level security;
alter table public.technicians enable row level security;
alter table public.technician_private enable row level security;
alter table public.technician_locations enable row level security;
alter table public.missions enable row level security;
alter table public.messages enable row level security;
alter table public.payments enable row level security;
alter table public.notifications enable row level security;
alter table public.settings enable row level security;
alter table public.stats enable row level security;
alter table public.admin_allowlist enable row level security;

create policy profiles_select on public.profiles
for select to authenticated
using (id = auth.uid() or public.is_admin());

create policy profiles_insert on public.profiles
for insert to authenticated
with check (id = auth.uid() and role in ('client', 'technician') and blocked = false);

create policy profiles_update on public.profiles
for update to authenticated
using (id = auth.uid() or public.is_admin())
with check (id = auth.uid() or public.is_admin());

create policy technicians_select on public.technicians
for select to authenticated
using (
  public.is_admin()
  or id = auth.uid()
  or (verified = true and available = true)
  or exists (
    select 1 from public.missions m
    where m.technician_id = technicians.id
      and (m.client_id = auth.uid() or m.technician_id = auth.uid())
  )
);

create policy technicians_insert on public.technicians
for insert to authenticated
with check (
  id = auth.uid()
  and verified = false
  and verification_status = 'pending'
  and exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role = 'technician' and p.blocked = false
  )
);

create policy technicians_update on public.technicians
for update to authenticated
using (id = auth.uid() or public.is_admin())
with check (id = auth.uid() or public.is_admin());

create policy private_select on public.technician_private
for select to authenticated
using (id = auth.uid() or public.is_admin());

create policy private_update on public.technician_private
for update to authenticated
using (id = auth.uid())
with check (id = auth.uid());

create policy locations_select on public.technician_locations
for select to authenticated
using (
  technician_id = auth.uid()
  or public.is_admin()
  or exists (
    select 1 from public.technicians t
    where t.id = technician_locations.technician_id
      and t.verified = true
      and t.available = true
  )
);

create policy locations_write on public.technician_locations
for insert to authenticated
with check (technician_id = auth.uid());

create policy locations_update on public.technician_locations
for update to authenticated
using (technician_id = auth.uid())
with check (technician_id = auth.uid());

create policy missions_select on public.missions
for select to authenticated
using (
  public.is_admin()
  or client_id = auth.uid()
  or technician_id = auth.uid()
  or (
    status = 'pending'
    and exists (
      select 1 from public.profiles p
      where p.id = auth.uid() and p.role = 'technician' and p.blocked = false
    )
  )
);

create policy missions_insert on public.missions
for insert to authenticated
with check (
  client_id = auth.uid()
  and status = 'pending'
  and payment_status = 'unpaid'
  and exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.blocked = false
  )
);

create policy missions_update_photo on public.missions
for update to authenticated
using (client_id = auth.uid() or public.is_admin())
with check (client_id = auth.uid() or public.is_admin());

create policy messages_select on public.messages
for select to authenticated
using (
  public.is_admin()
  or exists (
    select 1 from public.missions m
    where m.id = messages.mission_id
      and (m.client_id = auth.uid() or m.technician_id = auth.uid())
  )
);

create policy messages_insert on public.messages
for insert to authenticated
with check (
  sender_id = auth.uid()::text
  and type = 'text'
  and exists (
    select 1 from public.missions m
    join public.profiles p on p.id = auth.uid()
    where m.id = messages.mission_id
      and p.blocked = false
      and (m.client_id = auth.uid() or m.technician_id = auth.uid())
  )
);

create policy payments_select on public.payments
for select to authenticated
using (uid = auth.uid() or public.is_admin());

create policy notifications_select on public.notifications
for select to authenticated
using (user_id = auth.uid() or public.is_admin());

create policy notifications_update on public.notifications
for update to authenticated
using (user_id = auth.uid())
with check (user_id = auth.uid());

create policy settings_select on public.settings
for select to authenticated
using (true);

create policy settings_update on public.settings
for update to authenticated
using (public.is_admin())
with check (public.is_admin());

create policy stats_select on public.stats
for select to authenticated
using (public.is_admin());

revoke all on all tables in schema public from anon, public;
grant select, insert, update on public.profiles to authenticated;
grant select, insert, update on public.technicians to authenticated;
grant select, update on public.technician_private to authenticated;
grant select, insert, update on public.technician_locations to authenticated;
grant select, insert, update on public.missions to authenticated;
grant select, insert on public.messages to authenticated;
grant select on public.payments to authenticated;
grant select, update on public.notifications to authenticated;
grant select, update on public.settings to authenticated;
grant select on public.stats to authenticated;

revoke all on function public.apply_payment_success(uuid, text, integer, text, text) from public, anon, authenticated;
grant execute on function public.apply_payment_success(uuid, text, integer, text, text) to service_role;
grant execute on function public.respond_to_mission(uuid, boolean, integer) to authenticated;
grant execute on function public.update_mission_status(uuid, text, text) to authenticated;
grant execute on function public.declare_cash_payment(uuid) to authenticated;
grant execute on function public.rate_mission(uuid, integer, text) to authenticated;
grant execute on function public.validate_technician(uuid, boolean, text) to authenticated;
grant execute on function public.set_user_blocked(uuid, boolean) to authenticated;
grant execute on function public.claim_admin() to authenticated;
grant execute on function public.is_admin() to authenticated;
grant execute on function public.distance_km(double precision, double precision, double precision, double precision) to authenticated;

alter table public.profiles replica identity full;
alter table public.technicians replica identity full;
alter table public.technician_private replica identity full;
alter table public.technician_locations replica identity full;
alter table public.missions replica identity full;
alter table public.messages replica identity full;
alter table public.notifications replica identity full;
alter table public.settings replica identity full;
alter table public.stats replica identity full;

do $$
declare
  t text;
begin
  foreach t in array array[
    'profiles', 'technicians', 'technician_private', 'technician_locations',
    'missions', 'messages', 'notifications', 'settings', 'stats'
  ]
  loop
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('avatars', 'avatars', true, 5242880, array['image/jpeg', 'image/png', 'image/webp']),
  ('issues', 'issues', true, 8388608, array['image/jpeg', 'image/png', 'image/webp']),
  ('kyc', 'kyc', false, 8388608, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

create policy avatars_read on storage.objects
for select to public
using (bucket_id = 'avatars');

create policy avatars_insert on storage.objects
for insert to authenticated
with check (
  bucket_id = 'avatars'
  and (storage.foldername(name))[1] = auth.uid()::text
);

create policy avatars_update on storage.objects
for update to authenticated
using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text)
with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

create policy issues_read on storage.objects
for select to public
using (bucket_id = 'issues');

create policy issues_insert on storage.objects
for insert to authenticated
with check (
  bucket_id = 'issues'
  and exists (
    select 1 from public.missions m
    where m.id::text = (storage.foldername(name))[1]
      and m.client_id = auth.uid()
  )
);

create policy kyc_read on storage.objects
for select to authenticated
using (
  bucket_id = 'kyc'
  and (
    (storage.foldername(name))[1] = auth.uid()::text
    or public.is_admin()
  )
);

create policy kyc_insert on storage.objects
for insert to authenticated
with check (
  bucket_id = 'kyc'
  and (storage.foldername(name))[1] = auth.uid()::text
);

create policy kyc_update on storage.objects
for update to authenticated
using (bucket_id = 'kyc' and (storage.foldername(name))[1] = auth.uid()::text)
with check (bucket_id = 'kyc' and (storage.foldername(name))[1] = auth.uid()::text);

notify pgrst, 'reload schema';
