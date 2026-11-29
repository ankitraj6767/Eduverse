-- Optional internal Scenario F synthetic proof. Disposable loopback services only.
-- Apply after demo-school.sql using the ordinary five verified actors from
-- scripts/lib/live-keycloak-fixtures.py and scripts/lib/live-report-card-fixtures.py.
-- Bind registrar/reviewer/publisher/guardian/student_subject variables. Do not
-- apply any other overlay. Keep the platform provisioner subject list empty.
-- With trusted Node 24 and a fresh mode-0600 signer file under its owned real
-- mode-0700 directory, and no Node debug, preloads, or coverage:
--   env -u NODE_OPTIONS -u NODE_DEBUG -u NODE_DEBUG_NATIVE -u NODE_V8_COVERAGE \
--     EDUVERSE_SMOKE_RECORDED_PAYMENT_CONTINUITY_FIXTURE="$tokens" \
--     node --test --test-concurrency=1 apps/web/qa-recorded-payment-continuity-live/exact-issued-ledger.test.mjs
-- Owner only: SELECT public.qa_recorded_payment_continuity_audit(); expect 'verified'.
-- All amounts are deliberately fabricated; there is no settlement, accounting
-- journal, payment provider, collection, callback, refund or outbound action.
begin;

create table public.qa_recorded_payment_actors(actor text primary key,subject text not null unique);
insert into public.qa_recorded_payment_actors values
 ('issuer',:'registrar_subject'),('recorder',:'reviewer_subject'),('reverser',:'publisher_subject'),
 ('family',:'guardian_subject'),('peer',:'student_subject');
revoke all on table public.qa_recorded_payment_actors from public,edu_app;

create temporary table qa_fee_school(n integer,school_id uuid,year_id uuid,today date) on commit drop;
insert into qa_fee_school
select n,s.id,('ae150000-0000-4000-8001-'||lpad(n::text,12,'0'))::uuid,
 (clock_timestamp() at time zone s.timezone)::date
from (values(1,'cedar-school'),(2,'willow-school')) v(n,slug) join school s using(slug);
insert into school_membership(school_id,subject)
select school_id,subject
from qa_fee_school cross join public.qa_recorded_payment_actors
where (n=1 and actor<>'issuer') or (n=2 and actor='family');

create temporary table qa_fee_roles(role_id uuid,label text,actor text,permissions text[]) on commit drop;
insert into qa_fee_roles values
 ('ae150000-0000-4000-8000-000000000001','Synthetic Continuity Invoice Issuer','issuer',array['fees.read','fees.manage','fees.issue']),
 ('ae150000-0000-4000-8000-000000000002','Synthetic Continuity Recorder','recorder',array['fees.read','fees.payments.record']),
 ('ae150000-0000-4000-8000-000000000003','Synthetic Continuity Reverser','reverser',array['fees.read','fees.payments.reverse']);
insert into school_role(school_id,id,label)
select school_id,role_id,label from qa_fee_school cross join qa_fee_roles where n=1;
insert into role_permission(school_id,role_id,permission)
select school_id,role_id,permission from qa_fee_school cross join qa_fee_roles
cross join lateral unnest(permissions) p(permission) where n=1;
insert into membership_role(school_id,subject,role_id)
select school_id,subject,role_id from qa_fee_school cross join qa_fee_roles
join public.qa_recorded_payment_actors using(actor) where n=1;

insert into academic_year(school_id,id,label,starts_on,ends_on)
select school_id,year_id,'QA Recorded Continuity Year',today-60,today+60 from qa_fee_school;
insert into academic_class(school_id,year_id,id,label,section)
select school_id,year_id,'ae150000-0000-4000-8002-000000000001','QA Recorded Continuity Class','A' from qa_fee_school where n=1;
insert into student(school_id,id,student_number,display_name)
select school_id,id,student_number,display_name from qa_fee_school
join (values
 (1,'ae150000-0000-4000-8003-000000000001'::uuid,'QA-LEDGER-TARGET','Fictional Local Ledger Learner'),
 (1,'ae150000-0000-4000-8003-000000000002','QA-LEDGER-PEER','Fictional Peer Ledger Learner'),
 (2,'ae150000-0000-4000-8003-000000000003','QA-LEDGER-WILLOW','Fictional Other School Ledger Learner')
) v(n,id,student_number,display_name) using(n);
insert into student_placement(school_id,year_id,student_id,class_id)
select school_id,year_id,'ae150000-0000-4000-8003-000000000001','ae150000-0000-4000-8002-000000000001'
from qa_fee_school where n=1;
insert into guardian_relationship(school_id,student_id,subject,verified_at)
select school_id,student_id,subject,clock_timestamp()
from qa_fee_school join (values
 (1,'ae150000-0000-4000-8003-000000000001'::uuid,'family'),
 (1,'ae150000-0000-4000-8003-000000000002','peer'),
 (2,'ae150000-0000-4000-8003-000000000003','family')
) v(n,student_id,actor) using(n) join public.qa_recorded_payment_actors using(actor);

-- Two pre-existing positive controls only. Never seed the target fee plan,
-- target invoice, recorded receipts, reversals, or phase audit events.
create temporary table qa_fee_control on commit drop as
select school_id,year_id,today,
 ('ae150000-0000-4000-8003-'||lpad((n+1)::text,12,'0'))::uuid student_id,
 ('ae150000-0000-4000-8004-'||lpad(n::text,12,'0'))::uuid plan_id,
 ('ae150000-0000-4000-8005-'||lpad(n::text,12,'0'))::uuid invoice_id,
 case when n=1 then 'INR' else 'GBP' end currency,
 case when n=1 then 600 else 900 end amount,
 case when n=1 then 'QA-RECORDED-CONTROL-CEDAR' else 'QA-RECORDED-CONTROL-WILLOW' end reference
from qa_fee_school;
insert into fee_plan(school_id,id,year_id,label,currency,published,revision)
select school_id,plan_id,year_id,'QA Recorded Continuity Existing Control',currency,true,1 from qa_fee_control;
insert into fee_plan_line(school_id,plan_id,position,label,amount_minor,due_on)
select school_id,plan_id,1,'QA Control Line',amount,today-5 from qa_fee_control;
insert into fee_invoice(school_id,id,plan_id,student_id,reference,currency,state,created_at,revision,issued_at)
select school_id,invoice_id,plan_id,student_id,reference,currency,'ISSUED',now()-interval '2 days',1,now()-interval '1 day'
from qa_fee_control;
insert into fee_invoice_line(school_id,invoice_id,position,label,amount_minor,due_on)
select school_id,invoice_id,1,'QA Control Line',amount,today-5 from qa_fee_control;

-- Bound existing controls and policies as owner data, never return their raw content.
create function public.qa_recorded_payment_controls() returns jsonb language sql stable as $qa$
select jsonb_build_object(
 'schools',(select jsonb_agg(to_jsonb(t) order by id) from school t),
 'roles',(select jsonb_agg(to_jsonb(t) order by school_id,id) from school_role t),
 'permissions',(select jsonb_agg(to_jsonb(t) order by school_id,role_id,permission) from role_permission t),
 'role_members',(select jsonb_agg(to_jsonb(t) order by school_id,subject,role_id) from membership_role t),
 'memberships',(select jsonb_agg(to_jsonb(t) order by school_id,subject) from school_membership t),
 'modules',(select jsonb_agg(to_jsonb(t) order by school_id,module_key) from school_module_setting t),
 'years',(select jsonb_agg(to_jsonb(t) order by school_id,id) from academic_year t),
 'classes',(select jsonb_agg(to_jsonb(t) order by school_id,year_id,id) from academic_class t),
 'students',(select jsonb_agg(to_jsonb(t) order by school_id,id) from student t),
 'placements',(select jsonb_agg(to_jsonb(t) order by school_id,year_id,student_id) from student_placement t),
 'guardian_links',(select jsonb_agg(to_jsonb(t) order by school_id,student_id,subject) from guardian_relationship t),
 'invitations',(select count(*) from school_member_invite),
 'control_plan',(select jsonb_agg(to_jsonb(t) order by school_id,id) from fee_plan t where label<>'QA Recorded Continuity New Plan'),
 'control_plan_line',(select jsonb_agg(to_jsonb(t) order by t.school_id,t.plan_id,t.position) from fee_plan_line t
   join fee_plan p on (p.school_id,p.id)=(t.school_id,t.plan_id) where p.label<>'QA Recorded Continuity New Plan'),
 'control_invoice',(select jsonb_agg(to_jsonb(t) order by school_id,id) from fee_invoice t
   where student_id<>'ae150000-0000-4000-8003-000000000001'),
 'control_invoice_line',(select jsonb_agg(to_jsonb(t) order by t.school_id,t.invoice_id,t.position) from fee_invoice_line t
   join fee_invoice i on (i.school_id,i.id)=(t.school_id,t.invoice_id) where i.student_id<>'ae150000-0000-4000-8003-000000000001'),
 'admissions',(select count(*) from admission_case),
 'documents',(select count(*) from admission_document),
 'availability_signals',(select count(*) from school_report_release_signal),
 'availability_recipients',(select count(*) from school_report_signal_recipient)
)
$qa$;
revoke all on function public.qa_recorded_payment_controls() from public,edu_app;
create table public.qa_recorded_payment_controls_before as select public.qa_recorded_payment_controls() contents;
revoke all on table public.qa_recorded_payment_controls_before from public,edu_app;

create function public.qa_recorded_payment_continuity_audit() returns text language sql stable as $qa$
with lineage as (
 select p.school_id,p.id plan_id,i.id invoice_id,i.student_id,i.issued_at,
  s.timezone school_timezone,(i.issued_at at time zone s.timezone)::date issued_local_day
 from school s join fee_plan p on p.school_id=s.id
 join fee_invoice i on (i.school_id,i.plan_id)=(p.school_id,p.id)
 where s.id='ab100000-0000-4000-8000-000000000001' and p.label='QA Recorded Continuity New Plan'
  and p.year_id='ae150000-0000-4000-8001-000000000001' and p.class_id='ae150000-0000-4000-8002-000000000001'
  and p.currency='KWD' and p.published and p.revision=1
  and i.student_id='ae150000-0000-4000-8003-000000000001' and i.state='ISSUED' and i.revision=1
  and i.currency='KWD' and i.reference ~ '^FEE-[A-F0-9]{32}$' and i.created_at<=i.issued_at
), recorded as (
 select t.id,t.operation_id,t.received_on,t.amount_minor,t.created_at,l.school_id,l.invoice_id
 from lineage l join fee_recorded_payment t on (t.school_id,t.invoice_id)=(l.school_id,l.invoice_id)
 where t.method='CASH' and t.receipt_reference='RCPT-'||upper(replace(t.id::text,'-',''))
  and t.created_at>=l.issued_at
  and t.received_on between l.issued_local_day and (t.created_at at time zone l.school_timezone)::date
), original as (
 select * from recorded where operation_id='ae150000-0000-4000-8006-000000000001' and amount_minor=501
), winner as (
 select * from recorded where operation_id in
  ('ae150000-0000-4000-8006-000000000002','ae150000-0000-4000-8006-000000000003') and amount_minor=733
), exact_reversal as (
 select r.reversed_at from original o join fee_recorded_payment_reversal r
 on (r.school_id,r.invoice_id,r.payment_id)=(o.school_id,o.invoice_id,o.id)
 where r.reason='Synthetic duplicate cashbook entry' and r.reversed_at>=o.created_at
), control_plan_lines as (
 select t.position,t.label,t.amount_minor,t.due_on,l.issued_local_day from lineage l
 join fee_plan_line t on (t.school_id,t.plan_id)=(l.school_id,l.plan_id)
), control_invoice_lines as (
 select t.position,t.label,t.amount_minor,t.due_on,l.issued_local_day from lineage l
 join fee_invoice_line t on (t.school_id,t.invoice_id)=(l.school_id,l.invoice_id)
), expected_events as (
 select l.school_id,a.subject actor_subject,v.action,v.resource_id,v.target_resource_id,null::varchar target_subject,
  v.payment_occurred_at
 from lineage l cross join original o cross join winner w cross join exact_reversal r
 cross join lateral (values
  ('issuer','fees.plan.created',l.plan_id,null::uuid,null::timestamptz),
  ('issuer','fees.plan.published',l.plan_id,null,null),
  ('issuer','fees.invoice.drafted',l.invoice_id,l.student_id,null),
  ('issuer','fees.invoice.issued',l.invoice_id,l.student_id,null),
  ('recorder','fees.payment.offline-recorded',o.id,l.invoice_id,o.created_at),
  ('recorder','fees.payment.offline-recorded',w.id,l.invoice_id,w.created_at),
  ('reverser','fees.payment.offline-reversed',o.id,l.invoice_id,r.reversed_at)
 ) v(actor,action,resource_id,target_resource_id,payment_occurred_at)
 join public.qa_recorded_payment_actors a using(actor)
), observed_events as (
 select school_id,actor_subject,action,resource_id,target_resource_id,target_subject,
  case when action in ('fees.payment.offline-recorded','fees.payment.offline-reversed')
    then occurred_at end payment_occurred_at
 from audit_event
)
select case when
      (select contents from public.qa_recorded_payment_controls_before)=public.qa_recorded_payment_controls()
  and (select count(*) from lineage)=1
  and (select count(*) from fee_plan)=3 and (select count(*) from fee_invoice)=3
  and (select count(*) from fee_plan_line)=4 and (select count(*) from fee_invoice_line)=4
  and (select count(*) from control_plan_lines)=2 and (select count(*) from control_invoice_lines)=2
  and exists (select 1 from control_plan_lines a join control_plan_lines b on b.due_on=a.due_on+10
    where a.position=1 and a.label='QA First Installment' and a.amount_minor=501
      and a.due_on between a.issued_local_day-6 and a.issued_local_day-5
      and b.position=2 and b.label='QA Second Installment' and b.amount_minor=733)
  and not exists ((select * from control_plan_lines except all select * from control_invoice_lines)
      union all (select * from control_invoice_lines except all select * from control_plan_lines))
  and (select count(*) from fee_recorded_payment)=2 and (select count(*) from recorded)=2
  and (select count(*) from original)=1 and (select count(*) from winner)=1
  and (select count(*) from fee_recorded_payment_reversal)=1 and (select count(*) from exact_reversal)=1
  and (select count(*) from observed_events)=7
  and not exists ((select * from expected_events except all select * from observed_events)
      union all (select * from observed_events except all select * from expected_events))
  then 'verified' else 'unexpected change' end
$qa$;
revoke all on function public.qa_recorded_payment_continuity_audit() from public,edu_app;
commit;
