-- Fixed owner-only outcome; never print rows, subject IDs, tokens or hashes.
\set ON_ERROR_STOP on
with baseline as (select * from public.qa_guardian_invitation_before),
 targets as (
   select 'ab100000-0000-4000-8000-000000000001'::uuid school,'af250000-0000-4000-8000-000000000001'::uuid child,
       registrar staff,guardian,true revoked from baseline
   union all
   select 'ab100000-0000-4000-8000-000000000002'::uuid,'af250000-0000-4000-8000-000000000001'::uuid,
       staff,guardian,false from baseline
 )
select case when
 current_user='edu_migrate' and current_database()='eduverse' and
 inet_server_addr() in ('127.0.0.1'::inet,'::1'::inet) and current_setting('server_version_num')::int=170012 and
 (select count(*) from baseline)=1 and
 (select contents from baseline)=public.qa_guardian_invitation_snapshot() and
 (select count(*) from school_membership)=4 and
 (select staff_memberships from baseline)=(select jsonb_agg(to_jsonb(m) order by to_jsonb(m)::text)
   from school_membership m cross join baseline b where m.subject<>b.guardian) and
 (select count(*) from school_membership m join targets t on m.school_id=t.school and m.subject=t.guardian where m.active)=2 and
 (select count(*) from guardian_relationship)=2 and
 (select count(*) from guardian_relationship g join targets t on g.school_id=t.school and g.student_id=t.child and g.subject=t.guardian
   where g.verified_at is not null and (g.revoked_at is not null)=t.revoked)=2 and
 (select count(*) from school_member_invite)=3 and
 (select count(distinct token_hash) from school_member_invite)=3 and
 (select count(*) from school_member_invite i join targets t on i.school_id=t.school and i.guardian_student_id=t.child
   where i.email='cedar-guardian@example.test' and i.bootstrap_owner_role_id is null and i.student_account_student_id is null and
     i.redeemed_at is not null and i.redeemed_subject=t.guardian and i.revoked_at is null and i.expires_at>i.redeemed_at)=2 and
 not exists(select 1 from targets t where (select count(*) from school_member_invite i where i.school_id=t.school and
   i.guardian_student_id=t.child and i.redeemed_at is not null and i.redeemed_subject=t.guardian)<>1) and
 (select count(*) from school_member_invite i join targets t on i.school_id=t.school and i.guardian_student_id=t.child
   where t.revoked and i.email='cedar-guardian@example.test' and i.bootstrap_owner_role_id is null and i.student_account_student_id is null
     and i.redeemed_at is null and i.redeemed_subject is null and i.revoked_at is null)=1 and
 (select count(*) from audit_event)=8 and
 not exists(select 1 from school_member_invite i join targets t on i.school_id=t.school
   where (select count(*) from audit_event a where a.school_id=i.school_id and a.resource_id=i.id
     and a.action='school.guardian-invite.issued' and a.actor_subject=t.staff and a.target_subject is null and a.target_resource_id is null)<>1) and
 not exists(select 1 from school_member_invite i join targets t on i.school_id=t.school
   where (select count(*) from audit_event a where a.school_id=i.school_id and a.resource_id=i.id
     and a.action='school.invite.redeemed' and a.actor_subject=t.guardian and a.target_subject=t.guardian
     and a.target_resource_id is null)<>(case when i.redeemed_at is not null then 1 else 0 end)) and
 not exists(select 1 from targets t where (select count(*) from audit_event a where a.school_id=t.school and a.resource_id=t.child
    and a.action='school.guardian.linked' and a.actor_subject=t.guardian and a.target_subject=t.guardian and a.target_resource_id is null)<>1) and
 not exists(select 1 from targets t where (select count(*) from audit_event a where a.school_id=t.school and a.resource_id=t.child
    and a.action='school.guardian.revoked' and a.actor_subject=t.staff and a.target_subject=t.guardian and a.target_resource_id is null)
      <>(case when t.revoked then 1 else 0 end))
 then 'passed' else 'unexpected change' end;
