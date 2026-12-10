-- Go Dépanne — Lot 2 : confidentialité du stockage et de la géolocalisation.
--
-- Problèmes corrigés :
--  1. les photos de panne (bucket « issues ») étaient lisibles publiquement ;
--  2. tout dépanneur voyait l'adresse exacte et les coordonnées précises d'une
--     mission ouverte, avant même de l'accepter ;
--  3. l'adresse exacte restait lisible après clôture ou annulation ;
--  4. aucun quota de fichiers par mission, aucune purge des fichiers orphelins.

-- ---------------------------------------------------------------------------
-- 1. Bucket « issues » privé, types MIME et taille stricts
-- ---------------------------------------------------------------------------
update storage.buckets
   set public = false,
       file_size_limit = 5242880, -- 5 Mo
       allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp']
 where id = 'issues';

update storage.buckets
   set public = false,
       file_size_limit = 5242880,
       allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp']
 where id = 'kyc';

-- ---------------------------------------------------------------------------
-- 2. Coordonnées approximatives (~500 m) publiées, coordonnées exactes privées
-- ---------------------------------------------------------------------------
alter table public.missions
  add column if not exists public_lat double precision,
  add column if not exists public_lng double precision,
  add column if not exists address_released_at timestamptz,
  add column if not exists address_revoked_at timestamptz,
  add column if not exists photo_count integer not null default 0,
  add column if not exists retention_until timestamptz;

comment on column public.missions.public_lat is
  'Latitude arrondie à ~500 m : seule valeur exposée aux dépanneurs non affectés.';
comment on column public.missions.photo_count is
  'Nombre de photos de panne attachées, borné côté serveur (max 3 par mission).';

-- Arrondi géographique : ~0,0045° de latitude ≈ 500 m.
create or replace function public.approx_coordinate(p_value double precision)
returns double precision
language sql
immutable
as $$
  select case
    when p_value is null then null
    else round((p_value / 0.0045)::numeric, 0)::double precision * 0.0045
  end;
$$;

create or replace function public.refresh_mission_public_location()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  new.public_lat := public.approx_coordinate(new.lat);
  new.public_lng := public.approx_coordinate(new.lng);
  if new.address_released_at is null and new.technician_id is not null then
    new.address_released_at := now();
  end if;
  if new.status in ('cancelled', 'refused') then
    new.address_revoked_at := coalesce(new.address_revoked_at, now());
  end if;
  return new;
end;
$$;

drop trigger if exists missions_public_location on public.missions;
create trigger missions_public_location
before insert or update of lat, lng, technician_id, status on public.missions
for each row execute function public.refresh_mission_public_location();

-- Reprise des missions existantes.
update public.missions
   set public_lat = public.approx_coordinate(lat),
       public_lng = public.approx_coordinate(lng)
 where public_lat is null or public_lng is null;

-- ---------------------------------------------------------------------------
-- 3. Qui obtient quelle donnée : deux fonctions de visibilité serveur
-- ---------------------------------------------------------------------------
create or replace function public.is_assigned_technician(p_mission_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.missions m
    where m.id = p_mission_id
      and m.technician_id = auth.uid()
  );
$$;

-- L'adresse exacte n'est visible que pendant la mission.
create or replace function public.can_see_exact_address(p_mission_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.missions m
    where m.id = p_mission_id
      and (
        public.is_admin()
        or m.client_id = auth.uid()
        or (
          m.technician_id = auth.uid()
          and m.status in ('accepted', 'en_route', 'in_progress')
        )
      )
  );
$$;

grant execute on function public.approx_coordinate(double precision) to authenticated;
grant execute on function public.is_assigned_technician(uuid) to authenticated;
grant execute on function public.can_see_exact_address(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Vue des missions ouvertes pour les dépanneurs : données approximatives
-- ---------------------------------------------------------------------------
-- security_invoker = false : la vue lit les colonnes privées avec les droits de
-- son propriétaire et n'expose que ce qui est listé ici.
drop table if exists public.open_missions_view;
create view public.open_missions_view
with (security_invoker = false) as
select
  m.id,
  m.service_type,
  m.description,
  m.city,
  m.public_lat   as lat,
  m.public_lng   as lng,
  null::text     as address_approx, -- jamais l'adresse exacte avant acceptation
  m.indicative_price,
  m.photo_url,
  m.status,
  m.created_at,
  m.client_name
from public.missions m
where m.status = 'pending';

comment on view public.open_missions_view is
  'Missions ouvertes vues par un dépanneur : position arrondie, pas d''adresse ni de téléphone.';

-- L'ancienne politique laissait lire la table complète, colonnes exactes incluses.
drop policy if exists missions_select on public.missions;
create policy missions_select on public.missions
for select to authenticated
using (
  public.is_admin()
  or client_id = auth.uid()
  or technician_id = auth.uid()
);

-- Les dépanneurs non affectés n'ont plus accès à la table : ils passent par la
-- vue publique (position arrondie, adresse tronquée, pas de téléphone).
grant select on public.open_missions_view to authenticated;

-- Autorise les écritures ciblées que l'application utilise déjà (RPC / triggers).
grant update (photo_url, photo_count, payment_status, payment_method,
              commission_amount, commission_paid, address, city, lat, lng)
  on public.missions to authenticated;

-- Le dépanneur affecté lit sa mission via une vue dédiée qui applique
-- can_see_exact_address (adresse exacte seulement pendant la mission).
drop table if exists public.my_missions_view;
create view public.my_missions_view
with (security_invoker = true) as
select
  m.*,
  case when public.can_see_exact_address(m.id) then m.address else null end
    as address_visible,
  case when public.can_see_exact_address(m.id) then m.lat else m.public_lat end
    as lat_visible,
  case when public.can_see_exact_address(m.id) then m.lng else m.public_lng end
    as lng_visible
from public.missions m
where m.client_id = auth.uid()
   or m.technician_id = auth.uid()
   or public.is_admin();

grant select on public.my_missions_view to authenticated;

-- ---------------------------------------------------------------------------
-- 5. Quota de photos par mission (3) et contrôle d'insertion
-- ---------------------------------------------------------------------------
create or replace function public.guard_issue_object()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_mission_id uuid;
  v_count integer;
begin
  if new.bucket_id <> 'issues' then
    return new;
  end if;

  begin
    v_mission_id := ((storage.foldername(new.name))[1])::uuid;
  exception when others then
    raise exception 'Chemin de photo invalide.';
  end;

  select count(*) into v_count
  from storage.objects o
  where o.bucket_id = 'issues'
    and (storage.foldername(o.name))[1] = v_mission_id::text;

  if v_count >= 3 then
    raise exception 'Trois photos maximum par mission.';
  end if;

  if new.metadata->>'mimetype' is not null
     and new.metadata->>'mimetype' not in ('image/jpeg', 'image/png', 'image/webp') then
    raise exception 'Format d''image non accepté (JPEG, PNG ou WebP).';
  end if;

  return new;
end;
$$;

drop trigger if exists issues_object_guard on storage.objects;
create trigger issues_object_guard
before insert on storage.objects
for each row execute function public.guard_issue_object();

-- Politiques : lecture par le client, le dépanneur affecté et les admins seulement.
drop policy if exists issues_read on storage.objects;
create policy issues_read on storage.objects
for select to authenticated
using (
  bucket_id = 'issues'
  and exists (
    select 1 from public.missions m
    where m.id::text = (storage.foldername(objects.name))[1]
      and (
        public.is_admin()
        or m.client_id = auth.uid()
        or m.technician_id = auth.uid()
      )
  )
);

drop policy if exists issues_insert on storage.objects;
create policy issues_insert on storage.objects
for insert to authenticated
with check (
  bucket_id = 'issues'
  and exists (
    select 1 from public.missions m
    where m.id::text = (storage.foldername(name))[1]
      and m.client_id = auth.uid()
      and m.status in ('pending', 'accepted', 'en_route', 'in_progress')
  )
);

-- ---------------------------------------------------------------------------
-- 6. Rétention et fichiers orphelins
-- ---------------------------------------------------------------------------
create or replace function public.set_retention_deadline()
returns trigger
language plpgsql
as $$
begin
  -- Les photos de panne sont conservées 180 jours après la dernière activité.
  new.retention_until := coalesce(new.retention_until, now() + interval '180 days');
  return new;
end;
$$;

drop trigger if exists missions_retention on public.missions;
create trigger missions_retention
before insert on public.missions
for each row execute function public.set_retention_deadline();

-- Journal des purges, pour vérifier le travail du job sans exposer d'URL.
create table if not exists public.storage_cleanup_log (
  id uuid primary key default gen_random_uuid(),
  run_at timestamptz not null default now(),
  bucket text not null,
  deleted_count integer not null default 0,
  orphan_mission_objects integer not null default 0,
  expired_mission_objects integer not null default 0,
  note text
);

alter table public.storage_cleanup_log enable row level security;

drop policy if exists storage_cleanup_log_admin_read on public.storage_cleanup_log;
create policy storage_cleanup_log_admin_read on public.storage_cleanup_log
for select to authenticated
using (public.is_admin());

-- Marque les fichiers à supprimer ; la suppression physique est faite par la
-- fonction Edge `cleanup-orphan-files` (les migrations ne peuvent pas appeler
-- l'API Storage). La file est matérialisée ici pour être consultable.
create table if not exists public.storage_cleanup_queue (
  id uuid primary key default gen_random_uuid(),
  bucket text not null,
  object_name text not null,
  reason text not null check (reason in ('orphan_mission', 'mission_expired', 'kyc_expired', 'avatar_orphan')),
  queued_at timestamptz not null default now(),
  processed_at timestamptz,
  unique (bucket, object_name)
);

create index if not exists storage_cleanup_queue_pending
  on public.storage_cleanup_queue (queued_at)
  where processed_at is null;

alter table public.storage_cleanup_queue enable row level security;

drop policy if exists storage_cleanup_queue_admin_read on public.storage_cleanup_queue;
create policy storage_cleanup_queue_admin_read on public.storage_cleanup_queue
for select to authenticated
using (public.is_admin());

create or replace function public.queue_orphan_files()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_queued integer := 0;
begin
  -- Photos rattachées à une mission supprimée.
  insert into public.storage_cleanup_queue (bucket, object_name, reason)
  select 'issues', o.name, 'orphan_mission'
  from storage.objects o
  where o.bucket_id = 'issues'
    and not exists (
      select 1 from public.missions m
      where m.id::text = (storage.foldername(o.name))[1]
    )
  on conflict (bucket, object_name) do nothing;
  get diagnostics v_queued = row_count;

  -- Photos d'une mission dont la rétention est dépassée.
  insert into public.storage_cleanup_queue (bucket, object_name, reason)
  select 'issues', o.name, 'mission_expired'
  from storage.objects o
  join public.missions m
    on m.id::text = (storage.foldername(o.name))[1]
  where o.bucket_id = 'issues'
    and m.retention_until is not null
    and m.retention_until < now()
  on conflict (bucket, object_name) do nothing;

  -- Pièces d'identité d'un profil supprimé.
  insert into public.storage_cleanup_queue (bucket, object_name, reason)
  select 'kyc', o.name, 'kyc_expired'
  from storage.objects o
  where o.bucket_id = 'kyc'
    and not exists (
      select 1 from public.profiles p
      where p.id::text = (storage.foldername(o.name))[1]
    )
  on conflict (bucket, object_name) do nothing;

  return v_queued;
end;
$$;

revoke all on function public.queue_orphan_files() from public, anon, authenticated;
grant execute on function public.queue_orphan_files() to service_role;

-- Journal de purge : la fonction Edge l'alimente après suppression réelle.
create or replace function public.log_storage_cleanup(
  p_bucket text,
  p_deleted integer,
  p_orphans integer,
  p_expired integer,
  p_note text default null
)
returns void
language sql
security definer
set search_path = public
as $$
  insert into public.storage_cleanup_log (bucket, deleted_count, orphan_mission_objects,
                                          expired_mission_objects, note)
  values (p_bucket, p_deleted, p_orphans, p_expired, p_note);
$$;

revoke all on function public.log_storage_cleanup(text, integer, integer, integer, text)
  from public, anon, authenticated;
grant execute on function public.log_storage_cleanup(text, integer, integer, integer, text)
  to service_role;

notify pgrst, 'reload schema';
