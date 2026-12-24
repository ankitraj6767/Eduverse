-- Owner-only fresh disposable quiz browser fixture; no broad school roles.
begin;
\echo QA_QUIZ_FIXTURE_PHASE=fresh
do $qa$
begin
 if exists(select 1 from school) or exists(select 1 from learning_course) or exists(select 1 from learning_lesson)
    or exists(select 1 from learning_completion) or exists(select 1 from learning_quiz)
    or exists(select 1 from learning_quiz_question) or exists(select 1 from learning_quiz_attempt)
 then raise exception 'Expected fresh disposable quiz database'; end if;
end $qa$;
\echo QA_QUIZ_FIXTURE_PHASE=school
insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values
 ('ab100000-0000-4000-8000-000000000001','cedar-school','Cedar School','#164E63','Asia/Kolkata','en-IN',true),
 ('ab100000-0000-4000-8000-000000000002','willow-school','Willow School','#4C1D95','Europe/London','en-GB',true);
\echo QA_QUIZ_FIXTURE_PHASE=membership
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001',:'quiz_guardian'),('ab100000-0000-4000-8000-000000000001',:'quiz_learner'),('ab100000-0000-4000-8000-000000000001',:'quiz_peer'),
 ('ab100000-0000-4000-8000-000000000002',:'quiz_foreign');
insert into school_module_setting(school_id,module_key,enabled,revision)
 select id,'learning',true,1 from school;
\echo QA_QUIZ_FIXTURE_PHASE=academic
insert into academic_year(school_id,id,label,starts_on,ends_on)
 select id,'ac730000-0000-4000-8000-000000000002','Synthetic current year',
 (clock_timestamp() at time zone timezone)::date-7,(clock_timestamp() at time zone timezone)::date+7 from school;
insert into academic_class(school_id,year_id,id,label,section)
 select id,'ac730000-0000-4000-8000-000000000002','ac730000-0000-4000-8000-000000000003','Synthetic class','A' from school;
insert into academic_subject(school_id,year_id,id,code,label)
 select id,'ac730000-0000-4000-8000-000000000002','ac730000-0000-4000-8000-000000000004','SCI','Synthetic science' from school;
\echo QA_QUIZ_FIXTURE_PHASE=students
insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','ac730000-0000-4000-8000-000000000005','SYN-QUIZ-A','Synthetic quiz learner'),
 ('ab100000-0000-4000-8000-000000000001','ac730000-0000-4000-8000-000000000006','SYN-QUIZ-B','Synthetic quiz classmate'),
 ('ab100000-0000-4000-8000-000000000002','ac730000-0000-4000-8000-000000000005','SYN-QUIZ-C','Synthetic Willow learner');
insert into student_placement(school_id,year_id,student_id,class_id)
 select school_id,'ac730000-0000-4000-8000-000000000002',id,'ac730000-0000-4000-8000-000000000003' from student;
insert into student_account(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','ac730000-0000-4000-8000-000000000005',:'quiz_learner'),
 ('ab100000-0000-4000-8000-000000000001','ac730000-0000-4000-8000-000000000006',:'quiz_peer'),
 ('ab100000-0000-4000-8000-000000000002','ac730000-0000-4000-8000-000000000005',:'quiz_foreign');
insert into guardian_relationship(school_id,student_id,subject)
 values('ab100000-0000-4000-8000-000000000001','ac730000-0000-4000-8000-000000000005',:'quiz_guardian');
\echo QA_QUIZ_FIXTURE_PHASE=courses
-- Deliberately identical local course and quiz identifiers in both schools.
-- Only already-published synthetic sources; no staff authorship in this witness.
insert into learning_course(school_id,year_id,class_id,subject_id,id,title,summary,state,revision,published_at) values
 ('ab100000-0000-4000-8000-000000000001','ac730000-0000-4000-8000-000000000002','ac730000-0000-4000-8000-000000000003','ac730000-0000-4000-8000-000000000004','ac730000-0000-4000-8000-000000000008',
  'Synthetic Cedar private quiz course','Synthetic Cedar course summary.','PUBLISHED',2,clock_timestamp()),
 ('ab100000-0000-4000-8000-000000000002','ac730000-0000-4000-8000-000000000002','ac730000-0000-4000-8000-000000000003','ac730000-0000-4000-8000-000000000004','ac730000-0000-4000-8000-000000000008',
  'Synthetic Willow independent course','Synthetic Willow course summary.','PUBLISHED',2,clock_timestamp());
insert into learning_lesson(school_id,course_id,id,position,title,body) values
 ('ab100000-0000-4000-8000-000000000001','ac730000-0000-4000-8000-000000000008','ac730000-0000-4000-8000-000000000009',1,'Synthetic Cedar reading','Synthetic Cedar reading body.'),
 ('ab100000-0000-4000-8000-000000000002','ac730000-0000-4000-8000-000000000008','ac730000-0000-4000-8000-000000000009',1,'Synthetic Willow reading','Synthetic Willow reading body.');
\echo QA_QUIZ_FIXTURE_PHASE=quizzes
insert into learning_quiz(school_id,course_id,id,title,state,revision) values
 ('ab100000-0000-4000-8000-000000000001','ac730000-0000-4000-8000-000000000008','ac730000-0000-4000-8000-000000000010','Synthetic Cedar published quiz','PUBLISHED',3),
 ('ab100000-0000-4000-8000-000000000002','ac730000-0000-4000-8000-000000000008','ac730000-0000-4000-8000-000000000010','Synthetic Willow independent quiz','PUBLISHED',2);
insert into learning_quiz_question(school_id,course_id,quiz_id,id,position,prompt,choices,correct_index) values
 ('ab100000-0000-4000-8000-000000000001','ac730000-0000-4000-8000-000000000008','ac730000-0000-4000-8000-000000000010','ac730000-0000-4000-8000-000000000011',1,'Cedar synthetic question one?','["Cedar choice one A","Cedar choice one B"]'::jsonb,1),
 ('ab100000-0000-4000-8000-000000000001','ac730000-0000-4000-8000-000000000008','ac730000-0000-4000-8000-000000000010','ac730000-0000-4000-8000-000000000012',2,'Cedar synthetic question two?','["Cedar choice two C","Cedar choice two D"]'::jsonb,0),
 ('ab100000-0000-4000-8000-000000000002','ac730000-0000-4000-8000-000000000008','ac730000-0000-4000-8000-000000000010','ac730000-0000-4000-8000-000000000011',1,'Willow independent question?','["Willow choice A","Willow choice B"]'::jsonb,0);
\echo QA_QUIZ_FIXTURE_PHASE=baseline
create table public.qa_signed_quiz_baseline as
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
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from guardian_relationship x) guardian_relationship,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from class_attendance x) class_attendance,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from learning_course x) learning_course,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from learning_lesson x) learning_lesson,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from learning_quiz x) learning_quiz,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from learning_quiz_question x) learning_quiz_question,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from learning_completion x) learning_completion,
 (select count(*) from audit_event) audits;
revoke all on table public.qa_signed_quiz_baseline from public,edu_app;
\echo QA_QUIZ_FIXTURE_PHASE=commit
commit;
