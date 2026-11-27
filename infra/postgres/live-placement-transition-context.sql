-- Apply only in fresh disposable V115+ after demo-school.sql and unchanged
-- live-placement-provenance.sql (seed only, not its test or owner audit).
-- Five genuine synthetic UUID subjects are exactly the same for both seeds.
-- The only real signed write after this setup is genuine V24 promotion (plus
-- the separate operator feature opt-in). Final protected owner function below.
begin;
create table public.qa_v115_actors(actor text primary key,subject text not null unique);
insert into public.qa_v115_actors values
 ('review',(:'registrar_subject')::uuid::text), ('promote',(:'reviewer_subject')::uuid::text),
 ('partial',(:'publisher_subject')::uuid::text), ('family',(:'guardian_subject')::uuid::text),
 ('learner',(:'student_subject')::uuid::text);
revoke all on table public.qa_v115_actors from public,edu_app;

-- A separate role supplies only the new gate. Publisher still lacks the
-- independently required academics.manage permission. No preview role in Willow.
insert into school_role(school_id,id,label) values
 ('ab100000-0000-4000-8000-000000000001','ae150000-0000-4000-8010-000000000001','Synthetic exact transition context reviewer');
insert into role_permission(school_id,role_id,permission) values
 ('ab100000-0000-4000-8000-000000000001','ae150000-0000-4000-8010-000000000001','placement_lifecycle.preview');
insert into membership_role(school_id,subject,role_id)
 select 'ab100000-0000-4000-8000-000000000001',subject,'ae150000-0000-4000-8010-000000000001'
 from public.qa_v115_actors where actor in ('review','partial');

do $qa$
declare
 cedar constant uuid:='ab100000-0000-4000-8000-000000000001';
 source_year constant uuid:='ad860000-0000-4000-8002-000000000001';
 next_year constant uuid:='ad860000-0000-4000-8002-000000000002';
 school_wall timestamp;
 source_end date;
 changed integer;
begin
 if exists(select 1 from student_promotion) or (select count(*) from student_placement)<>3
   or (select count(*) from audit_event)<>1 or
   exists(select 1 from school_module_setting where module_key='placement_lifecycle') or
   (select default_enabled from school_module_catalog where module_key='placement_lifecycle') is distinct from false then
   raise exception 'Expected only the untouched V86 seed and default-off V115.';
 end if;
 select clock_timestamp() at time zone timezone into strict school_wall
  from school where id=cedar and timezone='Asia/Kolkata' and active;
 select ends_on into strict source_end from academic_year where school_id=cedar and id=source_year;
 if school_wall::time not between time '00:10' and time '23:50' or school_wall::date<=source_end then
  raise exception 'Run this fixture away from school-local midnight and after the old source ends.';
 end if;

 -- Update this exact unused successor's fixture calendar only, before its
 -- owner baseline. Do not alter any original configured/class/attendance row.
 update academic_year set starts_on=school_wall::date,ends_on=school_wall::date+40
  where school_id=cedar and id=next_year and starts_on=date '2025-01-01';
 get diagnostics changed=row_count;
 if changed<>1 then raise exception 'Expected the exact unused V86 target year.'; end if;
end $qa$;
-- Independent direct-current comparison. It uses the other already placed
-- synthetic learner; it does not manufacture a promotion for the subject.
insert into student_placement(school_id,year_id,class_id,student_id)
values ('ab100000-0000-4000-8000-000000000001','ad860000-0000-4000-8002-000000000002',
 'ad860000-0000-4000-8003-000000000002','ad860000-0000-4000-8001-000000000002');

create function public.qa_v115_transition_controls() returns jsonb language sql stable as $qa$
 select public.qa_v86_catalog_snapshot() || jsonb_build_object(
  'school',(select jsonb_agg(to_jsonb(s) order by id) from school s),
  'membership',(select jsonb_agg(to_jsonb(s) order by school_id,subject) from school_membership s),
  'roles',(select jsonb_agg(to_jsonb(s) order by school_id,id) from school_role s),
  'rolePermissions',(select jsonb_agg(to_jsonb(s) order by school_id,role_id,permission) from role_permission s),
  'roleAssignments',(select jsonb_agg(to_jsonb(s) order by school_id,subject,role_id) from membership_role s),
  'otherModules',(select jsonb_agg(to_jsonb(s) order by school_id,module_key)
    from school_module_setting s where module_key<>'placement_lifecycle'),
  'otherPlacements',(select jsonb_agg(to_jsonb(s) order by school_id,year_id,student_id) from student_placement s
    where (s.school_id,s.year_id,s.class_id,s.student_id)<>('ab100000-0000-4000-8000-000000000001',
      'ad860000-0000-4000-8002-000000000002','ad860000-0000-4000-8003-000000000002',
      'ad860000-0000-4000-8001-000000000001')),
  'feeReceipts',(select jsonb_agg(to_jsonb(s) order by to_jsonb(s)::text) from fee_recorded_payment s),
  'feeReversals',(select jsonb_agg(to_jsonb(s) order by to_jsonb(s)::text) from fee_recorded_payment_reversal s)
 );
$qa$;
revoke all on function public.qa_v115_transition_controls() from public,edu_app;
create table public.qa_v115_transition_before as select public.qa_v115_transition_controls() contents;
create table public.qa_v115_audit_before as select * from audit_event;
revoke all on table public.qa_v115_transition_before,public.qa_v115_audit_before from public,edu_app;

create function public.qa_v115_transition_context_audit() returns text language sql stable as $qa$
with exact as (
 select 'ab100000-0000-4000-8000-000000000001'::uuid cedar,
        'ad860000-0000-4000-8002-000000000001'::uuid source_year,
        'ad860000-0000-4000-8002-000000000002'::uuid target_year,
        'ad860000-0000-4000-8003-000000000002'::uuid target_class,
        'ad860000-0000-4000-8001-000000000001'::uuid learner,
        (select subject from public.qa_v115_actors where actor='review') reviewer,
        (select subject from public.qa_v115_actors where actor='promote') promoter
), wanted as (
 select v.school_id,v.actor_subject,v.action,v.resource_id,v.target_resource_id
 from exact e cross join lateral (values
  (e.cedar,e.reviewer,'school.module.placement_lifecycle.enabled',e.cedar,null::uuid),
  (e.cedar,e.promoter,'academic.student.placed',e.learner,e.target_class),
  (e.cedar,e.promoter,'academic.student.promoted',e.learner,e.target_class)
 ) v(school_id,actor_subject,action,resource_id,target_resource_id)
), seen as (
 select a.school_id,a.actor_subject,a.action,a.resource_id,a.target_resource_id
 from audit_event a where not exists(select 1 from public.qa_v115_audit_before b where b.id=a.id)
)
select case when (select contents from public.qa_v115_transition_before)=public.qa_v115_transition_controls()
 and not exists(select * from public.qa_v115_audit_before except all select * from audit_event)
 and (select count(*) from seen)=3
 and not exists((select * from wanted except all select * from seen) union all
                (select * from seen except all select * from wanted))
 and not exists(select 1 from audit_event where target_subject is not null
   or attendance_session_date is not null or student_record_revision is not null)
 and (select count(*) from student_placement)=5
 and (select count(*) from student_promotion)=1
 and exists(select 1 from exact e
   join student_placement p on (p.school_id,p.year_id,p.class_id,p.student_id)=(e.cedar,e.target_year,e.target_class,e.learner)
   join student_promotion r on (r.school_id,r.student_id,r.source_year_id,r.target_year_id,r.target_class_id)=
     (e.cedar,e.learner,e.source_year,e.target_year,e.target_class) and r.promoted_at>=p.placed_at)
 and (select count(*) from school_module_setting where module_key='placement_lifecycle')=1
 and exists(select 1 from exact e join school_module_setting m on m.school_id=e.cedar
   where m.module_key='placement_lifecycle' and m.enabled and m.revision=1)
 then 'unchanged' else 'unexpected change' end;
$qa$;
revoke all on function public.qa_v115_transition_context_audit() from public,edu_app;
commit;
