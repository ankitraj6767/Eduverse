-- V78+ separately signed exact receipt verification. Fresh synthetic local database only.
-- After demo-school.sql bind registrar_subject, reviewer_subject, publisher_subject,
-- guardian_subject, student_subject from scripts/lib/live-report-card-fixtures.py.
--   EDUVERSE_SMOKE_REVIEWED_ATTENDANCE_VERIFY_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-reviewed-attendance-verify-live/verification.test.mjs
-- Run select public.qa_v78_attendance_verification_audit() as disposable migration owner;
-- expect 'unchanged'. No attendance mark, closure, stored receipt, or module setting is seeded.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject');
insert into school_role(school_id,id,label) values
 ('ab100000-0000-4000-8000-000000000001','ad780000-0000-4000-8000-000000000001','Synthetic reviewed attendance manager'),
 ('ab100000-0000-4000-8000-000000000002','ad780000-0000-4000-8000-000000000001','Synthetic reviewed attendance manager');
insert into role_permission(school_id,role_id,permission)
 select school_id,id,x.permission from school_role cross join (values
 ('academics.manage'),('academics.class-staff.manage'),('attendance.read'),('attendance.manage'),
 ('schools.modules.manage'),('calendar.manage')) x(permission)
 where id='ad780000-0000-4000-8000-000000000001';
insert into membership_role(school_id,subject,role_id)
 select school_id,:'registrar_subject',id from school_role where id='ad780000-0000-4000-8000-000000000001';
insert into academic_year(school_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad781000-0000-4000-8000-000000000001','Synthetic Reviewed Attendance Year',current_date-80,current_date+80),
 ('ab100000-0000-4000-8000-000000000002','ad781000-0000-4000-8000-000000000002','Synthetic Foreign Attendance Year',current_date-80,current_date+80);
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','ad781000-0000-4000-8000-000000000001','ad782000-0000-4000-8000-000000000001','Synthetic Reviewed Class','A'),
 ('ab100000-0000-4000-8000-000000000001','ad781000-0000-4000-8000-000000000001','ad782000-0000-4000-8000-000000000002','Synthetic Other Class','B'),
 ('ab100000-0000-4000-8000-000000000002','ad781000-0000-4000-8000-000000000002','ad782000-0000-4000-8000-000000000003','Synthetic Foreign Class','C');
insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','ad783000-0000-4000-8000-000000000001','QA-REVIEW-01','Synthetic Unmarked Comparison Learner'),
 ('ab100000-0000-4000-8000-000000000001','ad783000-0000-4000-8000-000000000002','QA-REVIEW-02','Synthetic First Learner'),
 ('ab100000-0000-4000-8000-000000000001','ad783000-0000-4000-8000-000000000003','QA-REVIEW-03','Synthetic Second Learner'),
 ('ab100000-0000-4000-8000-000000000001','ad783000-0000-4000-8000-000000000004','QA-REVIEW-04','Synthetic Other Class Learner'),
 ('ab100000-0000-4000-8000-000000000002','ad783000-0000-4000-8000-000000000005','QA-REVIEW-05','Synthetic Foreign Learner');
insert into student_placement(school_id,year_id,student_id,class_id) values
 ('ab100000-0000-4000-8000-000000000001','ad781000-0000-4000-8000-000000000001','ad783000-0000-4000-8000-000000000001','ad782000-0000-4000-8000-000000000001'),
 ('ab100000-0000-4000-8000-000000000001','ad781000-0000-4000-8000-000000000001','ad783000-0000-4000-8000-000000000002','ad782000-0000-4000-8000-000000000001'),
 ('ab100000-0000-4000-8000-000000000001','ad781000-0000-4000-8000-000000000001','ad783000-0000-4000-8000-000000000003','ad782000-0000-4000-8000-000000000001'),
 ('ab100000-0000-4000-8000-000000000001','ad781000-0000-4000-8000-000000000001','ad783000-0000-4000-8000-000000000004','ad782000-0000-4000-8000-000000000002'),
 ('ab100000-0000-4000-8000-000000000002','ad781000-0000-4000-8000-000000000002','ad783000-0000-4000-8000-000000000005','ad782000-0000-4000-8000-000000000003');
insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values
 ('ab100000-0000-4000-8000-000000000001','ad781000-0000-4000-8000-000000000001','ad782000-0000-4000-8000-000000000001', :'reviewer_subject',true),
 ('ab100000-0000-4000-8000-000000000001','ad781000-0000-4000-8000-000000000001','ad782000-0000-4000-8000-000000000001', :'publisher_subject',true),
 ('ab100000-0000-4000-8000-000000000001','ad781000-0000-4000-8000-000000000001','ad782000-0000-4000-8000-000000000001', :'guardian_subject',false),
 ('ab100000-0000-4000-8000-000000000001','ad781000-0000-4000-8000-000000000001','ad782000-0000-4000-8000-000000000002', :'student_subject',true);

-- Final truth: one reviewed receipt, exactly two reviewed marks, and only one
-- later independent legacy change. No verify observation is a successful write.
create function public.qa_v78_attendance_verification_audit() returns text language sql stable as $qa$
 with receipt as (
   select * from reviewed_attendance_receipt where operation_id='ad784000-0000-4000-8000-000000000001'
     and school_id='ab100000-0000-4000-8000-000000000001' and year_id='ad781000-0000-4000-8000-000000000001'
     and class_id='ad782000-0000-4000-8000-000000000001' and applied_count=2
 ), wanted(student_id,status,revision) as (
   values ('ad783000-0000-4000-8000-000000000002'::uuid,'PRESENT',1),
          ('ad783000-0000-4000-8000-000000000002'::uuid,'EXCUSED',2),
          ('ad783000-0000-4000-8000-000000000003'::uuid,'LATE',1)
 ), expected_audits(action,count) as (
   values ('academic.attendance.marked',3),('school.module.attendance_reviewed_batches.enabled',2),
     ('school.module.attendance-corrections-required.enabled',1),('calendar.event.created',1),
     ('calendar.event.published',1),('academic.class-staff.revoked',1)
 )
 select case when (select count(*) from receipt)=1 and (select count(*) from reviewed_attendance_receipt)=1
   and (select count(*) from class_attendance)=2
   and not exists(select 1 from wanted w cross join receipt r
     where (select count(*) from audit_event a where a.action='academic.attendance.marked' and
       (a.school_id,a.target_resource_id,a.attendance_session_date,a.resource_id,a.actor_subject,a.attendance_status,a.attendance_revision)
         =(r.school_id,r.class_id,r.session_date,w.student_id,r.actor_subject,w.status,w.revision))<>1)
   and not exists(select 1 from wanted w cross join receipt r where w.status<>'PRESENT' and
      (select count(*) from class_attendance a where (a.school_id,a.year_id,a.class_id,a.session_date,a.student_id,a.status,a.revision)
          =(r.school_id,r.year_id,r.class_id,r.session_date,w.student_id,w.status,w.revision))<>1)
   and (select count(*) from audit_event)=9
   and not exists(select 1 from expected_audits e where (select count(*) from audit_event a where a.action=e.action)<>e.count)
   and not exists(select 1 from audit_event where school_id='ab100000-0000-4000-8000-000000000002' and action like 'academic.attendance.%')
   then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v78_attendance_verification_audit() from public, edu_app;
commit;
