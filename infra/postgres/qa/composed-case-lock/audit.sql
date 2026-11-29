begin isolation level repeatable read read only;
\ir guard.sql
-- Compare the exact earlier private state internally. No row/byte/identity outputs.
select case when :'expected_receipts' in ('0','1')
  and (select count(*) from held_review_atomic.baseline)=1
  and held_review_atomic.snapshot()=(select value from held_review_atomic.baseline)
  and exists (select from public.admission_review_slot_head head
    join public.admission_document d on (d.school_id,d.case_id,d.id)=(head.school_id,head.case_id,head.document_id)
    cross join held_review_atomic.claim c
    where (head.school_id,head.case_id,head.pipeline_id,head.checklist_version,head.requirement_id,
           head.generation,head.document_id)=('ec000000-0000-4000-8000-000000000001'::uuid,
      'ec000000-0000-4000-8000-000000000003'::uuid,'ec000000-0000-4000-8000-000000000002'::uuid,
      1::bigint,'ec000000-0000-4000-8000-000000000005'::uuid,c.generation,
      'ec000000-0000-4000-8000-000000000007'::uuid)
      and head.object_fingerprint=sha256(convert_to(jsonb_build_array('eduverse-admission-review-slot/v1',
        d.school_id,d.case_id,d.id,d.object_version,d.sha256)::text,'UTF8')))
  and (select count(*) from public.admission_review_delivery_witness)=1
  and exists (select from public.admission_review_delivery_witness w
    join held_review_atomic.claim c on (w.id,w.authority_id,w.request_audit_id,w.completion_reference)
      =(c.witness,c.authority_ref,c.request_ref,c.completion)
    where w.school_id='ec000000-0000-4000-8000-000000000001'::uuid)
  and (select count(*) from public.admission_review_human_receipt)=:'expected_receipts'::int
  and (not exists(select from public.admission_review_human_receipt r
    where not exists(select from held_review_atomic.claim c where (c.receipt,c.witness)=(r.id,r.witness_id))))
  then 'UNCHANGED_CASE_AND_EVIDENCE_COUNTS'
  else 'UNEXPECTED_NATIVE_RESULT' end;
rollback;
