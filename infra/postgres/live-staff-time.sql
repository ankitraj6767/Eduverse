-- V80+ signed own staff time acceptance. Fresh disposable local synthetic DB only.
-- After demo-school.sql, bind registrar_subject, reviewer_subject, publisher_subject,
-- guardian_subject and student_subject from live-report-card-fixtures.py.
--   EDUVERSE_SMOKE_STAFF_TIME_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-staff-time-live/own-day.test.mjs
-- Afterward select public.qa_v80_staff_time_audit() as migration owner; expect 'unchanged'.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'publisher_subject');
create temporary table qa_staff_time_roles(school_id uuid,role_id uuid,label varchar(100),subject varchar(255),permission text) on commit drop;
insert into qa_staff_time_roles values
 ('ab100000-0000-4000-8000-000000000001','ad800000-0000-4000-8000-000000000001','Synthetic Module Operator', :'registrar_subject','schools.modules.manage'),
 ('ab100000-0000-4000-8000-000000000002','ad800000-0000-4000-8000-000000000001','Synthetic Module Operator', :'registrar_subject','schools.modules.manage'),
 ('ab100000-0000-4000-8000-000000000001','ad800000-0000-4000-8000-000000000002','Synthetic Own Time A', :'reviewer_subject','staff_time.self'),
 ('ab100000-0000-4000-8000-000000000001','ad800000-0000-4000-8000-000000000003','Synthetic Own Time B', :'publisher_subject','staff_time.self'),
 ('ab100000-0000-4000-8000-000000000002','ad800000-0000-4000-8000-000000000003','Synthetic Own Time B', :'publisher_subject','staff_time.self');
insert into school_role(school_id,id,label) select school_id,role_id,label from qa_staff_time_roles;
insert into role_permission(school_id,role_id,permission) select school_id,role_id,permission from qa_staff_time_roles;
insert into membership_role(school_id,subject,role_id) select school_id,subject,role_id from qa_staff_time_roles;

-- One alternate actor with two sandbox-only historical open entries, each derived from
-- actual Cedar local today so the exact 30-day inclusive window can be checked.
with calendar as (
 select (clock_timestamp() at time zone 'Asia/Kolkata')::date as today
), historical(age,day_id,operation_id) as (
 values (30,'ad800000-0000-4000-8001-000000000030'::uuid,'ad800000-0000-4000-8002-000000000030'::uuid),
        (31,'ad800000-0000-4000-8001-000000000031'::uuid,'ad800000-0000-4000-8002-000000000031'::uuid)
)
insert into school_staff_time_punch(school_id,staff_subject,school_day,day_id,timezone,action,operation_id,occurred_at)
select 'ab100000-0000-4000-8000-000000000001', :'publisher_subject',today-age,day_id,'Asia/Kolkata','CHECK_IN',
 operation_id,((today-age)+time '10:00') at time zone 'Asia/Kolkata'
from calendar cross join historical;

-- Only the disposable database owner can observe across synthetic actors.
create function public.qa_v80_staff_time_audit() returns text language sql stable as $qa$
 with exact as (
  select p.* from school_staff_time_punch p join membership_role mr
    on (p.school_id,p.staff_subject)=(mr.school_id,mr.subject)
  where p.school_id='ab100000-0000-4000-8000-000000000001'
    and mr.role_id='ad800000-0000-4000-8000-000000000002'
    and p.timezone='Asia/Kolkata'
    and ((p.action='CHECK_IN' and p.operation_id='ad800000-0000-4000-8002-000000000001')
       or (p.action='CHECK_OUT' and p.operation_id='ad800000-0000-4000-8002-000000000002'))
 ), historical as (
  select p.* from school_staff_time_punch p join membership_role mr
    on (p.school_id,p.staff_subject)=(mr.school_id,mr.subject)
  where p.school_id='ab100000-0000-4000-8000-000000000001'
    and mr.role_id='ad800000-0000-4000-8000-000000000003' and p.action='CHECK_IN'
    and p.timezone='Asia/Kolkata'
    and (p.occurred_at at time zone p.timezone)::time=time '10:00'
    and ((p.day_id='ad800000-0000-4000-8001-000000000030' and p.operation_id='ad800000-0000-4000-8002-000000000030')
      or (p.day_id='ad800000-0000-4000-8001-000000000031' and p.operation_id='ad800000-0000-4000-8002-000000000031'))
 )
 select case when (select count(*) from school_staff_time_punch)=4
   and (select count(*) from historical)=2 and (select count(*) from exact)=2
   and (select count(distinct (school_day,day_id,school_id,staff_subject,timezone)) from exact)=1
   and (select max(occurred_at) filter(where action='CHECK_IN') <= max(occurred_at) filter(where action='CHECK_OUT') from exact)
   and (select count(*) from audit_event where action like 'staff.time.%')=2
   and not exists (
     select 1 from exact p where (select count(*) from audit_event a where
       (a.school_id,a.actor_subject,a.resource_id,a.occurred_at)=(p.school_id,p.staff_subject,p.day_id,p.occurred_at)
       and a.action=case p.action when 'CHECK_IN' then 'staff.time.checked-in' else 'staff.time.checked-out' end
       and a.target_resource_id is null)<>1)
   and not has_table_privilege('edu_app','school_staff_time_punch','UPDATE,DELETE')
  then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v80_staff_time_audit() from public, edu_app;
commit;
