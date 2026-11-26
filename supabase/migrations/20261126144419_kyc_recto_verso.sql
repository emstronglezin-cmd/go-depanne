-- Migration enregistrée depuis l'historique live Supabase (20261126144419)
alter table public.technician_private add column if not exists id_document_front_path text;
alter table public.technician_private add column if not exists id_document_back_path text;
alter table public.technician_private add column if not exists kyc_submitted_at timestamptz;
alter table public.technicians add column if not exists kyc_reviewed_at timestamptz;
alter table public.technicians add column if not exists kyc_reviewed_by uuid;

create or replace function public.save_kyc_side(p_side text, p_path text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_uid uuid := auth.uid();
  v_front text;
  v_back text;
  v_complete boolean;
begin
  if v_uid is null then
    raise exception 'Connectez-vous pour continuer.';
  end if;
  if p_side not in ('front', 'back') then
    raise exception 'Côté de document inconnu.';
  end if;
  if p_path is not null and (length(p_path) < 8 or position(v_uid::text in p_path) = 0 or position('kyc/' in p_path) <> 1) then
    raise exception 'Document invalide.';
  end if;
  if p_side = 'front' then
    update public.technician_private
      set id_document_front_path = p_path,
          id_document_path = coalesce(p_path, id_document_path),
          updated_at = now()
      where id = v_uid
      returning id_document_front_path, id_document_back_path into v_front, v_back;
  else
    update public.technician_private
      set id_document_back_path = p_path,
          updated_at = now()
      where id = v_uid
      returning id_document_front_path, id_document_back_path into v_front, v_back;
  end if;
  if v_front is null and v_back is null and not found then
    raise exception 'Dossier introuvable.';
  end if;
  v_complete := v_front is not null and v_back is not null;
  if v_complete then
    update public.technician_private set kyc_submitted_at = now(), updated_at = now() where id = v_uid;
    update public.technicians
      set verification_status = 'pending',
          verified = false,
          rejection_note = null,
          updated_at = now()
      where id = v_uid;
  elsif (select verification_status from public.technicians where id = v_uid) is distinct from 'approved' then
    update public.technicians
      set verification_status = 'pending',
          verified = false,
          updated_at = now()
      where id = v_uid;
    update public.technician_private set kyc_submitted_at = null, updated_at = now() where id = v_uid;
  end if;
  return jsonb_build_object('ok', true, 'complete', v_complete, 'front', v_front, 'back', v_back);
end;
$$;

revoke all on function public.save_kyc_side(text, text) from public;
grant execute on function public.save_kyc_side(text, text) to authenticated;
