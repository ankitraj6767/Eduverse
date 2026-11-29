-- Execute once after the exact two preceding held fixtures. This is an inert
-- placeholder witness created by the scratch owner, not verified byte delivery.
begin;
\ir guard.sql
do $fixture$
begin
  if exists(select from public.admission_review_delivery_witness)
     or exists(select from public.admission_review_human_receipt) then
    raise exception 'Fresh native attempt needed' using errcode='55000';
  end if;
end
$fixture$;
insert into public.admission_review_delivery_witness(school_id,id,authority_id,document_id,object_version,sha256,byte_length,
    scan_event_id,request_audit_id,completion_reference,completed_at,expires_at)
select h.school_id,c.witness,c.authority_ref,d.id,d.object_version,d.sha256,d.size_bytes,
  'qa.atomic.synthetic.clean',c.request_ref,c.completion,c.completed,c.expires
from held_review_atomic.claim c
join public.admission_review_slot_head h on h.generation=c.generation
join public.admission_document d on (d.school_id,d.case_id,d.id)=(h.school_id,h.case_id,h.document_id)
where (h.school_id,h.case_id,h.requirement_id) = ('ec000000-0000-4000-8000-000000000001'::uuid,
    'ec000000-0000-4000-8000-000000000003'::uuid,'ec000000-0000-4000-8000-000000000005'::uuid);
do $count$
begin
  if (select count(*) from public.admission_review_delivery_witness)<>1 then
    raise exception 'Witness fixture incomplete' using errcode='55000';
  end if;
end
$count$;
commit;
select 'INERT_WITNESS_PREPARED';
