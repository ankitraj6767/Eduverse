-- V101 optional synthetic signed admission-to-invoice bridge. Disposable local services only.
-- Seed demo-school.sql first; bind all five subjects from scripts/lib/live-report-card-fixtures.py
-- (ordinary emailVerified=true realm, no V95 negative-role changes). Do not run on hosted data.
-- Slots: registrar=intake/enrollment/placement/invite, reviewer=decision, publisher=finance,
-- guardian=original verified applicant, student=separate verified guardian of a control sibling.
-- With trusted Node 24, a disposable local API on 127.0.0.1:8080 and a fresh 0600 fixture inside its owned, real 0700 directory:
--   env -u NODE_OPTIONS -u NODE_DEBUG -u NODE_DEBUG_NATIVE -u NODE_V8_COVERAGE \
--     EDUVERSE_SMOKE_ADMISSION_INVOICE_BRIDGE_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-admission-invoice-bridge-live/lineage.test.mjs
-- Run only the inert direct-transport check without tokens/services by adding --test-name-pattern='^direct bridge transport'.
-- Explicit numeric IPv4 transport does not use global proxy settings or redirect; do not enable HTTP debugging.
-- As disposable migration owner: SELECT public.qa_v101_admission_invoice_bridge_audit(); expect 'unchanged'.
-- No document verification, payment events, settlement or communications are simulated.
begin;

create table public.qa_v101_actors(actor text primary key, subject text not null unique);
insert into public.qa_v101_actors values
 ('registrar',:'registrar_subject'),('decision',:'reviewer_subject'),('finance',:'publisher_subject'),
 ('guardian',:'guardian_subject'),('wrong',:'student_subject');
revoke all on table public.qa_v101_actors from public,edu_app;

insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001',:'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001',:'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001',:'student_subject'),
 ('ab100000-0000-4000-8000-000000000002',:'guardian_subject');
create temporary table qa_v101_roles(role_id uuid, label text, subject text, permissions text[]) on commit drop;
insert into qa_v101_roles values
 ('ae010000-0000-4000-8000-000000000001','Synthetic V101 Registrar',:'registrar_subject',
   array['admissions.read','admissions.transition','admissions.enroll','students.guardians.manage','academics.read','academics.manage']),
 ('ae010000-0000-4000-8000-000000000002','Synthetic V101 Decision',:'reviewer_subject',
   array['admissions.read','admissions.transition','admissions.decide']),
 ('ae010000-0000-4000-8000-000000000003','Synthetic V101 Finance',:'publisher_subject',
   array['fees.read','fees.manage','fees.issue']);
insert into school_role(school_id,id,label)
select 'ab100000-0000-4000-8000-000000000001',role_id,label from qa_v101_roles;
insert into role_permission(school_id,role_id,permission)
select 'ab100000-0000-4000-8000-000000000001',role_id,p from qa_v101_roles
cross join lateral unnest(permissions) as u(p);
insert into membership_role(school_id,subject,role_id)
select 'ab100000-0000-4000-8000-000000000001',subject,role_id from qa_v101_roles;

insert into academic_year(school_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ae010000-0000-4000-8001-000000000001','QA V101 Billing Year','2027-01-01','2027-12-31'),
 ('ab100000-0000-4000-8000-000000000002','ae010000-0000-4000-8001-000000000002','QA V101 Other Year','2027-01-01','2027-12-31');
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','ae010000-0000-4000-8001-000000000001','ae010000-0000-4000-8002-000000000001','QA V101 Receiving Class','A');
insert into admission_pipeline(school_id,id,label) values
 ('ab100000-0000-4000-8000-000000000001','ae010000-0000-4000-8006-000000000001','QA V101 Admission Workflow');
insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order)
select 'ab100000-0000-4000-8000-000000000001','ae010000-0000-4000-8006-000000000001',stage,label,entry,outcome,ordinal
from (values ('start','QA V101 Intake',true,'OPEN',0),('review','QA V101 Review',false,'OPEN',1),
 ('admitted','QA V101 Admitted',false,'ADMITTED',2)) s(stage,label,entry,outcome,ordinal);
insert into admission_transition(school_id,pipeline_id,from_stage,to_stage) values
 ('ab100000-0000-4000-8000-000000000001','ae010000-0000-4000-8006-000000000001','start','review'),
 ('ab100000-0000-4000-8000-000000000001','ae010000-0000-4000-8006-000000000001','review','admitted');
insert into public_admission_form(school_id,id,pipeline_id,form_key,title,guidance,questions,enabled,revision) values
 ('ab100000-0000-4000-8000-000000000001','ae010000-0000-4000-8007-000000000001','ae010000-0000-4000-8006-000000000001',
  'qa-admission-invoice','QA V101 Admission Form','Synthetic only',
  '[{"key":"program","label":"QA V101 Program","required":true,"options":["Day","Other"]}]',true,1);

-- Controls only. The lifecycle submission, case, learner, guardian membership/link,
-- placement, fee plan and invoice must all be created through the signed HTTP flow.
insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','ae010000-0000-4000-8003-000000000001','QA-V101-PEER','QA V101 Unlinked Cedar Peer'),
 ('ab100000-0000-4000-8000-000000000002','ae010000-0000-4000-8003-000000000002','QA-V101-WILLOW','QA V101 Linked Willow Learner');
insert into guardian_relationship(school_id,student_id,subject,verified_at) values
 ('ab100000-0000-4000-8000-000000000001','ae010000-0000-4000-8003-000000000001',:'student_subject','2026-01-15T10:00:00Z'),
 ('ab100000-0000-4000-8000-000000000002','ae010000-0000-4000-8003-000000000002',:'guardian_subject','2026-01-15T10:00:00Z');
insert into fee_plan(school_id,id,year_id,label,currency,published,revision) values
 ('ab100000-0000-4000-8000-000000000001','ae010000-0000-4000-8004-000000000001','ae010000-0000-4000-8001-000000000001','QA V101 Cedar Peer Control','INR',true,1),
 ('ab100000-0000-4000-8000-000000000002','ae010000-0000-4000-8004-000000000002','ae010000-0000-4000-8001-000000000002','QA V101 Willow Control','GBP',true,1);
insert into fee_plan_line(school_id,plan_id,position,label,amount_minor,due_on)
select school_id,id,1,'QA V101 Existing Charge',7501,'2027-03-15' from fee_plan;
insert into fee_invoice(school_id,id,plan_id,student_id,reference,currency,state,created_at,revision,issued_at) values
 ('ab100000-0000-4000-8000-000000000001','ae010000-0000-4000-8005-000000000001','ae010000-0000-4000-8004-000000000001',
  'ae010000-0000-4000-8003-000000000001','QA-V101-CEDAR-CONTROL','INR','ISSUED','2026-02-01T00:00:00Z',1,'2026-02-02T00:00:00Z'),
 ('ab100000-0000-4000-8000-000000000002','ae010000-0000-4000-8005-000000000002','ae010000-0000-4000-8004-000000000002',
  'ae010000-0000-4000-8003-000000000002','QA-V101-WILLOW-CONTROL','GBP','ISSUED','2026-02-01T00:00:00Z',1,'2026-02-02T00:00:00Z');
insert into fee_invoice_line(school_id,invoice_id,position,label,amount_minor,due_on)
select school_id,id,1,'QA V101 Existing Charge',7501,'2027-03-15' from fee_invoice;

create function public.qa_v101_controls() returns jsonb language sql stable as $qa$
 select jsonb_build_object(
  'schools',(select jsonb_agg(to_jsonb(t) order by id) from school t),
  'forms',(select jsonb_agg(to_jsonb(t) order by school_id,id) from public_admission_form t),
  'roles',(select jsonb_agg(to_jsonb(t) order by school_id,id) from school_role t),
  'grants',(select jsonb_agg(to_jsonb(t) order by school_id,role_id,permission) from role_permission t),
  'role_members',(select jsonb_agg(to_jsonb(t) order by school_id,subject,role_id) from membership_role t),
  'students',(select jsonb_agg(to_jsonb(t) order by school_id,id) from student t where student_number<>'QA-V101-NEW-LEARNER'),
  'memberships',(select jsonb_agg(to_jsonb(t) order by school_id,subject) from school_membership t where not
     (school_id='ab100000-0000-4000-8000-000000000001' and subject=(select subject from public.qa_v101_actors where actor='guardian'))),
  'guardian_links',(select jsonb_agg(to_jsonb(g) order by g.school_id,g.student_id,g.subject) from guardian_relationship g
     join student s on (s.school_id,s.id)=(g.school_id,g.student_id) where s.student_number<>'QA-V101-NEW-LEARNER'),
  'plans',(select jsonb_agg(to_jsonb(t) order by school_id,id) from fee_plan t where label<>'QA V101 New Fee Plan'),
  'plan_lines',(select jsonb_agg(to_jsonb(l) order by l.school_id,l.plan_id,l.position) from fee_plan_line l
     join fee_plan p on (p.school_id,p.id)=(l.school_id,l.plan_id) where p.label<>'QA V101 New Fee Plan'),
  'invoices',(select jsonb_agg(to_jsonb(i) order by i.school_id,i.id) from fee_invoice i
     join student s on (s.school_id,s.id)=(i.school_id,i.student_id) where s.student_number<>'QA-V101-NEW-LEARNER'),
  'invoice_lines',(select jsonb_agg(to_jsonb(l) order by l.school_id,l.invoice_id,l.position) from fee_invoice_line l
     join fee_invoice i on (i.school_id,i.id)=(l.school_id,l.invoice_id)
     join student s on (s.school_id,s.id)=(i.school_id,i.student_id) where s.student_number<>'QA-V101-NEW-LEARNER'),
  'recorded_payments',(select jsonb_agg(to_jsonb(t) order by to_jsonb(t)) from fee_recorded_payment t),
  'reversals',(select jsonb_agg(to_jsonb(t) order by to_jsonb(t)) from fee_recorded_payment_reversal t),
  'documents',(select jsonb_agg(to_jsonb(t) order by to_jsonb(t)) from admission_document t),
  'verdicts',(select jsonb_agg(to_jsonb(t) order by to_jsonb(t)) from admission_document_verdict t),
  'blobs',(select count(*) from admission_document_blob)
 )
$qa$;
revoke all on function public.qa_v101_controls() from public,edu_app;
create table public.qa_v101_controls_before as select public.qa_v101_controls() contents;
revoke all on table public.qa_v101_controls_before from public,edu_app;

create function public.qa_v101_admission_invoice_bridge_audit() returns text language sql stable as $qa$
 with r as (
   select (select subject from public.qa_v101_actors where actor='registrar') registrar,
          (select subject from public.qa_v101_actors where actor='decision') decision,
          (select subject from public.qa_v101_actors where actor='finance') finance,
          (select subject from public.qa_v101_actors where actor='guardian') guardian
 ), lineage as (
   select a.school_id,a.id case_id,u.id student_id,b.id invite_id,f.id plan_id,i.id invoice_id,
          p.class_id
   from public_admission_submission s
   join admission_case a on (a.school_id,a.id)=(s.school_id,s.case_id)
   join admission_enrollment e on (e.school_id,e.case_id)=(a.school_id,a.id)
   join student u on (u.school_id,u.id)=(e.school_id,e.student_id)
   join guardian_relationship g on (g.school_id,g.student_id,g.subject)=(u.school_id,u.id,s.applicant_subject)
   join school_member_invite b on (b.school_id,b.guardian_student_id,b.redeemed_subject)=(g.school_id,g.student_id,g.subject)
   join school_membership m on (m.school_id,m.subject)=(g.school_id,g.subject)
   join student_placement p on (p.school_id,p.student_id)=(u.school_id,u.id)
   join fee_plan f on (f.school_id,f.year_id,f.class_id)=(p.school_id,p.year_id,p.class_id)
   join fee_invoice i on (i.school_id,i.plan_id,i.student_id)=(f.school_id,f.id,u.id)
   cross join r
   where a.school_id='ab100000-0000-4000-8000-000000000001'
     and s.form_id='ae010000-0000-4000-8007-000000000001'
     and s.applicant_subject=r.guardian and s.answers='{"program":"Day"}'
     and a.reference ~ '^APP-[A-F0-9]{32}$' and a.stage_key='admitted' and a.revision=2
     and a.applicant_name='Synthetic V101 New Applicant' and u.display_name=a.applicant_name
     and u.student_number='QA-V101-NEW-LEARNER' and g.revoked_at is null and m.active
     and b.email='new-member@example.test' and b.revoked_at is null
     and b.redeemed_at is not null and b.redeemed_at<b.expires_at
     and length(b.token_hash)=64 and b.token_hash ~ '^[a-f0-9]{64}$'
     and b.bootstrap_owner_role_id is null and b.student_account_student_id is null
     and s.submitted_at<=e.enrolled_at and e.enrolled_at<=b.redeemed_at and b.redeemed_at<=p.placed_at
     and p.placed_at<=i.created_at and i.created_at<=i.issued_at
     and p.year_id='ae010000-0000-4000-8001-000000000001'
     and p.class_id='ae010000-0000-4000-8002-000000000001'
     and f.label='QA V101 New Fee Plan' and f.currency='INR' and f.published and f.revision=1
     and i.currency=f.currency and i.state='ISSUED' and i.revision=1 and i.reference ~ '^FEE-[A-F0-9]{32}$'
 ), expected_history as (
   select l.school_id,l.case_id,h.revision,h.actor_subject,h.previous_stage,h.next_stage
   from lineage l cross join r cross join lateral (values
    (0::bigint,r.guardian,null::varchar,'start'),(1::bigint,r.registrar,'start','review'),
    (2::bigint,r.decision,'review','admitted')) h(revision,actor_subject,previous_stage,next_stage)
 ), observed_history as (
   select school_id,case_id,revision,actor_subject,previous_stage,next_stage from admission_case_history
 ), expected_events as (
   select l.school_id,e.actor_subject,e.action,e.resource_id,e.target_resource_id,e.target_subject
   from lineage l cross join r cross join lateral (values
    (r.guardian,'admissions.application.submitted',l.case_id,null::uuid,null::text),
    (r.registrar,'admissions.case.moved',l.case_id,null,null),
    (r.decision,'admissions.case.decided',l.case_id,null,null),
    (r.registrar,'student.created',l.student_id,null,null),
    (r.registrar,'admissions.case.enrolled',l.case_id,l.student_id,null),
    (r.registrar,'school.guardian-invite.issued',l.invite_id,null,null),
    (r.guardian,'school.guardian.linked',l.student_id,null,r.guardian),
    (r.guardian,'school.invite.redeemed',l.invite_id,null,r.guardian),
    (r.registrar,'academic.student.placed',l.student_id,l.class_id,null),
    (r.finance,'fees.plan.created',l.plan_id,null,null),
    (r.finance,'fees.plan.published',l.plan_id,null,null),
    (r.finance,'fees.invoice.drafted',l.invoice_id,l.student_id,null),
    (r.finance,'fees.invoice.issued',l.invoice_id,l.student_id,null)
   ) e(actor_subject,action,resource_id,target_resource_id,target_subject)
 ), observed_events as (
   select school_id,actor_subject,action,resource_id,target_resource_id,target_subject from audit_event
 ), expected_lines(position,label,amount_minor,due_on) as (
   values (1,'QA V101 First Installment',210001::bigint,date '2027-04-15'),
          (2,'QA V101 Second Installment',389999::bigint,date '2027-09-15')
 ), plan_lines as (
   select p.position,p.label,p.amount_minor,p.due_on from fee_plan_line p
   join lineage l on (l.school_id,l.plan_id)=(p.school_id,p.plan_id)
 ), invoice_lines as (
   select p.position,p.label,p.amount_minor,p.due_on from fee_invoice_line p
   join lineage l on (l.school_id,l.invoice_id)=(p.school_id,p.invoice_id)
 )
 select case when
       (select contents from public.qa_v101_controls_before)=public.qa_v101_controls()
   and (select count(*) from lineage)=1
   and (select count(*) from admission_case)=1 and (select count(*) from public_admission_submission)=1
   and (select count(*) from admission_enrollment)=1 and (select count(*) from student)=3
   and (select count(*) from school_member_invite)=1 and (select count(*) from guardian_relationship)=3
   and (select count(*) from student_placement)=1 and (select count(*) from fee_plan)=3
   and (select count(*) from fee_invoice)=3 and (select count(*) from fee_plan_line)=4
   and (select count(*) from fee_invoice_line)=4
   and not exists (select * from fee_recorded_payment)
   and not exists (select * from fee_recorded_payment_reversal)
   and not exists ((select * from expected_history except all select * from observed_history)
       union all (select * from observed_history except all select * from expected_history))
   and not exists ((select * from expected_events except all select * from observed_events)
       union all (select * from observed_events except all select * from expected_events))
   and not exists ((select * from expected_lines except all select * from plan_lines)
       union all (select * from plan_lines except all select * from expected_lines))
   and not exists ((select * from expected_lines except all select * from invoice_lines)
       union all (select * from invoice_lines except all select * from expected_lines))
   then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v101_admission_invoice_bridge_audit() from public,edu_app;
commit;
