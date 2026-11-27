-- V89+ supervised orphan recovery: isolated local synthetic database only.
-- Apply after demo-school.sql using five signed actors from live-report-card-fixtures.py.
--   EDUVERSE_SMOKE_HELPDESK_RECOVERY_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-helpdesk-recovery-live/exact-return.test.mjs
-- Then SELECT public.qa_v89_helpdesk_recovery_audit() as the disposable owner; expect 'unchanged'.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'publisher_subject');

create temporary table qa_recovery_roles(school_id uuid,role_id uuid,label varchar(100),subject varchar(255),permissions text[]) on commit drop;
insert into qa_recovery_roles values
 ('ab100000-0000-4000-8000-000000000001','ad890000-0000-4000-8000-000000000001','Synthetic Module and Role Operator', :'registrar_subject',
   array['schools.modules.manage','schools.roles.manage','helpdesk.queue.manage']),
 ('ab100000-0000-4000-8000-000000000002','ad890000-0000-4000-8000-000000000001','Synthetic Module Operator', :'registrar_subject',
   array['schools.modules.manage']),
 ('ab100000-0000-4000-8000-000000000001','ad890000-0000-4000-8000-000000000002','Synthetic Exact Supervisor Only', :'reviewer_subject',
   array['helpdesk.queue.recover']),
 ('ab100000-0000-4000-8000-000000000002','ad890000-0000-4000-8000-000000000002','Synthetic Exact Supervisor Only', :'reviewer_subject',
   array['helpdesk.queue.recover']),
 ('ab100000-0000-4000-8000-000000000001','ad890000-0000-4000-8000-000000000003','Synthetic Retained Queue Read', :'publisher_subject',
   array['helpdesk.queue.read']),
 ('ab100000-0000-4000-8000-000000000001','ad890000-0000-4000-8000-000000000004','Synthetic Revocable Prior Claim Manage', :'publisher_subject',
   array['helpdesk.queue.manage']),
 ('ab100000-0000-4000-8000-000000000001','ad890000-0000-4000-8000-000000000005','Synthetic Independent New Claim Manage', :'student_subject',
   array['helpdesk.queue.manage']);
insert into school_role(school_id,id,label) select school_id,role_id,label from qa_recovery_roles;
insert into role_permission(school_id,role_id,permission)
select r.school_id,r.role_id,p.permission from qa_recovery_roles r cross join lateral unnest(r.permissions) p(permission);
insert into membership_role(school_id,subject,role_id) select school_id,subject,role_id from qa_recovery_roles;

insert into helpdesk_category(school_id,id,code,label,enabled,revision) values
 ('ab100000-0000-4000-8000-000000000001','ad890000-0000-4000-8001-000000000001','QA_RECOVERY','QA Private Category Cedar',true,0),
 ('ab100000-0000-4000-8000-000000000002','ad890000-0000-4000-8001-000000000002','QA_RECOVERY','QA Private Category Willow',true,0);
insert into helpdesk_ticket(school_id,id,creator_subject,operation_id,category_id,category_label,title,body,
  state,assigned_subject,resolution,created_at,closed_at,revision) values
 ('ab100000-0000-4000-8000-000000000001','ad890000-0000-4000-8002-000000000001', :'guardian_subject',
  'ad890000-0000-4000-8003-000000000001','ad890000-0000-4000-8001-000000000001','QA Private Category Cedar',
  'QA Private Request Exact','QA Private Body Exact','IN_PROGRESS', :'publisher_subject',null,'2025-03-04T09:00:00Z',null,3),
 ('ab100000-0000-4000-8000-000000000001','ad890000-0000-4000-8002-000000000002', :'guardian_subject',
  'ad890000-0000-4000-8003-000000000002','ad890000-0000-4000-8001-000000000001','QA Private Category Cedar',
  'QA Private Request Active','QA Private Body Active','IN_PROGRESS', :'student_subject',null,'2025-03-04T09:00:00Z',null,1),
 ('ab100000-0000-4000-8000-000000000001','ad890000-0000-4000-8002-000000000003', :'guardian_subject',
  'ad890000-0000-4000-8003-000000000003','ad890000-0000-4000-8001-000000000001','QA Private Category Cedar',
  'QA Private Request Resolved','QA Private Body Resolved','RESOLVED', :'publisher_subject','QA Private Resolution',
  '2025-03-04T09:00:00Z','2025-03-06T09:00:00Z',2),
 ('ab100000-0000-4000-8000-000000000001','ad890000-0000-4000-8002-000000000004', :'guardian_subject',
  'ad890000-0000-4000-8003-000000000004','ad890000-0000-4000-8001-000000000001','QA Private Category Cedar',
  'QA Private Request Cancelled','QA Private Body Cancelled','CANCELLED',null,null,'2025-03-04T09:00:00Z','2025-03-06T09:00:00Z',1),
 ('ab100000-0000-4000-8000-000000000001','ad890000-0000-4000-8002-000000000005', :'guardian_subject',
  'ad890000-0000-4000-8003-000000000005','ad890000-0000-4000-8001-000000000001','QA Private Category Cedar',
  'QA Private Request Open','QA Private Body Open','OPEN',null,null,'2025-03-04T09:00:00Z',null,0),
 ('ab100000-0000-4000-8000-000000000002','ad890000-0000-4000-8002-000000000006', :'registrar_subject',
  'ad890000-0000-4000-8003-000000000006','ad890000-0000-4000-8001-000000000002','QA Private Category Willow',
  'QA Private Request Willow','QA Private Body Willow','IN_PROGRESS', :'publisher_subject',null,'2025-03-04T09:00:00Z',null,1);
insert into helpdesk_ticket_message(school_id,ticket_id,id,seq,author_subject,author_kind,operation_id,body,created_at) values
 ('ab100000-0000-4000-8000-000000000001','ad890000-0000-4000-8002-000000000001','ad890000-0000-4000-8004-000000000001',
   1, :'guardian_subject','MEMBER','ad890000-0000-4000-8005-000000000001','QA Private Member Note','2025-03-04T09:30:00Z'),
 ('ab100000-0000-4000-8000-000000000001','ad890000-0000-4000-8002-000000000001','ad890000-0000-4000-8004-000000000002',
   2, :'publisher_subject','SUPPORT','ad890000-0000-4000-8005-000000000002','QA Private Prior Support Note','2025-03-04T10:00:00Z');

create function public.qa_v89_helpdesk_recovery_baseline() returns jsonb language sql stable as $qa$
 select jsonb_build_object(
  'schools',(select jsonb_agg(to_jsonb(v) order by id) from school v),
  'categories',(select jsonb_agg(to_jsonb(v) order by school_id,id) from helpdesk_category v),
  'members',(select jsonb_agg(to_jsonb(v) order by school_id,subject) from school_membership v),
  'roles',(select jsonb_agg(to_jsonb(v) order by school_id,id) from school_role v),
  'permissions',(select jsonb_agg(to_jsonb(v) order by school_id,role_id,permission) from role_permission v),
  'assignments',(select jsonb_agg(to_jsonb(v) order by school_id,subject,role_id) from membership_role v
          where role_id<>'ad890000-0000-4000-8000-000000000004'),
  'exactTicket',(select to_jsonb(v)-array['state','assigned_subject','revision'] from helpdesk_ticket v
          where school_id='ab100000-0000-4000-8000-000000000001' and id='ad890000-0000-4000-8002-000000000001'),
  'controlTickets',(select jsonb_agg(to_jsonb(v) order by school_id,id) from helpdesk_ticket v
          where (school_id,id)<>('ab100000-0000-4000-8000-000000000001','ad890000-0000-4000-8002-000000000001')),
  'notes',(select jsonb_agg(to_jsonb(v) order by school_id,ticket_id,seq) from helpdesk_ticket_message v)
 )
$qa$;
revoke all on function public.qa_v89_helpdesk_recovery_baseline() from public,edu_app;
create table public.qa_v89_helpdesk_recovery_before as select public.qa_v89_helpdesk_recovery_baseline() contents;
revoke all on table public.qa_v89_helpdesk_recovery_before from public,edu_app;

create function public.qa_v89_helpdesk_recovery_audit() returns text language sql stable as $qa$
 with expected(action,school,resource,actor_role,n) as (
 values
  ('school.module.helpdesk.enabled','ab100000-0000-4000-8000-000000000001'::uuid,'ab100000-0000-4000-8000-000000000001'::uuid,
   'ad890000-0000-4000-8000-000000000001'::uuid,1),
  ('school.module.helpdesk.enabled','ab100000-0000-4000-8000-000000000002','ab100000-0000-4000-8000-000000000002',
   'ad890000-0000-4000-8000-000000000001',1),
  ('school.role.revoked','ab100000-0000-4000-8000-000000000001','ad890000-0000-4000-8000-000000000004',
   'ad890000-0000-4000-8000-000000000001',2),
  ('school.role.assigned','ab100000-0000-4000-8000-000000000001','ad890000-0000-4000-8000-000000000004',
   'ad890000-0000-4000-8000-000000000001',1),
  ('helpdesk.ticket.requeued','ab100000-0000-4000-8000-000000000001','ad890000-0000-4000-8002-000000000001',
   'ad890000-0000-4000-8000-000000000002',1),
  ('helpdesk.ticket.claimed','ab100000-0000-4000-8000-000000000001','ad890000-0000-4000-8002-000000000001',
   'ad890000-0000-4000-8000-000000000005',1)
 )
 select case when (select contents from public.qa_v89_helpdesk_recovery_before)=public.qa_v89_helpdesk_recovery_baseline()
  and (select count(*) from helpdesk_ticket)=6 and (select count(*) from helpdesk_ticket_message)=2
  and (select count(*) from helpdesk_ticket t join membership_role m on (t.school_id,t.assigned_subject)=(m.school_id,m.subject)
       where t.school_id='ab100000-0000-4000-8000-000000000001' and t.id='ad890000-0000-4000-8002-000000000001'
         and t.state='IN_PROGRESS' and t.revision=5 and m.role_id='ad890000-0000-4000-8000-000000000005')=1
  and not exists(select 1 from membership_role where role_id='ad890000-0000-4000-8000-000000000004')
  and (select count(*) from audit_event)=7
  and not exists (select 1 from expected e where (select count(*) from audit_event a
     join membership_role m on (a.school_id,a.actor_subject)=(m.school_id,m.subject)
     where (a.school_id,a.resource_id,a.action,m.role_id)=(e.school,e.resource,e.action,e.actor_role)
       and a.target_resource_id is null
       and case when a.action in ('school.role.assigned','school.role.revoked') then
          exists(select 1 from membership_role q where (q.school_id,q.subject,q.role_id)
            =(a.school_id,a.target_subject,'ad890000-0000-4000-8000-000000000003'))
          else a.target_subject is null end)<>e.n)
  then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v89_helpdesk_recovery_audit() from public,edu_app;
commit;
