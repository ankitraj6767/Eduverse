-- V77+ optional reviewed attendance proof; fresh disposable local synthetic DB only.
-- After demo-school.sql bind registrar_subject, reviewer_subject, publisher_subject,
-- guardian_subject, student_subject (existing local signed fixture helper order).
--   EDUVERSE_SMOKE_REVIEWED_ATTENDANCE_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-reviewed-attendance-live/receipt.test.mjs
-- After the test, select public.qa_v77_reviewed_attendance_audit() as local
-- migration owner; expect 'unchanged'. Does not seed marks, closures or receipts.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject');
insert into school_role(school_id,id,label) values
 ('ab100000-0000-4000-8000-000000000001','ad770000-0000-4000-8000-000000000001','Synthetic reviewed attendance manager'),
 ('ab100000-0000-4000-8000-000000000002','ad770000-0000-4000-8000-000000000001','Synthetic reviewed attendance manager');
insert into role_permission(school_id,role_id,permission)
 select school_id,id,x.permission from school_role cross join (values
 ('academics.manage'),('academics.class-staff.manage'),('attendance.read'),('attendance.manage'),
 ('schools.modules.manage'),('calendar.manage')) x(permission)
 where id='ad770000-0000-4000-8000-000000000001';
insert into membership_role(school_id,subject,role_id)
 select school_id,:'registrar_subject',id from school_role where id='ad770000-0000-4000-8000-000000000001';
insert into academic_year(school_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad771000-0000-4000-8000-000000000001','Synthetic Reviewed Attendance Year',current_date-80,current_date+80),
 ('ab100000-0000-4000-8000-000000000002','ad771000-0000-4000-8000-000000000002','Synthetic Foreign Attendance Year',current_date-80,current_date+80);
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','ad771000-0000-4000-8000-000000000001','ad772000-0000-4000-8000-000000000001','Synthetic Reviewed Class','A'),
 ('ab100000-0000-4000-8000-000000000001','ad771000-0000-4000-8000-000000000001','ad772000-0000-4000-8000-000000000002','Synthetic Other Class','B'),
 ('ab100000-0000-4000-8000-000000000002','ad771000-0000-4000-8000-000000000002','ad772000-0000-4000-8000-000000000003','Synthetic Foreign Class','C');
insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','ad773000-0000-4000-8000-000000000001','QA-REVIEW-01','Synthetic Atomic Rollback Learner'),
 ('ab100000-0000-4000-8000-000000000001','ad773000-0000-4000-8000-000000000002','QA-REVIEW-02','Synthetic First Learner'),
 ('ab100000-0000-4000-8000-000000000001','ad773000-0000-4000-8000-000000000003','QA-REVIEW-03','Synthetic Second Learner'),
 ('ab100000-0000-4000-8000-000000000001','ad773000-0000-4000-8000-000000000004','QA-REVIEW-04','Synthetic Other Class Learner'),
 ('ab100000-0000-4000-8000-000000000002','ad773000-0000-4000-8000-000000000005','QA-REVIEW-05','Synthetic Foreign Learner');
insert into student_placement(school_id,year_id,student_id,class_id) values
 ('ab100000-0000-4000-8000-000000000001','ad771000-0000-4000-8000-000000000001','ad773000-0000-4000-8000-000000000001','ad772000-0000-4000-8000-000000000001'),
 ('ab100000-0000-4000-8000-000000000001','ad771000-0000-4000-8000-000000000001','ad773000-0000-4000-8000-000000000002','ad772000-0000-4000-8000-000000000001'),
 ('ab100000-0000-4000-8000-000000000001','ad771000-0000-4000-8000-000000000001','ad773000-0000-4000-8000-000000000003','ad772000-0000-4000-8000-000000000001'),
 ('ab100000-0000-4000-8000-000000000001','ad771000-0000-4000-8000-000000000001','ad773000-0000-4000-8000-000000000004','ad772000-0000-4000-8000-000000000002'),
 ('ab100000-0000-4000-8000-000000000002','ad771000-0000-4000-8000-000000000002','ad773000-0000-4000-8000-000000000005','ad772000-0000-4000-8000-000000000003');
insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values
 ('ab100000-0000-4000-8000-000000000001','ad771000-0000-4000-8000-000000000001','ad772000-0000-4000-8000-000000000001', :'reviewer_subject',true),
 ('ab100000-0000-4000-8000-000000000001','ad771000-0000-4000-8000-000000000001','ad772000-0000-4000-8000-000000000001', :'publisher_subject',true),
 ('ab100000-0000-4000-8000-000000000001','ad771000-0000-4000-8000-000000000001','ad772000-0000-4000-8000-000000000001', :'guardian_subject',false),
 ('ab100000-0000-4000-8000-000000000001','ad771000-0000-4000-8000-000000000001','ad772000-0000-4000-8000-000000000002', :'student_subject',true);

-- Owner-only audit ties each accepted mark to its exact class/date/actor/revision.
-- The one legitimate legacy mark is expected one day before the two reviewed marks.
create function public.qa_v77_reviewed_attendance_audit() returns text language sql stable as $qa$
 with receipt as (
   select * from reviewed_attendance_receipt where operation_id='ad774000-0000-4000-8000-000000000001'
     and school_id='ab100000-0000-4000-8000-000000000001' and year_id='ad771000-0000-4000-8000-000000000001'
     and class_id='ad772000-0000-4000-8000-000000000001' and applied_count=2
 ), wanted as (
   select school_id,year_id,class_id,session_date,actor_subject,'ad773000-0000-4000-8000-000000000002'::uuid student,'PRESENT' as mark_status from receipt
   union all select school_id,year_id,class_id,session_date,actor_subject,'ad773000-0000-4000-8000-000000000003','LATE' from receipt
   union all select school_id,year_id,class_id,session_date-1,actor_subject,'ad773000-0000-4000-8000-000000000001','EXCUSED' from receipt
 )
 select case when (select count(*) from receipt)=1 and (select count(*) from reviewed_attendance_receipt)=1
   and (select count(*) from class_attendance)=3
   and (select count(*) from audit_event where action='academic.attendance.marked')=3
   and not exists(select 1 from wanted w where (select count(*) from class_attendance a where
       (a.school_id,a.year_id,a.class_id,a.session_date,a.student_id,a.status,a.revision)
        =(w.school_id,w.year_id,w.class_id,w.session_date,w.student,w.mark_status,1))<>1)
   and not exists(select 1 from wanted w where (select count(*) from audit_event a where a.action='academic.attendance.marked' and
       (a.school_id,a.target_resource_id,a.attendance_session_date,a.resource_id,a.actor_subject,a.attendance_status,a.attendance_revision)
        =(w.school_id,w.class_id,w.session_date,w.student,w.actor_subject,w.mark_status,1))<>1)
   and not exists(select 1 from audit_event where school_id='ab100000-0000-4000-8000-000000000002' and action like 'academic.attendance.%')
   then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v77_reviewed_attendance_audit() from public, edu_app;
commit;
