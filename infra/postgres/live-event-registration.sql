-- Optional V69+ signed event-seat proof. Use only fresh local synthetic DB after demo-school.sql.
-- Bind registrar_subject, reviewer_subject, publisher_subject, guardian_subject, student_subject
-- (in that order) from scripts/lib/live-report-card-fixtures.py, and use its private token fixture.
--   EDUVERSE_SMOKE_EVENT_REGISTRATION_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-event-registration-live/last-seat.test.mjs
-- After the test, run select public.qa_v69_event_registration_audit() as migration owner in
-- the same disposable database; expect 'unchanged'. Calendar events are published via V40 APIs.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'publisher_subject');
create temporary table qa_event_roles(role_id uuid,label varchar(100),subject varchar(255),permissions text[]) on commit drop;
insert into qa_event_roles values
 ('ac690000-0000-4000-8000-000000000001','Synthetic original calendar publisher', :'registrar_subject',
   array['schools.modules.manage','calendar.manage','students.guardians.manage']),
 ('ac690000-0000-4000-8000-000000000002','Synthetic seat count reader', :'reviewer_subject',
   array['event_registration.capacity.read']),
 ('ac690000-0000-4000-8000-000000000003','Synthetic capacity manager', :'publisher_subject',
   array['event_registration.capacity.manage']);
insert into school_role(school_id,id,label)
select m.school_id,f.role_id,f.label from qa_event_roles f join school_membership m on m.subject=f.subject;
insert into role_permission(school_id,role_id,permission)
select r.school_id,r.id,permission from qa_event_roles f join school_role r on r.id=f.role_id
cross join lateral unnest(f.permissions) as capability(permission);
insert into membership_role(school_id,subject,role_id)
select r.school_id,f.subject,r.id from qa_event_roles f join school_role r on r.id=f.role_id;
insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','ac691000-0000-4000-8000-000000000001','QA-EVENT-01','Synthetic Linked Actor'),
 ('ab100000-0000-4000-8000-000000000001','ac691000-0000-4000-8000-000000000002','QA-EVENT-02','Synthetic Unlinked Actor');
insert into academic_year(school_id,id,label,starts_on,ends_on)
select id,'ac692000-0000-4000-8000-000000000001','Synthetic Event Academic Year',current_date-30,current_date+30
from school where id in ('ab100000-0000-4000-8000-000000000001','ab100000-0000-4000-8000-000000000002');
insert into academic_class(school_id,year_id,id,label,section)
select school_id,id,'ac693000-0000-4000-8000-000000000001','Synthetic Event Class','A'
from academic_year where id='ac692000-0000-4000-8000-000000000001';
insert into student_placement(school_id,year_id,student_id,class_id) values
 ('ab100000-0000-4000-8000-000000000001','ac692000-0000-4000-8000-000000000001','ac691000-0000-4000-8000-000000000001','ac693000-0000-4000-8000-000000000001'),
 ('ab100000-0000-4000-8000-000000000001','ac692000-0000-4000-8000-000000000001','ac691000-0000-4000-8000-000000000002','ac693000-0000-4000-8000-000000000001');
insert into student_account(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','ac691000-0000-4000-8000-000000000001', :'student_subject'),
 ('ab100000-0000-4000-8000-000000000001','ac691000-0000-4000-8000-000000000002', :'registrar_subject');
insert into guardian_relationship(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','ac691000-0000-4000-8000-000000000001', :'guardian_subject');

-- Tenant-aware, read-only exact evidence, deliberately not executable by API role.
create function public.qa_v69_event_registration_audit() returns text language sql stable as $qa$
 with event as (
   select id,school_id from school_calendar_event
   where school_id='ab100000-0000-4000-8000-000000000001' and title='Synthetic Original Published Event'
      and revision=1 and state='PUBLISHED' and event_kind='EVENT'
      and year_id='ac692000-0000-4000-8000-000000000001' and class_id='ac693000-0000-4000-8000-000000000001'
 ), seats as (
   select s.* from school_event_registration_seat s join event e on (s.school_id,s.event_id)=(e.school_id,e.id)
 ), history as (
   select id,school_id,event_id from seats where state='CANCELLED' and revision=1 and cancelled_at is not null
      and operation_id in ('ac694000-0000-4000-8000-000000000001','ac694000-0000-4000-8000-000000000002')
 ), active as (
   select id,school_id,event_id from seats where state='REGISTERED' and revision=0 and cancelled_at is null
      and operation_id='ac694000-0000-4000-8000-000000000003' and student_id='ac691000-0000-4000-8000-000000000001'
 ), wanted_actions as (
   select id,school_id,event_id,'calendar.registration.created' as action from seats
   union all select id,school_id,event_id,'calendar.registration.cancelled' from history
 )
 select case when (select count(*) from event)=1 and (select count(*) from history)=1 and (select count(*) from active)=1
    and (select count(*) from school_event_registration_seat)=2
    and (select count(*) from school_event_seat_config)=1
    and (select count(*) from audit_event where action='calendar.registration.capacity_configured')=3
    and (select count(*) from audit_event where action in ('calendar.registration.created','calendar.registration.cancelled'))=3
    and not exists (select 1 from wanted_actions w where (select count(*) from audit_event a
       where (a.school_id,a.resource_id,a.target_resource_id,a.action)=(w.school_id,w.id,w.event_id,w.action))<>1)
   then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v69_event_registration_audit() from public, edu_app;
commit;
