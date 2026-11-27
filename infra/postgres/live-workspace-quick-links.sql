-- V88+ signed private workspace quick links; fresh isolated disposable local PostgreSQL only.
-- Apply after demo-school.sql using live-report-card-fixtures.py's five signed actor subjects.
--   EDUVERSE_SMOKE_WORKSPACE_QUICK_LINKS_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-workspace-quick-links-live/school-order.test.mjs
-- Then SELECT public.qa_v88_workspace_quick_links_audit() as the disposable migration owner; expect 'unchanged'.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'publisher_subject');

create temporary table qa_v88_pin_roles(school_id uuid,role_id uuid,label varchar(100),subject varchar(255),permissions text[]) on commit drop;
insert into qa_v88_pin_roles values
 ('ab100000-0000-4000-8000-000000000001','ad880000-0000-4000-8000-000000000001','Synthetic Module and Calendar Role Operator', :'registrar_subject',
   array['schools.modules.manage','schools.roles.manage','calendar.read']),
 ('ab100000-0000-4000-8000-000000000001','ad880000-0000-4000-8000-000000000002','Synthetic Quick Links Configure Only', :'reviewer_subject',
   array['workspace_quick_links.configure']),
 ('ab100000-0000-4000-8000-000000000001','ad880000-0000-4000-8000-000000000003','Synthetic Quick Links Reader and Academic Exam Sources', :'publisher_subject',
   array['workspace_quick_links.read','academics.read','exams.read']),
 ('ab100000-0000-4000-8000-000000000001','ad880000-0000-4000-8000-000000000004','Synthetic Independently Revocable Calendar Source', :'publisher_subject',
   array['calendar.read']),
 ('ab100000-0000-4000-8000-000000000001','ad880000-0000-4000-8000-000000000005','Synthetic Quick Links Reader with Academic Manage Only', :'guardian_subject',
   array['workspace_quick_links.read','academics.manage']),
 ('ab100000-0000-4000-8000-000000000002','ad880000-0000-4000-8000-000000000001','Synthetic Module Operator', :'registrar_subject',
   array['schools.modules.manage']),
 ('ab100000-0000-4000-8000-000000000002','ad880000-0000-4000-8000-000000000006','Synthetic Second School Quick Links Pure Reader', :'publisher_subject',
   array['workspace_quick_links.read']);
insert into school_role(school_id,id,label) select school_id,role_id,label from qa_v88_pin_roles;
insert into role_permission(school_id,role_id,permission)
select source.school_id,source.role_id,permission
from qa_v88_pin_roles source cross join lateral unnest(source.permissions) as grants(permission);
insert into membership_role(school_id,subject,role_id) select school_id,subject,role_id from qa_v88_pin_roles;

insert into academic_year(school_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad880000-0000-4000-8001-000000000001','QA Cedar Academic Year','2025-01-01','2025-12-31'),
 ('ab100000-0000-4000-8000-000000000002','ad880000-0000-4000-8001-000000000002','QA Willow Academic Year','2025-01-01','2025-12-31');
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','ad880000-0000-4000-8001-000000000001','ad880000-0000-4000-8002-000000000001','QA Private Academic Class','A'),
 ('ab100000-0000-4000-8000-000000000002','ad880000-0000-4000-8001-000000000002','ad880000-0000-4000-8002-000000000002','QA Willow Academic Class','B');
insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad880000-0000-4000-8001-000000000001','ad880000-0000-4000-8003-000000000001','QA Private Term','2025-01-01','2025-06-30');
insert into academic_subject(school_id,year_id,id,code,label) values
 ('ab100000-0000-4000-8000-000000000001','ad880000-0000-4000-8001-000000000001','ad880000-0000-4000-8004-000000000001','QA-MATH','QA Private Subject');
insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute,room,room_key,state,revision) values
 ('ab100000-0000-4000-8000-000000000001','ad880000-0000-4000-8001-000000000001','ad880000-0000-4000-8003-000000000001',
   'ad880000-0000-4000-8002-000000000001','ad880000-0000-4000-8004-000000000001','ad880000-0000-4000-8005-000000000001',
   'QA Private Exam Sentinel','2025-03-11',540,600,'QA Private Room','qa private room','PUBLISHED',1);
insert into school_calendar_event(school_id,id,year_id,class_id,title,event_kind,starts_on,ends_on,state,revision) values
 ('ab100000-0000-4000-8000-000000000001','ad880000-0000-4000-8005-000000000002','ad880000-0000-4000-8001-000000000001',null,
   'QA Private Calendar Sentinel','EVENT','2025-03-10','2025-03-10','PUBLISHED',1),
 ('ab100000-0000-4000-8000-000000000002','ad880000-0000-4000-8005-000000000003','ad880000-0000-4000-8001-000000000002',null,
   'QA Willow Calendar Sentinel','EVENT','2025-03-10','2025-03-10','PUBLISHED',1);
insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','ad880000-0000-4000-8006-000000000001','QA-PIN-01','QA Private Learner');
insert into student_placement(school_id,year_id,class_id,student_id,placed_at) values
 ('ab100000-0000-4000-8000-000000000001','ad880000-0000-4000-8001-000000000001','ad880000-0000-4000-8002-000000000001',
  'ad880000-0000-4000-8006-000000000001','2025-01-05T09:00:00+05:30');
insert into student_account(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','ad880000-0000-4000-8006-000000000001', :'student_subject');
insert into guardian_relationship(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','ad880000-0000-4000-8006-000000000001', :'guardian_subject');

create function public.qa_v88_workspace_pin_baseline() returns jsonb language sql stable as $qa$
 select jsonb_build_object(
   'schools',(select jsonb_agg(to_jsonb(s) order by id) from school s),
   'memberships',(select jsonb_agg(to_jsonb(m) order by school_id,subject) from school_membership m),
   'roles',(select jsonb_agg(to_jsonb(r) order by school_id,id) from school_role r),
   'permissions',(select jsonb_agg(to_jsonb(p) order by school_id,role_id,permission) from role_permission p),
   'role_assignments',(select jsonb_agg(to_jsonb(m) order by school_id,subject,role_id) from membership_role m),
   'years',(select jsonb_agg(to_jsonb(y) order by school_id,id) from academic_year y),
   'classes',(select jsonb_agg(to_jsonb(c) order by school_id,id) from academic_class c),
   'terms',(select jsonb_agg(to_jsonb(t) order by school_id,id) from academic_term t),
   'subjects',(select jsonb_agg(to_jsonb(s) order by school_id,id) from academic_subject s),
   'exams',(select jsonb_agg(to_jsonb(e) order by school_id,id) from exam_session e),
   'calendar',(select jsonb_agg(to_jsonb(e) order by school_id,id) from school_calendar_event e),
   'students',(select jsonb_agg(to_jsonb(s) order by school_id,id) from student s),
   'placements',(select jsonb_agg(to_jsonb(p) order by school_id,year_id,student_id) from student_placement p),
   'student_accounts',(select jsonb_agg(to_jsonb(a) order by school_id,student_id,subject) from student_account a),
   'guardians',(select jsonb_agg(to_jsonb(g) order by school_id,student_id,subject) from guardian_relationship g)
 )
$qa$;
revoke all on function public.qa_v88_workspace_pin_baseline() from public,edu_app;
create table public.qa_v88_workspace_pin_before as select public.qa_v88_workspace_pin_baseline() contents;
revoke all on table public.qa_v88_workspace_pin_before from public,edu_app;

create function public.qa_v88_workspace_quick_links_audit() returns text language sql stable as $qa$
 with identifiers(cedar,willow,operator,config,reader,calendar_role) as (
  values ('ab100000-0000-4000-8000-000000000001'::uuid,'ab100000-0000-4000-8000-000000000002'::uuid,
          'ad880000-0000-4000-8000-000000000001'::uuid,'ad880000-0000-4000-8000-000000000002'::uuid,
          'ad880000-0000-4000-8000-000000000003'::uuid,'ad880000-0000-4000-8000-000000000004'::uuid)
 ), expected(action,school,resource,actor_role,target_role,n) as (
  select 'school.workspace-quick-links.changed',cedar,cedar,config,null::uuid,2 from identifiers union all
  select 'school.module.workspace_quick_links.enabled',cedar,cedar,operator,null,2 from identifiers union all
  select 'school.module.workspace_quick_links.disabled',cedar,cedar,operator,null,1 from identifiers union all
  select 'school.module.workspace_quick_links.enabled',willow,willow,operator,null,1 from identifiers union all
  select 'school.module.exams.disabled',cedar,cedar,operator,null,1 from identifiers union all
  select 'school.module.exams.enabled',cedar,cedar,operator,null,1 from identifiers union all
  select 'school.module.calendar.disabled',cedar,cedar,operator,null,1 from identifiers union all
  select 'school.module.calendar.enabled',cedar,cedar,operator,null,1 from identifiers union all
  select 'school.role.revoked',cedar,calendar_role,operator,reader,1 from identifiers union all
  select 'school.role.assigned',cedar,calendar_role,operator,reader,1 from identifiers
 )
 select case when (select contents from public.qa_v88_workspace_pin_before)=public.qa_v88_workspace_pin_baseline()
  and (select count(*) from school_workspace_quick_links)=1
  and exists(select 1 from school_workspace_quick_links p,identifiers i where p.school_id=i.cedar and p.revision=2
    and p.links='["ACADEMIC_SETUP","EXAM_CALENDAR","CURRICULUM","SCHOOL_CALENDAR"]'::jsonb)
  and (select count(*) from school_module_setting)=4
  and (select count(*) from school_module_setting s,identifiers i where s.enabled and (
    (s.school_id=i.cedar and s.module_key='workspace_quick_links' and s.revision=3)
    or (s.school_id=i.willow and s.module_key='workspace_quick_links' and s.revision=1)
    or (s.school_id=i.cedar and s.module_key in ('exams','calendar') and s.revision=2)))=4
  and (select count(*) from audit_event)=12
  and not exists(select 1 from expected e where (select count(*) from audit_event a
    join membership_role actor on (a.school_id,a.actor_subject)=(actor.school_id,actor.subject)
    where (a.school_id,a.action,a.resource_id,actor.role_id)=(e.school,e.action,e.resource,e.actor_role)
      and a.target_resource_id is null
      and (case when e.target_role is null then a.target_subject is null else
        exists(select 1 from membership_role target where (target.school_id,target.subject,target.role_id)=(e.school,a.target_subject,e.target_role))
      end))<>e.n)
 then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v88_workspace_quick_links_audit() from public,edu_app;
commit;
