-- =====================================================================
-- Réinitialisation de l'état des comptes de TEST QA
-- ---------------------------------------------------------------------
-- À exécuter AVANT chaque campagne de tests (comptes qa.*@godepanne.test
-- uniquement ; aucun compte réel n'est touché).
--
-- NOTE IMPORTANTE : `financial_ledger` est append-only par conception
-- (trigger prevent_ledger_mutation). Les suppressions ci-dessous sont
-- volontairement limitées aux lignes rattachées aux comptes QA, et le
-- trigger est désactivé le temps du nettoyage. Sur un environnement réel,
-- on ne supprime JAMAIS d'écriture comptable : en production, la table
-- est conservée et seule la purge RGPD d'un compte justifierait un
-- traitement documenté.
-- =====================================================================
begin;

-- 1. Écritures comptables des missions QA
alter table public.financial_ledger disable trigger financial_ledger_immutable;
delete from public.financial_ledger
 where mission_id in (
   select id from public.missions
    where client_id in (select id from public.profiles where email like 'qa.%@godepanne.test')
       or technician_id in (select id from public.profiles where email like 'qa.%@godepanne.test')
 );
alter table public.financial_ledger enable trigger financial_ledger_immutable;

-- 2. Paiements / missions / décisions KYC / droits des comptes QA
delete from public.payments
 where uid in (select id from public.profiles where email like 'qa.%@godepanne.test');

delete from public.missions
 where client_id in (select id from public.profiles where email like 'qa.%@godepanne.test')
    or technician_id in (select id from public.profiles where email like 'qa.%@godepanne.test');

delete from public.kyc_reviews
 where technician_id in (select id from public.profiles where email like 'qa.%@godepanne.test');

delete from public.technician_entitlements
 where technician_id in (select id from public.profiles where email like 'qa.%@godepanne.test');

-- 3. Retour du technicien QA à l'état « à vérifier »
update public.technicians t
   set verified = false,
       verification_status = 'incomplete',
       available = false,
       rejection_note = null,
       kyc_reviewed_at = null,
       kyc_reviewed_by = null,
       rating = 0,
       review_count = 0,
       premium_until = null,
       featured_until = null
 where t.id in (select id from public.profiles where email like 'qa.%@godepanne.test');

update public.technician_private p
   set commission_due = 0,
       total_earnings = 0,
       kyc_submitted_at = null,
       id_document_path = null,
       id_document_front_path = null,
       id_document_back_path = null,
       kyc_document_type = 'cnib'
 where p.id in (select id from public.profiles where email like 'qa.%@godepanne.test');

commit;

select
  (select count(*) from public.missions)  as missions,
  (select count(*) from public.payments)  as payments,
  (select count(*) from public.kyc_reviews) as kyc_reviews,
  (select count(*) from public.financial_ledger) as ledger_rows,
  (select verification_status from public.technicians
     where id in (select id from public.profiles where email like 'qa.tech%@godepanne.test')) as qa_tech_status,
  (select tgenabled::text from pg_trigger where tgname = 'financial_ledger_immutable') as ledger_trigger;
