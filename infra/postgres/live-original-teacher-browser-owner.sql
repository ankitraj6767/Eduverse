-- Exact post-browser owner evidence for two revisions and no unrelated change.
with desired as (
 select s.* from school_lesson_plan_snapshot s cross join public.qa_original_teacher_day d
 where (s.school_id,s.year_id,s.class_id,s.term_id,s.period_id)=
 ('ab100000-0000-4000-8000-000000000001','a1830000-0000-4000-8001-000000000001','a1830000-0000-4000-8003-000000000001',
  'a1830000-0000-4000-8002-000000000001','a1830000-0000-4000-8005-000000000001')
 and s.lesson_on=d.lesson_on and s.author_subject=:'teacher_a'
 and s.planned_timezone='Asia/Kolkata' and (s.starts_at at time zone s.planned_timezone)::time=time '10:00'
 and (s.ends_at at time zone s.planned_timezone)::time=time '11:00'
 and (s.observed_at at time zone s.planned_timezone)::date=s.planned_on
 and s.observed_at<s.starts_at
 and extract(isodow from s.lesson_on)=2
 and ((s.revision=1 and s.objective='Compare repeating patterns' and s.activities='["Sort three patterns"]'::jsonb and s.wrap_up is null)
  or (s.revision=2 and s.objective='Explain growing patterns' and s.activities='["Compare two patterns"]'::jsonb and s.wrap_up='Describe the rule'))
), valid_audit as (
 select x.id from desired x where (select count(*) from audit_event a where
  (a.school_id,a.actor_subject,a.resource_id,a.target_resource_id)=(x.school_id,x.author_subject,x.id,x.period_id)
  and a.action='curriculum.lesson-plan.drafted' and a.target_subject is null)=1
)
select case when (select count(*) from school_lesson_plan_snapshot)=2
 and (select count(*) from desired)=2
 and (select count(distinct id) from desired)=2
 and (select count(*) from valid_audit)=2
 and (select count(*) from audit_event where action like 'curriculum.lesson-plan.%')=2
 and (select count(*) from school_lesson_plan_pointer)=1
 and (select count(*) from school_lesson_plan_pointer p join desired s
  on (p.school_id,p.year_id,p.class_id,p.term_id,p.period_id,p.lesson_on,p.revision,p.snapshot_id)=
     (s.school_id,s.year_id,s.class_id,s.term_id,s.period_id,s.lesson_on,s.revision,s.id)
  where s.revision=2)=1
 and (select snapshot from public.qa_original_teacher_baseline)=public.qa_original_teacher_unchanged()
 and not has_table_privilege('edu_app','school_lesson_plan_snapshot','UPDATE,DELETE')
 and not has_table_privilege('edu_app','public.qa_original_teacher_baseline','SELECT')
 and not has_function_privilege('edu_app','public.qa_original_teacher_unchanged()','EXECUTE')
 then 'unchanged' else 'unexpected change' end;
