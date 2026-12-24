-- Disposable synthetic historical attendance correction only.
\echo QA_ATTENDANCE_CORRECTION_FIXTURE_PHASE=fresh
begin;
do $qa$
begin
 if exists(select 1 from school) or exists(select 1 from class_attendance) or exists(select 1 from attendance_correction) then
  raise exception 'Expected fresh disposable attendance correction database';
 end if;
end $qa$;
\echo QA_ATTENDANCE_CORRECTION_FIXTURE_PHASE=school
insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values
 ('ab100000-0000-4000-8000-000000000001','cedar-school','Cedar School','#164E63','Asia/Kolkata','en-IN',true),
 ('ab100000-0000-4000-8000-000000000002','willow-school','Willow School','#4C1D95','Europe/London','en-GB',true);
\echo QA_ATTENDANCE_CORRECTION_FIXTURE_PHASE=membership
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001',:'att_requester'),('ab100000-0000-4000-8000-000000000001',:'att_reviewer'),('ab100000-0000-4000-8000-000000000001',:'att_family'),('ab100000-0000-4000-8000-000000000001',:'att_peer'),('ab100000-0000-4000-8000-000000000002',:'att_peer');
\echo QA_ATTENDANCE_CORRECTION_FIXTURE_PHASE=role
insert into school_role(school_id,id,label) values ('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000001','Synthetic correction requester'),('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000002','Synthetic independent reviewer');
insert into role_permission(school_id,role_id,permission) values
 ('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000001','attendance.corrections.request'),('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000001','attendance.corrections.decide'),
 ('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000001','attendance.read'),('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000002','attendance.corrections.decide');
insert into membership_role(school_id,subject,role_id) values
 ('ab100000-0000-4000-8000-000000000001',:'att_requester','af730000-0000-4000-8000-000000000001'),('ab100000-0000-4000-8000-000000000001',:'att_reviewer','af730000-0000-4000-8000-000000000002');
\echo QA_ATTENDANCE_CORRECTION_FIXTURE_PHASE=module
insert into school_module_setting(school_id,module_key,enabled,revision)
 values ('ab100000-0000-4000-8000-000000000001','attendance-corrections-required',true,1);
\echo QA_ATTENDANCE_CORRECTION_FIXTURE_PHASE=academic-year
insert into academic_year(school_id,id,label,starts_on,ends_on)
 select id,'af730000-0000-4000-8000-000000000003'::uuid,'Synthetic historical year',date '2025-07-01',date '2026-06-30' from school;
\echo QA_ATTENDANCE_CORRECTION_FIXTURE_PHASE=class
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000003','af730000-0000-4000-8000-000000000004','Synthetic correction class','A'),('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000003','af730000-0000-4000-8000-000000000005','Synthetic sibling class','B'),
 ('ab100000-0000-4000-8000-000000000002','af730000-0000-4000-8000-000000000003','af730000-0000-4000-8000-000000000004','Synthetic Willow class','W');
\echo QA_ATTENDANCE_CORRECTION_FIXTURE_PHASE=assignment
insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values
 ('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000003','af730000-0000-4000-8000-000000000004',:'att_requester',true),('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000003','af730000-0000-4000-8000-000000000004',:'att_reviewer',false);
\echo QA_ATTENDANCE_CORRECTION_FIXTURE_PHASE=student
insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000006','SYN-ATT-A','Synthetic primary learner'),('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000007','SYN-ATT-B','Synthetic sibling learner'),
 ('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000008','SYN-ATT-C','Synthetic peer learner'),('ab100000-0000-4000-8000-000000000002','af730000-0000-4000-8000-000000000006','SYN-ATT-W','Synthetic Willow learner');
\echo QA_ATTENDANCE_CORRECTION_FIXTURE_PHASE=placement
insert into student_placement(school_id,year_id,student_id,class_id) values
 ('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000003','af730000-0000-4000-8000-000000000006','af730000-0000-4000-8000-000000000004'),('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000003','af730000-0000-4000-8000-000000000007','af730000-0000-4000-8000-000000000005'),('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000003','af730000-0000-4000-8000-000000000008','af730000-0000-4000-8000-000000000005'),
 ('ab100000-0000-4000-8000-000000000002','af730000-0000-4000-8000-000000000003','af730000-0000-4000-8000-000000000006','af730000-0000-4000-8000-000000000004');
\echo QA_ATTENDANCE_CORRECTION_FIXTURE_PHASE=guardian
insert into guardian_relationship(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000006',:'att_family'),('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000007',:'att_family'),('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000008',:'att_peer'),('ab100000-0000-4000-8000-000000000002','af730000-0000-4000-8000-000000000006',:'att_peer');
\echo QA_ATTENDANCE_CORRECTION_FIXTURE_PHASE=mark
insert into class_attendance(school_id,year_id,class_id,student_id,session_date,status,revision) values
 ('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000003','af730000-0000-4000-8000-000000000004','af730000-0000-4000-8000-000000000006','2025-07-10','ABSENT',1),
 ('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000003','af730000-0000-4000-8000-000000000005','af730000-0000-4000-8000-000000000007','2025-07-10','LATE',1),
 ('ab100000-0000-4000-8000-000000000001','af730000-0000-4000-8000-000000000003','af730000-0000-4000-8000-000000000005','af730000-0000-4000-8000-000000000008','2025-07-10','EXCUSED',1),
 ('ab100000-0000-4000-8000-000000000002','af730000-0000-4000-8000-000000000003','af730000-0000-4000-8000-000000000004','af730000-0000-4000-8000-000000000006','2025-07-10','PRESENT',1);
\echo QA_ATTENDANCE_CORRECTION_FIXTURE_PHASE=baseline
create table public.qa_signed_attendance_correction_baseline as select
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school x) school,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_membership x) school_membership,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_role x) school_role,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from role_permission x) role_permission,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from membership_role x) membership_role,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_module_setting x) school_module_setting,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from academic_year x) academic_year,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from academic_class x) academic_class,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from class_staff x) class_staff,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from student x) student,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from student_placement x) student_placement,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from guardian_relationship x) guardian_relationship,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from student_account x) student_account,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from class_attendance x where not (x.school_id,x.year_id,x.class_id,x.student_id,x.session_date)=('ab100000-0000-4000-8000-000000000001'::uuid,'af730000-0000-4000-8000-000000000003'::uuid,'af730000-0000-4000-8000-000000000004'::uuid,'af730000-0000-4000-8000-000000000006'::uuid,date '2025-07-10')) class_attendance,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from fee_plan x) fee_plan,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from fee_plan_line x) fee_plan_line,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from fee_invoice x) fee_invoice,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from fee_invoice_line x) fee_invoice_line,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from admission_case x) admission_case,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from admission_document x) admission_document,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_report_release_signal x) school_report_release_signal,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_report_signal_recipient x) school_report_signal_recipient,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from audit_event x) audits;
revoke all on table public.qa_signed_attendance_correction_baseline from public,edu_app;
\echo QA_ATTENDANCE_CORRECTION_FIXTURE_PHASE=commit
commit;
