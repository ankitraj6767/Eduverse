-- Standalone owner-only comparison. Print a fixed outcome, never rows/identities.
\set ON_ERROR_STOP on
with baseline as (select * from public.qa_signed_programs_browser_before),
 invite as (select id,redeemed_subject from school_member_invite
   where school_id='ab100000-0000-4000-8000-000000000001'
     and guardian_student_id='a1260000-0000-4000-8000-000000000001'
     and email='admission-guardian@example.test' and redeemed_at is not null and revoked_at is null),
 link as (select subject from guardian_relationship
   where school_id='ab100000-0000-4000-8000-000000000001'
     and student_id='a1260000-0000-4000-8000-000000000001' and revoked_at is not null),
 expected(action,actor,resource,target_resource,target_subject) as (
   select 'school.guardian-invite.issued',b.registrar,i.id,null::uuid,null::text from baseline b cross join invite i
   union all select 'school.invite.redeemed',l.subject,i.id,null::uuid,l.subject from link l cross join invite i
   union all select 'school.guardian.linked',l.subject,'a1260000-0000-4000-8000-000000000001'::uuid,null::uuid,l.subject from link l
   union all select 'school.guardian.revoked',b.registrar,'a1260000-0000-4000-8000-000000000001'::uuid,null::uuid,l.subject from baseline b cross join link l
 )
select case when
 current_user='edu_migrate' and current_database()='eduverse' and
 inet_server_addr() in ('127.0.0.1'::inet,'::1'::inet) and
 (select count(*) from baseline)=1 and
 (select contents from baseline)=public.qa_signed_programs_browser_snapshot() and
 (select count(*) from school_member_invite)=1 and (select count(*) from invite)=1 and
 (select count(*) from guardian_relationship)=1 and (select count(*) from link)=1 and
 (select redeemed_subject from invite)=(select subject from link) and
 (select count(*) from school_membership)=3 and
 exists(select 1 from school_membership m join link l on m.subject=l.subject where m.active and
  m.school_id='ab100000-0000-4000-8000-000000000001') and
 not exists(select 1 from school_membership m join link l on m.subject=l.subject
  where m.school_id<>'ab100000-0000-4000-8000-000000000001') and
 (select count(*) from audit_event)=4 and (select count(*) from expected)=4 and
 not exists(select 1 from expected e where (select count(*) from audit_event a
   where a.school_id='ab100000-0000-4000-8000-000000000001'
     and a.action=e.action and a.actor_subject=e.actor and a.resource_id=e.resource
     and a.target_resource_id is not distinct from e.target_resource
     and a.target_subject is not distinct from e.target_subject)<>1)
 then 'unchanged' else 'unexpected change' end;
