-- Fixed owner witness only, never print role IDs, dates, subjects or row contents.
\set ON_ERROR_STOP on
with baseline as (select * from public.qa_school_timezone_before)
select case when current_user='edu_migrate' and current_database()='eduverse' and
 inet_server_addr() in ('127.0.0.1'::inet,'::1'::inet) and current_setting('server_version_num')::int=170012 and
 (select count(*) from baseline)=1 and
 (select contents from baseline)=public.qa_school_timezone_snapshot() and
 (select count(*) from school)=2 and
 (select count(*) from school where id='ab100000-0000-4000-8000-000000000001' and timezone='Asia/Dhaka' and brand_revision=1)=1 and
 (select count(*) from school where id='ab100000-0000-4000-8000-000000000002' and timezone='Europe/London' and brand_revision=0)=1 and
 (select count(*) from school_calendar_event)=2 and
 (select count(*) from audit_event)=1 and
 (select count(*) from audit_event a cross join baseline b where
   a.school_id='ab100000-0000-4000-8000-000000000001' and
   a.resource_id='ab100000-0000-4000-8000-000000000001' and
   a.action='school.branding.updated' and a.actor_subject=b.cedar_manager and a.target_resource_id is null and a.target_subject is null)=1
 then 'unchanged' else 'unexpected change' end;
