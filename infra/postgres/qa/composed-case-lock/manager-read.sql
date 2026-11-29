-- Run in the same manager connection AFTER its exact case lock.
-- Intentionally not FOR SHARE/UPDATE on a V122 witness or authority; this
-- ordinary MVCC SELECT ignores uncommitted receipt rows. It is not an action.
select case when a.revision<>1 or a.stage_key<>'review' then 'UNEXPECTED_CASE_STATE'
    when not exists (
      select from public.admission_review_human_receipt r
      join public.admission_review_delivery_witness w
        on (w.school_id,w.id)=(r.school_id,r.witness_id)
      join public.admission_review_officer_authority officer
        on (officer.school_id,officer.id)=(w.school_id,w.authority_id)
      join held_review_atomic.claim expected on (expected.receipt,expected.witness,expected.authority_ref)
        =(r.id,w.id,officer.id)
      where (officer.school_id,officer.case_id,officer.case_revision)=(a.school_id,a.id,a.revision)
        and r.outcome='VERIFIED' and officer.officer_subject='inert-fixture-officer'
    ) then 'NO_COMMITTED_STRUCTURAL_RECEIPT'
    else 'COMMITTED_STRUCTURAL_RECEIPT_ONLY' end
from public.admission_case a where (a.school_id,a.id)=('ec000000-0000-4000-8000-000000000001'::uuid,
    'ec000000-0000-4000-8000-000000000003'::uuid);
rollback;
