-- Separate disposable original-teacher browser fixture. Never seed a real school.
-- Both identities are genuine disposable Keycloak subjects; neither has broad academic authority.
begin;
insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values
 ('ab100000-0000-4000-8000-000000000001','cedar-school','Cedar School','#164E63','Asia/Kolkata','en-IN',true),
 ('ab100000-0000-4000-8000-000000000002','willow-school','Willow School','#4C1D95','Europe/London','en-GB',true);
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'teacher_a'),
 ('ab100000-0000-4000-8000-000000000001', :'teacher_b');
insert into school_role(school_id,id,label) values
 ('ab100000-0000-4000-8000-000000000001','a1830000-0000-4000-8000-000000000001','Synthetic original lesson teacher');
insert into role_permission(school_id,role_id,permission) values
 ('ab100000-0000-4000-8000-000000000001','a1830000-0000-4000-8000-000000000001','lesson_plans.assigned');
insert into membership_role(school_id,subject,role_id) values
 ('ab100000-0000-4000-8000-000000000001', :'teacher_a','a1830000-0000-4000-8000-000000000001'),
 ('ab100000-0000-4000-8000-000000000001', :'teacher_b','a1830000-0000-4000-8000-000000000001');
insert into school_module_setting(school_id,module_key,enabled,revision) values
 ('ab100000-0000-4000-8000-000000000001','lesson_plans',true,1);
-- One database-clock sample, deliberately 7–13 days ahead to avoid same-day/start races.
create table public.qa_original_teacher_day as
with tick as (select (clock_timestamp() at time zone 'Asia/Kolkata')::date today)
select today, today+(7+(2-extract(isodow from today)::integer+7)%7) as lesson_on from tick;
revoke all on table public.qa_original_teacher_day from public,edu_app;
insert into academic_year(school_id,id,label,starts_on,ends_on)
 select school_id,year_id,label,today-60,today+60 from public.qa_original_teacher_day cross join (values
 ('ab100000-0000-4000-8000-000000000001'::uuid,'a1830000-0000-4000-8001-000000000001'::uuid,'Synthetic Teacher Year'),
 ('ab100000-0000-4000-8000-000000000002'::uuid,'a1830000-0000-4000-8001-000000000002'::uuid,'Synthetic Willow Year')
 ) as v(school_id,year_id,label);
insert into academic_term(school_id,year_id,id,label,starts_on,ends_on)
 select school_id,year_id,term_id,label,today-30,today+45 from public.qa_original_teacher_day cross join (values
 ('ab100000-0000-4000-8000-000000000001'::uuid,'a1830000-0000-4000-8001-000000000001'::uuid,'a1830000-0000-4000-8002-000000000001'::uuid,'Synthetic Teacher Term'),
 ('ab100000-0000-4000-8000-000000000002'::uuid,'a1830000-0000-4000-8001-000000000002'::uuid,'a1830000-0000-4000-8002-000000000002'::uuid,'Synthetic Willow Term')
 ) as v(school_id,year_id,term_id,label);
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','a1830000-0000-4000-8001-000000000001','a1830000-0000-4000-8003-000000000001','Synthetic Shared Teacher Class','A'),
 ('ab100000-0000-4000-8000-000000000001','a1830000-0000-4000-8001-000000000001','a1830000-0000-4000-8003-000000000003','Synthetic Unassigned Teacher Class','Z'),
 ('ab100000-0000-4000-8000-000000000002','a1830000-0000-4000-8001-000000000002','a1830000-0000-4000-8003-000000000002','Synthetic Willow Private Class','B');
insert into academic_subject(school_id,year_id,id,code,label) values
 ('ab100000-0000-4000-8000-000000000001','a1830000-0000-4000-8001-000000000001','a1830000-0000-4000-8004-000000000001','QA-ORIGINAL','Synthetic Original Patterns'),
 ('ab100000-0000-4000-8000-000000000001','a1830000-0000-4000-8001-000000000001','a1830000-0000-4000-8004-000000000002','QA-PEER','Synthetic Peer Geometry'),
 ('ab100000-0000-4000-8000-000000000002','a1830000-0000-4000-8001-000000000002','a1830000-0000-4000-8004-000000000003','QA-WILLOW','Synthetic Willow Subject');
insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values
 ('ab100000-0000-4000-8000-000000000001','a1830000-0000-4000-8001-000000000001','a1830000-0000-4000-8003-000000000001', :'teacher_a',false),
 ('ab100000-0000-4000-8000-000000000001','a1830000-0000-4000-8001-000000000001','a1830000-0000-4000-8003-000000000001', :'teacher_b',false);
insert into class_timetable_period(school_id,year_id,class_id,term_id,id,subject_id,teacher_subject,weekday,starts_minute,ends_minute) values
 ('ab100000-0000-4000-8000-000000000001','a1830000-0000-4000-8001-000000000001','a1830000-0000-4000-8003-000000000001',
  'a1830000-0000-4000-8002-000000000001','a1830000-0000-4000-8005-000000000001','a1830000-0000-4000-8004-000000000001', :'teacher_a',2,600,660),
 ('ab100000-0000-4000-8000-000000000001','a1830000-0000-4000-8001-000000000001','a1830000-0000-4000-8003-000000000001',
  'a1830000-0000-4000-8002-000000000001','a1830000-0000-4000-8005-000000000002','a1830000-0000-4000-8004-000000000002', :'teacher_b',2,660,720);
-- Owner-only evidence, never available to the runtime role. Canonical ordered
-- JSON values prove the scopes, catalogue, attendance and unrelated audit rows
-- did not change. All rows are synthetic; no raw evidence is printed.
create function public.qa_original_teacher_unchanged() returns jsonb language sql stable as $qa$
 select jsonb_build_object(
 'school',(select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text),'[]'::jsonb) from school t),
 'membership',(select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text),'[]'::jsonb) from school_membership t),
 'role',(select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text),'[]'::jsonb) from school_role t),
 'member_role',(select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text),'[]'::jsonb) from membership_role t),
 'permission',(select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text),'[]'::jsonb) from role_permission t),
 'module',(select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text),'[]'::jsonb) from school_module_setting t),
 'year',(select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text),'[]'::jsonb) from academic_year t),
 'term',(select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text),'[]'::jsonb) from academic_term t),
 'class',(select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text),'[]'::jsonb) from academic_class t),
 'subject',(select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text),'[]'::jsonb) from academic_subject t),
 'assignment',(select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text),'[]'::jsonb) from class_staff t),
 'timetable',(select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text),'[]'::jsonb) from class_timetable_period t),
 'attendance',(select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text),'[]'::jsonb) from class_attendance t),
 'substitution',(select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text),'[]'::jsonb) from school_teacher_substitution t),
 'calendar',(select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text),'[]'::jsonb) from school_calendar_event t),
 'student',(select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text),'[]'::jsonb) from student t),
 'placement',(select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text),'[]'::jsonb) from student_placement t),
 'other_audit',(select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text),'[]'::jsonb) from audit_event t
  where action<>'curriculum.lesson-plan.drafted'));
$qa$;
revoke all on function public.qa_original_teacher_unchanged() from public,edu_app;
create table public.qa_original_teacher_baseline as select public.qa_original_teacher_unchanged() as snapshot;
revoke all on table public.qa_original_teacher_baseline from public,edu_app;
-- This run starts with no draft/pointer/audit. Only the browser should create them.
do $$ begin
 if exists(select 1 from school_lesson_plan_snapshot) or exists(select 1 from school_lesson_plan_pointer)
  or exists(select 1 from audit_event where action like 'curriculum.lesson-plan.%') then
   raise exception 'Unexpected pre-existing synthetic lesson record';
 end if;
end $$;
commit;
select lesson_on::text from public.qa_original_teacher_day;
