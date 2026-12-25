-- Fresh disposable school timezone witness. Owner only; no actual school or user.
\set ON_ERROR_STOP on
begin;
\echo QA_SCHOOL_TIMEZONE_FIXTURE_PHASE=fresh
create temporary table qa_timezone_signers(cedar_manager text,willow_manager text,cedar_peer text,willow_peer text);
insert into qa_timezone_signers values (:'cedar_manager',:'willow_manager',:'cedar_peer',:'willow_peer');
do $guard$
begin
 if current_user<>'edu_migrate' or current_database()<>'eduverse' or
    inet_server_addr() is null or inet_server_addr() not in ('127.0.0.1'::inet,'::1'::inet) or
    current_setting('server_version_num')::int<>170012 or
    not exists(select 1 from qa_timezone_signers where cedar_manager=cedar_manager::uuid::text
      and willow_manager=willow_manager::uuid::text and cedar_peer=cedar_peer::uuid::text and willow_peer=willow_peer::uuid::text
      and (select count(distinct v) from unnest(array[cedar_manager,willow_manager,cedar_peer,willow_peer]) as v)=4) or
    exists(select 1 from school) or exists(select 1 from school_membership) or exists(select 1 from audit_event) or
    exists(select 1 from academic_year) or exists(select 1 from school_calendar_event)
 then raise exception 'Expected fresh disposable school timezone database'; end if;
end $guard$;
\echo QA_SCHOOL_TIMEZONE_FIXTURE_PHASE=school
insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values
 ('ab100000-0000-4000-8000-000000000001','cedar-school','Cedar School','#164e63','Asia/Kolkata','en-IN',true),
 ('ab100000-0000-4000-8000-000000000002','willow-school','Willow School','#4c1d95','Europe/London','en-GB',true);
\echo QA_SCHOOL_TIMEZONE_FIXTURE_PHASE=membership
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001',:'cedar_manager'),('ab100000-0000-4000-8000-000000000001',:'cedar_peer'),
 ('ab100000-0000-4000-8000-000000000002',:'willow_manager'),('ab100000-0000-4000-8000-000000000002',:'willow_peer');
insert into school_role(school_id,id,label)
 select id,'af260000-0000-4000-8000-000000000001'::uuid,'Synthetic branding manager' from school;
insert into role_permission(school_id,role_id,permission)
 select id,'af260000-0000-4000-8000-000000000001'::uuid,'schools.brand.configure' from school;
insert into membership_role(school_id,subject,role_id) values
 ('ab100000-0000-4000-8000-000000000001',:'cedar_manager','af260000-0000-4000-8000-000000000001'),
 ('ab100000-0000-4000-8000-000000000002',:'willow_manager','af260000-0000-4000-8000-000000000001');
\echo QA_SCHOOL_TIMEZONE_FIXTURE_PHASE=calendar
-- Existing dates are canary rows only. No calculation of new dates or
-- claim about historic time displays or schedule availability.
insert into academic_year(school_id,id,label,starts_on,ends_on)
 select id,'af260000-0000-4000-8000-000000000002'::uuid,'Synthetic calendar year',
 date '2026-01-01',date '2027-12-31' from school;
insert into school_calendar_event(school_id,id,year_id,class_id,title,event_kind,starts_on,ends_on)
 select id,'af260000-0000-4000-8000-000000000003'::uuid,'af260000-0000-4000-8000-000000000002'::uuid,null,
 case when slug='cedar-school' then 'Private Cedar timezone canary' else 'Private Willow timezone canary' end,
 'EVENT',date '2026-12-28',date '2026-12-28' from school;
\echo QA_SCHOOL_TIMEZONE_FIXTURE_PHASE=baseline
create function public.qa_school_timezone_snapshot() returns jsonb language sql stable set search_path=pg_catalog,public as $snapshot$
 select jsonb_build_object(
   'school',(select jsonb_agg(case when x.slug='cedar-school' then to_jsonb(x)-'timezone'-'brand_revision' else to_jsonb(x) end order by x.id) from public.school x),
   'membership',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_membership x),
   'roles',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_role x),
   'permissions',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.role_permission x),
   'membership_roles',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.membership_role x),
   'module_settings',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_module_setting x),
   'year',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.academic_year x),
   'calendar',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_calendar_event x),
   'exam',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.exam_session x),
   'student',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.student x),
   'family',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.guardian_relationship x),
   'invites',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_member_invite x),
   'fee_plan',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.fee_plan x));
$snapshot$;
revoke all on function public.qa_school_timezone_snapshot() from public,edu_app;
create table public.qa_school_timezone_before as
 select public.qa_school_timezone_snapshot() as contents,cedar_manager from qa_timezone_signers;
revoke all on table public.qa_school_timezone_before from public,edu_app;
\echo QA_SCHOOL_TIMEZONE_FIXTURE_PHASE=commit
commit;
