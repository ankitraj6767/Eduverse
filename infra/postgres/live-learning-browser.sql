-- Owner-only fresh disposable learning browser fixture. No demo registrar grant.
begin;
do $qa$
begin
 if exists(select 1 from school) or exists(select 1 from learning_course) or exists(select 1 from learning_lesson) or exists(select 1 from learning_completion) then
  raise exception 'Expected a fresh disposable learning database';
 end if;
end $qa$;
insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values
 ('ab100000-0000-4000-8000-000000000001','cedar-school','Cedar School','#164E63','Asia/Kolkata','en-IN',true),
 ('ab100000-0000-4000-8000-000000000002','willow-school','Willow School','#4C1D95','Europe/London','en-GB',true);
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001',:'learning_author'),
 ('ab100000-0000-4000-8000-000000000001',:'learning_learner'),
 ('ab100000-0000-4000-8000-000000000001',:'learning_peer'),
 ('ab100000-0000-4000-8000-000000000002',:'learning_foreign');
insert into school_role(school_id,id,label) values
 ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000001','Synthetic assigned course author');
insert into role_permission(school_id,role_id,permission) values
 ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000001','learning.courses.manage');
insert into membership_role(school_id,subject,role_id) values
 ('ab100000-0000-4000-8000-000000000001',:'learning_author','ac710000-0000-4000-8000-000000000001');
insert into school_module_setting(school_id,module_key,enabled,revision)
 select id,'learning',true,1 from school;
insert into academic_year(school_id,id,label,starts_on,ends_on)
 select id,'ac710000-0000-4000-8000-000000000002','Synthetic current year',
 (clock_timestamp() at time zone timezone)::date-7,(clock_timestamp() at time zone timezone)::date+7 from school;
insert into academic_class(school_id,year_id,id,label,section)
 select id,'ac710000-0000-4000-8000-000000000002','ac710000-0000-4000-8000-000000000003','Synthetic class','A' from school;
insert into academic_subject(school_id,year_id,id,code,label)
 select id,'ac710000-0000-4000-8000-000000000002','ac710000-0000-4000-8000-000000000004','SCI','Synthetic science' from school;
insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values
 ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000002','ac710000-0000-4000-8000-000000000003',:'learning_author',false);
insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000005','SYN-LEARNER-A','Synthetic learner A'),
 ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000006','SYN-LEARNER-B','Synthetic learner B'),
 ('ab100000-0000-4000-8000-000000000002','ac710000-0000-4000-8000-000000000007','SYN-LEARNER-C','Synthetic learner C');
insert into student_placement(school_id,year_id,student_id,class_id)
 select school_id,'ac710000-0000-4000-8000-000000000002',id,'ac710000-0000-4000-8000-000000000003' from student;
insert into student_account(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000005',:'learning_learner'),
 ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000006',:'learning_peer'),
 ('ab100000-0000-4000-8000-000000000002','ac710000-0000-4000-8000-000000000007',:'learning_foreign');
-- No courses, lessons or completions seeded. Exact protected setup comparison.
create table public.qa_signed_learning_baseline as
 select
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school x) school,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_membership x) school_membership,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_role x) school_role,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from role_permission x) role_permission,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from membership_role x) membership_role,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_module_setting x) school_module_setting,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from academic_year x) academic_year,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from academic_class x) academic_class,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from academic_subject x) academic_subject,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from class_staff x) class_staff,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from student x) student,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from student_placement x) student_placement,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from student_account x) student_account,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from class_attendance x) class_attendance,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from learning_quiz_attempt x) learning_quiz_attempt,
 (select count(*) from audit_event) audits;
revoke all on table public.qa_signed_learning_baseline from public,edu_app;
commit;
