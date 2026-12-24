-- Independent guardian-invitation two-school signed synthetic browser fixture. Fresh disposable loopback database only.
\set ON_ERROR_STOP on
begin;
create temporary table qa_invite_signers(registrar text, staff text, guardian text, wrong_account text);
insert into qa_invite_signers values (:'registrar_subject',:'willow_staff_subject',:'cedar_guardian_subject',:'willow_guardian_subject');
do $guard$
begin
 if current_user <> 'edu_migrate' or current_database() <> 'eduverse' or
    inet_server_addr() is null or inet_server_addr() not in ('127.0.0.1'::inet,'::1'::inet) or
    current_setting('server_version_num')::int <> 170012 or
    not exists(select 1 from qa_invite_signers where registrar=registrar::uuid::text
      and staff=staff::uuid::text and guardian=guardian::uuid::text and wrong_account=wrong_account::uuid::text
      and (select count(distinct v) from unnest(array[registrar,staff,guardian,wrong_account]) as v)=4) or
    (select count(*) from school)<>2 or
    not exists(select 1 from school where id='ab100000-0000-4000-8000-000000000001' and slug='cedar-school'
      and display_name='Cedar School' and upper(brand_color)='#164E63' and active and public_enabled) or
    not exists(select 1 from school where id='ab100000-0000-4000-8000-000000000002' and slug='willow-school'
      and display_name='Willow School' and upper(brand_color)='#4C1D95' and active and public_enabled) or
    (select count(*) from school_membership)<>1 or
    not exists(select 1 from school_membership m join qa_invite_signers s on m.subject=s.registrar
       where m.school_id='ab100000-0000-4000-8000-000000000001' and m.active) or
    exists(select 1 from student) or exists(select 1 from guardian_relationship) or
    exists(select 1 from school_member_invite) or exists(select 1 from audit_event) or exists(select 1 from student_account) or
    exists(select 1 from school_module_setting) or exists(select 1 from academic_year) or
    exists(select 1 from class_homework) or exists(select 1 from fee_plan) or exists(select 1 from fee_invoice) then
   raise exception 'Expected exact fresh independent synthetic fixture';
 end if;
end $guard$;
-- Base registrar has students.create only for the canonical fixture. This
-- separate synthetic fixture restricts both staff to the existing dual read/manage grants.
delete from role_permission where school_id='ab100000-0000-4000-8000-000000000001'
  and role_id='ab200000-0000-4000-8000-000000000001' and permission='students.create';
insert into role_permission(school_id,role_id,permission) values
 ('ab100000-0000-4000-8000-000000000001','ab200000-0000-4000-8000-000000000001','students.guardians.manage');
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000002',:'willow_staff_subject');
insert into school_role(school_id,id,label) values
 ('ab100000-0000-4000-8000-000000000002','ab200000-0000-4000-8000-000000000001','Synthetic guardian manager');
insert into membership_role(school_id,subject,role_id) values
 ('ab100000-0000-4000-8000-000000000002',:'willow_staff_subject','ab200000-0000-4000-8000-000000000001');
insert into role_permission(school_id,role_id,permission) values
 ('ab100000-0000-4000-8000-000000000002','ab200000-0000-4000-8000-000000000001','students.read'),
 ('ab100000-0000-4000-8000-000000000002','ab200000-0000-4000-8000-000000000001','students.guardians.manage');
-- The local IDs deliberately collide across tenants. No guardian membership,
-- invitation, relationship, account or audit is fabricated in the fixture.
insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','af250000-0000-4000-8000-000000000001','SYN-INVITE-C1','Synthetic Cedar invited learner'),
 ('ab100000-0000-4000-8000-000000000001','af250000-0000-4000-8000-000000000002','SYN-INVITE-C2','Synthetic Cedar unrelated learner'),
 ('ab100000-0000-4000-8000-000000000002','af250000-0000-4000-8000-000000000001','SYN-INVITE-W1','Synthetic Willow invited learner'),
 ('ab100000-0000-4000-8000-000000000002','af250000-0000-4000-8000-000000000002','SYN-INVITE-W2','Synthetic Willow unrelated learner');
create function public.qa_guardian_invitation_snapshot() returns jsonb language sql stable set search_path=pg_catalog,public as $snapshot$
 select jsonb_build_object(
   'schools',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school x),
   'roles',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_role x),
   'rolePermissions',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.role_permission x),
   'membershipRoles',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.membership_role x),
   'students',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.student x),
   'modules',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_module_setting x),
   'academic_year',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.academic_year x),
   'academic_term',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.academic_term x),
   'academic_subject',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.academic_subject x),
   'academic_class',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.academic_class x),
   'student_placement',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.student_placement x),
   'class_homework',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.class_homework x),
   'fee_plan',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.fee_plan x),
   'fee_plan_line',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.fee_plan_line x),
   'fee_invoice',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.fee_invoice x),
   'fee_invoice_line',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.fee_invoice_line x),
   'fee_recorded_payment',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.fee_recorded_payment x),
   'fee_recorded_payment_reversal',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.fee_recorded_payment_reversal x),
   'student_accounts',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.student_account x));
$snapshot$;
revoke all on function public.qa_guardian_invitation_snapshot() from public,edu_app;
create table public.qa_guardian_invitation_before as
 select public.qa_guardian_invitation_snapshot() contents,registrar,staff,guardian,wrong_account,
   (select jsonb_agg(to_jsonb(m) order by to_jsonb(m)::text) from school_membership m) staff_memberships
 from qa_invite_signers;
revoke all on table public.qa_guardian_invitation_before from public,edu_app;
commit;
