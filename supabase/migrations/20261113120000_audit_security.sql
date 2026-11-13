-- Correctifs d'audit. Ne réapplique pas la migration initiale.

revoke all on function public.notify_user(uuid, text, text, uuid) from public, anon, authenticated;

revoke execute on function public.claim_admin() from anon;
revoke execute on function public.respond_to_mission(uuid, boolean, integer) from anon;
revoke execute on function public.update_mission_status(uuid, text, text) from anon;
revoke execute on function public.declare_cash_payment(uuid) from anon;
revoke execute on function public.rate_mission(uuid, integer, text) from anon;
revoke execute on function public.validate_technician(uuid, boolean, text) from anon;
revoke execute on function public.set_user_blocked(uuid, boolean) from anon;

revoke truncate on all tables in schema public from anon, authenticated;

create or replace function public.is_verified_technician()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.technicians t
    join public.profiles p on p.id = t.id
    where t.id = auth.uid()
      and t.verified = true
      and p.blocked = false
  );
$$;

revoke all on function public.is_verified_technician() from public;
grant execute on function public.is_verified_technician() to authenticated;

drop policy if exists missions_select on public.missions;
create policy missions_select on public.missions
for select to authenticated
using (
  public.is_admin()
  or client_id = auth.uid()
  or technician_id = auth.uid()
  or (status = 'pending' and public.is_verified_technician())
);

create or replace function public.guard_mission()
returns trigger
language plpgsql
set search_path = public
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
  if old.status is distinct from 'pending' and (
    new.description is distinct from old.description
    or new.address is distinct from old.address
    or new.city is distinct from old.city
    or new.lat is distinct from old.lat
    or new.lng is distinct from old.lng
    or new.service_type is distinct from old.service_type
    or new.client_name is distinct from old.client_name
  ) then
    raise exception 'Modification non autorisée.';
  end if;
  return new;
end;
$$;

update storage.buckets set public = false where id = 'issues';

drop policy if exists issues_read on storage.objects;
create policy issues_read on storage.objects
for select to authenticated
using (
  bucket_id = 'issues'
  and exists (
    select 1
    from public.missions m
    where m.id::text = (storage.foldername(objects.name))[1]
      and (
        public.is_admin()
        or m.client_id = auth.uid()
        or m.technician_id = auth.uid()
        or (m.status = 'pending' and public.is_verified_technician())
      )
  )
);

create unique index if not exists payments_one_open_mission
  on public.payments (mission_id, type)
  where status in ('PENDING', 'SUCCESS')
    and mission_id is not null
    and type in ('mission_full', 'commission');

alter table public.settings
  add column if not exists phone_auth_enabled boolean not null default false;

create or replace function public.phone_auth_enabled()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(
    (select phone_auth_enabled from public.settings where id = 'monetization'),
    false
  );
$$;

revoke all on function public.phone_auth_enabled() from public;
grant execute on function public.phone_auth_enabled() to anon, authenticated;

create table if not exists public.device_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  token text not null check (char_length(token) between 20 and 4096),
  platform text not null check (platform in ('android', 'ios')),
  updated_at timestamptz not null default now(),
  unique (token)
);

alter table public.device_tokens enable row level security;

drop policy if exists device_tokens_select on public.device_tokens;
drop policy if exists device_tokens_insert on public.device_tokens;
drop policy if exists device_tokens_update on public.device_tokens;
drop policy if exists device_tokens_delete on public.device_tokens;

create policy device_tokens_select on public.device_tokens
for select to authenticated
using (user_id = auth.uid() or public.is_admin());

create policy device_tokens_insert on public.device_tokens
for insert to authenticated
with check (user_id = auth.uid());

create policy device_tokens_update on public.device_tokens
for update to authenticated
using (user_id = auth.uid())
with check (user_id = auth.uid());

create policy device_tokens_delete on public.device_tokens
for delete to authenticated
using (user_id = auth.uid());

revoke all on public.device_tokens from anon, public;
grant select, insert, update, delete on public.device_tokens to authenticated;

create or replace function public.block_double_digital_payment()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.status = 'SUCCESS'
     and coalesce(old.status, '') <> 'SUCCESS'
     and new.type = 'mission_full'
     and new.mission_id is not null
     and exists (
       select 1 from public.missions m
       where m.id = new.mission_id and m.payment_status in ('paid', 'cash')
     ) then
    raise exception 'Cette intervention est deja reglee.';
  end if;
  return new;
end;
$$;

drop trigger if exists payments_no_double on public.payments;
create trigger payments_no_double
before update on public.payments
for each row execute function public.block_double_digital_payment();

create or replace function public.block_payment_insert()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.type = 'mission_full'
     and new.mission_id is not null
     and exists (
       select 1 from public.missions m
       where m.id = new.mission_id and m.payment_status in ('paid', 'cash')
     ) then
    raise exception 'Cette intervention est deja reglee.';
  end if;
  return new;
end;
$$;

drop trigger if exists payments_insert_guard on public.payments;
create trigger payments_insert_guard
before insert on public.payments
for each row execute function public.block_payment_insert();

revoke all on function public.block_double_digital_payment() from public, anon, authenticated;
revoke all on function public.block_payment_insert() from public, anon, authenticated;

drop policy if exists issues_update on storage.objects;
create policy issues_update on storage.objects
for update to authenticated
using (
  bucket_id = 'issues'
  and exists (
    select 1 from public.missions m
    where m.id::text = (storage.foldername(objects.name))[1]
      and m.client_id = auth.uid()
  )
)
with check (
  bucket_id = 'issues'
  and exists (
    select 1 from public.missions m
    where m.id::text = (storage.foldername(objects.name))[1]
      and m.client_id = auth.uid()
  )
);

drop policy if exists issues_delete on storage.objects;
create policy issues_delete on storage.objects
for delete to authenticated
using (
  bucket_id = 'issues'
  and exists (
    select 1 from public.missions m
    where m.id::text = (storage.foldername(objects.name))[1]
      and m.client_id = auth.uid()
  )
);

drop policy if exists avatars_delete on storage.objects;
create policy avatars_delete on storage.objects
for delete to authenticated
using (
  bucket_id = 'avatars'
  and (storage.foldername(name))[1] = (auth.uid())::text
);

drop policy if exists kyc_delete on storage.objects;
create policy kyc_delete on storage.objects
for delete to authenticated
using (
  bucket_id = 'kyc'
  and (storage.foldername(name))[1] = (auth.uid())::text
);
