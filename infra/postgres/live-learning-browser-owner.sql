-- Private owner comparison; no course content, account or audit details printed.
with target as (
 select * from learning_course where school_id='ab100000-0000-4000-8000-000000000001'
 and year_id='ac710000-0000-4000-8000-000000000002' and class_id='ac710000-0000-4000-8000-000000000003'
 and subject_id='ac710000-0000-4000-8000-000000000004'
 and title='Synthetic private science course' and summary='Synthetic course overview.'
 and state='ARCHIVED' and revision=4 and published_at is not null and published_at>=created_at
), lessons as (
 select l.* from learning_lesson l join target t on (l.school_id,l.course_id)=(t.school_id,t.id)
 where (l.position=1 and l.title='First synthetic reading' and l.body='Literal first reading.')
 or (l.position=2 and l.title='Second synthetic reading' and l.body='Literal second reading.')
), good_completion as (
 select d.* from learning_completion d join lessons l on (d.school_id,d.course_id,d.lesson_id)=(l.school_id,l.course_id,l.id)
 where l.position=1 and d.student_id='ac710000-0000-4000-8000-000000000005'
 and d.completed_on=(d.created_at at time zone 'Asia/Kolkata')::date
), course_audits as (
 select a.action from audit_event a join target t on (a.school_id,a.resource_id)=(t.school_id,t.id)
 where a.actor_subject=:'learning_author' and a.target_resource_id=t.class_id
 and a.action in ('learning.course.created','learning.course.published','learning.course.archived')
), lesson_audits as (
 select a.resource_id from audit_event a join lessons l on (a.school_id,a.resource_id,a.target_resource_id)=(l.school_id,l.id,l.course_id)
 where a.actor_subject=:'learning_author' and a.action='learning.lesson.created'
), completion_audit as (
 select a.id from audit_event a join good_completion d on (a.school_id,a.resource_id,a.target_resource_id)=(d.school_id,d.lesson_id,d.course_id)
 where a.actor_subject=:'learning_learner' and a.action='learning.lesson.completed'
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
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from class_attendance x) class_attendance,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from learning_quiz_attempt x) learning_quiz_attempt,
 (select count(*)-6 from audit_event) audits
)
select case when
 (select count(*) from learning_course)=1 and (select count(*) from target)=1
 and (select count(*) from learning_lesson)=2 and (select count(*) from lessons)=2
 and (select count(distinct position) from lessons)=2
 and (select count(*) from learning_completion)=1 and (select count(*) from good_completion)=1
 and (select count(*) from course_audits)=3 and (select count(distinct action) from course_audits)=3
 and (select count(*) from lesson_audits)=2 and (select count(distinct resource_id) from lesson_audits)=2
 and (select count(*) from completion_audit)=1 and (select count(*) from audit_event where action like 'learning.%')=6
 and not exists(select 1 from audit_event where actor_subject in (:'learning_peer',:'learning_foreign'))
 and (select count(*) from public.qa_signed_learning_baseline)=1
 and (select to_jsonb(x) from current_setup x)=(select to_jsonb(b) from public.qa_signed_learning_baseline b)
 then 'unchanged' else 'unexpected change' end;
