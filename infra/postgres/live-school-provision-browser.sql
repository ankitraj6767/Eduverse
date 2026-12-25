-- Owner-only fresh disposable baseline. Target schools are created only through the browser.
begin;
\echo QA_SCHOOL_PROVISION_FIXTURE_PHASE=fresh
create temporary table qa_provision_signers(peer text,operator_actor text,owner_a text,owner_b text);
insert into qa_provision_signers values(:'peer_subject',:'operator_subject',:'owner_a_subject',:'owner_b_subject');
do $qa$
begin
 if current_user<>'edu_migrate' or current_database()<>'eduverse'
  or inet_server_addr() is null or inet_server_addr() not in ('127.0.0.1'::inet,'::1'::inet)
  or current_setting('server_version_num')::int<>170012
  or not exists(select 1 from qa_provision_signers where peer=peer::uuid::text and operator_actor=operator_actor::uuid::text
    and owner_a=owner_a::uuid::text and owner_b=owner_b::uuid::text
    and (select count(distinct v) from unnest(array[peer,operator_actor,owner_a,owner_b]) v)=4)
  or exists(select 1 from school) or exists(select 1 from school_member_invite)
  or exists(select 1 from school_membership) or exists(select 1 from school_role)
  or exists(select 1 from membership_role) or exists(select 1 from role_permission)
  or exists(select 1 from audit_event) or exists(select 1 from student)
 then raise exception 'Expected fresh disposable provisioning fixture'; end if;
end $qa$;
\echo QA_SCHOOL_PROVISION_FIXTURE_PHASE=peer
insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
 values ('ab550000-0000-4000-8000-000000000001','cedar-school','Cedar School','#164E63','Asia/Kolkata','en-IN',true);
insert into school_membership(school_id,subject)
 values ('ab550000-0000-4000-8000-000000000001',:'peer_subject');
insert into school_role(school_id,id,label)
 values ('ab550000-0000-4000-8000-000000000001','ab550000-0000-4000-8000-000000000002','Synthetic peer role');
insert into role_permission(school_id,role_id,permission)
 values ('ab550000-0000-4000-8000-000000000001','ab550000-0000-4000-8000-000000000002','academics.read');
insert into membership_role(school_id,subject,role_id)
 values ('ab550000-0000-4000-8000-000000000001',:'peer_subject','ab550000-0000-4000-8000-000000000002');
\echo QA_SCHOOL_PROVISION_FIXTURE_PHASE=baseline
create function public.qa_provision_controls() returns jsonb language sql stable set search_path=pg_catalog,public as $snapshot$
 select jsonb_build_object(
 'peerSchool',(select to_jsonb(x) from public.school x where id='ab550000-0000-4000-8000-000000000001'),
 'peerMembership',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_membership x where school_id='ab550000-0000-4000-8000-000000000001'),
 'peerRoles',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_role x where school_id='ab550000-0000-4000-8000-000000000001'),
 'peerPermissions',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.role_permission x where school_id='ab550000-0000-4000-8000-000000000001'),
 'peerAssignments',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.membership_role x where school_id='ab550000-0000-4000-8000-000000000001'),
 'peerInvitations',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_member_invite x where school_id='ab550000-0000-4000-8000-000000000001'),
 'peerAudits',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.audit_event x where school_id='ab550000-0000-4000-8000-000000000001'),
 'catalogue',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.permission_catalog x),
 'modules',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_module_setting x),
 'campuses',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_campus x),
 'campusGrants',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_campus_access_grant x),
 'students',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.student x),
 'guardianLinks',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.guardian_relationship x),
 'studentAccounts',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.student_account x),
 'routes',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.transport_route x),
 'feePlans',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.fee_plan x),
 'invoices',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.fee_invoice x),
 'exams',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.exam_session x));
$snapshot$;
revoke all on function public.qa_provision_controls() from public,edu_app;
create table public.qa_provision_before as
 select public.qa_provision_controls() contents,peer,operator_actor,owner_a,owner_b from qa_provision_signers;
revoke all on table public.qa_provision_before from public,edu_app;
\echo QA_SCHOOL_PROVISION_FIXTURE_PHASE=commit
commit;
