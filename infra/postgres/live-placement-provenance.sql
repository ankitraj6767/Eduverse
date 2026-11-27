-- V86+ signed placement evidence. Fresh disposable local synthetic DB only.
-- Apply after demo-school.sql with the five live-report-card-fixtures.py signed actors.
--   EDUVERSE_SMOKE_PLACEMENT_PROVENANCE_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-placement-provenance-live/exact-facts.test.mjs
-- Then SELECT public.qa_v86_placement_provenance_audit() as the disposable migration owner; expect 'unchanged'.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject');
create temporary table qa_provenance_roles(role_id uuid,label varchar(100),subject varchar(255),permissions text[]) on commit drop;
insert into qa_provenance_roles values
 ('ad860000-0000-4000-8000-000000000001','Synthetic Provenance Reader and Module Operator', :'registrar_subject',
   array['schools.modules.manage','placement_provenance.read','academics.manage','students.read']),
 ('ad860000-0000-4000-8000-000000000002','Synthetic Independent Legacy Placement Operator', :'reviewer_subject',
   array['academics.manage','students.read']),
 ('ad860000-0000-4000-8000-000000000003','Synthetic Provenance Grant Without Academic Manage', :'publisher_subject',
   array['placement_provenance.read','academics.read','students.read']),
 ('ad860000-0000-4000-8000-000000000004','Synthetic Provenance Grant Without Student Read', :'student_subject',
   array['placement_provenance.read','academics.manage']);
insert into school_role(school_id,id,label)
select m.school_id,f.role_id,f.label from qa_provenance_roles f join school_membership m on m.subject=f.subject;
insert into role_permission(school_id,role_id,permission)
select r.school_id,r.id,p.permission from school_role r join qa_provenance_roles f on r.id=f.role_id
cross join lateral unnest(f.permissions) p(permission);
insert into membership_role(school_id,subject,role_id)
select r.school_id,f.subject,r.id from school_role r join qa_provenance_roles f on r.id=f.role_id;

insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','ad860000-0000-4000-8001-000000000001','QA-PP-01','Synthetic Private Learner A'),
 ('ab100000-0000-4000-8000-000000000001','ad860000-0000-4000-8001-000000000002','QA-PP-02','Synthetic Private Learner B'),
 ('ab100000-0000-4000-8000-000000000002','ad860000-0000-4000-8001-000000000003','QA-PP-03','Synthetic Private Learner C');
insert into guardian_relationship(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','ad860000-0000-4000-8001-000000000001', :'guardian_subject');
insert into student_account(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','ad860000-0000-4000-8001-000000000001', :'student_subject');
insert into academic_year(school_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad860000-0000-4000-8002-000000000001','QA Source Year','2024-01-01','2024-12-31'),
 ('ab100000-0000-4000-8000-000000000001','ad860000-0000-4000-8002-000000000002','QA Target Year','2025-01-01','2025-12-31'),
 ('ab100000-0000-4000-8000-000000000002','ad860000-0000-4000-8002-000000000003','QA Foreign Year','2024-09-01','2025-07-31');
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','ad860000-0000-4000-8002-000000000001','ad860000-0000-4000-8003-000000000001','QA Source Class','A'),
 ('ab100000-0000-4000-8000-000000000001','ad860000-0000-4000-8002-000000000002','ad860000-0000-4000-8003-000000000002','QA Target Class','A'),
 ('ab100000-0000-4000-8000-000000000002','ad860000-0000-4000-8002-000000000003','ad860000-0000-4000-8003-000000000003','QA Foreign Class','A'),
 ('ab100000-0000-4000-8000-000000000001','ad860000-0000-4000-8002-000000000001','ad860000-0000-4000-8003-000000000004','QA Sibling Class','B');
insert into student_placement(school_id,year_id,class_id,student_id,placed_at) values
 ('ab100000-0000-4000-8000-000000000001','ad860000-0000-4000-8002-000000000001','ad860000-0000-4000-8003-000000000001',
   'ad860000-0000-4000-8001-000000000001','2024-01-02T09:15:30.123456+05:30'),
 ('ab100000-0000-4000-8000-000000000001','ad860000-0000-4000-8002-000000000001','ad860000-0000-4000-8003-000000000004',
   'ad860000-0000-4000-8001-000000000002','2024-01-03T09:00:00+05:30'),
 ('ab100000-0000-4000-8000-000000000002','ad860000-0000-4000-8002-000000000003','ad860000-0000-4000-8003-000000000003',
   'ad860000-0000-4000-8001-000000000003','2024-10-03T12:31:20.654321+01:00');
-- Old attachment records exist before the signed calls. The fixed report is a private seeded
-- revision, not a new release; the resulting test never calls three unrelated feature APIs.
insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad860000-0000-4000-8002-000000000001','ad860000-0000-4000-8004-000000000001',
  'QA Historical Term','2024-01-01','2024-06-30');
insert into class_attendance(school_id,year_id,class_id,session_date,student_id,status,revision) values
 ('ab100000-0000-4000-8000-000000000001','ad860000-0000-4000-8002-000000000001','ad860000-0000-4000-8003-000000000001',
 '2024-02-05','ad860000-0000-4000-8001-000000000001','PRESENT',1);
insert into report_card_template(school_id,id,template_key,label,version) values
 ('ab100000-0000-4000-8000-000000000001','ad860000-0000-4000-8005-000000000001','qa-historical','QA Historical Template',1);
insert into school_report_card(school_id,id,year_id,term_id,class_id,student_id,revision) values
 ('ab100000-0000-4000-8000-000000000001','ad860000-0000-4000-8006-000000000001','ad860000-0000-4000-8002-000000000001',
  'ad860000-0000-4000-8004-000000000001','ad860000-0000-4000-8003-000000000001','ad860000-0000-4000-8001-000000000001',1);
insert into school_report_card_revision(school_id,card_id,version,template_id,snapshot) values
 ('ab100000-0000-4000-8000-000000000001','ad860000-0000-4000-8006-000000000001',1,
  'ad860000-0000-4000-8005-000000000001','{"attendance":[{"status":"PRESENT","recordedDays":1}]}');
insert into fee_plan(school_id,id,year_id,class_id,label,currency,published,revision) values
 ('ab100000-0000-4000-8000-000000000001','ad860000-0000-4000-8007-000000000001','ad860000-0000-4000-8002-000000000001',
  'ad860000-0000-4000-8003-000000000001','QA Old Fee Plan','INR',true,1);
insert into fee_invoice(school_id,id,plan_id,student_id,reference,currency,state,revision,issued_at) values
 ('ab100000-0000-4000-8000-000000000001','ad860000-0000-4000-8008-000000000001','ad860000-0000-4000-8007-000000000001',
  'ad860000-0000-4000-8001-000000000001','QA-OLD-INVOICE','INR','ISSUED',1,'2024-02-02T08:00:00Z');
insert into fee_invoice_line(school_id,invoice_id,position,label,amount_minor,due_on) values
 ('ab100000-0000-4000-8000-000000000001','ad860000-0000-4000-8008-000000000001',1,'QA Old Fee Line',25000,'2024-02-08');

insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,occurred_at) values
 ('ad860000-0000-4000-8009-000000000001','ab100000-0000-4000-8000-000000000001', :'reviewer_subject',
  'academic.student.placed','ad860000-0000-4000-8001-000000000001','ad860000-0000-4000-8003-000000000001','2024-01-02T09:15:30.123456+05:30');

create function public.qa_v86_catalog_snapshot() returns jsonb language sql stable as $qa$
 select jsonb_build_object(
  'students',(select jsonb_agg(to_jsonb(s) order by school_id,id) from student s),
  'accounts',(select jsonb_agg(to_jsonb(s) order by school_id,student_id,subject) from student_account s),
  'guardians',(select jsonb_agg(to_jsonb(s) order by school_id,student_id,subject) from guardian_relationship s),
  'years',(select jsonb_agg(to_jsonb(s) order by school_id,id) from academic_year s),
  'classes',(select jsonb_agg(to_jsonb(s) order by school_id,id) from academic_class s),
  'terms',(select jsonb_agg(to_jsonb(s) order by school_id,id) from academic_term s),
  'attendance',(select jsonb_agg(to_jsonb(s) order by school_id,student_id,session_date) from class_attendance s),
  'reports',(select jsonb_agg(to_jsonb(s) order by school_id,id) from school_report_card s),
  'reportRevision',(select jsonb_agg(to_jsonb(s) order by school_id,card_id,version) from school_report_card_revision s),
  'feePlan',(select jsonb_agg(to_jsonb(s) order by school_id,id) from fee_plan s),
  'feeInvoice',(select jsonb_agg(to_jsonb(s) order by school_id,id) from fee_invoice s),
  'feeLine',(select jsonb_agg(to_jsonb(s) order by school_id,invoice_id,position) from fee_invoice_line s),
  'placements',(select jsonb_agg(to_jsonb(s) order by school_id,year_id,student_id) from student_placement s
                where year_id<>'ad860000-0000-4000-8002-000000000002'),
  'audit',(select jsonb_agg(to_jsonb(s) order by id) from audit_event s where id='ad860000-0000-4000-8009-000000000001')
 )
$qa$;
revoke all on function public.qa_v86_catalog_snapshot() from public,edu_app;
create table public.qa_v86_provenance_before as select public.qa_v86_catalog_snapshot() contents;
revoke all on table public.qa_v86_provenance_before from public,edu_app;

create function public.qa_v86_placement_provenance_audit() returns text language sql stable as $qa$
 with extra as (
  select p.* from student_placement p
  where (p.school_id,p.year_id,p.class_id,p.student_id)=('ab100000-0000-4000-8000-000000000001',
   'ad860000-0000-4000-8002-000000000002','ad860000-0000-4000-8003-000000000002','ad860000-0000-4000-8001-000000000001')
 ), promote as (
  select r.* from student_promotion r join extra p
   on (r.school_id,r.student_id,r.target_year_id,r.target_class_id)=(p.school_id,p.student_id,p.year_id,p.class_id)
  where r.source_year_id='ad860000-0000-4000-8002-000000000001' and r.promoted_at>=p.placed_at
 ), allowed(action,school,resource,target,role_id,n) as (
  values
   ('school.module.placement_provenance.enabled','ab100000-0000-4000-8000-000000000001'::uuid,
    'ab100000-0000-4000-8000-000000000001'::uuid,null::uuid,'ad860000-0000-4000-8000-000000000001'::uuid,2),
   ('school.module.placement_provenance.disabled','ab100000-0000-4000-8000-000000000001',
    'ab100000-0000-4000-8000-000000000001',null,'ad860000-0000-4000-8000-000000000001',1),
   ('school.module.placement_provenance.enabled','ab100000-0000-4000-8000-000000000002',
    'ab100000-0000-4000-8000-000000000002',null,'ad860000-0000-4000-8000-000000000001',1),
   ('academic.student.placed','ab100000-0000-4000-8000-000000000001',
    'ad860000-0000-4000-8001-000000000001','ad860000-0000-4000-8003-000000000002','ad860000-0000-4000-8000-000000000002',1),
   ('academic.student.promoted','ab100000-0000-4000-8000-000000000001',
    'ad860000-0000-4000-8001-000000000001','ad860000-0000-4000-8003-000000000002','ad860000-0000-4000-8000-000000000002',1)
 )
 select case when (select contents from public.qa_v86_provenance_before)=public.qa_v86_catalog_snapshot()
  and (select count(*) from student_placement)=4 and (select count(*) from extra)=1
  and (select count(*) from student_promotion)=1 and (select count(*) from promote)=1
  and (select count(*) from audit_event)=7
  and not exists (select 1 from allowed e where (select count(*) from audit_event a join membership_role m
   on (a.school_id,a.actor_subject)=(m.school_id,m.subject)
   where (a.school_id,a.resource_id,a.action,m.role_id)=(e.school,e.resource,e.action,e.role_id)
     and a.target_resource_id is not distinct from e.target and a.target_subject is null)<>e.n)
  and (select count(*) from class_attendance)=1
  and (select count(*) from school_report_card)=1 and (select count(*) from school_report_card_revision)=1
  and (select count(*) from fee_plan)=1 and (select count(*) from fee_invoice)=1
  and (select count(*) from fee_invoice_line)=1
  then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v86_placement_provenance_audit() from public,edu_app;
commit;
