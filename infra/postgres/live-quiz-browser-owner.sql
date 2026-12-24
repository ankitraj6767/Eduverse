-- Private owner comparison; no answers, IDs, actors or rows returned.
with exact_attempt as (
 select * from learning_quiz_attempt
 where school_id='ab100000-0000-4000-8000-000000000001' and course_id='ac730000-0000-4000-8000-000000000008'
 and quiz_id='ac730000-0000-4000-8000-000000000010' and student_id='ac730000-0000-4000-8000-000000000005'
 and score=1 and total=2 and operation_id<>'00000000-0000-0000-0000-000000000000'
 and id<>'00000000-0000-0000-0000-000000000000'
 and answers=jsonb_build_object('ac730000-0000-4000-8000-000000000011',1,'ac730000-0000-4000-8000-000000000012',1)
), exact_audit as (
 select a.id from audit_event a join exact_attempt p on
  (a.school_id,a.resource_id,a.target_resource_id)=(p.school_id,p.id,p.quiz_id)
 where a.actor_subject=:'quiz_learner' and a.action='learning.quiz.attempt.submitted'
), current_setup as (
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
 (select count(*)-1 from audit_event) audits
)
select case when
 (select count(*) from learning_quiz_attempt)=1 and (select count(*) from exact_attempt)=1
 and (select count(*) from exact_audit)=1
 and (select count(*) from audit_event where action='learning.quiz.attempt.submitted')=1
 and not exists(select 1 from audit_event where actor_subject in (:'quiz_guardian',:'quiz_peer',:'quiz_foreign'))
 and (select count(*) from public.qa_signed_quiz_baseline)=1
 and (select to_jsonb(x) from current_setup x)=(select to_jsonb(b) from public.qa_signed_quiz_baseline b)
 then 'unchanged' else 'unexpected change' end;
