-- Optional core Scenario C signed API check. Fresh disposable local PostgreSQL/Keycloak only.
-- Apply after demo-school.sql; registrar, reviewer and publisher from the standard verified
-- scripts/lib/live-report-card-fixtures.py, as owner-only UUID vars. Reviewer has no seeded role;
-- publisher is a positive Willow route and campus-read control. No supervisor roles or route grants are preseeded.
-- Leave EDU_PLATFORM_PROVISIONER_SUBJECTS empty: the reviewer fixture login is not a platform operator here.
-- This checks exact assigned route and private campus catalogue boundaries, not medical records, navigation,
-- trips, payment movement, or provider/notification activity.
-- Trusted Node 24, numeric loopback on 8080, fresh 0600 signer JSON in owned canonical 0700 directory:
--   env -u NODE_OPTIONS -u NODE_DEBUG -u NODE_DEBUG_NATIVE -u NODE_V8_COVERAGE \
--     EDUVERSE_SMOKE_CUSTOM_TRANSPORT_SUPERVISOR_FIXTURE="$tokens" \
--     node --test --test-concurrency=1 apps/web/qa-custom-transport-supervisor-live/role-and-route.test.mjs
-- As owner: SELECT public.qa_custom_transport_supervisor_audit(); expect 'unchanged'.
begin;
create table public.qa_custom_transport_actor(actor text primary key,subject text not null unique);
insert into public.qa_custom_transport_actor values
 ('admin',(:'registrar_subject')::uuid::text),('supervisor',(:'reviewer_subject')::uuid::text),
 ('other',(:'publisher_subject')::uuid::text);
revoke all on table public.qa_custom_transport_actor from public,edu_app;

insert into school_module_setting(school_id,module_key,enabled,revision)
 select s.id,m.module_key,true,1 from school s
 cross join (values ('transport'),('campuses'),('campus_access')) m(module_key)
 where s.slug in ('cedar-school','willow-school');
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001',:'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000002',:'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000002',:'publisher_subject');
insert into school_role(school_id,id,label) values
 ('ab100000-0000-4000-8000-000000000001','ae110000-0000-4000-8010-000000000001','Synthetic QA-C delegated registrar'),
 ('ab100000-0000-4000-8000-000000000002','ae110000-0000-4000-8010-000000000002','Synthetic QA-C Willow reader');
insert into role_permission(school_id,role_id,permission)
 select 'ab100000-0000-4000-8000-000000000001','ae110000-0000-4000-8010-000000000001',p
 from unnest(array['schools.roles.manage','transport.routes.assigned','transport.routes.read','transport.supervisors.manage',
               'fees.read','exams.manage','exams.marks.enter','campuses.directory.read','campus_access.assigned.read']) p;
insert into role_permission(school_id,role_id,permission) values
 ('ab100000-0000-4000-8000-000000000002','ae110000-0000-4000-8010-000000000002','transport.routes.read'),
 ('ab100000-0000-4000-8000-000000000002','ae110000-0000-4000-8010-000000000002','campuses.directory.read');
insert into membership_role(school_id,subject,role_id) values
 ('ab100000-0000-4000-8000-000000000001',:'registrar_subject','ae110000-0000-4000-8010-000000000001'),
 ('ab100000-0000-4000-8000-000000000002',:'publisher_subject','ae110000-0000-4000-8010-000000000002');

-- Independently readable, existing campus controls; no campus capability is seeded for the supervisor.
insert into school_campus(school_id,id,code,label) values
 ('ab100000-0000-4000-8000-000000000001','ae110000-0000-4000-8011-000000000001','QA_C_CEDAR','Synthetic Cedar campus'),
 ('ab100000-0000-4000-8000-000000000002','ae110000-0000-4000-8011-000000000002','QA_C_WILLOW','Synthetic Willow campus');
insert into school_campus_access_grant(school_id,campus_id,id,subject,membership_generation)
 select c.school_id,c.id,'ae110000-0000-4000-8012-000000000001',m.subject,
   coalesce(m.campus_access_generation,'00000000-0000-0000-0000-000000000000'::uuid)
 from school_campus c join school_membership m on m.school_id=c.school_id
 where c.id='ae110000-0000-4000-8011-000000000001' and m.subject=:'registrar_subject' and m.active;

insert into transport_route(school_id,id,code,label,state,revision) values
 ('ab100000-0000-4000-8000-000000000001','ae110000-0000-4000-8000-000000000001','QA-C-ASSIGNED','Synthetic assigned route','PUBLISHED',2),
 ('ab100000-0000-4000-8000-000000000001','ae110000-0000-4000-8000-000000000002','QA-C-PEER','Synthetic other Cedar route','PUBLISHED',2),
 ('ab100000-0000-4000-8000-000000000002','ae110000-0000-4000-8000-000000000003','QA-C-WILLOW','Synthetic Willow route','PUBLISHED',2);
insert into transport_stop(school_id,route_id,id,position,label,pickup,drop_off) values
 ('ab100000-0000-4000-8000-000000000001','ae110000-0000-4000-8000-000000000001','ae110000-0000-4000-8001-000000000001',1,
     'Synthetic assigned stop','07:20','15:30'),
 ('ab100000-0000-4000-8000-000000000001','ae110000-0000-4000-8000-000000000002','ae110000-0000-4000-8001-000000000002',1,
     'Synthetic other Cedar stop','07:55','15:55'),
 ('ab100000-0000-4000-8000-000000000002','ae110000-0000-4000-8000-000000000003','ae110000-0000-4000-8001-000000000003',1,
     'Synthetic Willow stop','06:50','14:55');

insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','ae110000-0000-4000-8002-000000000001','QA-C-INERT','Synthetic private learner');
insert into academic_year(school_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ae110000-0000-4000-8003-000000000001','Synthetic QA-C year','2026-01-01','2026-12-31');
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','ae110000-0000-4000-8003-000000000001','ae110000-0000-4000-8003-000000000002',
    'Synthetic QA-C classroom','A');
insert into student_placement(school_id,year_id,class_id,student_id) values
 ('ab100000-0000-4000-8000-000000000001','ae110000-0000-4000-8003-000000000001','ae110000-0000-4000-8003-000000000002',
    'ae110000-0000-4000-8002-000000000001');
insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ae110000-0000-4000-8003-000000000001','ae110000-0000-4000-8004-000000000001',
    'Synthetic QA-C term','2026-01-01','2026-06-30');
insert into academic_subject(school_id,year_id,id,code,label) values
 ('ab100000-0000-4000-8000-000000000001','ae110000-0000-4000-8003-000000000001','ae110000-0000-4000-8004-000000000002',
    'QA-C-EXAM','Synthetic QA-C subject');
insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute,state,revision) values
 ('ab100000-0000-4000-8000-000000000001','ae110000-0000-4000-8003-000000000001','ae110000-0000-4000-8004-000000000001',
    'ae110000-0000-4000-8003-000000000002','ae110000-0000-4000-8004-000000000002','ae110000-0000-4000-8005-000000000001',
    'Synthetic private exam','2026-03-15',540,600,'PUBLISHED',1);
insert into exam_mark_policy(school_id,exam_id,maximum_points) values
 ('ab100000-0000-4000-8000-000000000001','ae110000-0000-4000-8005-000000000001',100);
insert into exam_mark(school_id,exam_id,year_id,class_id,student_id) values
 ('ab100000-0000-4000-8000-000000000001','ae110000-0000-4000-8005-000000000001','ae110000-0000-4000-8003-000000000001',
    'ae110000-0000-4000-8003-000000000002','ae110000-0000-4000-8002-000000000001');
insert into exam_mark_version(school_id,exam_id,student_id,version,mark_status,points) values
 ('ab100000-0000-4000-8000-000000000001','ae110000-0000-4000-8005-000000000001','ae110000-0000-4000-8002-000000000001',
    1,'SCORED',73.5);
update exam_mark set revision=1,current_version=1
 where school_id='ab100000-0000-4000-8000-000000000001' and exam_id='ae110000-0000-4000-8005-000000000001';

insert into fee_plan(school_id,id,year_id,class_id,label,currency,published,revision) values
 ('ab100000-0000-4000-8000-000000000001','ae110000-0000-4000-8006-000000000001','ae110000-0000-4000-8003-000000000001',
    'ae110000-0000-4000-8003-000000000002','Synthetic QA-C fee plan','INR',true,1);
insert into fee_plan_line(school_id,plan_id,position,label,amount_minor,due_on) values
 ('ab100000-0000-4000-8000-000000000001','ae110000-0000-4000-8006-000000000001',1,'Synthetic inert line',24123,'2026-03-25');
insert into fee_invoice(school_id,id,plan_id,student_id,reference,currency,state,revision,created_at,issued_at) values
 ('ab100000-0000-4000-8000-000000000001','ae110000-0000-4000-8007-000000000001','ae110000-0000-4000-8006-000000000001',
    'ae110000-0000-4000-8002-000000000001','QA-C-PRIVATE-FEE','INR','ISSUED',1,'2026-02-21T06:00:00Z','2026-02-22T06:00:00Z');
insert into fee_invoice_line(school_id,invoice_id,position,label,amount_minor,due_on) values
 ('ab100000-0000-4000-8000-000000000001','ae110000-0000-4000-8007-000000000001',1,'Synthetic inert line',24123,'2026-03-25');

create function public.qa_custom_transport_protected() returns jsonb language sql stable as $qa$
 select jsonb_build_object(
   'schools',(select jsonb_agg(to_jsonb(t) order by id) from school t),
   'settings',(select jsonb_agg(to_jsonb(t) order by school_id,module_key) from school_module_setting t),
   'memberships',(select jsonb_agg(to_jsonb(t) order by school_id,subject) from school_membership t),
   'preexisting_roles',(select jsonb_agg(to_jsonb(t) order by school_id,id) from school_role t
      where row(t.school_id,t.label)<>row('ab100000-0000-4000-8000-000000000001'::uuid,'Synthetic Transport Supervisor')),
   'preexisting_permissions',(select jsonb_agg(to_jsonb(p) order by p.school_id,p.role_id,p.permission) from role_permission p
      join school_role r on (r.school_id,r.id)=(p.school_id,p.role_id)
      where row(r.school_id,r.label)<>row('ab100000-0000-4000-8000-000000000001'::uuid,'Synthetic Transport Supervisor')),
   'preexisting_assignments',(select jsonb_agg(to_jsonb(m) order by m.school_id,m.subject,m.role_id) from membership_role m
      join school_role r on (r.school_id,r.id)=(m.school_id,m.role_id)
      where row(r.school_id,r.label)<>row('ab100000-0000-4000-8000-000000000001'::uuid,'Synthetic Transport Supervisor')),
   'campuses',(select jsonb_agg(to_jsonb(t) order by school_id,id) from school_campus t),
   'campus_grants',(select jsonb_agg(to_jsonb(t) order by school_id,campus_id,id) from school_campus_access_grant t),
   'routes',(select jsonb_agg(to_jsonb(t) order by school_id,id) from transport_route t),
   'stops',(select jsonb_agg(to_jsonb(t) order by school_id,route_id,position) from transport_stop t),
   'students',(select jsonb_agg(to_jsonb(t) order by school_id,id) from student t),
   'placements',(select jsonb_agg(to_jsonb(t) order by school_id,student_id,year_id) from student_placement t),
   'exams',(select jsonb_agg(to_jsonb(t) order by school_id,id) from exam_session t),
   'exam_policies',(select jsonb_agg(to_jsonb(t) order by school_id,exam_id) from exam_mark_policy t),
   'exam_marks',(select jsonb_agg(to_jsonb(t) order by school_id,exam_id,student_id) from exam_mark t),
   'exam_versions',(select jsonb_agg(to_jsonb(t) order by school_id,exam_id,student_id,version) from exam_mark_version t),
   'plans',(select jsonb_agg(to_jsonb(t) order by school_id,id) from fee_plan t),
   'plan_lines',(select jsonb_agg(to_jsonb(t) order by school_id,plan_id,position) from fee_plan_line t),
   'invoices',(select jsonb_agg(to_jsonb(t) order by school_id,id) from fee_invoice t),
   'invoice_lines',(select jsonb_agg(to_jsonb(t) order by school_id,invoice_id,position) from fee_invoice_line t)
 )
$qa$;
revoke all on function public.qa_custom_transport_protected() from public,edu_app;
create table public.qa_custom_transport_before as select public.qa_custom_transport_protected() contents;
revoke all on table public.qa_custom_transport_before from public,edu_app;
create function public.qa_custom_transport_supervisor_audit() returns text language sql stable as $qa$
 with actors as (
   select (select subject from public.qa_custom_transport_actor where actor='admin') admin,
          (select subject from public.qa_custom_transport_actor where actor='supervisor') supervisor
 ), exact as (
   select r.school_id,r.id role_id,g.id grant_id,m.subject,g.route_id,g.created_at,g.revoked_at
   from school_role r cross join actors a
   join membership_role m on m.subject=a.supervisor
   join transport_supervisor_grant g on (g.school_id,g.subject)=(m.school_id,m.subject)
   where r.school_id='ab100000-0000-4000-8000-000000000001' and r.label='Synthetic Transport Supervisor' and r.revision=0
     and (m.school_id,m.role_id)=(r.school_id,r.id)
     and g.route_id='ae110000-0000-4000-8000-000000000001' and g.revoked_at>g.created_at
     and not exists(select 1 from role_permission p where (p.school_id,p.role_id)=(r.school_id,r.id)
      and p.permission<>'transport.routes.assigned')
     and exists(select 1 from role_permission p where (p.school_id,p.role_id)=(r.school_id,r.id)
      and p.permission='transport.routes.assigned')
 ), added as (
   select e.school_id,e.actor_subject,e.action,e.resource_id,e.target_subject,e.target_resource_id
   from audit_event e
 ), expected as (
   select x.school_id,a.admin,z.action,z.resource_id,z.target_subject,z.target_resource_id
   from exact x cross join actors a cross join lateral(values
    ('school.role.created',x.role_id,null::text,null::uuid),
    ('school.role.assigned',x.role_id,x.subject,null),
    ('school.role.revoked',x.role_id,x.subject,null),
    ('school.role.assigned',x.role_id,x.subject,null),
    ('transport.supervisor.granted',x.grant_id,null,x.route_id),
    ('transport.supervisor.revoked',x.grant_id,null,x.route_id)
   ) z(action,resource_id,target_subject,target_resource_id)
 )
 select case when
       (select contents from public.qa_custom_transport_before)=public.qa_custom_transport_protected()
   and (select count(*) from exact)=1 and (select count(*) from school_role where label='Synthetic Transport Supervisor')=1
   and (select count(*) from membership_role m join exact x on (m.school_id,m.role_id)=(x.school_id,x.role_id))=1
   and (select count(*) from membership_role m join actors a on m.subject=a.supervisor)=1
   and (select count(*) from transport_supervisor_grant)=1 and (select count(*) from audit_event)=6
   and not exists((select * from expected except all select * from added) union all (select * from added except all select * from expected))
   and exists(select 1 from audit_event e join exact x on (e.school_id,e.resource_id)=(x.school_id,x.grant_id)
      where e.action='transport.supervisor.granted' and e.occurred_at=x.created_at)
   and exists(select 1 from audit_event e join exact x on (e.school_id,e.resource_id)=(x.school_id,x.grant_id)
      where e.action='transport.supervisor.revoked' and e.occurred_at=x.revoked_at)
   and not exists(select 1 from transport_assignment)
   and not exists(select 1 from transport_trip)
   and not exists(select 1 from exam_mark_delivery)
   and not exists(select 1 from fee_recorded_payment)
   and not exists(select 1 from fee_recorded_payment_reversal)
   then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_custom_transport_supervisor_audit() from public,edu_app;
commit;
