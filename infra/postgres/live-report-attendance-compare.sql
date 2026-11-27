-- V94+ signed read-only attendance comparison, fresh disposable synthetic PostgreSQL only.
-- Apply after demo-school.sql using five signed subjects from live-report-card-fixtures.py.
--   EDUVERSE_SMOKE_REPORT_ATTENDANCE_COMPARE_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-report-attendance-compare-live/released-window.test.mjs
-- Verify as migration owner: SELECT public.qa_v94_report_attendance_compare_audit(); expect 'unchanged'.
-- No digest/evidence row is seeded; version one represents pre-V93 legacy content only.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'publisher_subject');
create temporary table qa_evidence_roles(role_id uuid,label varchar(100),subject varchar(255),permissions text[]) on commit drop;
insert into qa_evidence_roles values
 ('ad940000-0000-4000-8000-000000000001','Synthetic Exact Draft Author and Attendance Operator', :'registrar_subject',
   array['academics.manage','reports.cards.draft','attendance.manage','attendance.read','schools.modules.manage']),
 ('ad940000-0000-4000-8000-000000000002','Synthetic Report Approver and Compare Preview Without Attendance Read', :'reviewer_subject',
   array['academics.manage','reports.cards.approve','reports.cards.publish']),
 ('ad940000-0000-4000-8000-000000000003','Synthetic Independent Report Publisher', :'publisher_subject',
   array['academics.manage','reports.cards.publish','attendance.read']);
insert into school_role(school_id,id,label)
select m.school_id,g.role_id,g.label from school_membership m join qa_evidence_roles g on g.subject=m.subject;
insert into role_permission(school_id,role_id,permission)
select r.school_id,r.id,p.permission from school_role r join qa_evidence_roles g on r.id=g.role_id
cross join lateral unnest(g.permissions) p(permission);
insert into membership_role(school_id,subject,role_id)
select r.school_id,g.subject,r.id from school_role r join qa_evidence_roles g on r.id=g.role_id;

insert into academic_year(school_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8001-000000000001','QA Capture Year','2025-01-01','2025-12-31');
insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8001-000000000001','ad940000-0000-4000-8002-000000000001',
  'QA Capture Term','2025-01-01','2025-06-30');
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8001-000000000001','ad940000-0000-4000-8003-000000000001','QA Capture Class','A');
insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8004-000000000001','QA-CAPTURE-TARGET','Synthetic Report Learner'),
 ('ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8004-000000000002','QA-CAPTURE-PEER','Synthetic Unrelated Peer');
insert into student_placement(school_id,year_id,class_id,student_id) values
 ('ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8001-000000000001','ad940000-0000-4000-8003-000000000001','ad940000-0000-4000-8004-000000000001'),
 ('ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8001-000000000001','ad940000-0000-4000-8003-000000000001','ad940000-0000-4000-8004-000000000002');
insert into guardian_relationship(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8004-000000000001', :'guardian_subject');
insert into student_account(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8004-000000000001', :'student_subject');
insert into class_attendance(school_id,year_id,class_id,student_id,session_date,status,revision) values
 ('ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8001-000000000001','ad940000-0000-4000-8003-000000000001',
   'ad940000-0000-4000-8004-000000000001','2025-02-01','PRESENT',1),
 ('ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8001-000000000001','ad940000-0000-4000-8003-000000000001',
   'ad940000-0000-4000-8004-000000000001','2025-02-02','ABSENT',1),
 ('ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8001-000000000001','ad940000-0000-4000-8003-000000000001',
   'ad940000-0000-4000-8004-000000000001','2025-08-01','EXCUSED',9),
 ('ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8001-000000000001','ad940000-0000-4000-8003-000000000001',
   'ad940000-0000-4000-8004-000000000002','2025-02-02','LATE',8);

insert into report_card_template(school_id,id,template_key,label,version) values
 ('ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8005-000000000001','qa-attendance-capture','QA Exact Template',1);
insert into report_card_template_section(school_id,template_id,position,section_key,heading) values
 ('ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8005-000000000001',1,'ATTENDANCE_SUMMARY','Attendance'),
 ('ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8005-000000000001',2,'TEACHER_REMARKS','Comments');
insert into school_report_card(school_id,id,year_id,term_id,class_id,student_id,revision) values
 ('ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8006-000000000001','ad940000-0000-4000-8001-000000000001',
  'ad940000-0000-4000-8002-000000000001','ad940000-0000-4000-8003-000000000001','ad940000-0000-4000-8004-000000000001',1);
insert into school_report_card_revision(school_id,card_id,version,template_id,snapshot,created_at) values
 ('ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8006-000000000001',1,'ad940000-0000-4000-8005-000000000001',
 '{"studentName":"Synthetic Report Learner","classLabel":"QA Capture Class","section":"A","termLabel":"QA Capture Term",
   "templateLabel":"QA Exact Template","sections":[{"kind":"ATTENDANCE_SUMMARY","heading":"Attendance"},
   {"kind":"TEACHER_REMARKS","heading":"Comments"}],"exams":[],
   "attendance":[{"status":"ABSENT","recordedDays":1},{"status":"PRESENT","recordedDays":1}],
   "teacherRemarks":"Synthetic attendance proof","principalRemarks":null}','2025-07-01T09:00:00Z');
insert into school_report_card_review(school_id,card_id,review_revision,approved_version,released_version) values
 ('ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8006-000000000001',2,1,1);

create function public.qa_v94_report_compare_baseline() returns jsonb language sql stable as $qa$
 select jsonb_build_object(
  'legacy',(select to_jsonb(v) from school_report_card_revision v where card_id='ad940000-0000-4000-8006-000000000001' and version=1),
  'untouchedAttendance',(select jsonb_agg(to_jsonb(v) order by school_id,student_id,session_date) from class_attendance v
    where student_id<>'ad940000-0000-4000-8004-000000000001' or session_date>'2025-06-30'),
  'placements',(select jsonb_agg(to_jsonb(v) order by school_id,year_id,student_id) from student_placement v),
  'accounts',(select jsonb_agg(to_jsonb(v) order by school_id,student_id,subject) from student_account v),
  'guardians',(select jsonb_agg(to_jsonb(v) order by school_id,student_id,subject) from guardian_relationship v),
  'template',(select jsonb_agg(to_jsonb(v) order by school_id,id) from report_card_template v),
  'sections',(select jsonb_agg(to_jsonb(v) order by school_id,template_id,position) from report_card_template_section v)
 )
$qa$;
revoke all on function public.qa_v94_report_compare_baseline() from public,edu_app;
create table public.qa_v94_report_compare_before as select public.qa_v94_report_compare_baseline() contents;
revoke all on table public.qa_v94_report_compare_before from public,edu_app;

create function public.qa_v94_report_attendance_compare_audit() returns text language sql stable as $qa$
 with card as (
   select * from school_report_card where school_id='ab100000-0000-4000-8000-000000000001'
    and id='ad940000-0000-4000-8006-000000000001' and student_id='ad940000-0000-4000-8004-000000000001' and revision=3
 ), exact_evidence as (
   select e.*,r.created_at,
     'eduverse.report-card.attendance/v1|'||c.school_id::text||'|'||c.year_id::text||'|'||c.term_id::text||'|'||
       c.class_id::text||'|'||c.student_id::text||'|2025-01-01|2025-06-30|'||e.salt::text||chr(10) as header
   from school_report_attendance_evidence e join card c on (e.school_id,e.card_id)=(c.school_id,c.id)
   join school_report_card_revision r on (e.school_id,e.card_id,e.report_version)=(r.school_id,r.card_id,r.version)
   where e.report_version in (2,3) and e.format_version=1 and (e.term_start,e.term_end)=(date '2025-01-01',date '2025-06-30')
 ), expected(action,role_id,resource,target,num) as (
  select 'reports.cards.draft-version-created','ad940000-0000-4000-8000-000000000001'::uuid,c.id,c.student_id,2 from card c
  union all select 'reports.cards.approve','ad940000-0000-4000-8000-000000000002',c.id,c.student_id,1 from card c
  union all select 'reports.cards.release','ad940000-0000-4000-8000-000000000003',c.id,c.student_id,1 from card c
  union all select 'academic.attendance.marked','ad940000-0000-4000-8000-000000000001',c.student_id,c.class_id,2 from card c
  union all select 'school.module.attendance.disabled','ad940000-0000-4000-8000-000000000001',c.school_id,null,1 from card c
  union all select 'school.module.attendance.enabled','ad940000-0000-4000-8000-000000000001',c.school_id,null,1 from card c
 )
 select case when (select contents from public.qa_v94_report_compare_before)=public.qa_v94_report_compare_baseline()
 and (select count(*) from card)=1 and (select count(*) from school_report_card)=1
 and (select count(*) from school_report_card_revision)=3
 and (select count(*) from school_report_card_revision where snapshot->'attendance' =
   '[{"status":"ABSENT","recordedDays":1},{"status":"PRESENT","recordedDays":1}]'::jsonb)=3
 and (select count(*) from school_report_card_review where review_revision=4 and approved_version=2 and released_version=2)=1
 and (select count(*) from school_report_attendance_evidence)=2 and (select count(*) from exact_evidence)=2
 and (select count(distinct salt) from exact_evidence)=2 and (select count(distinct digest) from exact_evidence)=2
 and (select count(*) from exact_evidence where report_version=2 and captured_at>=created_at and digest=sha256(convert_to(
      header||'2025-02-01:PRESENT:1'||chr(10)||'2025-02-02:ABSENT:1','UTF8')))=1
 and (select count(*) from exact_evidence where report_version=3 and captured_at>=created_at and digest=sha256(convert_to(
      header||'2025-02-01:ABSENT:2'||chr(10)||'2025-02-02:PRESENT:2','UTF8')))=1
 and (select count(*) from class_attendance)=4
 and (select count(*) from class_attendance a join card c on (a.school_id,a.year_id,a.class_id,a.student_id)=(c.school_id,c.year_id,c.class_id,c.student_id)
     where (a.session_date,a.status,a.revision) in ((date '2025-02-01','ABSENT',2),(date '2025-02-02','PRESENT',2)))=2
 and (select count(*) from audit_event)=8
 and (select count(*) from school_module_setting where module_key='attendance' and enabled and revision=2)=1
 and not exists(select 1 from expected e where (select count(*) from audit_event a join membership_role m
      on (a.school_id,a.actor_subject)=(m.school_id,m.subject)
      where a.school_id='ab100000-0000-4000-8000-000000000001'
        and (a.action,m.role_id,a.resource_id)=(e.action,e.role_id,e.resource)
        and a.target_resource_id is not distinct from e.target
        and a.target_subject is null)<>e.num)
 and not has_table_privilege('edu_app','school_report_attendance_evidence','UPDATE,DELETE')
 then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v94_report_attendance_compare_audit() from public,edu_app;
commit;
