-- Migration de stabilisation : KYC recto/verso & statuts, admin, monétisation 5%, journal comptable immuable, litiges et CGU.
-- Conçue pour être strictement additive sans supprimer ni réinitialiser les tables existantes.

-- 1. Administrateur autorisé
insert into public.admin_allowlist (email)
values ('lezinemmanuel12@gmail.com')
on conflict (email) do nothing;

update public.profiles
set role = 'admin'
where lower(email) = 'lezinemmanuel12@gmail.com'
  and role is distinct from 'admin';

create or replace function public.can_claim_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.admin_allowlist
    where email = lower(coalesce(auth.jwt() ->> 'email', ''))
  );
$$;

revoke all on function public.can_claim_admin() from public, anon;
grant execute on function public.can_claim_admin() to authenticated;

-- 2. Extension des statuts et métadonnées KYC
alter table public.technicians
  drop constraint if exists technicians_verification_status_check;

alter table public.technicians
  add constraint technicians_verification_status_check
  check (verification_status in (
    'not_submitted',
    'incomplete',
    'pending',
    'under_review',
    'approved',
    'rejected',
    'resubmission_required'
  ));

alter table public.technicians
  alter column verification_status set default 'not_submitted';

alter table public.technician_private
  add column if not exists kyc_document_type text not null default 'cnib',
  add column if not exists kyc_front_mime text,
  add column if not exists kyc_front_size integer,
  add column if not exists kyc_front_updated_at timestamptz,
  add column if not exists kyc_back_mime text,
  add column if not exists kyc_back_size integer,
  add column if not exists kyc_back_updated_at timestamptz,
  add column if not exists kyc_last_modified_at timestamptz not null default now();

alter table public.technician_private
  drop constraint if exists technician_private_kyc_doc_type_check;

alter table public.technician_private
  add constraint technician_private_kyc_doc_type_check
  check (kyc_document_type in ('cnib', 'passport', 'carte_professionnelle', 'permis'));

-- Corrige les états historiques existants sans perte de données
update public.technicians t
set
  verification_status = 'not_submitted',
  available = false
where t.verification_status = 'pending'
  and t.verified is not true
  and not exists (
    select 1 from public.technician_private tp
    where tp.id = t.id
      and (tp.id_document_front_path is not null or tp.id_document_back_path is not null or tp.id_document_path is not null)
  );

update public.technicians t
set
  verification_status = 'incomplete',
  available = false
where t.verification_status = 'pending'
  and t.verified is not true
  and exists (
    select 1 from public.technician_private tp
    where tp.id = t.id
      and (tp.id_document_front_path is null or tp.id_document_back_path is null)
      and (tp.id_document_front_path is not null or tp.id_document_back_path is not null or tp.id_document_path is not null)
  );

-- Politique d'insertion technicien compatible
drop policy if exists technicians_insert on public.technicians;
create policy technicians_insert on public.technicians
for insert to authenticated
with check (
  id = auth.uid()
  and verified = false
  and verification_status in ('not_submitted', 'pending')
  and exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role = 'technician' and p.blocked = false
  )
);

-- Garde-fou technicien : bloque la disponibilité sans validation KYC ou en cas de dette excessive
create or replace function public.guard_technician()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_debt integer := 0;
  v_limit integer := 15000;
begin
  if current_user in ('postgres', 'supabase_admin', 'service_role') then
    return new;
  end if;
  if tg_op = 'INSERT' then
    if new.verification_status = 'pending' then
      new.verification_status := 'not_submitted';
    end if;
    if new.id is distinct from auth.uid()
       or new.verified is true
       or new.verification_status is distinct from 'not_submitted'
       or new.available is true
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
     or new.kyc_reviewed_at is distinct from old.kyc_reviewed_at
     or new.kyc_reviewed_by is distinct from old.kyc_reviewed_by
     or new.id is distinct from old.id then
    raise exception 'Modification non autorisée.';
  end if;
  if new.available is true and old.available is not true then
    if new.verified is not true then
      raise exception 'Votre dossier doit être validé avant d''activer la disponibilité.';
    end if;
    select coalesce(commission_due, 0) into v_debt from public.technician_private where id = new.id;
    select coalesce(debt_limit, 15000) into v_limit from public.settings where id = 'monetization';
    if v_debt > v_limit then
      raise exception 'Réglez d''abord la commission due avant d''activer la disponibilité.';
    end if;
  end if;
  return new;
end;
$$;

-- Trigger inscription : nouveaux dépanneurs démarrent à not_submitted + suivi CGU
alter table public.profiles
  add column if not exists cgu_version_accepted text,
  add column if not exists cgu_accepted_at timestamptz;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text := coalesce(new.raw_user_meta_data ->> 'role', 'client');
  v_name text := nullif(trim(coalesce(new.raw_user_meta_data ->> 'name', '')), '');
  v_phone text := nullif(trim(coalesce(new.raw_user_meta_data ->> 'phone', '')), '');
  v_city text := coalesce(nullif(trim(coalesce(new.raw_user_meta_data ->> 'city', '')), ''), 'Ouagadougou');
  v_cgu text := nullif(trim(coalesce(new.raw_user_meta_data ->> 'cgu_version', '')), '');
  v_services text[];
  v_price integer;
begin
  if v_role not in ('client', 'technician') then
    v_role := 'client';
  end if;
  if v_name is null then
    v_name := 'Utilisateur';
  end if;
  insert into public.profiles (id, name, role, email, phone, city, cgu_version_accepted, cgu_accepted_at)
  values (
    new.id,
    v_name,
    v_role,
    new.email,
    v_phone,
    v_city,
    v_cgu,
    case when v_cgu is not null then now() else null end
  )
  on conflict (id) do nothing;

  if v_role = 'technician' then
    select coalesce(array_agg(value), array['autres']::text[])
    into v_services
    from jsonb_array_elements_text(coalesce(new.raw_user_meta_data -> 'services', '[]'::jsonb));
    if v_services is null or cardinality(v_services) = 0 then
      v_services := array['autres']::text[];
    end if;
    begin
      v_price := least(200000, greatest(1000, coalesce((new.raw_user_meta_data ->> 'indicative_price')::integer, 5000)));
    exception when others then
      v_price := 5000;
    end;
    insert into public.technicians (id, name, services, bio, city, indicative_price, available, verified, verification_status)
    values (new.id, v_name, v_services, left(coalesce(new.raw_user_meta_data ->> 'bio', ''), 500), v_city, v_price, false, false, 'not_submitted')
    on conflict (id) do nothing;
    insert into public.technician_private (id) values (new.id) on conflict (id) do nothing;
  end if;
  return new;
end;
$$;

-- Historique immuable des décisions KYC
create table if not exists public.kyc_reviews (
  id uuid primary key default gen_random_uuid(),
  technician_id uuid not null references public.technicians(id) on delete cascade,
  admin_id uuid not null references public.profiles(id),
  action text not null check (action in ('under_review', 'approved', 'rejected', 'resubmission_required')),
  note text,
  document_type text,
  front_path text,
  back_path text,
  created_at timestamptz not null default now()
);

create index if not exists kyc_reviews_tech_idx on public.kyc_reviews (technician_id, created_at desc);

alter table public.kyc_reviews enable row level security;

drop policy if exists kyc_reviews_select on public.kyc_reviews;
create policy kyc_reviews_select on public.kyc_reviews
for select to authenticated
using (public.is_admin() or technician_id = auth.uid());

revoke all on public.kyc_reviews from anon, public;
grant select on public.kyc_reviews to authenticated;

-- Garde-fou contre les écritures client directes sur les colonnes financières et KYC de technician_private
create or replace function public.guard_private()
returns trigger
language plpgsql
set search_path = public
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
    or new.id_document_path is distinct from old.id_document_path
    or new.id_document_front_path is distinct from old.id_document_front_path
    or new.id_document_back_path is distinct from old.id_document_back_path
    or new.kyc_submitted_at is distinct from old.kyc_submitted_at
    or new.kyc_document_type is distinct from old.kyc_document_type
    or new.kyc_front_mime is distinct from old.kyc_front_mime
    or new.kyc_front_size is distinct from old.kyc_front_size
    or new.kyc_front_updated_at is distinct from old.kyc_front_updated_at
    or new.kyc_back_mime is distinct from old.kyc_back_mime
    or new.kyc_back_size is distinct from old.kyc_back_size
    or new.kyc_back_updated_at is distinct from old.kyc_back_updated_at
    or new.kyc_last_modified_at is distinct from old.kyc_last_modified_at
  ) then
    raise exception 'Modification non autorisée.';
  end if;
  return new;
end;
$$;

-- Autorise le technicien à supprimer ses propres brouillons KYC du bucket privé kyc
drop policy if exists kyc_delete on storage.objects;
create policy kyc_delete on storage.objects
for delete to authenticated
using (
  bucket_id = 'kyc'
  and (storage.foldername(name))[1] = auth.uid()::text
);

-- RPC Brouillon recto/verso sans soumission prématurée
create or replace function public.save_kyc_draft_side(
  p_side text,
  p_path text,
  p_doc_type text default 'cnib',
  p_mime text default 'image/jpeg',
  p_size integer default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_status text;
  v_front text;
  v_back text;
  v_doc text := coalesce(nullif(trim(p_doc_type), ''), 'cnib');
  v_mime text := coalesce(nullif(trim(p_mime), ''), 'image/jpeg');
  v_now timestamptz := now();
begin
  if v_uid is null then
    raise exception 'Connectez-vous pour continuer.';
  end if;
  if p_side not in ('front', 'back') then
    raise exception 'Côté de document invalide.';
  end if;
  if v_doc not in ('cnib', 'passport', 'carte_professionnelle', 'permis') then
    raise exception 'Type de pièce inconnu.';
  end if;
  if v_mime not in ('image/jpeg', 'image/png', 'image/webp') then
    raise exception 'Format d''image non autorisé.';
  end if;
  if coalesce(p_size, 0) < 32 or p_size > 8388608 then
    raise exception 'Taille de fichier invalide (max 8 Mo).';
  end if;
  if p_path is null or p_path !~ ('^kyc/' || v_uid::text || '/.+') then
    raise exception 'Chemin de document invalide.';
  end if;

  select verification_status into v_status from public.technicians where id = v_uid for update;
  if not found then
    raise exception 'Profil dépanneur introuvable.';
  end if;
  if v_status = 'approved' then
    raise exception 'Votre dossier est déjà validé.';
  end if;
  if v_status = 'under_review' then
    raise exception 'Votre dossier est en cours d''analyse par un administrateur.';
  end if;

  insert into public.technician_private (id) values (v_uid) on conflict (id) do nothing;

  if p_side = 'front' then
    update public.technician_private
    set
      id_document_front_path = p_path,
      id_document_path = p_path,
      kyc_document_type = v_doc,
      kyc_front_mime = v_mime,
      kyc_front_size = p_size,
      kyc_front_updated_at = v_now,
      kyc_submitted_at = null,
      kyc_last_modified_at = v_now,
      updated_at = v_now
    where id = v_uid
    returning id_document_front_path, id_document_back_path into v_front, v_back;
  else
    update public.technician_private
    set
      id_document_back_path = p_path,
      kyc_document_type = v_doc,
      kyc_back_mime = v_mime,
      kyc_back_size = p_size,
      kyc_back_updated_at = v_now,
      kyc_submitted_at = null,
      kyc_last_modified_at = v_now,
      updated_at = v_now
    where id = v_uid
    returning id_document_front_path, id_document_back_path into v_front, v_back;
  end if;

  if v_status in ('pending', 'rejected', 'resubmission_required', 'not_submitted', 'incomplete') then
    update public.technicians
    set
      verification_status = 'incomplete',
      verified = false,
      available = false,
      updated_at = v_now
    where id = v_uid;
    v_status := 'incomplete';
  end if;

  return jsonb_build_object(
    'ok', true,
    'status', v_status,
    'documentType', v_doc,
    'front', v_front,
    'back', v_back,
    'complete', v_front is not null and v_back is not null,
    'lastModifiedAt', v_now
  );
end;
$$;

create or replace function public.clear_kyc_side(p_side text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_status text;
  v_front text;
  v_back text;
  v_now timestamptz := now();
begin
  if v_uid is null then raise exception 'Connectez-vous pour continuer.'; end if;
  if p_side not in ('front', 'back') then raise exception 'Côté de document invalide.'; end if;
  select verification_status into v_status from public.technicians where id = v_uid for update;
  if not found then raise exception 'Dossier introuvable.'; end if;
  if v_status = 'approved' then raise exception 'Un dossier validé ne peut pas être modifié.'; end if;
  if v_status = 'under_review' then raise exception 'Votre dossier est en cours d''analyse.'; end if;

  if p_side = 'front' then
    update public.technician_private
    set
      id_document_front_path = null,
      id_document_path = null,
      kyc_front_mime = null,
      kyc_front_size = null,
      kyc_front_updated_at = null,
      kyc_submitted_at = null,
      kyc_last_modified_at = v_now,
      updated_at = v_now
    where id = v_uid
    returning id_document_front_path, id_document_back_path into v_front, v_back;
  else
    update public.technician_private
    set
      id_document_back_path = null,
      kyc_back_mime = null,
      kyc_back_size = null,
      kyc_back_updated_at = null,
      kyc_submitted_at = null,
      kyc_last_modified_at = v_now,
      updated_at = v_now
    where id = v_uid
    returning id_document_front_path, id_document_back_path into v_front, v_back;
  end if;

  v_status := case when v_front is null and v_back is null then 'not_submitted' else 'incomplete' end;
  update public.technicians
  set verification_status = v_status, verified = false, available = false, updated_at = v_now
  where id = v_uid;

  return jsonb_build_object('ok', true, 'front', v_front, 'back', v_back, 'status', v_status);
end;
$$;

create or replace function public.submit_kyc_dossier(p_doc_type text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_tech public.technicians;
  v_priv public.technician_private;
  v_doc text;
  v_now timestamptz := now();
  v_admin record;
begin
  if v_uid is null then raise exception 'Connectez-vous pour continuer.'; end if;
  select * into v_tech from public.technicians where id = v_uid for update;
  if not found then raise exception 'Profil dépanneur introuvable.'; end if;
  if v_tech.verification_status = 'approved' then
    raise exception 'Votre dossier est déjà validé.';
  end if;
  if v_tech.verification_status in ('pending', 'under_review') then
    raise exception 'Votre dossier a déjà été transmis et attend sa vérification.';
  end if;

  select * into v_priv from public.technician_private where id = v_uid for update;
  if not found or v_priv.id_document_front_path is null or v_priv.id_document_back_path is null then
    raise exception 'Ajoutez la photo recto et la photo verso avant de soumettre.';
  end if;

  v_doc := coalesce(nullif(trim(coalesce(p_doc_type, '')), ''), v_priv.kyc_document_type, 'cnib');
  if v_doc not in ('cnib', 'passport', 'carte_professionnelle', 'permis') then
    raise exception 'Type de pièce inconnu.';
  end if;

  update public.technician_private
  set
    kyc_document_type = v_doc,
    kyc_submitted_at = v_now,
    kyc_last_modified_at = v_now,
    updated_at = v_now
  where id = v_uid;

  update public.technicians
  set
    verification_status = 'pending',
    verified = false,
    available = false,
    rejection_note = null,
    updated_at = v_now
  where id = v_uid;

  for v_admin in
    select id from public.profiles where role = 'admin' and blocked = false
  loop
    perform public.notify_user(
      v_admin.id,
      'Nouveau dossier KYC à vérifier',
      coalesce(v_tech.name, 'Un dépanneur') || ' a transmis son dossier.',
      null
    );
  end loop;

  return jsonb_build_object(
    'ok', true,
    'status', 'pending',
    'submittedAt', v_now,
    'documentType', v_doc,
    'front', v_priv.id_document_front_path,
    'back', v_priv.id_document_back_path
  );
end;
$$;

create or replace function public.start_kyc_review(p_uid uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tech public.technicians;
  v_priv public.technician_private;
  v_now timestamptz := now();
begin
  if not public.is_admin() then raise exception 'Réservé à l''administration.'; end if;
  if p_uid is null or p_uid = auth.uid() then raise exception 'Dossier invalide.'; end if;
  select * into v_tech from public.technicians where id = p_uid for update;
  if not found then raise exception 'Dépanneur introuvable.'; end if;
  select * into v_priv from public.technician_private where id = p_uid;
  if v_tech.verification_status = 'pending' then
    update public.technicians
    set verification_status = 'under_review', updated_at = v_now
    where id = p_uid;
    insert into public.kyc_reviews (technician_id, admin_id, action, document_type, front_path, back_path)
    values (p_uid, auth.uid(), 'under_review', v_priv.kyc_document_type, v_priv.id_document_front_path, v_priv.id_document_back_path);
  end if;
  return jsonb_build_object('ok', true, 'status', 'under_review');
end;
$$;

create or replace function public.review_kyc_dossier(
  p_uid uuid,
  p_decision text,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_priv public.technician_private;
  v_note text := nullif(trim(coalesce(p_note, '')), '');
  v_now timestamptz := now();
begin
  if auth.uid() is null then raise exception 'Connectez-vous pour continuer.'; end if;
  if not public.is_admin() then raise exception 'Réservé à l''administration.'; end if;
  if p_uid is null then raise exception 'Dépanneur manquant.'; end if;
  if p_uid = auth.uid() then raise exception 'Vous ne pouvez pas valider votre propre dossier.'; end if;
  if p_decision not in ('approved', 'rejected', 'resubmission_required') then
    raise exception 'Décision invalide.';
  end if;

  select * into v_priv from public.technician_private where id = p_uid;
  if not found then raise exception 'Dossier introuvable.'; end if;

  if p_decision = 'approved' then
    if v_priv.id_document_front_path is null or v_priv.id_document_back_path is null then
      raise exception 'Recto et verso sont requis avant validation.';
    end if;
    if v_note is not null then
      raise exception 'Une validation ne comporte pas de motif de refus.';
    end if;
  elsif char_length(coalesce(v_note, '')) < 5 then
    raise exception 'Indiquez un motif explicite (5 caractères minimum).';
  end if;

  update public.technicians set
    verified = (p_decision = 'approved'),
    available = case when p_decision = 'approved' then available else false end,
    verification_status = p_decision,
    rejection_note = case when p_decision = 'approved' then null else left(v_note, 500) end,
    kyc_reviewed_at = v_now,
    kyc_reviewed_by = auth.uid(),
    updated_at = v_now
  where id = p_uid;

  if not found then raise exception 'Dépanneur introuvable.'; end if;

  insert into public.kyc_reviews (technician_id, admin_id, action, note, document_type, front_path, back_path)
  values (
    p_uid,
    auth.uid(),
    p_decision,
    case when p_decision = 'approved' then null else left(v_note, 500) end,
    v_priv.kyc_document_type,
    v_priv.id_document_front_path,
    v_priv.id_document_back_path
  );

  perform public.notify_user(
    p_uid,
    case
      when p_decision = 'approved' then 'Dossier validé'
      when p_decision = 'resubmission_required' then 'Nouveaux documents demandés'
      else 'Dossier refusé'
    end,
    case
      when p_decision = 'approved' then 'Votre vérification est approuvée. Vous pouvez activer votre disponibilité.'
      else left(v_note, 220)
    end,
    null
  );

  return jsonb_build_object('ok', true, 'status', p_decision, 'reviewedAt', v_now);
end;
$$;

create or replace function public.validate_technician(
  p_uid uuid,
  p_approved boolean,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  return public.review_kyc_dossier(
    p_uid,
    case when coalesce(p_approved, false) then 'approved' else 'rejected' end,
    p_note
  );
end;
$$;

revoke all on function public.save_kyc_draft_side(text, text, text, text, integer) from public, anon;
revoke all on function public.submit_kyc_dossier(text) from public, anon;
revoke all on function public.start_kyc_review(uuid) from public, anon;
revoke all on function public.review_kyc_dossier(uuid, text, text) from public, anon;
grant execute on function public.save_kyc_draft_side(text, text, text, text, integer) to authenticated;
grant execute on function public.submit_kyc_dossier(text) to authenticated;
grant execute on function public.start_kyc_review(uuid) to authenticated;
grant execute on function public.review_kyc_dossier(uuid, text, text) to authenticated;

-- 3. Paramètres de monétisation centralisés + commission par défaut à 5 % + CGU
alter table public.settings
  add column if not exists premium_enabled boolean not null default true,
  add column if not exists boost_enabled boolean not null default true,
  add column if not exists store_iap_enabled boolean not null default false,
  add column if not exists allow_partial_commission_settlement boolean not null default true,
  add column if not exists premium_benefits jsonb not null default '["Commission réduite sur chaque intervention terminée (taux configurable côté serveur)", "Badge Premium visible par les clients sur votre profil", "Priorité d’affichage dans votre zone d’intervention"]'::jsonb,
  add column if not exists boost_benefits jsonb not null default '["Mise en avant en tête de liste des dépanneurs disponibles", "Badge Mis en avant visible pendant toute la durée du pack", "Suivi horodaté d’activation et d’expiration"]'::jsonb,
  add column if not exists cgu_version text not null default '2026-11-26',
  add column if not exists cgu_updated_at timestamptz not null default now();

update public.settings
set
  commission_rate = 0.05,
  premium_commission_rate = 0.03,
  premium_price = 5000,
  premium_days = 30,
  boost_price = 2000,
  boost_days = 7,
  debt_limit = 15000,
  allow_in_app_digital_saspay = false,
  updated_at = now()
where id = 'monetization';

update public.technician_private
set commission_rate = 0.05
where commission_rate = 0.10;

alter table public.settings
  drop constraint if exists settings_monetization_bounds_check;

alter table public.settings
  add constraint settings_monetization_bounds_check
  check (
    commission_rate >= 0 and commission_rate <= 0.30
    and premium_commission_rate >= 0 and premium_commission_rate <= commission_rate
    and premium_price >= 100
    and boost_price >= 100
    and premium_days >= 1
    and boost_days >= 1
    and debt_limit >= 0
  );

create or replace function public.accept_cgu(p_version text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_current text;
  v_now timestamptz := now();
begin
  if v_uid is null then raise exception 'Connectez-vous pour continuer.'; end if;
  select cgu_version into v_current from public.settings where id = 'monetization';
  if coalesce(trim(p_version), '') <> v_current then
    raise exception 'La version des CGU a changé. Actualisez l''écran.';
  end if;
  update public.profiles
  set cgu_version_accepted = v_current, cgu_accepted_at = v_now
  where id = v_uid;
  return jsonb_build_object('ok', true, 'version', v_current, 'acceptedAt', v_now);
end;
$$;

revoke all on function public.accept_cgu(text) from public, anon;
grant execute on function public.accept_cgu(text) to authenticated;

-- 4. Journal financier immuable, historique des packs, litiges et idempotence paiements
alter table public.payments
  add column if not exists idempotency_key text,
  add column if not exists source text not null default 'app',
  add column if not exists settled_mission_ids uuid[];

create unique index if not exists payments_uid_idempotency_idx
  on public.payments (uid, idempotency_key)
  where idempotency_key is not null;

create unique index if not exists payments_one_pending_balance_commission
  on public.payments (uid)
  where type = 'commission' and mission_id is null and status = 'PENDING';

create table if not exists public.technician_entitlements (
  id uuid primary key default gen_random_uuid(),
  technician_id uuid not null references public.technicians(id) on delete cascade,
  kind text not null check (kind in ('subscription', 'boost')),
  source text not null default 'saspay_web' check (source in ('saspay_web', 'saspay_direct', 'play_iap', 'apple_iap', 'admin_grant')),
  payment_id uuid references public.payments(id),
  amount integer not null default 0,
  days integer not null check (days > 0),
  starts_at timestamptz not null,
  expires_at timestamptz not null,
  status text not null default 'active' check (status in ('active', 'expired', 'revoked')),
  created_at timestamptz not null default now()
);

create index if not exists technician_entitlements_tech_idx
  on public.technician_entitlements (technician_id, created_at desc);

alter table public.technician_entitlements enable row level security;

drop policy if exists tech_entitlements_select on public.technician_entitlements;
create policy tech_entitlements_select on public.technician_entitlements
for select to authenticated
using (technician_id = auth.uid() or public.is_admin());

revoke all on public.technician_entitlements from anon, public;
grant select on public.technician_entitlements to authenticated;

create table if not exists public.financial_ledger (
  id uuid primary key default gen_random_uuid(),
  event_type text not null check (event_type in (
    'mission_saspay_paid',
    'cash_declared',
    'commission_accrued',
    'commission_settled',
    'premium_purchased',
    'boost_purchased',
    'correction_credit',
    'correction_debit',
    'dispute_opened',
    'dispute_resolved'
  )),
  technician_id uuid references public.profiles(id),
  client_id uuid references public.profiles(id),
  mission_id uuid references public.missions(id),
  payment_id uuid references public.payments(id),
  gross_amount integer not null default 0,
  commission_rate numeric,
  commission_delta integer not null default 0,
  net_amount integer not null default 0,
  currency text not null default 'XOF',
  balance_after integer,
  actor_id uuid,
  note text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists financial_ledger_tech_idx
  on public.financial_ledger (technician_id, created_at desc);
create index if not exists financial_ledger_mission_idx
  on public.financial_ledger (mission_id, created_at desc);

alter table public.financial_ledger enable row level security;

drop policy if exists financial_ledger_select on public.financial_ledger;
create policy financial_ledger_select on public.financial_ledger
for select to authenticated
using (
  public.is_admin()
  or technician_id = auth.uid()
  or client_id = auth.uid()
);

revoke all on public.financial_ledger from anon, public;
grant select on public.financial_ledger to authenticated;

create or replace function public.prevent_ledger_mutation()
returns trigger
language plpgsql
as $$
begin
  raise exception 'Le journal financier est immuable : passez une écriture corrective.';
end;
$$;

drop trigger if exists financial_ledger_immutable on public.financial_ledger;
create trigger financial_ledger_immutable
before update or delete on public.financial_ledger
for each row execute function public.prevent_ledger_mutation();

create table if not exists public.mission_disputes (
  id uuid primary key default gen_random_uuid(),
  mission_id uuid not null references public.missions(id),
  opened_by uuid not null references public.profiles(id),
  reason text not null check (char_length(trim(reason)) >= 10),
  claimed_amount integer,
  status text not null default 'open' check (status in ('open', 'under_review', 'resolved_upheld', 'resolved_adjusted', 'rejected')),
  resolution_note text,
  resolved_by uuid references public.profiles(id),
  resolved_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists mission_disputes_mission_idx
  on public.mission_disputes (mission_id, created_at desc);

alter table public.mission_disputes enable row level security;

drop policy if exists mission_disputes_select on public.mission_disputes;
create policy mission_disputes_select on public.mission_disputes
for select to authenticated
using (
  public.is_admin()
  or opened_by = auth.uid()
  or exists (
    select 1 from public.missions m
    where m.id = mission_disputes.mission_id
      and (m.client_id = auth.uid() or m.technician_id = auth.uid())
  )
);

revoke all on public.mission_disputes from anon, public;
grant select on public.mission_disputes to authenticated;

-- 5. Mise à jour declare_cash_payment avec traçabilité et écriture comptable immuable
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
  v_new_balance integer := 0;
  v_other uuid;
begin
  if v_uid is null then raise exception 'Connectez-vous pour continuer.'; end if;
  select * into v_user from public.profiles where id = v_uid;
  if not found or v_user.blocked then raise exception 'Compte suspendu.'; end if;

  select * into v_mission from public.missions where id = p_mission_id for update;
  if not found then raise exception 'Mission introuvable.'; end if;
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
  v_rate := coalesce(v_settings.commission_rate, 0.05);
  if v_mission.technician_id is not null then
    select * into v_tech from public.technicians where id = v_mission.technician_id;
    if v_tech.premium_until is not null and v_tech.premium_until > now() then
      v_rate := coalesce(v_settings.premium_commission_rate, v_rate);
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
    where id = v_mission.technician_id
    returning commission_due into v_new_balance;
  end if;

  insert into public.financial_ledger (
    event_type, technician_id, client_id, mission_id,
    gross_amount, commission_rate, commission_delta, net_amount,
    balance_after, actor_id, note
  ) values (
    'cash_declared', v_mission.technician_id, v_mission.client_id, p_mission_id,
    v_price, v_rate, v_commission, greatest(0, v_price - v_commission),
    v_new_balance, v_uid,
    case when v_uid = v_mission.client_id then 'Espèces déclarées par le client' else 'Espèces déclarées par le technicien' end
  );

  v_other := case when v_uid = v_mission.client_id then v_mission.technician_id else v_mission.client_id end;
  perform public.notify_user(
    v_other,
    'Paiement espèces enregistré',
    'Montant : ' || v_price || ' F CFA (commission ' || v_commission || ' F CFA). Contestez en cas d''erreur.',
    p_mission_id
  );

  return jsonb_build_object(
    'ok', true,
    'commission', v_commission,
    'rate', v_rate,
    'commissionDue', v_new_balance
  );
end;
$$;

-- 6. Application serveur d'un paiement confirmé (mission_full, commission unitaire ou solde global, premium, boost)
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
  if coalesce(auth.role(), '') <> 'service_role'
     and current_user not in ('postgres', 'supabase_admin', 'service_role') then
    raise exception 'Réservé au serveur.';
  end if;

  select * into v_pay from public.payments where id = p_payment_id for update;
  if not found then raise exception 'Paiement introuvable.'; end if;
  if v_pay.status = 'SUCCESS' then
    return jsonb_build_object('ok', true, 'already', true);
  end if;
  if upper(coalesce(p_status, '')) <> 'SUCCESS' or coalesce(p_amount, 0) < v_pay.amount then
    raise exception 'Le montant confirmé ne correspond pas.';
  end if;

  update public.payments set
    status = 'SUCCESS',
    reference = coalesce(p_reference, reference),
    saspay_payment_id = coalesce(p_saspay_id, saspay_payment_id),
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

  return jsonb_build_object('ok', true);
end;
$$;

-- 7. Procédure de contestation / litige commission
create or replace function public.open_commission_dispute(
  p_mission_id uuid,
  p_reason text,
  p_claimed_amount integer default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_mission public.missions;
  v_reason text := trim(coalesce(p_reason, ''));
  v_dispute_id uuid;
  v_admin record;
begin
  if v_uid is null then raise exception 'Connectez-vous pour continuer.'; end if;
  if char_length(v_reason) < 10 then raise exception 'Décrivez la contestation (10 caractères minimum).'; end if;
  select * into v_mission from public.missions where id = p_mission_id;
  if not found then raise exception 'Mission introuvable.'; end if;
  if v_mission.client_id <> v_uid and v_mission.technician_id is distinct from v_uid then
    raise exception 'Cette mission ne vous concerne pas.';
  end if;
  if exists (select 1 from public.mission_disputes where mission_id = p_mission_id and status in ('open', 'under_review')) then
    raise exception 'Un litige est déjà ouvert pour cette intervention.';
  end if;

  insert into public.mission_disputes (mission_id, opened_by, reason, claimed_amount)
  values (p_mission_id, v_uid, left(v_reason, 800), p_claimed_amount)
  returning id into v_dispute_id;

  insert into public.financial_ledger (
    event_type, technician_id, client_id, mission_id, gross_amount, actor_id, note
  ) values (
    'dispute_opened', v_mission.technician_id, v_mission.client_id, p_mission_id,
    coalesce(p_claimed_amount, v_mission.commission_amount, 0), v_uid, left(v_reason, 300)
  );

  for v_admin in select id from public.profiles where role = 'admin' and blocked = false
  loop
    perform public.notify_user(v_admin.id, 'Litige commission ouvert', left(v_reason, 180), p_mission_id);
  end loop;

  return jsonb_build_object('ok', true, 'disputeId', v_dispute_id);
end;
$$;

create or replace function public.resolve_commission_dispute(
  p_dispute_id uuid,
  p_status text,
  p_adjustment_delta integer default 0,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_dispute public.mission_disputes;
  v_mission public.missions;
  v_note text := trim(coalesce(p_note, ''));
  v_delta integer := coalesce(p_adjustment_delta, 0);
  v_new_balance integer := 0;
begin
  if not public.is_admin() then raise exception 'Réservé à l''administration.'; end if;
  if p_status not in ('resolved_upheld', 'resolved_adjusted', 'rejected') then
    raise exception 'Statut de résolution invalide.';
  end if;
  if char_length(v_note) < 5 then raise exception 'Ajoutez un motif de résolution.'; end if;

  select * into v_dispute from public.mission_disputes where id = p_dispute_id for update;
  if not found then raise exception 'Litige introuvable.'; end if;
  if v_dispute.status not in ('open', 'under_review') then
    raise exception 'Ce litige est déjà clôturé.';
  end if;

  select * into v_mission from public.missions where id = v_dispute.mission_id;

  update public.mission_disputes set
    status = p_status,
    resolution_note = left(v_note, 500),
    resolved_by = auth.uid(),
    resolved_at = now()
  where id = p_dispute_id;

  if v_delta <> 0 and v_mission.technician_id is not null then
    update public.technician_private
    set commission_due = greatest(0, commission_due + v_delta), updated_at = now()
    where id = v_mission.technician_id
    returning commission_due into v_new_balance;

    insert into public.financial_ledger (
      event_type, technician_id, client_id, mission_id,
      commission_delta, balance_after, actor_id, note
    ) values (
      case when v_delta < 0 then 'correction_credit' else 'correction_debit' end,
      v_mission.technician_id, v_mission.client_id, v_mission.id,
      v_delta, v_new_balance, auth.uid(), left(v_note, 500)
    );
  end if;

  insert into public.financial_ledger (
    event_type, technician_id, client_id, mission_id, actor_id, note
  ) values (
    'dispute_resolved', v_mission.technician_id, v_mission.client_id, v_mission.id, auth.uid(), left(v_note, 500)
  );

  perform public.notify_user(v_dispute.opened_by, 'Litige traité', left(v_note, 220), v_mission.id);
  return jsonb_build_object('ok', true, 'status', p_status, 'balanceAfter', v_new_balance);
end;
$$;

revoke all on function public.open_commission_dispute(uuid, text, integer) from public, anon;
revoke all on function public.resolve_commission_dispute(uuid, text, integer, text) from public, anon;
grant execute on function public.open_commission_dispute(uuid, text, integer) to authenticated;
grant execute on function public.resolve_commission_dispute(uuid, text, integer, text) to authenticated;

-- 8. Publication Realtime pour les nouvelles tables d'audit et finances
alter table public.kyc_reviews replica identity full;
alter table public.technician_entitlements replica identity full;
alter table public.financial_ledger replica identity full;
alter table public.mission_disputes replica identity full;

do $$
declare
  t text;
begin
  foreach t in array array['kyc_reviews', 'technician_entitlements', 'financial_ledger', 'mission_disputes']
  loop
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

notify pgrst, 'reload schema';
