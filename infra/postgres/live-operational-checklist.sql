-- V79+ optional signed routine acceptance. Fresh disposable local synthetic DB only.
-- Apply after demo-school.sql; bind registrar_subject, reviewer_subject, publisher_subject,
-- guardian_subject, student_subject from live-report-card-fixtures.py. All are staff role slots.
--   EDUVERSE_SMOKE_OPERATIONAL_CHECKLIST_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-operational-checklist-live/routine.test.mjs
-- Afterward select public.qa_v79_operational_checklist_audit() as migration owner; expect 'unchanged'.
-- No templates, day records, personal data or school workflow settings are seeded.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'student_subject');
create temporary table qa_checklist_roles(role_id uuid,label varchar(100),subject varchar(255),permission text) on commit drop;
insert into qa_checklist_roles values
 ('ad790000-0000-4000-8000-000000000001','Synthetic Module Operator', :'registrar_subject','schools.modules.manage'),
 ('ad790000-0000-4000-8000-000000000002','Synthetic Routine Reader', :'reviewer_subject','operational_checklists.read'),
 ('ad790000-0000-4000-8000-000000000003','Synthetic Routine Configurer', :'publisher_subject','operational_checklists.configure'),
 ('ad790000-0000-4000-8000-000000000004','Synthetic Routine Marker', :'guardian_subject','operational_checklists.complete'),
 ('ad790000-0000-4000-8000-000000000005','Synthetic Routine Closer', :'student_subject','operational_checklists.close');
insert into school_role(school_id,id,label)
select m.school_id,r.role_id,r.label from qa_checklist_roles r join school_membership m on m.subject=r.subject;
insert into role_permission(school_id,role_id,permission)
select r.school_id,r.id,f.permission from qa_checklist_roles f join school_role r on r.id=f.role_id;
insert into membership_role(school_id,subject,role_id)
select r.school_id,f.subject,r.id from qa_checklist_roles f join school_role r on r.id=f.role_id;

-- Only the disposable migration owner can compare the immutable versions,
-- exact frozen-day history, and authorized audit actor counts.
create function public.qa_v79_operational_checklist_audit() returns text language sql stable as $qa$
 with t as (
  select * from school_checklist_template where school_id='ab100000-0000-4000-8000-000000000001'
   and kind='OPENING' and state='RETIRED' and revision=3 and version=2
 ), daily as (
  select d.* from school_checklist_day d join t on (d.school_id,d.template_id)=(t.school_id,t.id)
  where d.state='CLOSED' and d.revision=6 and d.template_version=1
 ), actual as (
  select c.code,c.checked,c.revision from school_checklist_change c join daily d
   on (c.school_id,c.template_id,c.on_day,c.template_version)=(d.school_id,d.template_id,d.on_day,d.template_version)
 ), audit_expectations(action,role,resource,parent,num) as (
  select 'checklist.template.configured','ad790000-0000-4000-8000-000000000003'::uuid,t.id,null::uuid,2 from t
  union all select 'checklist.template.retired','ad790000-0000-4000-8000-000000000003',t.id,null,1 from t
  union all select 'checklist.day.started','ad790000-0000-4000-8000-000000000004',d.id,d.template_id,1 from daily d
  union all select 'checklist.day.checked','ad790000-0000-4000-8000-000000000004',d.id,d.template_id,3 from daily d
  union all select 'checklist.day.unchecked','ad790000-0000-4000-8000-000000000004',d.id,d.template_id,1 from daily d
  union all select 'checklist.day.closed','ad790000-0000-4000-8000-000000000005',d.id,d.template_id,1 from daily d
 )
 select case when (select count(*) from t)=1 and (select count(*) from daily)=1
  and (select count(*) from school_checklist_template)=1 and (select count(*) from school_checklist_day)=1
  and (select count(*) from school_checklist_version)=2 and (select count(*) from school_checklist_item)=3
  and (select array_agg(code::text order by ordinal) from school_checklist_item where version=1)
       =array['SHARED_AREAS_READY','LEARNING_SUPPLIES_READY']
  and (select array_agg(code::text order by ordinal) from school_checklist_item where version=2)
       =array['WORKSPACE_TIDIED']
  and (select count(*) from school_checklist_change)=4
  and (select jsonb_agg(to_jsonb(actual) order by revision) from actual)
       ='[{"code":"SHARED_AREAS_READY","checked":true,"revision":2},
          {"code":"SHARED_AREAS_READY","checked":false,"revision":3},
          {"code":"SHARED_AREAS_READY","checked":true,"revision":4},
          {"code":"LEARNING_SUPPLIES_READY","checked":true,"revision":5}]'::jsonb
  and (select count(*) from audit_event where action like 'checklist.%')=9
  and (select count(*) from audit_expectations)=6
  and not exists(select 1 from audit_expectations e where (select count(*) from audit_event a
     join membership_role mr on (a.school_id,a.actor_subject)=(mr.school_id,mr.subject)
     where a.school_id='ab100000-0000-4000-8000-000000000001' and mr.role_id=e.role
       and a.resource_id=e.resource and a.action=e.action and a.target_resource_id is not distinct from e.parent)<>e.num)
  then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v79_operational_checklist_audit() from public, edu_app;
commit;
