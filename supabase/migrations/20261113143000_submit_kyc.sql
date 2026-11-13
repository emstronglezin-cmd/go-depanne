create or replace function public.submit_kyc(p_path text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_status text;
begin
  if v_uid is null then
    raise exception 'Connectez-vous pour continuer.';
  end if;
  if p_path is null or position(v_uid::text in p_path) = 0 then
    raise exception 'Document invalide.';
  end if;
  update public.technician_private
  set id_document_path = p_path, updated_at = now()
  where id = v_uid;
  if not found then
    raise exception 'Dossier introuvable.';
  end if;
  select verification_status into v_status
  from public.technicians
  where id = v_uid;
  if v_status is distinct from 'approved' then
    update public.technicians
    set verification_status = 'pending',
        verified = false,
        rejection_note = null,
        updated_at = now()
    where id = v_uid;
    v_status := 'pending';
  end if;
  return jsonb_build_object('ok', true, 'status', v_status);
end;
$$;

revoke all on function public.submit_kyc(text) from public, anon;
grant execute on function public.submit_kyc(text) to authenticated;
