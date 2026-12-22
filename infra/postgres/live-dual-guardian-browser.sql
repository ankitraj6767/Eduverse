-- Independent two-guardian signed synthetic browser fixture. Fresh disposable loopback database only.
\set ON_ERROR_STOP on
begin;
create temporary table qa_dual_signers(registrar text, cedar text, willow text);
insert into qa_dual_signers values (:'registrar_subject',:'cedar_guardian_subject',:'willow_guardian_subject');
do $guard$
begin
 if current_user <> 'edu_migrate' or current_database() <> 'eduverse' or
    inet_server_addr() is null or inet_server_addr() not in ('127.0.0.1'::inet,'::1'::inet) or
    current_setting('server_version_num')::int <> 170012 or
    not exists(select 1 from qa_dual_signers where registrar=registrar::uuid::text
      and cedar=cedar::uuid::text and willow=willow::uuid::text
      and registrar<>cedar and registrar<>willow and cedar<>willow) or
    (select count(*) from school)<>2 or
    not exists(select 1 from school where id='ab100000-0000-4000-8000-000000000001' and slug='cedar-school'
      and display_name='Cedar School' and upper(brand_color)='#164E63' and active and public_enabled) or
    not exists(select 1 from school where id='ab100000-0000-4000-8000-000000000002' and slug='willow-school'
      and display_name='Willow School' and upper(brand_color)='#4C1D95' and active and public_enabled) or
    (select count(*) from school_membership)<>1 or
    not exists(select 1 from school_membership m join qa_dual_signers s on m.subject=s.registrar
       where m.school_id='ab100000-0000-4000-8000-000000000001' and m.active) or
    exists(select 1 from student) or exists(select 1 from guardian_relationship) or
    exists(select 1 from school_member_invite) or exists(select 1 from audit_event) or
    exists(select 1 from school_module_setting) then
   raise exception 'Expected exact fresh independent synthetic fixture';
 end if;
end $guard$;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001',:'cedar_guardian_subject'),
 ('ab100000-0000-4000-8000-000000000002',:'willow_guardian_subject');
insert into role_permission(school_id,role_id,permission) values
 ('ab100000-0000-4000-8000-000000000001','ab200000-0000-4000-8000-000000000001','students.guardians.manage');
insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','af220000-0000-4000-8000-000000000001','QA-DUAL-C1','Synthetic Cedar Linked Learner'),
 ('ab100000-0000-4000-8000-000000000001','af220000-0000-4000-8000-000000000002','QA-DUAL-C2','Synthetic Cedar Unlinked Peer'),
 ('ab100000-0000-4000-8000-000000000002','af220000-0000-4000-8000-000000000003','QA-DUAL-W1','Synthetic Willow Linked Learner'),
 ('ab100000-0000-4000-8000-000000000002','af220000-0000-4000-8000-000000000004','QA-DUAL-W2','Synthetic Willow Unlinked Peer');
insert into guardian_relationship(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','af220000-0000-4000-8000-000000000001',:'cedar_guardian_subject'),
 ('ab100000-0000-4000-8000-000000000002','af220000-0000-4000-8000-000000000003',:'willow_guardian_subject');
-- Compare every seeded authorization and school/learner record, including all
-- guardian fields except the single expected Cedar revoked_at transition.
create function public.qa_dual_guardians_snapshot() returns jsonb language sql stable set search_path=pg_catalog,public as $snapshot$
 select jsonb_build_object(
   'schools',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school x),
   'memberships',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_membership x),
   'roles',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_role x),
   'rolePermissions',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.role_permission x),
   'membershipRoles',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.membership_role x),
   'students',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.student x),
   'modules',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_module_setting x),
   'invites',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_member_invite x),
   'links',(select jsonb_agg(to_jsonb(x)-'revoked_at' order by school_id,student_id,subject) from public.guardian_relationship x));
$snapshot$;
revoke all on function public.qa_dual_guardians_snapshot() from public,edu_app;
create table public.qa_dual_guardians_before as
 select public.qa_dual_guardians_snapshot() as contents,registrar,cedar,willow from qa_dual_signers;
revoke all on table public.qa_dual_guardians_before from public,edu_app;
commit;
