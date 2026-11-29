-- Optional independent owner audit of the unchanged signed transport lifecycle.
-- Only the same fresh synthetic database; not a fixture, data grant or HTTP check.
-- psql -X -qAt -v ON_ERROR_STOP=1. Inputs: the five authenticated fixture
-- subject selectors already used for the seed. Service days stay private and
-- are independently reconciled with each retained trip-create event school clock.
begin isolation level repeatable read read only;
set local search_path=pg_catalog,public;
with i as (
 select :'registrar_subject'::uuid::text registrar, :'reviewer_subject'::uuid::text supervisor,
     :'publisher_subject'::uuid::text other_staff, :'guardian_subject'::uuid::text guardian,
     :'student_subject'::uuid::text learner_account,
     'ab100000-0000-4000-8000-000000000001'::uuid cedar,
     'ab100000-0000-4000-8000-000000000002'::uuid willow,
     'ab840000-0000-4000-8000-000000000001'::uuid original_route,
     'ab840000-0000-4000-8000-000000000002'::uuid peer_route,
     'ab840000-0000-4000-8000-000000000003'::uuid foreign_route,
     'ab850000-0000-4000-8000-000000000001'::uuid original_stop,
     'ab850000-0000-4000-8000-000000000002'::uuid peer_stop,
     'ab810000-0000-4000-8000-000000000001'::uuid learner,
     'ab810000-0000-4000-8000-000000000002'::uuid peer_learner
), exact as (
 select i.*,t.id original_trip,p.id peer_trip,w.id foreign_trip, old_a.id original_assignment,
    active_a.id current_assignment, peer_a.id peer_assignment, g.id supervisor_grant,
    old_a.assigned_at original_assigned_at,old_a.revoked_at original_revoked_at,
    active_a.assigned_at reassigned_at,peer_a.assigned_at peer_assigned_at,
    t.started_at,t.closed_at,g.created_at granted_at,g.revoked_at grant_revoked_at,
    gl.revoked_at guardian_revoked_at, t.service_on cedar_service_day, w.service_on willow_service_day,
    cs.timezone cedar_zone, ws.timezone willow_zone
 from i
 join public.school cs on cs.id=i.cedar and cs.active and cs.slug='cedar-school' and cs.timezone='Asia/Kolkata'
 join public.school ws on ws.id=i.willow and ws.active and ws.slug='willow-school' and ws.timezone='Europe/London'
 join public.transport_trip t on (t.school_id,t.route_id)=(i.cedar,i.original_route)
    and t.direction='PICKUP' and t.state='ENDED' and t.revision=2
 join public.transport_trip p on (p.school_id,p.route_id,p.service_on)=(i.cedar,i.peer_route,t.service_on)
    and p.direction='PICKUP' and p.state='READY' and p.revision=0 and p.started_at is null and p.closed_at is null
 join public.transport_trip w on (w.school_id,w.route_id)=(i.willow,i.foreign_route)
    and w.direction='PICKUP' and w.state='READY' and w.revision=0 and w.started_at is null and w.closed_at is null
 join public.transport_trip_rider capture on (capture.school_id,capture.route_id,capture.trip_id,capture.student_id,capture.stop_id)
    =(t.school_id,t.route_id,t.id,i.learner,i.original_stop) and capture.mark='BOARDED' and capture.revision=1
 join public.transport_assignment old_a on (old_a.school_id,old_a.student_id,old_a.route_id,old_a.stop_id,old_a.id)
    =(capture.school_id,capture.student_id,capture.route_id,capture.stop_id,capture.assignment_id)
 join public.transport_assignment active_a on (active_a.school_id,active_a.student_id,active_a.route_id,active_a.stop_id)
    =(i.cedar,i.learner,i.peer_route,i.peer_stop) and active_a.revoked_at is null
 join public.transport_assignment peer_a on (peer_a.school_id,peer_a.student_id,peer_a.route_id,peer_a.stop_id)
    =(i.cedar,i.peer_learner,i.peer_route,i.peer_stop) and peer_a.revoked_at is null
 join public.transport_supervisor_grant g on (g.school_id,g.route_id,g.subject)=(i.cedar,i.original_route,i.supervisor)
 join public.guardian_relationship gl on (gl.school_id,gl.student_id,gl.subject)=(i.cedar,i.learner,i.guardian)
 join public.student_account sa on (sa.school_id,sa.student_id,sa.subject)=(i.cedar,i.learner,i.learner_account)
    and sa.revoked_at is null
 join public.school_membership lm on (lm.school_id,lm.subject)=(sa.school_id,sa.subject) and lm.active
 join public.school_membership gm on (gm.school_id,gm.subject)=(gl.school_id,gl.subject) and gm.active
 join public.school_membership sm on (sm.school_id,sm.subject)=(g.school_id,g.subject) and sm.active
 where current_user='edu_migrate' and session_user='edu_migrate' and current_database()='eduverse'
    and (select count(distinct actor) from unnest(array[i.registrar,i.supervisor,i.other_staff,i.guardian,i.learner_account]) actor)=5
    and isfinite(t.service_on) and isfinite(w.service_on)
    and (t.started_at at time zone cs.timezone)::date=t.service_on
    and old_a.assigned_on<=t.service_on
    -- A valid STARTED trip may finish after local midnight; replacement
    -- assignment dates reflect their own effective write in the school zone.
    and old_a.assigned_on=(old_a.assigned_at at time zone cs.timezone)::date
    and peer_a.assigned_on=(peer_a.assigned_at at time zone cs.timezone)::date
    and active_a.assigned_on=(active_a.assigned_at at time zone cs.timezone)::date
    and isfinite(t.started_at) and isfinite(t.closed_at) and isfinite(old_a.revoked_at)
    and isfinite(gl.verified_at) and isfinite(sa.linked_at) and isfinite(g.created_at)
    and isfinite(g.revoked_at) and isfinite(gl.revoked_at)
    and old_a.assigned_at<g.created_at and g.created_at<t.started_at
    and t.started_at<old_a.revoked_at and old_a.revoked_at<active_a.assigned_at and active_a.assigned_at<t.closed_at
    and t.closed_at<g.revoked_at and g.revoked_at<gl.revoked_at
    and gl.verified_at<=t.started_at and sa.linked_at<=t.started_at
    and not exists(select from public.school_membership m where m.school_id=i.willow and m.subject=i.supervisor)
    and array(select rp.permission::text from public.membership_role mr
           join public.role_permission rp on (rp.school_id,rp.role_id)=(mr.school_id,mr.role_id)
           where mr.school_id=i.cedar and mr.subject=i.supervisor order by rp.permission)
       =array['transport.routes.assigned','transport.trips.assigned']
), expected as (
 select row.*
 from exact x cross join lateral(values
    (x.cedar,x.registrar,'transport.trip.created',x.original_trip,x.original_route,null::text,null::timestamptz,null::timestamptz,x.original_assigned_at,x.cedar_service_day,x.cedar_zone),
    (x.cedar,x.registrar,'transport.trip.created',x.peer_trip,x.peer_route,null,null,null,x.original_assigned_at,x.cedar_service_day,x.cedar_zone),
    (x.willow,x.other_staff,'transport.trip.created',x.foreign_trip,x.foreign_route,null,null,null,x.original_assigned_at,x.willow_service_day,x.willow_zone),
    (x.cedar,x.registrar,'transport.assignment.created',x.original_assignment,x.learner,null,x.original_assigned_at,null,null,null,null),
    (x.cedar,x.registrar,'transport.assignment.created',x.peer_assignment,x.peer_learner,null,x.peer_assigned_at,null,null,null,null),
    (x.cedar,x.registrar,'transport.assignment.revoked',x.original_assignment,x.learner,null,x.original_revoked_at,null,null,null,null),
    (x.cedar,x.registrar,'transport.assignment.created',x.current_assignment,x.learner,null,x.reassigned_at,null,null,null,null),
    (x.cedar,x.registrar,'transport.supervisor.granted',x.supervisor_grant,x.original_route,null,x.granted_at,null,null,null,null),
    (x.cedar,x.supervisor,'transport.trip.started',x.original_trip,x.original_route,null,x.started_at,null,null,null,null),
    (x.cedar,x.supervisor,'transport.trip.rider_marked',x.learner,x.original_trip,null,null,x.reassigned_at,x.closed_at,null,null),
    (x.cedar,x.supervisor,'transport.trip.ended',x.original_trip,x.original_route,null,x.closed_at,null,null,null,null),
    (x.cedar,x.registrar,'transport.supervisor.revoked',x.supervisor_grant,x.original_route,null,x.grant_revoked_at,null,null,null,null),
    (x.cedar,x.registrar,'school.guardian.revoked',x.learner,null,x.guardian,x.guardian_revoked_at,null,null,null,null)
 ) row(school,actor,action,resource,target,subject,expected_at,lower_at,upper_at,planned_local_day,zone)
), seen as (
 select row.*, (select count(*) from public.audit_event e
  where (e.school_id,e.actor_subject,e.action,e.resource_id)=(row.school,row.actor,row.action,row.resource)
    and e.target_resource_id is not distinct from row.target and e.target_subject is not distinct from row.subject
    and isfinite(e.occurred_at) and (row.expected_at is null or e.occurred_at=row.expected_at)
    and (row.lower_at is null or row.lower_at<e.occurred_at) and (row.upper_at is null or e.occurred_at<row.upper_at)
    and (row.planned_local_day is null or (e.occurred_at at time zone row.zone)::date=row.planned_local_day)
    and e.attendance_session_date is null and e.attendance_status is null and e.attendance_revision is null) matches
 from expected row
)
select case when
 (select count(*) from exact)=1
 and (select count(*) from public.transport_trip)=3
 and (select count(*) from public.transport_trip_rider)=1
 and (select count(*) from public.transport_assignment)=3
 and (select count(*) from public.transport_supervisor_grant)=1
 and (select count(*) from public.guardian_relationship)=1
 and (select count(*) from public.student_account)=1
 and (select count(*) from public.audit_event)=13
 and (select count(*) from seen where matches=1)=13
 then 'verified' else 'unverified' end;
commit;
