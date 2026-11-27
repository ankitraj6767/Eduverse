-- V95+ exact signed applicant cancellation. Fresh disposable local synthetic DB only.
-- Apply after demo-school.sql using five signed subjects from live-report-card-fixtures.py.
-- Before creating users in this disposable realm only, mint reviewer as emailVerified=false.
-- (In the transient live-keycloak-fixtures.py copy, set emailVerified to
-- username != "synthetic-platform-operator"; do not modify the common script or use real identities.)
--   EDUVERSE_SMOKE_APPLICANT_CANCELLATION_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-applicant-cancellation-live/exact-own.test.mjs
-- Verify as migration owner: SELECT public.qa_v95_applicant_cancellation_audit(); expect 'unchanged'.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject');
insert into school_role(school_id,id,label) values
 ('ab100000-0000-4000-8000-000000000001','ad950000-0000-4000-8000-000000000001','Synthetic Admission Workflow Operator'),
 ('ab100000-0000-4000-8000-000000000002','ad950000-0000-4000-8000-000000000001','Synthetic Admission Workflow Operator');
insert into role_permission(school_id,role_id,permission)
select r.school_id,r.id,p.permission from school_role r cross join (values
 ('schools.modules.manage'),('admissions.read'),('admissions.transition'),('admissions.decide'),('admissions.enroll')
) p(permission) where r.id='ad950000-0000-4000-8000-000000000001';
insert into membership_role(school_id,subject,role_id)
select r.school_id,:'registrar_subject',r.id from school_role r where r.id='ad950000-0000-4000-8000-000000000001';

insert into admission_pipeline(school_id,id,label) values
 ('ab100000-0000-4000-8000-000000000001','ad950000-0000-4000-8001-000000000001','QA Private Workflow Cedar'),
 ('ab100000-0000-4000-8000-000000000002','ad950000-0000-4000-8001-000000000002','QA Private Workflow Willow');
insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order)
select p.school_id,p.id,s.key,s.label,s.entry_point,s.outcome,s.ordinal from admission_pipeline p cross join (values
  ('start','QA Private Review',true,'OPEN',0),
  ('ambiguous','QA Private Ambiguous',false,'OPEN',1),
  ('blocked','QA Private No Exit',false,'OPEN',2),
  ('withdrawn','QA Private Withdrawn',false,'WITHDRAWN',3),
  ('alternate','QA Private Alternate Withdrawn',false,'WITHDRAWN',4),
  ('declined','QA Private Declined',false,'REJECTED',5)
) s(key,label,entry_point,outcome,ordinal);
insert into admission_transition(school_id,pipeline_id,from_stage,to_stage)
select p.school_id,p.id,e.origin,e.target from admission_pipeline p cross join (values
 ('start','withdrawn'),('start','declined'),('start','ambiguous'),('start','blocked'),
 ('ambiguous','withdrawn'),('ambiguous','alternate')
) e(origin,target);

create temporary table qa_cancel_cases(n integer,school_id uuid,pipeline_id uuid,form_id uuid,case_id uuid,
 form_key text,subject varchar(255),stage text,revision bigint,enabled boolean) on commit drop;
insert into qa_cancel_cases
select v.n,
 case when v.n=7 then 'ab100000-0000-4000-8000-000000000002'::uuid else 'ab100000-0000-4000-8000-000000000001'::uuid end,
 case when v.n=7 then 'ad950000-0000-4000-8001-000000000002'::uuid else 'ad950000-0000-4000-8001-000000000001'::uuid end,
 ('ad950000-0000-4000-8002-'||lpad(v.n::text,12,'0'))::uuid,
 ('ad950000-0000-4000-8003-'||lpad(v.n::text,12,'0'))::uuid,
 v.key,case when v.n=6 then :'reviewer_subject' when v.n=7 then :'publisher_subject' else :'guardian_subject' end,
 v.stage,v.revision,v.enabled
from (values (1,'closed-application','start',0,false),(2,'race-application','start',0,false),
 (3,'ambiguous-application','ambiguous',1,true),(4,'blocked-application','blocked',1,true),
 (5,'terminal-application','declined',1,true),(6,'unverified-application','start',0,true),
 (7,'closed-application','start',0,true)
) v(n,key,stage,revision,enabled);
insert into public_admission_form(school_id,id,pipeline_id,form_key,title,guidance,questions,enabled,revision)
select t.school_id,t.form_id,t.pipeline_id,t.form_key,'QA Private Form '||t.n,'Synthetic fixture form guidance',
 '[{"key":"slot","label":"Intake slot","required":true,"options":["Morning","Afternoon"]}]'::jsonb,t.enabled,2
from qa_cancel_cases t;
insert into admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key,revision)
select t.school_id,t.case_id,t.pipeline_id,'QA-REF-APPLICANT-'||t.n,'Synthetic Private Applicant '||t.n,t.stage,t.revision
from qa_cancel_cases t;
insert into admission_case_history(school_id,case_id,revision,actor_subject,previous_stage,next_stage,occurred_at)
select t.school_id,t.case_id,0,t.subject,null,'start','2025-02-01T09:00:00Z'::timestamptz from qa_cancel_cases t
union all select t.school_id,t.case_id,1,:'registrar_subject','start',t.stage,'2025-02-02T10:00:00Z'::timestamptz
from qa_cancel_cases t where t.revision=1;
insert into public_admission_submission(school_id,form_id,case_id,applicant_subject,answers,submitted_at)
select t.school_id,t.form_id,t.case_id,t.subject,'{"slot":"Morning"}'::jsonb,'2025-02-01T09:00:00Z'::timestamptz
from qa_cancel_cases t;
-- Only inert custody metadata and a pre-existing scan verdict; no files or storage provider.
insert into admission_document(school_id,case_id,id,label,object_key,object_version,sha256,size_bytes,state) values
 ('ab100000-0000-4000-8000-000000000001','ad950000-0000-4000-8003-000000000001','ad950000-0000-4000-8004-000000000001',
  'QA Private Attachment','qa-cancel-fixture-clean','qa-inert-version',repeat('a',64),1,'CLEAN'),
 ('ab100000-0000-4000-8000-000000000001','ad950000-0000-4000-8003-000000000002','ad950000-0000-4000-8004-000000000002',
  'QA Private Pending Attachment','qa-cancel-fixture-pending',null,null,null,'PENDING');
insert into admission_document_verdict(school_id,document_id,event_id,object_version,sha256,verdict) values
 ('ab100000-0000-4000-8000-000000000001','ad950000-0000-4000-8004-000000000001','qa-inert-scan-marker','qa-inert-version',repeat('a',64),'CLEAN');

create function public.qa_v95_applicant_cancellation_baseline() returns jsonb language sql stable as $qa$
 select jsonb_build_object(
  'schools',(select jsonb_agg(to_jsonb(v) order by id) from school v),
  'pipelines',(select jsonb_agg(to_jsonb(v) order by school_id,id) from admission_pipeline v),
  'stages',(select jsonb_agg(to_jsonb(v) order by school_id,pipeline_id,stage_key) from admission_stage v),
  'edges',(select jsonb_agg(to_jsonb(v) order by school_id,pipeline_id,from_stage,to_stage) from admission_transition v),
  'forms',(select jsonb_agg(to_jsonb(v) order by school_id,id) from public_admission_form v),
  'submissions',(select jsonb_agg(to_jsonb(v) order by school_id,case_id) from public_admission_submission v),
  'docs',(select jsonb_agg(to_jsonb(v) order by school_id,id) from admission_document v),
  'verdicts',(select jsonb_agg(to_jsonb(v) order by school_id,document_id,event_id) from admission_document_verdict v),
  'blobs',(select jsonb_agg(to_jsonb(v) order by school_id,document_id) from admission_document_blob v),
  'cases',(select jsonb_agg(case when v.id in ('ad950000-0000-4000-8003-000000000001','ad950000-0000-4000-8003-000000000002')
    then to_jsonb(v)-array['stage_key','revision'] else to_jsonb(v) end order by school_id,id) from admission_case v),
  'history',(select jsonb_agg(to_jsonb(v) order by school_id,case_id,revision) from admission_case_history v
    where not (v.case_id in ('ad950000-0000-4000-8003-000000000001','ad950000-0000-4000-8003-000000000002') and v.revision>0))
 )
$qa$;
revoke all on function public.qa_v95_applicant_cancellation_baseline() from public,edu_app;
create table public.qa_v95_cancellation_before as select public.qa_v95_applicant_cancellation_baseline() contents;
revoke all on table public.qa_v95_cancellation_before from public,edu_app;

create function public.qa_v95_applicant_cancellation_audit() returns text language sql stable as $qa$
 with changed as (
  select a.school_id,a.id,a.stage_key,a.revision,s.applicant_subject
  from admission_case a join public_admission_submission s on (a.school_id,a.id)=(s.school_id,s.case_id)
  where a.school_id='ab100000-0000-4000-8000-000000000001' and a.revision=1 and (
    (a.id='ad950000-0000-4000-8003-000000000001' and a.stage_key='withdrawn')
    or (a.id='ad950000-0000-4000-8003-000000000002' and a.stage_key in ('withdrawn','declined')))
 ), exact_history as (
  select c.*, h.actor_subject from changed c join admission_case_history h
    on (h.school_id,h.case_id,h.revision,h.previous_stage,h.next_stage)=(c.school_id,c.id,c.revision,'start',c.stage_key)
  where (c.stage_key='withdrawn' and h.actor_subject=c.applicant_subject)
     or (c.stage_key='declined' and exists(select 1 from membership_role m
        where (m.school_id,m.subject,m.role_id)=(c.school_id,h.actor_subject,'ad950000-0000-4000-8000-000000000001')))
 ), expected_module(school,action,n) as (
  values
  ('ab100000-0000-4000-8000-000000000001'::uuid,'school.module.applicant_cancellation.enabled',2),
  ('ab100000-0000-4000-8000-000000000001','school.module.applicant_cancellation.disabled',1),
  ('ab100000-0000-4000-8000-000000000002','school.module.applicant_cancellation.enabled',1)
 )
 select case when (select contents from public.qa_v95_cancellation_before)=public.qa_v95_applicant_cancellation_baseline()
  and (select count(*) from changed)=2 and (select count(*) from exact_history)=2
  and (select count(*) from admission_case_history)=12
  and (select count(*) from audit_event)=6
  and not exists(select 1 from exact_history h where (select count(*) from audit_event a
    where (a.school_id,a.resource_id,a.actor_subject)=(h.school_id,h.id,h.actor_subject)
      and a.action=case h.stage_key when 'withdrawn' then 'admissions.application.cancelled' else 'admissions.case.decided' end
      and a.target_resource_id is null and a.target_subject is null)<>1)
  and not exists(select 1 from expected_module e where (select count(*) from audit_event a
      join membership_role m on (a.school_id,a.actor_subject)=(m.school_id,m.subject)
      where (a.school_id,a.resource_id,a.action)=(e.school,e.school,e.action)
       and m.role_id='ad950000-0000-4000-8000-000000000001' and a.target_resource_id is null and a.target_subject is null)<>e.n)
  and not exists(select 1 from admission_enrollment) and not exists(select 1 from student)
  and not exists(select 1 from student_placement) and not exists(select 1 from fee_invoice)
  and not exists(select 1 from fee_recorded_payment)
  then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v95_applicant_cancellation_audit() from public,edu_app;
commit;
