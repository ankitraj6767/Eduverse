-- V92 signed report source review. Fresh isolated disposable SQL only after demo-school.sql.
-- Bind the five live-report-card-fixtures.py subjects.
--   EDUVERSE_SMOKE_REPORT_CARD_SOURCE_REVIEW_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-report-card-source-review-live/exact-pins.test.mjs
-- Verify as the local migration owner: SELECT public.qa_v92_report_card_source_review_audit(); expect 'unchanged'.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'reviewer_subject');
create temporary table qa_source_roles(role_id uuid,label varchar(100),subject varchar(255),permissions text[]) on commit drop;
insert into qa_source_roles values
 ('ad920000-0000-4000-8000-000000000001','Synthetic Calendar Module Operator Without Report Publish', :'registrar_subject',
  array['schools.modules.manage','academics.manage','exams.manage','exams.marks.publish']),
 ('ad920000-0000-4000-8000-000000000002','Synthetic Exact Report and Exam Source Reviewer', :'reviewer_subject',
  array['academics.manage','reports.cards.publish','exams.manage','exams.marks.publish']),
 ('ad920000-0000-4000-8000-000000000003','Synthetic Report Reviewer Without Exam Mark Publish', :'publisher_subject',
  array['academics.manage','reports.cards.publish','exams.manage']);
insert into school_role(school_id,id,label)
select m.school_id,r.role_id,r.label from qa_source_roles r join school_membership m on m.subject=r.subject;
insert into role_permission(school_id,role_id,permission)
select r.school_id,r.id,p.permission from school_role r join qa_source_roles f on r.id=f.role_id
cross join lateral unnest(f.permissions) p(permission);
insert into membership_role(school_id,subject,role_id)
select r.school_id,f.subject,r.id from school_role r join qa_source_roles f on r.id=f.role_id;

insert into academic_year(school_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad920000-0000-4000-8001-000000000001','QA Source Year','2025-01-01','2025-12-31'),
 ('ab100000-0000-4000-8000-000000000002','ad920000-0000-4000-8001-000000000002','QA Willow Year','2025-01-01','2025-12-31');
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','ad920000-0000-4000-8001-000000000001','ad920000-0000-4000-8002-000000000001','QA Source Class','A'),
 ('ab100000-0000-4000-8000-000000000002','ad920000-0000-4000-8001-000000000002','ad920000-0000-4000-8002-000000000002','QA Willow Class','B');
insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad920000-0000-4000-8001-000000000001','ad920000-0000-4000-8003-000000000001','QA Source Term','2025-01-01','2025-06-30'),
 ('ab100000-0000-4000-8000-000000000001','ad920000-0000-4000-8001-000000000001','ad920000-0000-4000-8003-000000000003','QA Other Term','2025-07-01','2025-12-31'),
 ('ab100000-0000-4000-8000-000000000002','ad920000-0000-4000-8001-000000000002','ad920000-0000-4000-8003-000000000002','QA Willow Term','2025-01-01','2025-06-30');
insert into academic_subject(school_id,year_id,id,code,label) values
 ('ab100000-0000-4000-8000-000000000001','ad920000-0000-4000-8001-000000000001','ad920000-0000-4000-8004-000000000001','QA-REVIEW','QA Private Subject');
insert into exam_session(school_id,id,year_id,term_id,class_id,subject_id,title,exam_on,starts_minute,ends_minute,state,revision) values
 ('ab100000-0000-4000-8000-000000000001','ad920000-0000-4000-8005-000000000001','ad920000-0000-4000-8001-000000000001',
  'ad920000-0000-4000-8003-000000000001','ad920000-0000-4000-8002-000000000001','ad920000-0000-4000-8004-000000000001',
  'QA Private Exam','2025-03-04',540,600,'PUBLISHED',1);
insert into exam_mark_policy(school_id,exam_id,maximum_points) values
 ('ab100000-0000-4000-8000-000000000001','ad920000-0000-4000-8005-000000000001',100);
insert into report_card_template(school_id,id,template_key,label,version) values
 ('ab100000-0000-4000-8000-000000000001','ad920000-0000-4000-8006-000000000001','qa-source-template','QA Private Template',1),
 ('ab100000-0000-4000-8000-000000000002','ad920000-0000-4000-8006-000000000002','qa-source-template','QA Willow Template',1);
insert into report_card_template_section(school_id,template_id,position,section_key,heading) values
 ('ab100000-0000-4000-8000-000000000001','ad920000-0000-4000-8006-000000000001',1,'EXAM_RESULTS','Results'),
 ('ab100000-0000-4000-8000-000000000001','ad920000-0000-4000-8006-000000000001',2,'ATTENDANCE_SUMMARY','Attendance'),
 ('ab100000-0000-4000-8000-000000000001','ad920000-0000-4000-8006-000000000001',3,'TEACHER_REMARKS','Comments'),
 ('ab100000-0000-4000-8000-000000000002','ad920000-0000-4000-8006-000000000002',1,'TEACHER_REMARKS','Comments');

create temporary table qa_source_cases(n integer,school_id uuid,year_id uuid,class_id uuid,term_id uuid,template_id uuid,
 student_id uuid,card_id uuid,student_name text,head_version bigint,release_version bigint) on commit drop;
insert into qa_source_cases
select v.n,
 case when v.n=7 then 'ab100000-0000-4000-8000-000000000002'::uuid else 'ab100000-0000-4000-8000-000000000001'::uuid end,
 ('ad920000-0000-4000-8001-'||lpad(v.scope::text,12,'0'))::uuid, ('ad920000-0000-4000-8002-'||lpad(v.scope::text,12,'0'))::uuid,
 ('ad920000-0000-4000-8003-'||lpad(v.scope::text,12,'0'))::uuid, ('ad920000-0000-4000-8006-'||lpad(v.scope::text,12,'0'))::uuid,
 ('ad920000-0000-4000-8007-'||lpad(v.n::text,12,'0'))::uuid, ('ad920000-0000-4000-8008-'||lpad(v.n::text,12,'0'))::uuid,
 'Synthetic Pinned Learner '||v.n, v.head, v.released
from (values (1,1,2,1),(2,1,2,2),(3,1,1,1),(4,1,1,1),(5,1,1,1),(6,1,1,1),(7,2,1,1),(8,1,1,null)) v(n,scope,head,released);
insert into student(school_id,id,student_number,display_name)
select school_id,student_id,'QA-REVIEW-STUDENT-'||n,student_name from qa_source_cases;
insert into student_placement(school_id,year_id,class_id,student_id)
select school_id,year_id,class_id,student_id from qa_source_cases;
insert into guardian_relationship(school_id,student_id,subject)
select school_id,student_id,:'guardian_subject' from qa_source_cases where n between 1 and 6;
insert into student_account(school_id,student_id,subject)
select school_id,student_id,:'student_subject' from qa_source_cases where n=1;
insert into class_attendance(school_id,year_id,class_id,session_date,student_id,status,revision)
select school_id,year_id,class_id,'2025-03-04',student_id,'LATE',2 from qa_source_cases where n=1;

-- Cases: legitimate old pin under later draft, later released mark, and withdrawn old pin.
insert into exam_mark(school_id,exam_id,year_id,class_id,student_id,revision)
select school_id,'ad920000-0000-4000-8005-000000000001',year_id,class_id,student_id,4 from qa_source_cases where n in(1,2,3);
insert into exam_mark_version(school_id,exam_id,student_id,version,mark_status,points)
select school_id,'ad920000-0000-4000-8005-000000000001',student_id,v.ver,'SCORED',v.points
from qa_source_cases cross join (values (1,64),(2,91)) v(ver,points) where n in(1,2,3);
update exam_mark m set current_version=2,released_version=case when t.n=1 then 1 else 2 end
from qa_source_cases t where (m.school_id,m.student_id)=(t.school_id,t.student_id);
insert into exam_mark_delivery(school_id,exam_id,student_id,mark_version,withdrawn_at)
select school_id,'ad920000-0000-4000-8005-000000000001',student_id,v.ver,
 case when n=3 and v.ver=1 then '2025-04-01T12:00:00Z'::timestamptz else null end
from qa_source_cases cross join (values (1),(2)) v(ver) where n=1 and v.ver=1 or n in(2,3);

-- Seed already captured snapshots/pointers; this proof never changes an actual report release.
insert into school_report_card(school_id,id,year_id,term_id,class_id,student_id,revision)
select school_id,card_id,year_id,term_id,class_id,student_id,head_version from qa_source_cases;
insert into school_report_card_revision(school_id,card_id,version,template_id,snapshot)
select c.school_id,c.card_id,v.ver,c.template_id,
 jsonb_build_object(
  'studentName', c.student_name,'classLabel', case when c.n=7 then 'QA Willow Class' else 'QA Source Class' end,
  'section', case when c.n=7 then 'B' else 'A' end, 'termLabel',case when c.n=7 then 'QA Willow Term' else 'QA Source Term' end,
  'templateLabel',case when c.n=7 then 'QA Willow Template' else 'QA Private Template' end,
  'sections',case when c.n in(5,7) then '[{"kind":"TEACHER_REMARKS","heading":"Comments"}]'::jsonb
            else '[{"kind":"EXAM_RESULTS","heading":"Results"},{"kind":"ATTENDANCE_SUMMARY","heading":"Attendance"},{"kind":"TEACHER_REMARKS","heading":"Comments"}]'::jsonb end,
  'exams', case
   when c.n in(1,2,3) then jsonb_build_array(jsonb_build_object('examId','ad920000-0000-4000-8005-000000000001','markVersion',1,
    'examTitle','QA Private Exam','subjectLabel','QA Private Subject','status','SCORED','points',64,'maximumPoints',100,'gradeLabel',null))
    || case when c.n=3 then '[{"examId":"ad920000-0000-4000-8005-000000000099","markVersion":1,
      "examTitle":"QA Missing Pin","subjectLabel":"QA Private Subject","status":"SCORED","points":33,"maximumPoints":100}]'::jsonb else '[]'::jsonb end
   when c.n=6 then '[{"examId":"ad920000-0000-4000-8005-000000000099","markVersion":1,
      "examTitle":"QA Missing Pin","subjectLabel":"QA Private Subject","status":"SCORED","points":33,"maximumPoints":100}]'::jsonb
   else '[]'::jsonb end,
  'attendance',case when c.n in(5,7) then '[]'::jsonb else '[{"status":"PRESENT","recordedDays":1}]'::jsonb end,
  'teacherRemarks',case when v.ver=c.release_version then 'Frozen report marker' else 'Unreleased synthetic snapshot' end,
  'principalRemarks',null::text)
from qa_source_cases c cross join lateral generate_series(1,c.head_version) v(ver);
insert into school_report_card_review(school_id,card_id,review_revision,approved_version,released_version)
select school_id,card_id,4,release_version,release_version from qa_source_cases;

create function public.qa_v92_source_review_baseline() returns jsonb language sql stable as $qa$
 select jsonb_build_object(
  'cards',(select jsonb_agg(to_jsonb(v) order by school_id,id) from school_report_card v),
  'cardRevisions',(select jsonb_agg(to_jsonb(v) order by school_id,card_id,version) from school_report_card_revision v),
  'review',(select jsonb_agg(to_jsonb(v) order by school_id,card_id) from school_report_card_review v),
  'schedules',(select jsonb_agg(to_jsonb(v) order by school_id,card_id) from school_report_card_schedule v),
  'exams',(select jsonb_agg(to_jsonb(v) order by school_id,id) from exam_session v),
  'examMarks',(select jsonb_agg(to_jsonb(v) order by school_id,exam_id,student_id) from exam_mark v),
  'markVersions',(select jsonb_agg(to_jsonb(v) order by school_id,exam_id,student_id,version) from exam_mark_version v),
  'delivery',(select jsonb_agg(to_jsonb(v) order by school_id,exam_id,student_id,mark_version) from exam_mark_delivery v),
  'attendance',(select jsonb_agg(to_jsonb(v) order by school_id,student_id,session_date) from class_attendance v),
  'placement',(select jsonb_agg(to_jsonb(v) order by school_id,year_id,student_id) from student_placement v),
  'guardian',(select jsonb_agg(to_jsonb(v) order by school_id,student_id,subject) from guardian_relationship v),
  'studentIdentity',(select jsonb_agg(to_jsonb(v) order by school_id,student_id,subject) from student_account v)
 )
$qa$;
revoke all on function public.qa_v92_source_review_baseline() from public,edu_app;
create table public.qa_v92_report_source_before as select public.qa_v92_source_review_baseline() contents;
revoke all on table public.qa_v92_report_source_before from public,edu_app;

create function public.qa_v92_report_card_source_review_audit() returns text language sql stable as $qa$
 with expected(action) as (values ('school.module.exams.disabled'),('school.module.exams.enabled'),
   ('school.module.attendance.disabled'),('school.module.attendance.enabled'))
 select case when (select contents from public.qa_v92_report_source_before)=public.qa_v92_source_review_baseline()
  and (select count(*) from school_report_card)=8 and (select count(*) from school_report_card_revision)=10
  and (select count(*) from exam_mark_delivery)=5 and (select count(*) from class_attendance)=1
  and (select count(*) from audit_event)=4
  and not exists(select 1 from expected e where (select count(*) from audit_event a join membership_role r
    on (a.school_id,a.actor_subject)=(r.school_id,r.subject)
    where a.school_id='ab100000-0000-4000-8000-000000000001' and a.resource_id=a.school_id and a.action=e.action
      and r.role_id='ad920000-0000-4000-8000-000000000001' and a.target_resource_id is null and a.target_subject is null)<>1)
  and (select count(*) from school_module_setting where school_id='ab100000-0000-4000-8000-000000000001'
         and module_key in ('attendance','exams') and enabled and revision=2)=2
  then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v92_report_card_source_review_audit() from public,edu_app;
commit;
