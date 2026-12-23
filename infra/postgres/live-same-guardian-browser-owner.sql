-- Owner-only fixed outcome: no rows, subjects, or synthetic credentials are printed.
\set ON_ERROR_STOP on
with baseline as (select * from public.qa_same_guardians_before)
select case when
 current_user='edu_migrate' and current_database()='eduverse' and
 inet_server_addr() in ('127.0.0.1'::inet,'::1'::inet) and current_setting('server_version_num')::int=170012 and
 (select count(*) from baseline)=1 and
 (select contents from baseline)=public.qa_same_guardians_snapshot() and
 (select count(*) from guardian_relationship)=2 and
 (select count(*) from guardian_relationship g join baseline b on g.subject=b.cedar
   where g.school_id='ab100000-0000-4000-8000-000000000001'
     and g.student_id='af220000-0000-4000-8000-000000000001' and g.revoked_at is not null)=1 and
 (select count(*) from guardian_relationship g join baseline b on g.subject=b.cedar
   where g.school_id='ab100000-0000-4000-8000-000000000002'
     and g.student_id='af220000-0000-4000-8000-000000000003' and g.revoked_at is null)=1 and
 (select count(*) from school_membership m cross join baseline b where m.subject=b.cedar and m.active)=2 and
 (select count(*) from school_membership m cross join baseline b where m.subject=b.willow)=0 and
 (select count(*) from audit_event)=1 and
 (select count(*) from audit_event a cross join baseline b where
   a.school_id='ab100000-0000-4000-8000-000000000001' and a.action='school.guardian.revoked' and
   a.actor_subject=b.registrar and a.resource_id='af220000-0000-4000-8000-000000000001'
   and a.target_resource_id is null and a.target_subject=b.cedar)=1
 then 'unchanged' else 'unexpected change' end;
