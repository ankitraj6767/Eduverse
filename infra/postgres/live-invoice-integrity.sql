-- V85+ read-only integrity proof. Fresh isolated disposable synthetic database only.
-- Apply after demo-school.sql, binding the five signed live-report-card-fixtures.py actors.
--   EDUVERSE_SMOKE_INVOICE_INTEGRITY_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-invoice-integrity-live/recorded-totals.test.mjs
-- Then select public.qa_v85_invoice_integrity_audit() as disposable owner; expect 'unchanged'.
-- Monetary values below are inert fixture integers, not receipts from real payments.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject');
create temporary table qa_integrity_roles(role_id uuid,label varchar(100),subject varchar(255),permission text) on commit drop;
insert into qa_integrity_roles values
 ('ad850000-0000-4000-8000-000000000001','Synthetic Fees Read-only Staff', :'registrar_subject','fees.read'),
 ('ad850000-0000-4000-8000-000000000002','Synthetic Record Grant Only', :'reviewer_subject','fees.payments.record'),
 ('ad850000-0000-4000-8000-000000000003','Synthetic Reverse Grant Only', :'publisher_subject','fees.payments.reverse');
insert into school_role(school_id,id,label)
select m.school_id,f.role_id,f.label from qa_integrity_roles f join school_membership m on m.subject=f.subject;
insert into role_permission(school_id,role_id,permission)
select r.school_id,r.id,f.permission from school_role r join qa_integrity_roles f on r.id=f.role_id;
insert into membership_role(school_id,subject,role_id)
select r.school_id,f.subject,r.id from school_role r join qa_integrity_roles f on r.id=f.role_id;

create temporary table qa_integrity_invoices(n integer,school_id uuid,student_id uuid,year_id uuid,plan_id uuid,invoice_id uuid,today date) on commit drop;
insert into qa_integrity_invoices
select n,s.id,
 ('ad850000-0000-4000-8001-'||lpad(n::text,12,'0'))::uuid,
 ('ad850000-0000-4000-8002-'||lpad((case when n=5 then 2 else 1 end)::text,12,'0'))::uuid,
 ('ad850000-0000-4000-8003-'||lpad((case when n=5 then 2 else 1 end)::text,12,'0'))::uuid,
 ('ad850000-0000-4000-8004-'||lpad(n::text,12,'0'))::uuid,
 (clock_timestamp() at time zone s.timezone)::date
from generate_series(1,5)n join school s on s.slug=case when n=5 then 'willow-school' else 'cedar-school' end;
insert into student(school_id,id,student_number,display_name)
select school_id,student_id,'QA-INTEGRITY-'||n,'Synthetic Learner '||n from qa_integrity_invoices;
insert into guardian_relationship(school_id,student_id,subject)
select school_id,student_id,:'guardian_subject' from qa_integrity_invoices where n=1;
insert into student_account(school_id,student_id,subject)
select school_id,student_id,:'student_subject' from qa_integrity_invoices where n=1;
insert into academic_year(school_id,id,label,starts_on,ends_on)
select school_id,year_id,'QA Integrity Year',today-60,today+60 from qa_integrity_invoices where n in (1,5);
insert into fee_plan(school_id,id,year_id,label,currency,published,revision)
select school_id,plan_id,year_id,'QA Integrity Plan','INR',true,1 from qa_integrity_invoices where n in (1,5);
insert into fee_invoice(school_id,id,plan_id,student_id,reference,currency,state,revision,created_at,issued_at)
select school_id,invoice_id,plan_id,student_id,'QA-PRIVATE-INVOICE-'||n,'INR',
 case when n=2 then 'DRAFT' else 'ISSUED' end,case when n=2 then 0 else 1 end,
 (today-22)::timestamp at time zone 'UTC',
 case when n<>2 then (today-21)::timestamp at time zone 'UTC' else null end
from qa_integrity_invoices;

-- Normal (partial), draft, owner-inserted mismatched legacy record, empty and fully recorded in the second tenant.
insert into fee_invoice_line(school_id,invoice_id,position,label,amount_minor,due_on)
select i.school_id,i.invoice_id,l.position,l.label,l.amount_minor,i.today+l.day_delta
from qa_integrity_invoices i join (values
 (1,1,'QA Line Today',1000000,-5),(1,2,'QA Line Later',1400,10),
 (2,1,'QA Draft Line',500,-1),
 (3,1,'QA Legacy Current Date',300,-3),(3,3,'QA Legacy Out-of-Year Date',200,90),
 (4,1,'QA Empty Ledger Line',800,10),(5,1,'QA Fully Recorded Line',2400,-3)
) l(n,position,label,amount_minor,day_delta) on l.n=i.n;
insert into fee_recorded_payment(school_id,invoice_id,id,operation_id,receipt_reference,method,received_on,amount_minor,created_at)
select i.school_id,i.invoice_id,
 ('ad850000-0000-4000-8005-'||lpad(p.seq::text,12,'0'))::uuid,
 ('ad850000-0000-4000-8006-'||lpad(p.seq::text,12,'0'))::uuid,
 'QA-PRIVATE-RECEIPT-'||p.seq,p.method,i.today-2,p.amount_minor,(i.today-2)::timestamp at time zone 'UTC'
from qa_integrity_invoices i join (values
 (1,1,'CASH',600000),(1,2,'BANK_TRANSFER',50000),(1,3,'OTHER',100000),(5,1,'CHEQUE',2400)
) p(n,seq,method,amount_minor) on p.n=i.n;
-- No normal receiving endpoint is called to produce a legacy anomaly. These 1026 maximum-sized
-- rows exercise PostgreSQL numeric above signed BIGINT; one pre-existing reversal partitions them.
insert into fee_recorded_payment(school_id,invoice_id,id,operation_id,receipt_reference,method,received_on,amount_minor,created_at)
select i.school_id,i.invoice_id,
 ('ad850000-0000-4000-8007-'||lpad(g.seq::text,12,'0'))::uuid,
 ('ad850000-0000-4000-8008-'||lpad(g.seq::text,12,'0'))::uuid,
 'QA-LEGACY-RECEIPT-'||g.seq,'OTHER',i.today-1,9007199254740991,(i.today-1)::timestamp at time zone 'UTC'
from qa_integrity_invoices i cross join generate_series(1,1026) g(seq) where i.n=3;
insert into fee_recorded_payment_reversal(school_id,invoice_id,payment_id,reason,reversed_at)
select i.school_id,i.invoice_id,
 case when i.n=1 then 'ad850000-0000-4000-8005-000000000003'::uuid else 'ad850000-0000-4000-8007-000000000001'::uuid end,
 'QA Private Reversal Note',i.today::timestamp at time zone 'UTC'
from qa_integrity_invoices i where i.n in (1,3);
-- Direct owner seed of existing audit, not endpoint mutations under test.
insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,occurred_at)
select ('ad850000-0000-4000-8009-'||lpad(i.n::text,12,'0'))::uuid,
 i.school_id,:'registrar_subject','fees.invoice.issued',i.invoice_id,null,i.today::timestamp at time zone 'UTC'
from qa_integrity_invoices i where n in (1,5);
insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,occurred_at)
select 'ad850000-0000-4000-8009-000000000010',i.school_id,:'publisher_subject','fees.payment.offline-reversed',
 'ad850000-0000-4000-8005-000000000003',i.invoice_id,i.today::timestamp at time zone 'UTC'
from qa_integrity_invoices i where n=1;

create function public.qa_v85_fee_snapshot() returns jsonb language sql stable as $qa$
 select jsonb_build_object(
  'plan',(select jsonb_agg(to_jsonb(p) order by school_id,id) from fee_plan p),
  'plan_line',(select jsonb_agg(to_jsonb(l) order by school_id,plan_id,position) from fee_plan_line l),
  'invoice',(select jsonb_agg(to_jsonb(i) order by school_id,id) from fee_invoice i),
  'line',(select jsonb_agg(to_jsonb(l) order by school_id,invoice_id,position) from fee_invoice_line l),
  'payment',(select jsonb_agg(to_jsonb(p) order by school_id,id) from fee_recorded_payment p),
  'reversal',(select jsonb_agg(to_jsonb(r) order by school_id,payment_id) from fee_recorded_payment_reversal r),
  'audit',(select jsonb_agg(to_jsonb(a) order by id) from audit_event a)
 )
$qa$;
revoke all on function public.qa_v85_fee_snapshot() from public,edu_app;
create table public.qa_v85_fee_before as select public.qa_v85_fee_snapshot() contents;
revoke all on table public.qa_v85_fee_before from public,edu_app;
create function public.qa_v85_invoice_integrity_audit() returns text language sql stable as $qa$
 select case when (select contents from public.qa_v85_fee_before)=public.qa_v85_fee_snapshot()
  and (select count(*) from fee_invoice)=5 and (select count(*) from fee_invoice_line)=7
  and (select count(*) from fee_recorded_payment)=1030 and (select count(*) from fee_recorded_payment_reversal)=2
  and (select count(*) from audit_event)=3 then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v85_invoice_integrity_audit() from public,edu_app;
commit;
