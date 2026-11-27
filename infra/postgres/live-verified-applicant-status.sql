-- V96+ verified applicant receipt status. Fresh isolated disposable local PostgreSQL only.
-- Apply after demo-school.sql using five signed actors from live-report-card-fixtures.py.
-- Mint reviewer with emailVerified=false only in a disposable realm (as in V95 acceptance).
--   EDUVERSE_SMOKE_VERIFIED_APPLICANT_STATUS_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-verified-applicant-status-live/exact-original.test.mjs
-- As migration owner: SELECT public.qa_v96_verified_applicant_status_audit(); expect 'unchanged'.
begin;
-- Cedar is active/public (closed form below). Willow is active with public branding hidden.
-- The third school retains a once-submitted application with active-public bits separated.
update school set public_enabled=false where id='ab100000-0000-4000-8000-000000000002';
insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled,active) values
 ('ad960000-0000-4000-8000-000000000099','inactive-status-school','QA Inactive School','#164E63','Asia/Kolkata','en-IN',true,false);

-- Only the existing registrar belongs to a school. No applicant has a staff/student membership.
insert into school_role(school_id,id,label) values
 ('ab100000-0000-4000-8000-000000000001','ad960000-0000-4000-8000-000000000001','Synthetic Admissions Case Reader');
insert into role_permission(school_id,role_id,permission) values
 ('ab100000-0000-4000-8000-000000000001','ad960000-0000-4000-8000-000000000001','admissions.read');
insert into membership_role(school_id,subject,role_id) values
 ('ab100000-0000-4000-8000-000000000001', :'registrar_subject','ad960000-0000-4000-8000-000000000001');

insert into admission_pipeline(school_id,id,label) values
 ('ab100000-0000-4000-8000-000000000001','ad960000-0000-4000-8001-000000000001','QA Private Workflow Cedar'),
 ('ab100000-0000-4000-8000-000000000002','ad960000-0000-4000-8001-000000000002','QA Private Workflow Willow'),
 ('ad960000-0000-4000-8000-000000000099','ad960000-0000-4000-8001-000000000003','QA Private Workflow Inactive');
insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order)
select p.school_id,p.id,s.key,s.label,s.entry_point,s.outcome,s.ordinal
from admission_pipeline p cross join (values
 ('start','QA Private Workflow Open',true,'OPEN',0),
 ('admitted','QA Private Workflow Admitted',false,'ADMITTED',1),
 ('rejected','QA Private Workflow Rejected',false,'REJECTED',2),
 ('withdrawn','QA Private Workflow Withdrawn',false,'WITHDRAWN',3)
) s(key,label,entry_point,outcome,ordinal);
insert into admission_transition(school_id,pipeline_id,from_stage,to_stage)
select p.school_id,p.id,'start',s.key from admission_pipeline p
cross join (values ('admitted'),('rejected'),('withdrawn')) s(key);

create temporary table qa_v96_forms(n integer primary key,school_id uuid,form_id uuid,pipeline_id uuid,form_key text,enabled boolean)
 on commit drop;
insert into qa_v96_forms
select v.n,p.school_id,('ad960000-0000-4000-8002-'||lpad(v.n::text,12,'0'))::uuid,p.id,v.form_key,v.enabled
from (values
 (1,1,'closed-application',false),
 (2,1,'admitted-application',true),
 (3,1,'rejected-application',true),
 (4,1,'withdrawn-application',true),
 (5,1,'unverified-application',true),
 (7,2,'closed-application',true),
 (8,3,'closed-application',true),
 (9,1,'empty-application',true)
) v(n,pipeline,form_key,enabled)
join admission_pipeline p on p.id=('ad960000-0000-4000-8001-'||lpad(v.pipeline::text,12,'0'))::uuid;
insert into public_admission_form(school_id,id,pipeline_id,form_key,title,guidance,questions,enabled,revision)
select t.school_id,t.form_id,t.pipeline_id,t.form_key,'QA Private Form '||t.n,'QA Private Form Guidance',
 '[{"key":"preference","label":"QA Private Answer Preference","required":true,"options":["QA Private Answer First","QA Private Answer Second"]}]'::jsonb,
 t.enabled,2 from qa_v96_forms t;

create temporary table qa_v96_apps(n integer primary key,school_id uuid,form_id uuid,pipeline_id uuid,case_id uuid,
 subject varchar(255),stage text,revision bigint,submitted_at timestamptz) on commit drop;
insert into qa_v96_apps
select v.n,t.school_id,t.form_id,t.pipeline_id,
 ('ad960000-0000-4000-8003-'||lpad(v.n::text,12,'0'))::uuid,
 case v.n when 5 then :'reviewer_subject' when 6 then :'student_subject' when 7 then :'publisher_subject' else :'guardian_subject' end,
 v.stage,case when v.stage='start' then 0 else 1 end,'2025-02-01T09:10:00Z'::timestamptz+(v.n-1)*interval '1 day'
from (values (1,1,'start'),(2,2,'admitted'),(3,3,'rejected'),(4,4,'withdrawn'),
 (5,5,'start'),(6,1,'rejected'),(7,7,'admitted'),(8,8,'start')) v(n,form_no,stage)
join qa_v96_forms t on t.n=v.form_no;
insert into admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key,revision)
select school_id,case_id,pipeline_id,'QA-REF-STATUS-'||n,'QA Private Applicant '||n,stage,revision from qa_v96_apps;
insert into admission_case_history(school_id,case_id,revision,actor_subject,previous_stage,next_stage,occurred_at)
select school_id,case_id,0,subject,null,'start',submitted_at from qa_v96_apps
union all select school_id,case_id,1,:'registrar_subject','start',stage,submitted_at+interval '1 day'
from qa_v96_apps where revision=1;
insert into public_admission_submission(school_id,form_id,case_id,applicant_subject,answers,submitted_at)
select school_id,form_id,case_id,subject,'{"preference":"QA Private Answer First"}'::jsonb,submitted_at from qa_v96_apps;
-- Inert private custody metadata only; no files or provider.
insert into admission_document(school_id,case_id,id,label,object_key,state) values
 ('ab100000-0000-4000-8000-000000000001','ad960000-0000-4000-8003-000000000001','ad960000-0000-4000-8004-000000000001',
  'QA Private Attachment','qa-inert-status-pending','PENDING');

create function public.qa_v96_verified_status_baseline() returns jsonb language sql stable as $qa$
 select jsonb_build_object(
  'schools',(select jsonb_agg(to_jsonb(t) order by id) from school t),
  'members',(select jsonb_agg(to_jsonb(t) order by school_id,subject) from school_membership t),
  'roles',(select jsonb_agg(to_jsonb(t) order by school_id,id) from school_role t),
  'role_permissions',(select jsonb_agg(to_jsonb(t) order by school_id,role_id,permission) from role_permission t),
  'role_assignments',(select jsonb_agg(to_jsonb(t) order by school_id,subject,role_id) from membership_role t),
  'module_settings',(select jsonb_agg(to_jsonb(t) order by school_id,module_key) from school_module_setting t),
  'pipelines',(select jsonb_agg(to_jsonb(t) order by school_id,id) from admission_pipeline t),
  'stages',(select jsonb_agg(to_jsonb(t) order by school_id,pipeline_id,stage_key) from admission_stage t),
  'transitions',(select jsonb_agg(to_jsonb(t) order by school_id,pipeline_id,from_stage,to_stage) from admission_transition t),
  'forms',(select jsonb_agg(to_jsonb(t) order by school_id,id) from public_admission_form t),
  'cases',(select jsonb_agg(to_jsonb(t) order by school_id,id) from admission_case t),
  'history',(select jsonb_agg(to_jsonb(t) order by school_id,case_id,revision) from admission_case_history t),
  'submissions',(select jsonb_agg(to_jsonb(t) order by school_id,case_id) from public_admission_submission t),
  'custody',(select jsonb_agg(to_jsonb(t) order by school_id,id) from admission_document t),
  'verdicts',(select jsonb_agg(to_jsonb(t) order by school_id,document_id,event_id) from admission_document_verdict t),
  'blobs',(select jsonb_agg(to_jsonb(t) order by school_id,document_id) from admission_document_blob t),
  'audit',(select jsonb_agg(to_jsonb(t) order by school_id,id) from audit_event t)
 )
$qa$;
revoke all on function public.qa_v96_verified_status_baseline() from public,edu_app;
create table public.qa_v96_verified_status_before as select public.qa_v96_verified_status_baseline() contents;
revoke all on table public.qa_v96_verified_status_before from public,edu_app;

create function public.qa_v96_verified_applicant_status_audit() returns text language sql stable as $qa$
 select case when (select contents from public.qa_v96_verified_status_before)=public.qa_v96_verified_status_baseline()
  and (select count(*) from public_admission_form)=8 and (select count(*) from public_admission_submission)=8
  and (select count(*) from admission_case)=8 and (select count(*) from admission_case_history)=13
  and (select count(*) from admission_document)=1 and (select count(*) from school)=3
  and exists(select 1 from school where slug='cedar-school' and active and public_enabled)
  and exists(select 1 from school where slug='willow-school' and active and not public_enabled)
  and exists(select 1 from school where slug='inactive-status-school' and not active and public_enabled)
  and not exists(select 1 from public_admission_submission app join school_membership m on m.subject=app.applicant_subject)
  and not exists(select 1 from school_module_setting) and not exists(select 1 from audit_event)
  and not exists(select 1 from admission_enrollment) and not exists(select 1 from student)
  and not exists(select 1 from student_placement) and not exists(select 1 from fee_invoice)
  and not exists(select 1 from fee_recorded_payment)
 then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v96_verified_applicant_status_audit() from public,edu_app;
commit;
