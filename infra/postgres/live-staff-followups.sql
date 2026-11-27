-- V90+ signed exact staff follow-ups. Fresh isolated local synthetic database only.
-- Apply after demo-school.sql using five signed actors from live-report-card-fixtures.py.
--   EDUVERSE_SMOKE_STAFF_FOLLOWUPS_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-staff-followups-live/own-review.test.mjs
-- Then SELECT public.qa_v90_staff_followups_audit() as the disposable migration owner; expect 'unchanged'.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'reviewer_subject');
create temporary table qa_followup_roles(school_id uuid,role_id uuid,label varchar(100),subject varchar(255),permissions text[]) on commit drop;
insert into qa_followup_roles values
 ('ab100000-0000-4000-8000-000000000001','ad900000-0000-4000-8000-000000000001','Synthetic Follow-up Module and School Zone Operator',
   :'registrar_subject',array['schools.modules.manage','schools.brand.configure']),
 ('ab100000-0000-4000-8000-000000000002','ad900000-0000-4000-8000-000000000001','Synthetic Follow-up Module Operator',
   :'registrar_subject',array['schools.modules.manage']),
 ('ab100000-0000-4000-8000-000000000001','ad900000-0000-4000-8000-000000000002','Synthetic Owner', :'reviewer_subject',array['staff_followups.own']),
 ('ab100000-0000-4000-8000-000000000002','ad900000-0000-4000-8000-000000000002','Synthetic Owner in the Other School', :'reviewer_subject',
   array['staff_followups.own']),
 ('ab100000-0000-4000-8000-000000000001','ad900000-0000-4000-8000-000000000003','Synthetic Peer Owner', :'publisher_subject',array['staff_followups.own']),
 ('ab100000-0000-4000-8000-000000000001','ad900000-0000-4000-8000-000000000004','Synthetic Independent Checklists Reader', :'guardian_subject',
   array['operational_checklists.read']);
insert into school_role(school_id,id,label) select school_id,role_id,label from qa_followup_roles;
insert into role_permission(school_id,role_id,permission)
select r.school_id,r.role_id,p.permission from qa_followup_roles r cross join lateral unnest(r.permissions) p(permission);
insert into membership_role(school_id,subject,role_id) select school_id,subject,role_id from qa_followup_roles;

insert into school_staff_followup(school_id,id,staff_subject,operation_id,kind,priority,due_on,created_school_day,timezone)
 values ('ab100000-0000-4000-8000-000000000001','ad900000-0000-4000-8004-000000000001', :'reviewer_subject',
 'ad900000-0000-4000-8003-000000000001','REVIEW_SUPPLY_LEVEL','NORMAL','2024-01-05','2024-01-01','Asia/Kolkata');

-- Existing checklist and its one checked item are independent from follow-ups.
insert into school_module_setting(school_id,module_key,enabled,revision) values
 ('ab100000-0000-4000-8000-000000000001','operational_checklists',true,1);
insert into school_checklist_template(school_id,id,kind,state,revision,version) values
 ('ab100000-0000-4000-8000-000000000001','ad900000-0000-4000-8001-000000000001','OPENING','ACTIVE',1,1);
insert into school_checklist_version(school_id,template_id,version) values
 ('ab100000-0000-4000-8000-000000000001','ad900000-0000-4000-8001-000000000001',1);
insert into school_checklist_item(school_id,template_id,version,ordinal,code) values
 ('ab100000-0000-4000-8000-000000000001','ad900000-0000-4000-8001-000000000001',1,1,'EQUIPMENT_STORED');
insert into school_checklist_day(school_id,template_id,on_day,id,template_version,state,revision) values
 ('ab100000-0000-4000-8000-000000000001','ad900000-0000-4000-8001-000000000001','2024-01-05',
  'ad900000-0000-4000-8002-000000000001',1,'CLOSED',3);
insert into school_checklist_change(school_id,template_id,on_day,template_version,code,revision,checked) values
 ('ab100000-0000-4000-8000-000000000001','ad900000-0000-4000-8001-000000000001','2024-01-05',1,'EQUIPMENT_STORED',2,true);

create function public.qa_v90_staff_followup_baseline() returns jsonb language sql stable as $qa$
 select jsonb_build_object(
  'schools',(select jsonb_agg(to_jsonb(v)-'brand_revision' order by id) from school v),
  'members',(select jsonb_agg(to_jsonb(v) order by school_id,subject) from school_membership v),
  'roles',(select jsonb_agg(to_jsonb(v) order by school_id,id) from school_role v),
  'permissions',(select jsonb_agg(to_jsonb(v) order by school_id,role_id,permission) from role_permission v),
  'roleAssignments',(select jsonb_agg(to_jsonb(v) order by school_id,subject,role_id) from membership_role v),
  'checklistModule',(select jsonb_agg(to_jsonb(v) order by school_id) from school_module_setting v where module_key='operational_checklists'),
  'checklistTemplate',(select jsonb_agg(to_jsonb(v) order by school_id,id) from school_checklist_template v),
  'checklistVersion',(select jsonb_agg(to_jsonb(v) order by school_id,template_id,version) from school_checklist_version v),
  'checklistItem',(select jsonb_agg(to_jsonb(v) order by school_id,template_id,version,ordinal) from school_checklist_item v),
  'checklistDay',(select jsonb_agg(to_jsonb(v) order by school_id,template_id,on_day) from school_checklist_day v),
  'checklistChange',(select jsonb_agg(to_jsonb(v) order by school_id,template_id,on_day,revision) from school_checklist_change v),
  'oldFollowup',(select to_jsonb(v)-array['state','revision'] from school_staff_followup v
                  where school_id='ab100000-0000-4000-8000-000000000001' and id='ad900000-0000-4000-8004-000000000001')
 )
$qa$;
revoke all on function public.qa_v90_staff_followup_baseline() from public,edu_app;
create table public.qa_v90_staff_followup_before as select public.qa_v90_staff_followup_baseline() contents;
revoke all on table public.qa_v90_staff_followup_before from public,edu_app;

create function public.qa_v90_staff_followups_audit() returns text language sql stable as $qa$
 with expected_rows(school,owner_role,operation,kind,priority,zone,state,revision,days_from_creation) as (
  values
   ('ab100000-0000-4000-8000-000000000001'::uuid,'ad900000-0000-4000-8000-000000000002'::uuid,
    'ad900000-0000-4000-8003-000000000001'::uuid,'REVIEW_SUPPLY_LEVEL','NORMAL','Asia/Kolkata','DISMISSED',2,4),
   ('ab100000-0000-4000-8000-000000000001','ad900000-0000-4000-8000-000000000002',
    'ad900000-0000-4000-8003-000000000002','CHECK_SHARED_EQUIPMENT','NORMAL','Asia/Kolkata','COMPLETED',2,0),
   ('ab100000-0000-4000-8000-000000000001','ad900000-0000-4000-8000-000000000002',
    'ad900000-0000-4000-8003-000000000003','PREPARE_SHARED_MATERIALS','HIGH','Asia/Kolkata','OPEN',1,90),
   ('ab100000-0000-4000-8000-000000000001','ad900000-0000-4000-8000-000000000003',
    'ad900000-0000-4000-8003-000000000002','REVIEW_ROOM_SETUP','HIGH','Asia/Kolkata','OPEN',1,1),
   ('ab100000-0000-4000-8000-000000000002','ad900000-0000-4000-8000-000000000002',
    'ad900000-0000-4000-8003-000000000002','CHECK_RESOURCE_RETURN','NORMAL','Europe/London','OPEN',1,1)
 ), actual as (
   select a.*,e.owner_role, e.operation
   from school_staff_followup a join membership_role m on (a.school_id,a.staff_subject)=(m.school_id,m.subject)
   join expected_rows e on (a.school_id,m.role_id,a.operation_id,a.kind,a.priority,a.timezone,a.state,a.revision,a.due_on-a.created_school_day)
       =(e.school,e.owner_role,e.operation,e.kind,e.priority,e.zone,e.state,e.revision,e.days_from_creation)
 ), expected_audit(action,school,resource,actor_role,n) as (
   select 'staff.followup.created',school_id,id,owner_role,1 from actual where operation<>'ad900000-0000-4000-8003-000000000001'
   union all select 'staff.followup.completed',school_id,id,owner_role,1 from actual where state='COMPLETED'
   union all select 'staff.followup.dismissed',school_id,id,owner_role,1 from actual where state='DISMISSED'
   union all select 'school.module.staff_followups.enabled','ab100000-0000-4000-8000-000000000001',
         'ab100000-0000-4000-8000-000000000001','ad900000-0000-4000-8000-000000000001',2
   union all select 'school.module.staff_followups.disabled','ab100000-0000-4000-8000-000000000001',
         'ab100000-0000-4000-8000-000000000001','ad900000-0000-4000-8000-000000000001',1
   union all select 'school.module.staff_followups.enabled','ab100000-0000-4000-8000-000000000002',
         'ab100000-0000-4000-8000-000000000002','ad900000-0000-4000-8000-000000000001',1
   union all select 'school.branding.updated','ab100000-0000-4000-8000-000000000001',
         'ab100000-0000-4000-8000-000000000001','ad900000-0000-4000-8000-000000000001',2
 )
 select case when (select contents from public.qa_v90_staff_followup_before)=public.qa_v90_staff_followup_baseline()
  and (select count(*) from school_staff_followup)=5 and (select count(*) from actual)=5
  and (select count(*) from expected_audit)=10 and (select count(*) from audit_event)=12
  and not exists(select 1 from expected_audit e where (select count(*) from audit_event a join membership_role m
    on (a.school_id,a.actor_subject)=(m.school_id,m.subject)
    where (a.school_id,a.resource_id,a.action,m.role_id)=(e.school,e.resource,e.action,e.actor_role)
      and a.target_resource_id is null and a.target_subject is null)<>e.n)
  and not has_column_privilege('edu_app','school_staff_followup','due_on','UPDATE')
  and not has_table_privilege('edu_app','school_staff_followup','DELETE')
  and not exists(select 1 from student)
  then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v90_staff_followups_audit() from public,edu_app;
commit;
