-- V83+ signed exact lesson plans, only on a fresh local disposable synthetic database.
-- After demo-school.sql, bind registrar_subject, reviewer_subject, publisher_subject,
-- guardian_subject and student_subject from live-report-card-fixtures.py.
--   EDUVERSE_SMOKE_LESSON_PLANS_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-lesson-plans-live/exact-occurrence.test.mjs
-- Then select public.qa_v83_lesson_plans_audit() as disposable owner; expect 'unchanged'.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'publisher_subject');
create temporary table qa_lesson_roles(role_id uuid,label varchar(100),subject varchar(255),permissions text[]) on commit drop;
insert into qa_lesson_roles values
 ('ad830000-0000-4000-8000-000000000001','Synthetic Academic Draft and Calendar Operator', :'registrar_subject',
   array['schools.modules.manage','academics.read','academics.manage','academics.class-staff.manage','calendar.manage','lesson_plans.draft',
         'timetable_substitutions.draft','timetable_substitutions.read']),
 ('ad830000-0000-4000-8000-000000000002','Synthetic Original Assigned Planner', :'reviewer_subject',array['lesson_plans.assigned']),
 ('ad830000-0000-4000-8000-000000000003','Synthetic Dual-scope Read-only Planner and Cover Publisher', :'publisher_subject',
   array['academics.read','lesson_plans.read','lesson_plans.assigned','timetable_substitutions.publish','timetable_substitutions.read']),
 ('ad830000-0000-4000-8000-000000000004','Synthetic Cover Planner Grant', :'guardian_subject',
   array['timetable_substitutions.cover','lesson_plans.assigned']);
insert into school_role(school_id,id,label)
select m.school_id,f.role_id,f.label from qa_lesson_roles f join school_membership m on m.subject=f.subject;
insert into role_permission(school_id,role_id,permission)
select r.school_id,r.id,p.permission from school_role r join qa_lesson_roles f on r.id=f.role_id
cross join lateral unnest(f.permissions) p(permission);
insert into membership_role(school_id,subject,role_id)
select r.school_id,f.subject,r.id from school_role r join qa_lesson_roles f on r.id=f.role_id;

insert into academic_year(school_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad830000-0000-4000-8001-000000000001','QA Lesson Year',current_date-80,current_date+80),
 ('ab100000-0000-4000-8000-000000000002','ad830000-0000-4000-8001-000000000002','QA Other Lesson Year',current_date-80,current_date+80);
insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad830000-0000-4000-8001-000000000001','ad830000-0000-4000-8002-000000000001',
  'QA Lesson Term',current_date-60,current_date+60),
 ('ab100000-0000-4000-8000-000000000002','ad830000-0000-4000-8001-000000000002','ad830000-0000-4000-8002-000000000002',
  'QA Other Lesson Term',current_date-60,current_date+60);
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','ad830000-0000-4000-8001-000000000001','ad830000-0000-4000-8003-000000000001','QA Lesson Class','A'),
 ('ab100000-0000-4000-8000-000000000001','ad830000-0000-4000-8001-000000000001','ad830000-0000-4000-8003-000000000003','QA Other Class','Z'),
 ('ab100000-0000-4000-8000-000000000002','ad830000-0000-4000-8001-000000000002','ad830000-0000-4000-8003-000000000002','QA Other School Class','B');
insert into academic_subject(school_id,year_id,id,code,label) values
 ('ab100000-0000-4000-8000-000000000001','ad830000-0000-4000-8001-000000000001','ad830000-0000-4000-8004-000000000001','QA-PATTERN','QA Patterns'),
 ('ab100000-0000-4000-8000-000000000002','ad830000-0000-4000-8001-000000000002','ad830000-0000-4000-8004-000000000002','QA-FORM','QA Forms');
insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values
 ('ab100000-0000-4000-8000-000000000001','ad830000-0000-4000-8001-000000000001','ad830000-0000-4000-8003-000000000001', :'reviewer_subject',false),
 ('ab100000-0000-4000-8000-000000000001','ad830000-0000-4000-8001-000000000001','ad830000-0000-4000-8003-000000000001', :'guardian_subject',false),
 ('ab100000-0000-4000-8000-000000000001','ad830000-0000-4000-8001-000000000001','ad830000-0000-4000-8003-000000000001', :'student_subject',false),
 ('ab100000-0000-4000-8000-000000000002','ad830000-0000-4000-8001-000000000002','ad830000-0000-4000-8003-000000000002', :'publisher_subject',false);
insert into class_timetable_period(school_id,year_id,class_id,term_id,id,subject_id,teacher_subject,weekday,starts_minute,ends_minute) values
 ('ab100000-0000-4000-8000-000000000001','ad830000-0000-4000-8001-000000000001','ad830000-0000-4000-8003-000000000001',
   'ad830000-0000-4000-8002-000000000001','ad830000-0000-4000-8005-000000000001','ad830000-0000-4000-8004-000000000001',
   :'reviewer_subject',2,600,660),
 ('ab100000-0000-4000-8000-000000000001','ad830000-0000-4000-8001-000000000001','ad830000-0000-4000-8003-000000000001',
   'ad830000-0000-4000-8002-000000000001','ad830000-0000-4000-8005-000000000003','ad830000-0000-4000-8004-000000000001',
   :'student_subject',2,660,720),
 ('ab100000-0000-4000-8000-000000000002','ad830000-0000-4000-8001-000000000002','ad830000-0000-4000-8003-000000000002',
   'ad830000-0000-4000-8002-000000000002','ad830000-0000-4000-8005-000000000002','ad830000-0000-4000-8004-000000000002',
   :'publisher_subject',2,780,840);

create table public.qa_v83_base_timetable as
select jsonb_agg(to_jsonb(p) order by school_id,id) rows from class_timetable_period p;
revoke all on table public.qa_v83_base_timetable from public,edu_app;

create function public.qa_v83_lesson_plans_audit() returns text language sql stable as $qa$
 with selected as (
  select min(lesson_on) as first_day from school_lesson_plan_snapshot
 ), snapshots as (
  select s.*, s.lesson_on-d.first_day as day_delta from school_lesson_plan_snapshot s
   join membership_role a on (s.school_id,s.author_subject)=(a.school_id,a.subject) cross join selected d
   where (s.school_id,s.year_id,s.class_id,s.term_id,s.period_id)
     =('ab100000-0000-4000-8000-000000000001','ad830000-0000-4000-8001-000000000001','ad830000-0000-4000-8003-000000000001',
       'ad830000-0000-4000-8002-000000000001','ad830000-0000-4000-8005-000000000001')
     and s.planned_timezone='Asia/Kolkata' and (s.starts_at at time zone s.planned_timezone)::time=time '10:00'
     and (s.ends_at at time zone s.planned_timezone)::time=time '11:00' and extract(isodow from s.lesson_on)=2
     and ((s.lesson_on=d.first_day and s.revision=1 and s.objective='Compare café patterns'
        and s.activities='["Sort by groups","Sketch a repeating pattern"]'::jsonb and s.wrap_up is null
        and a.role_id='ad830000-0000-4000-8000-000000000002')
       or (s.lesson_on=d.first_day and s.revision=2 and s.objective='Explain increasing patterns'
        and s.activities='["Compare two examples"]'::jsonb and s.wrap_up='Summarize the rule'
        and a.role_id='ad830000-0000-4000-8000-000000000002')
       or (s.lesson_on=d.first_day+7 and s.revision=1 and s.objective='Compare consecutive examples'
        and s.activities='["Identify the rule"]'::jsonb and s.wrap_up is null and a.role_id='ad830000-0000-4000-8000-000000000001'))
 )
 select case when (select count(*) from school_lesson_plan_snapshot)=3 and (select count(*) from snapshots)=3
  and (select count(*) from school_lesson_plan_pointer)=2
  and (select count(*) from school_lesson_plan_pointer p join snapshots s
       on (p.school_id,p.lesson_on,p.revision,p.snapshot_id)=(s.school_id,s.lesson_on,s.revision,s.id)
       where (s.day_delta,s.revision) in ((0,2),(7,1)))=2
  and (select count(*) from audit_event where action like 'curriculum.lesson-plan.%')=3
  and not exists (select 1 from snapshots s where (select count(*) from audit_event a
       where (a.school_id,a.actor_subject,a.resource_id,a.target_resource_id)=(s.school_id,s.author_subject,s.id,s.period_id)
        and a.action='curriculum.lesson-plan.drafted' and a.target_subject is null)<>1)
  and (select rows from public.qa_v83_base_timetable)=(select jsonb_agg(to_jsonb(p) order by school_id,id) from class_timetable_period p)
  and (select count(*) from school_teacher_substitution)=1
  and (select count(*) from school_teacher_substitution where state='ASSIGNED' and revision=1 and author_subject<>publisher_subject
       and cover_on=(select first_day from selected) and period_id='ad830000-0000-4000-8005-000000000001')=1
  and (select count(*) from school_calendar_event)=1
  and (select count(*) from school_calendar_event e cross join selected d
       where (e.school_id,e.year_id,e.class_id)=('ab100000-0000-4000-8000-000000000001','ad830000-0000-4000-8001-000000000001',
         'ad830000-0000-4000-8003-000000000001')
       and (e.starts_on,e.ends_on,e.event_kind,e.state,e.revision)=(d.first_day,d.first_day,'CLOSURE','PUBLISHED',1))=1
  and (select count(*) from class_staff)=3
  and (select count(*) from audit_event a join snapshots s
     on (a.school_id,a.target_subject,a.resource_id)=(s.school_id,s.author_subject,s.class_id)
     where a.action='academic.class-staff.revoked' and s.day_delta=0 and s.revision=1)=1
  and not exists(select 1 from class_attendance) and not exists(select 1 from student) and not exists(select 1 from student_placement)
  and not exists(select 1 from audit_event where action like 'academic.attendance.%' or action like 'academic.timetable.%')
  and not has_table_privilege('edu_app','school_lesson_plan_snapshot','UPDATE,DELETE')
  then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v83_lesson_plans_audit() from public,edu_app;
commit;
