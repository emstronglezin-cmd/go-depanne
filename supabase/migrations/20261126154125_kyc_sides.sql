-- Migration enregistrée depuis l'historique live Supabase (20261126154125)
create or replace function public.submit_kyc_side(p_side text, p_path text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_front text;
  v_back text;
  v_status text;
  v_submitted timestamptz;
begin
  if v_uid is null then
    raise exception 'Connectez-vous pour continuer.';
  end if;
  if p_side not in ('front', 'back') then
    raise exception 'Côté de document invalide.';
  end if;
  if p_path is null or p_path !~ '^kyc/' or position(v_uid::text in p_path) = 0 then
    raise exception 'Document invalide.';
  end if;
  if p_side = 'front' then
    update public.technician_private
    set id_document_front_path = p_path, id_document_path = p_path, updated_at = now()
    where id = v_uid
    returning id_document_front_path, id_document_back_path into v_front, v_back;
  else
    update public.technician_private
    set id_document_back_path = p_path, updated_at = now()
    where id = v_uid
    returning id_document_front_path, id_document_back_path into v_front, v_back;
  end if;
  if not found then
    raise exception 'Dossier introuvable.';
  end if;
  select verification_status into v_status from public.technicians where id = v_uid;
  if v_front is not null and v_back is not null and v_status is distinct from 'approved' then
    update public.technician_private set kyc_submitted_at = now(), updated_at = now() where id = v_uid returning kyc_submitted_at into v_submitted;
    update public.technicians set verification_status = 'pending', verified = false, rejection_note = null, updated_at = now() where id = v_uid;
    v_status := 'pending';
  else
    select kyc_submitted_at into v_submitted from public.technician_private where id = v_uid;
  end if;
  return jsonb_build_object('ok', true, 'status', v_status, 'front', v_front, 'back', v_back, 'complete', v_front is not null and v_back is not null, 'submittedAt', v_submitted);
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
begin
  if v_uid is null then raise exception 'Connectez-vous pour continuer.'; end if;
  if p_side not in ('front', 'back') then raise exception 'Côté de document invalide.'; end if;
  select verification_status into v_status from public.technicians where id = v_uid;
  if v_status = 'approved' then raise exception 'Un dossier validé ne se retire pas depuis l’application.'; end if;
  if p_side = 'front' then
    update public.technician_private set id_document_front_path = null, id_document_path = null, kyc_submitted_at = null, updated_at = now() where id = v_uid returning id_document_front_path, id_document_back_path into v_front, v_back;
  else
    update public.technician_private set id_document_back_path = null, kyc_submitted_at = null, updated_at = now() where id = v_uid returning id_document_front_path, id_document_back_path into v_front, v_back;
  end if;
  if not found then raise exception 'Dossier introuvable.'; end if;
  return jsonb_build_object('ok', true, 'front', v_front, 'back', v_back, 'status', v_status);
end;
$$;

revoke all on function public.submit_kyc_side(text, text) from public, anon;
revoke all on function public.clear_kyc_side(text) from public, anon;
grant execute on function public.submit_kyc_side(text, text) to authenticated;
grant execute on function public.clear_kyc_side(text) to authenticated;
