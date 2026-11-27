-- After demo-school.sql on fresh disposable V112+ only. Five genuine synthetic
-- Keycloak actors. Do not provision any campus or setting for this module.
-- As migration owner, SELECT public.qa_v112_campus_directory_audit(): unchanged.
begin;
create table public.qa_v112_actors(actor text primary key,subject text not null unique);
insert into public.qa_v112_actors values
 ('admin', :'registrar_subject'), ('reader', :'reviewer_subject'),
 ('manager', :'publisher_subject'), ('willow', :'guardian_subject'),
 ('transport', :'student_subject');
revoke all on table public.qa_v112_actors from public,edu_app;
create temporary table qa_v112_grants(school_id uuid,role uuid,actor text,permission text) on commit drop;
insert into qa_v112_grants values
 ('ab100000-0000-4000-8000-000000000001','ae120000-0000-4000-8010-000000000001','admin','schools.modules.manage'),
 ('ab100000-0000-4000-8000-000000000002','ae120000-0000-4000-8010-000000000002','admin','schools.modules.manage'),
 ('ab100000-0000-4000-8000-000000000001','ae120000-0000-4000-8010-000000000003','reader','campuses.directory.read'),
 ('ab100000-0000-4000-8000-000000000001','ae120000-0000-4000-8010-000000000004','manager','campuses.directory.manage'),
 ('ab100000-0000-4000-8000-000000000002','ae120000-0000-4000-8010-000000000005','willow','campuses.directory.read'),
 ('ab100000-0000-4000-8000-000000000002','ae120000-0000-4000-8010-000000000005','willow','campuses.directory.manage'),
 ('ab100000-0000-4000-8000-000000000001','ae120000-0000-4000-8010-000000000006','transport','transport.routes.read');
insert into school_membership(school_id,subject)
 select distinct school_id,subject from qa_v112_grants join public.qa_v112_actors using(actor) on conflict do nothing;
insert into school_role(school_id,id,label)
 select distinct school_id,role,'Synthetic V112 '||actor from qa_v112_grants;
insert into role_permission(school_id,role_id,permission)
 select school_id,role,permission from qa_v112_grants;
insert into membership_role(school_id,subject,role_id)
 select distinct school_id,subject,role from qa_v112_grants join public.qa_v112_actors using(actor);

-- Existing non-campus controls: actual unrelated route/stop and placed learner.
insert into school_module_setting(school_id,module_key,enabled,revision) values
 ('ab100000-0000-4000-8000-000000000001','transport',true,1);
insert into transport_route(school_id,id,code,label,state,revision) values
 ('ab100000-0000-4000-8000-000000000001','ae120000-0000-4000-8002-000000000001','ROUTE_QA','Synthetic Route','PUBLISHED',1);
insert into transport_stop(school_id,route_id,id,position,label,pickup) values
 ('ab100000-0000-4000-8000-000000000001','ae120000-0000-4000-8002-000000000001','ae120000-0000-4000-8002-000000000002',1,'Synthetic Stop','08:10');

insert into academic_year(school_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ae120000-0000-4000-8003-000000000001','Synthetic School Year','2026-01-01','2027-12-31');
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','ae120000-0000-4000-8003-000000000001','ae120000-0000-4000-8003-000000000002','Synthetic Class','A');
insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','ae120000-0000-4000-8003-000000000003','QA-V112-SIS','Synthetic V112 Learner');
insert into student_placement(school_id,year_id,student_id,class_id,placed_at) values
 ('ab100000-0000-4000-8000-000000000001','ae120000-0000-4000-8003-000000000001','ae120000-0000-4000-8003-000000000003','ae120000-0000-4000-8003-000000000002','2026-02-01T10:00:00Z');

do $qa$
begin
 if exists(select 1 from school_campus) or exists(select 1 from audit_event)
     or exists(select 1 from school_module_setting where module_key='campuses')
     or (select default_enabled from school_module_catalog where module_key='campuses') is distinct from false then
  raise exception 'Expected a fresh default-off campus fixture';
 end if;
end
$qa$;
create function public.qa_v112_campus_controls() returns jsonb language sql stable as $qa$
select jsonb_build_object(
 'school',(select jsonb_agg(to_jsonb(t) order by t.id) from school t),
 'role',(select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from school_role t),
 'members',(select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from school_membership t),
 'grants',(select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from role_permission t),
 'roleAssociations',(select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from membership_role t),
 'modules',(select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from school_module_setting t where module_key<>'campuses'),
 'moduleCatalog',(select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from school_module_catalog t),
 'permissions',(select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from permission_catalog t),
 'academicYears',(select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from academic_year t),
 'classes',(select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from academic_class t),
 'placements',(select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from student_placement t),
 'student',(select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from student t),
 'route',(select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from transport_route t),
 'stop',(select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from transport_stop t),
 'facility',(select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from school_facility t),
 'forms',(select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from public_admission_form t),
 'homepage',(select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from school_homepage_pointer t));
$qa$;
revoke all on function public.qa_v112_campus_controls() from public,edu_app;
create table public.qa_v112_campus_before as select public.qa_v112_campus_controls() contents;
revoke all on table public.qa_v112_campus_before from public,edu_app;

create function public.qa_v112_campus_directory_audit() returns text language sql stable as $qa$
with actors_scope as (
 select 'ab100000-0000-4000-8000-000000000001'::uuid cedar,
        'ab100000-0000-4000-8000-000000000002'::uuid willow,
        (select subject from public.qa_v112_actors where actor='admin') admin,
        (select subject from public.qa_v112_actors where actor='manager') manager,
        (select subject from public.qa_v112_actors where actor='willow') other_m
), exact as (
 select a.id target,b.id control,c.id other_id
 from actors_scope g
 join school_campus a on a.school_id=g.cedar and a.code='CAMPUS_QA'
    and a.label='North Hall' and a.state='RETIRED' and a.revision=2
 join school_campus b on b.school_id=g.cedar and b.code='SITE_CONTROL'
    and b.label='South Annex' and b.state='ACTIVE' and b.revision=0
 join school_campus c on c.school_id=g.willow and c.code='CAMPUS_QA'
    and c.label='Willow Hall' and c.state='ACTIVE' and c.revision=0
), expected as (
 select v.school_id,v.actor_subject,v.action,v.resource_id from actors_scope g cross join exact e
 cross join lateral (
  values (g.cedar,g.admin,'school.module.campuses.enabled',g.cedar),
         (g.cedar,g.admin,'school.module.campuses.enabled',g.cedar),
         (g.cedar,g.admin,'school.module.campuses.disabled',g.cedar),
         (g.willow,g.admin,'school.module.campuses.enabled',g.willow),
         (g.cedar,g.manager,'campus.created',e.target),
         (g.cedar,g.manager,'campus.created',e.control),
         (g.cedar,g.manager,'campus.label.updated',e.target),
         (g.cedar,g.manager,'campus.retired',e.target),
         (g.willow,g.other_m,'campus.created',e.other_id)
 ) v(school_id,actor_subject,action,resource_id)
), observed as (
 select school_id,actor_subject,action,resource_id from audit_event
)
select case when (select count(*) from exact)=1
 and (select count(*) from school_campus)=3
 and (select count(*) from observed)=9
 and not exists((select * from expected except all select * from observed)
                union all (select * from observed except all select * from expected))
 and not exists(select 1 from audit_event where target_subject is not null
   or target_resource_id is not null or attendance_session_date is not null
   or student_record_revision is not null)
 and exists(select 1 from school_module_setting m cross join actors_scope g
   where m.school_id=g.cedar and module_key='campuses' and enabled and revision=3)
 and exists(select 1 from school_module_setting m cross join actors_scope g
   where m.school_id=g.willow and module_key='campuses' and enabled and revision=1)
 and (select count(*) from school_module_setting where module_key='campuses')=2
 and (select contents from public.qa_v112_campus_before)=public.qa_v112_campus_controls()
 then 'unchanged' else 'unexpected change' end;
$qa$;
revoke all on function public.qa_v112_campus_directory_audit() from public,edu_app;
commit;
