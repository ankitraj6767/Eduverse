-- Run only on a fresh isolated synthetic V114+ DB as migration owner.
-- Seed demo-school.sql, then exact live-custom-transport-supervisor.sql
-- (seed only, never run its signed test or original owner verdict here).
-- Seed this file with the same five actor UUID vars. Run signed phase before,
-- SELECT public.qa_v114_rotate_fixture_target() -> rotated, then signed phase
-- after. No real admin API performs the fixture activity transition.
-- Last: SELECT public.qa_v114_campus_epoch_audit() -> unchanged.
begin;
create table public.qa_v114_actors(actor text primary key,subject text not null unique);
insert into public.qa_v114_actors values
 ('admin',(:'registrar_subject')::uuid::text), ('target',(:'reviewer_subject')::uuid::text),
 ('broad',(:'publisher_subject')::uuid::text), ('foreign',(:'guardian_subject')::uuid::text),
 ('other',(:'student_subject')::uuid::text);
revoke all on table public.qa_v114_actors from public,edu_app;
create temporary table qa_v114_rights(school_id uuid,role_id uuid,actor text,permission text) on commit drop;
insert into qa_v114_rights values
 ('ab100000-0000-4000-8000-000000000001','ae140000-0000-4000-8020-000000000001','admin','schools.modules.manage'),
 ('ab100000-0000-4000-8000-000000000001','ae140000-0000-4000-8020-000000000001','admin','campus_access.grants.manage'),
 ('ab100000-0000-4000-8000-000000000002','ae140000-0000-4000-8020-000000000002','admin','schools.modules.manage'),
 ('ab100000-0000-4000-8000-000000000002','ae140000-0000-4000-8020-000000000002','admin','campus_access.grants.manage'),
 ('ab100000-0000-4000-8000-000000000001','ae140000-0000-4000-8020-000000000003','target','campus_access.assigned.read'),
 ('ab100000-0000-4000-8000-000000000001','ae140000-0000-4000-8020-000000000003','target','campuses.directory.read'),
 ('ab100000-0000-4000-8000-000000000002','ae140000-0000-4000-8020-000000000004','target','campus_access.assigned.read'),
 ('ab100000-0000-4000-8000-000000000001','ae140000-0000-4000-8020-000000000005','broad','campuses.directory.read'),
 ('ab100000-0000-4000-8000-000000000002','ae140000-0000-4000-8020-000000000006','foreign','campus_access.assigned.read'),
 ('ab100000-0000-4000-8000-000000000001','ae140000-0000-4000-8020-000000000007','other','campus_access.assigned.read');
insert into school_membership(school_id,subject)
 select distinct school_id,subject from qa_v114_rights join public.qa_v114_actors using(actor) on conflict do nothing;
insert into school_role(school_id,id,label)
 select distinct school_id,role_id,'Synthetic V114 '||actor from qa_v114_rights;
insert into role_permission(school_id,role_id,permission)
 select school_id,role_id,permission from qa_v114_rights;
insert into membership_role(school_id,subject,role_id)
 select distinct school_id,subject,role_id from qa_v114_rights join public.qa_v114_actors using(actor);
insert into school_campus(school_id,id,code,label) values
 ('ab100000-0000-4000-8000-000000000001','ae140000-0000-4000-8000-000000000001','HALL_EPOCH','Epoch Hall'),
 ('ab100000-0000-4000-8000-000000000001','ae140000-0000-4000-8000-000000000002','HALL_PEER','Peer Hall'),
 ('ab100000-0000-4000-8000-000000000002','ae140000-0000-4000-8000-000000000003','HALL_EPOCH','Willow Hall');
do $qa$
begin
 if exists(select 1 from audit_event) or exists(select 1 from school_campus_access_grant)
    or exists(select 1 from school_membership where campus_access_generation is not null)
    or exists(select 1 from school_module_setting where module_key in ('campuses','campus_access'))
    or (select count(*) from school_module_catalog where module_key in ('campuses','campus_access') and not default_enabled)<>2 then
   raise exception 'Expected a fresh, default-off synthetic membership fixture';
 end if;
end $qa$;

create function public.qa_v114_controls() returns jsonb language sql stable as $qa$
 select (public.qa_custom_transport_protected()-array['settings','memberships']::text[]) || jsonb_build_object(
    'otherModules',(select jsonb_agg(to_jsonb(t) order by school_id,module_key)
      from school_module_setting t where module_key not in ('campuses','campus_access')),
    'membershipStable',(select jsonb_agg(to_jsonb(t)-'campus_access_generation' order by school_id,subject) from school_membership t),
    'campuses',(select jsonb_agg(to_jsonb(t) order by school_id,id) from school_campus t),
    'invites',(select jsonb_agg(to_jsonb(t) order by school_id,id) from school_member_invite t),
    'familyLinks',(select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from guardian_relationship t));
$qa$;
revoke all on function public.qa_v114_controls() from public,edu_app;
create table public.qa_v114_before as select public.qa_v114_controls() contents;
revoke all on table public.qa_v114_before from public,edu_app;

create table public.qa_v114_rotation(phase integer primary key check(phase=1),old_epoch uuid,inactive_epoch uuid not null,new_epoch uuid not null);
revoke all on table public.qa_v114_rotation from public,edu_app;
create function public.qa_v114_rotate_fixture_target() returns text language plpgsql as $qa$
declare
 tenant constant uuid:='ab100000-0000-4000-8000-000000000001';
 picked constant uuid:='ae140000-0000-4000-8000-000000000001';
 target_member text:=(select subject from public.qa_v114_actors where actor='target');
 initial_epoch uuid;
 inactive_epoch uuid;
 restored_epoch uuid;
begin
 if exists(select 1 from public.qa_v114_rotation)
    or (select count(*) from school_campus_access_grant)<>1
    or (select count(*) from audit_event)<>5
    or not exists(select 1 from school_campus_access_grant g
       where g.school_id=tenant and g.campus_id=picked and g.id='ae140000-0000-4000-8010-000000000001'
       and g.subject=target_member and g.revoked_at is null
       and g.membership_generation='00000000-0000-0000-0000-000000000000') then
   raise exception 'Expected only the exact prior signed activity before synthetic rotation';
 end if;
 select campus_access_generation into strict initial_epoch from school_membership
  where school_id=tenant and subject=target_member and active for update;
 if initial_epoch is not null then raise exception 'Fixture target had already rotated'; end if;
 update school_membership set active=false where school_id=tenant and subject=target_member and active
  returning campus_access_generation into strict inactive_epoch;
 update school_membership set active=true where school_id=tenant and subject=target_member and not active
  returning campus_access_generation into strict restored_epoch;
 if inactive_epoch is null or restored_epoch is null or restored_epoch=inactive_epoch
    or restored_epoch='00000000-0000-0000-0000-000000000000' then
   raise exception 'Expected two independent opaque epochs for the exact target';
 end if;
 insert into public.qa_v114_rotation values (1,initial_epoch,inactive_epoch,restored_epoch);
 return 'rotated';
end
$qa$;
revoke all on function public.qa_v114_rotate_fixture_target() from public,edu_app;

create function public.qa_v114_campus_epoch_audit() returns text language sql stable as $qa$
 with a as (
  select 'ab100000-0000-4000-8000-000000000001'::uuid cedar,
         'ab100000-0000-4000-8000-000000000002'::uuid willow,
         'ae140000-0000-4000-8000-000000000001'::uuid campus,
         'ae140000-0000-4000-8010-000000000001'::uuid old_id,
         'ae140000-0000-4000-8010-000000000003'::uuid new_id,
         (select subject from public.qa_v114_actors where actor='admin') admin,
         (select subject from public.qa_v114_actors where actor='target') target
 ), wanted as (
  select v.school_id,a.admin actor_subject,v.action,v.resource_id,v.target_resource_id
   from a cross join lateral (values
    (a.cedar,'school.module.campuses.enabled',a.cedar,null::uuid),
    (a.cedar,'school.module.campus_access.enabled',a.cedar,null::uuid),
    (a.willow,'school.module.campuses.enabled',a.willow,null::uuid),
    (a.willow,'school.module.campus_access.enabled',a.willow,null::uuid),
    (a.cedar,'campus.access.granted',a.old_id,a.campus),
    (a.cedar,'campus.access.granted',a.new_id,a.campus),
    (a.cedar,'campus.access.revoked',a.new_id,a.campus)
   ) v(school_id,action,resource_id,target_resource_id)
 ), seen as (
  select school_id,actor_subject,action,resource_id,target_resource_id from audit_event
 )
 select case when (select contents from public.qa_v114_before)=public.qa_v114_controls()
 and (select count(*) from public.qa_v114_rotation)=1
 and (select count(*) from school_membership where campus_access_generation is not null)=1
 and exists(select 1 from a join school_membership m on m.school_id=a.cedar and m.subject=a.target and m.active
   join public.qa_v114_rotation rot on rot.phase=1 and rot.old_epoch is null and m.campus_access_generation=rot.new_epoch
   join school_campus_access_grant prior on prior.school_id=a.cedar and prior.campus_id=a.campus
     and prior.id=a.old_id and prior.subject=a.target and prior.revoked_at is null
     and prior.membership_generation='00000000-0000-0000-0000-000000000000'
   join school_campus_access_grant fresh on fresh.school_id=a.cedar and fresh.campus_id=a.campus
     and fresh.id=a.new_id and fresh.subject=a.target and fresh.revoked_at is not null
     and fresh.membership_generation=rot.new_epoch)
 and (select count(*) from school_campus_access_grant)=2
 and not exists(select 1 from school_campus_access_grant where id='ae140000-0000-4000-8010-000000000002')
 and (select count(*) from school_module_setting where module_key in ('campuses','campus_access') and enabled and revision=1)=4
 and (select count(*) from seen)=7
 and not exists((select * from wanted except all select * from seen) union all
                (select * from seen except all select * from wanted))
 and not exists(select 1 from audit_event where target_subject is not null
   or attendance_session_date is not null or student_record_revision is not null)
 then 'unchanged' else 'unexpected change' end;
$qa$;
revoke all on function public.qa_v114_campus_epoch_audit() from public,edu_app;
commit;
