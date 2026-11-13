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
  v_services text[];
  v_price integer;
begin
  if v_role not in ('client', 'technician') then
    v_role := 'client';
  end if;
  if v_name is null then
    v_name := 'Utilisateur';
  end if;
  insert into public.profiles (id, name, role, email, phone, city)
  values (new.id, v_name, v_role, new.email, v_phone, v_city)
  on conflict (id) do nothing;

  if v_role = 'technician' then
    select coalesce(array_agg(value), array['autres']::text[])
      into v_services
    from jsonb_array_elements_text(coalesce(new.raw_user_meta_data -> 'services', '[]'::jsonb));
    if v_services is null or cardinality(v_services) = 0 then
      v_services := array['autres']::text[];
    end if;
    v_price := least(200000, greatest(1000, coalesce((new.raw_user_meta_data ->> 'indicative_price')::integer, 5000)));
    insert into public.technicians (
      id, name, services, bio, city, indicative_price, available, verified, verification_status
    ) values (
      new.id,
      v_name,
      v_services,
      left(coalesce(new.raw_user_meta_data ->> 'bio', ''), 500),
      v_city,
      v_price,
      false,
      false,
      'pending'
    )
    on conflict (id) do nothing;
    insert into public.technician_private (id)
    values (new.id)
    on conflict (id) do nothing;
  end if;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();
