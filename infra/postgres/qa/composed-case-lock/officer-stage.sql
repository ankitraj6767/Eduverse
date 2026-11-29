-- Inside its own persistent psql session. Leave open until harness chooses
-- COMMIT or ROLLBACK. This exercises actual V122 triggers, not an app role.
begin isolation level read committed;
\ir guard.sql
set local application_name='held_composed_officer';
select 'OFFICER_ATTEMPT_START';
insert into public.admission_review_human_receipt(school_id,id,witness_id,outcome,recorded_at)
select w.school_id,c.receipt,w.id,'VERIFIED',clock_timestamp()
from held_review_atomic.claim c
join public.admission_review_delivery_witness w on w.id=c.witness
where w.school_id='ec000000-0000-4000-8000-000000000001'::uuid;
do $count$
begin
  if (select count(*) from public.admission_review_human_receipt)<>1 then
    raise exception 'Expected exactly one staged native receipt' using errcode='55000';
  end if;
end
$count$;
select 'OFFICER_RECEIPT_STAGED';
