-- Standalone signed Programs browser fixture; disposable database only.
-- Apply after demo-school.sql; never load into the historical canonical suite.
-- registrar_subject and willow_subject are exact synthetic Keycloak subjects.
\set ON_ERROR_STOP on
begin;
create temporary table qa_programs_signers(registrar text not null,willow text not null);
insert into qa_programs_signers values (:'registrar_subject',:'willow_subject');
do $guard$
begin
 if current_user <> 'edu_migrate' or current_database() <> 'eduverse' or
    inet_server_addr() is null or inet_server_addr() not in ('127.0.0.1'::inet,'::1'::inet) or
    current_setting('server_version_num')::int <> 170012 then
   raise exception 'Expected dedicated loopback synthetic PostgreSQL owner';
 end if;
 if not exists(select 1 from qa_programs_signers s
       where s.registrar=s.registrar::uuid::text and s.willow=s.willow::uuid::text and s.registrar<>s.willow) or
    (select count(*) from school)<>2 or
    not exists(select 1 from school where id='ab100000-0000-4000-8000-000000000001' and slug='cedar-school' and public_enabled and active) or
    not exists(select 1 from school where id='ab100000-0000-4000-8000-000000000002' and slug='willow-school' and public_enabled and active) or
    (select count(*) from school_membership)<>1 or
    not exists(select 1 from school_membership m join qa_programs_signers s on m.subject=s.registrar
       where m.school_id='ab100000-0000-4000-8000-000000000001' and m.active) or
    exists(select 1 from student) or exists(select 1 from guardian_relationship) or exists(select 1 from school_member_invite) or
    exists(select 1 from school_academic_programs_draft) or exists(select 1 from school_academic_programs_publication) or
    exists(select 1 from school_module_setting) or exists(select 1 from audit_event) then
   raise exception 'Expected fresh demo-school seed and no prior workflow data';
 end if;
end $guard$;
insert into school_membership(school_id,subject)
values ('ab100000-0000-4000-8000-000000000002',:'willow_subject');
insert into role_permission(school_id,role_id,permission)
values ('ab100000-0000-4000-8000-000000000001','ab200000-0000-4000-8000-000000000001','students.guardians.manage');
insert into school_module_setting(school_id,module_key,enabled,revision) values
 ('ab100000-0000-4000-8000-000000000001','website',true,1),
 ('ab100000-0000-4000-8000-000000000002','website',true,1);
insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','a1260000-0000-4000-8000-000000000001','QA-PROGRAMS-CHILD','Synthetic Programs Linked Child'),
 ('ab100000-0000-4000-8000-000000000001','a1260000-0000-4000-8000-000000000002','QA-PROGRAMS-PEER','Synthetic Programs Unlinked Peer'),
 ('ab100000-0000-4000-8000-000000000002','a1260000-0000-4000-8000-000000000003','QA-PROGRAMS-FOREIGN','Synthetic Programs Foreign Child');

-- Seed only the read projection: direct owner fixture, not publication-workflow evidence.
insert into school_academic_programs_draft(school_id,revision,id,author_subject,document) values
 ('ab100000-0000-4000-8000-000000000001',1,'a1260000-0000-4000-8000-000000000011',:'registrar_subject',
  '{"title":"Cedar Synthetic Programs","blocks":[{"kind":"PROGRAMS","heading":"Cedar program summaries","items":[{"title":"Cedar synthetic course","summary":"Cedar published neutral overview"}]}]}'::jsonb),
 ('ab100000-0000-4000-8000-000000000001',2,'a1260000-0000-4000-8000-000000000012',:'registrar_subject',
  '{"title":"Cedar unpublished synthetic draft","blocks":[{"kind":"PROGRAMS","heading":"Private review","items":[{"title":"Cedar unpublished marker","summary":"Private synthetic text"}]}]}'::jsonb),
 ('ab100000-0000-4000-8000-000000000002',1,'a1260000-0000-4000-8000-000000000021',:'willow_subject',
  '{"title":"Willow Synthetic Programs","blocks":[{"kind":"PROGRAMS","heading":"Willow program summaries","items":[{"title":"Willow synthetic course","summary":"Willow published neutral overview"}]}]}'::jsonb),
 ('ab100000-0000-4000-8000-000000000002',2,'a1260000-0000-4000-8000-000000000022',:'willow_subject',
  '{"title":"Willow unpublished synthetic draft","blocks":[{"kind":"PROGRAMS","heading":"Private review","items":[{"title":"Willow unpublished marker","summary":"Private synthetic text"}]}]}'::jsonb);
insert into school_academic_programs_publication(school_id,revision,draft_revision,id) values
 ('ab100000-0000-4000-8000-000000000001',1,1,'a1260000-0000-4000-8000-000000000031'),
 ('ab100000-0000-4000-8000-000000000002',1,1,'a1260000-0000-4000-8000-000000000032');
create function public.qa_signed_programs_browser_snapshot() returns jsonb
language sql stable set search_path=pg_catalog,public as $$
 select jsonb_build_object(
   'schools',(select jsonb_agg(to_jsonb(x) order by x.id) from public.school x),
   'students',(select jsonb_agg(to_jsonb(x) order by x.school_id,x.id) from public.student x),
   'roles',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_role x),
   'rolePermissions',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.role_permission x),
   'membershipRoles',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.membership_role x),
   'modules',(select jsonb_agg(to_jsonb(x) order by x.school_id,x.module_key) from public.school_module_setting x),
   'drafts',(select jsonb_agg(to_jsonb(x) order by x.school_id,x.revision) from public.school_academic_programs_draft x),
   'publication',(select jsonb_agg(to_jsonb(x) order by x.school_id,x.revision) from public.school_academic_programs_publication x));
$$;
revoke all on function public.qa_signed_programs_browser_snapshot() from public,edu_app;
create table public.qa_signed_programs_browser_before as
select public.qa_signed_programs_browser_snapshot() contents,registrar,willow from qa_programs_signers;
revoke all on table public.qa_signed_programs_browser_before from public,edu_app;
commit;
