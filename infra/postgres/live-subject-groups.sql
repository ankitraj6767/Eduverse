-- V91+ same-year subject groups. Fresh disposable synthetic PostgreSQL only.
-- Apply after demo-school.sql with live-report-card-fixtures.py's five signed actors.
--   EDUVERSE_SMOKE_SUBJECT_GROUPS_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-subject-groups-live/retired-order.test.mjs
-- Then SELECT public.qa_v91_subject_groups_audit() as the disposable migration owner; expect 'unchanged'.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'publisher_subject');
create temporary table qa_groups_roles(role_id uuid,label varchar(100),subject varchar(255),permissions text[]) on commit drop;
insert into qa_groups_roles values
 ('ad910000-0000-4000-8000-000000000001','Synthetic Catalog and Module Operator Without Subject Group Access', :'registrar_subject',
   array['schools.modules.manage','academics.read','academics.manage']),
 ('ad910000-0000-4000-8000-000000000002','Synthetic Explicit Group Manager', :'reviewer_subject',
   array['academics.read','academics.manage','subject_groups.read','subject_groups.manage']),
 ('ad910000-0000-4000-8000-000000000003','Synthetic Exact Group Reader', :'publisher_subject',
   array['academics.read','subject_groups.read']),
 ('ad910000-0000-4000-8000-000000000004','Synthetic Group Grants Without Academic Manage', :'guardian_subject',
   array['academics.read','subject_groups.read','subject_groups.manage']),
 ('ad910000-0000-4000-8000-000000000005','Synthetic Group Grants Without Academic Read', :'student_subject',
   array['academics.manage','subject_groups.read','subject_groups.manage']);
insert into school_role(school_id,id,label)
select m.school_id,g.role_id,g.label from school_membership m join qa_groups_roles g on g.subject=m.subject;
insert into role_permission(school_id,role_id,permission)
select r.school_id,r.id,p.permission from school_role r join qa_groups_roles g on r.id=g.role_id
cross join lateral unnest(g.permissions) p(permission);
insert into membership_role(school_id,subject,role_id)
select r.school_id,g.subject,r.id from school_role r join qa_groups_roles g on r.id=g.role_id;
insert into academic_year(school_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad910000-0000-4000-8001-000000000001','QA Group Source Year','2025-01-01','2025-12-31'),
 ('ab100000-0000-4000-8000-000000000001','ad910000-0000-4000-8001-000000000002','QA Group Other Cedar Year','2026-01-01','2026-12-31'),
 ('ab100000-0000-4000-8000-000000000002','ad910000-0000-4000-8001-000000000003','QA Group Willow Year','2025-01-01','2025-12-31');
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','ad910000-0000-4000-8001-000000000001','ad910000-0000-4000-8002-000000000001','QA Private Class','A'),
 ('ab100000-0000-4000-8000-000000000002','ad910000-0000-4000-8001-000000000003','ad910000-0000-4000-8002-000000000002','QA Willow Class','A');
insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad910000-0000-4000-8001-000000000001','ad910000-0000-4000-8003-000000000001','QA Private Term','2025-01-01','2025-06-30');
insert into academic_subject(school_id,year_id,id,code,label) values
 ('ab100000-0000-4000-8000-000000000001','ad910000-0000-4000-8001-000000000001','ad910000-0000-4000-8004-000000000001','QA-RATES','QA Rates'),
 ('ab100000-0000-4000-8000-000000000001','ad910000-0000-4000-8001-000000000001','ad910000-0000-4000-8004-000000000002','QA-PATTERNS','QA Patterns'),
 ('ab100000-0000-4000-8000-000000000001','ad910000-0000-4000-8001-000000000001','ad910000-0000-4000-8004-000000000003','QA-MODELS','QA Models'),
 ('ab100000-0000-4000-8000-000000000001','ad910000-0000-4000-8001-000000000002','ad910000-0000-4000-8004-000000000004','QA-OTHER','QA Other Year Subject'),
 ('ab100000-0000-4000-8000-000000000002','ad910000-0000-4000-8001-000000000003','ad910000-0000-4000-8004-000000000005','QA-FOREIGN','QA Willow Subject');
insert into class_timetable_period(school_id,year_id,class_id,term_id,id,subject_id,teacher_subject,room,room_key,weekday,starts_minute,ends_minute) values
 ('ab100000-0000-4000-8000-000000000001','ad910000-0000-4000-8001-000000000001','ad910000-0000-4000-8002-000000000001',
  'ad910000-0000-4000-8003-000000000001','ad910000-0000-4000-8005-000000000001','ad910000-0000-4000-8004-000000000002',
  :'reviewer_subject','QA Private Room','qa private room',2,600,660);
insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','ad910000-0000-4000-8006-000000000001','QA-GRP-001','Synthetic Private Learner');
insert into student_placement(school_id,year_id,class_id,student_id,placed_at) values
 ('ab100000-0000-4000-8000-000000000001','ad910000-0000-4000-8001-000000000001','ad910000-0000-4000-8002-000000000001',
  'ad910000-0000-4000-8006-000000000001','2025-01-06T08:00:00+05:30');
insert into student_account(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','ad910000-0000-4000-8006-000000000001', :'student_subject');
insert into guardian_relationship(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','ad910000-0000-4000-8006-000000000001', :'guardian_subject');

create function public.qa_v91_subject_groups_baseline() returns jsonb language sql stable as $qa$
 select jsonb_build_object(
  'schools',(select jsonb_agg(to_jsonb(v) order by id) from school v),
  'roles',(select jsonb_agg(to_jsonb(v) order by school_id,id) from school_role v),
  'members',(select jsonb_agg(to_jsonb(v) order by school_id,subject) from school_membership v),
  'permissions',(select jsonb_agg(to_jsonb(v) order by school_id,role_id,permission) from role_permission v),
  'assignments',(select jsonb_agg(to_jsonb(v) order by school_id,subject,role_id) from membership_role v),
  'years',(select jsonb_agg(to_jsonb(v) order by school_id,id) from academic_year v),
  'classes',(select jsonb_agg(to_jsonb(v) order by school_id,id) from academic_class v),
  'terms',(select jsonb_agg(to_jsonb(v) order by school_id,id) from academic_term v),
  'subjects',(select jsonb_agg(to_jsonb(v) order by school_id,year_id,id) from academic_subject v),
  'timetable',(select jsonb_agg(to_jsonb(v) order by school_id,id) from class_timetable_period v),
  'learners',(select jsonb_agg(to_jsonb(v) order by school_id,id) from student v),
  'placements',(select jsonb_agg(to_jsonb(v) order by school_id,year_id,student_id) from student_placement v),
  'studentAccounts',(select jsonb_agg(to_jsonb(v) order by school_id,student_id,subject) from student_account v),
  'guardians',(select jsonb_agg(to_jsonb(v) order by school_id,student_id,subject) from guardian_relationship v)
 )
$qa$;
revoke all on function public.qa_v91_subject_groups_baseline() from public,edu_app;
create table public.qa_v91_groups_before as select public.qa_v91_subject_groups_baseline() contents;
revoke all on table public.qa_v91_groups_before from public,edu_app;

create function public.qa_v91_subject_groups_audit() returns text language sql stable as $qa$
 with exact_groups as (
  select * from school_subject_group where code='RATES-SET'
   and ((school_id,year_id,state,revision,version)
       =('ab100000-0000-4000-8000-000000000001','ad910000-0000-4000-8001-000000000001','RETIRED',3,2)
    or (school_id,year_id,state,revision,version)
       =('ab100000-0000-4000-8000-000000000002','ad910000-0000-4000-8001-000000000003','ACTIVE',1,1))
 ), manifests as (
   select v.school_id,v.version,v.label,array_agg(m.subject_id order by m.ordinal) subjects
   from school_subject_group_version v join exact_groups g
     on (v.school_id,v.year_id,v.code)=(g.school_id,g.year_id,g.code)
   join school_subject_group_member m
     on (m.school_id,m.year_id,m.code,m.version)=(v.school_id,v.year_id,v.code,v.version)
   group by v.school_id,v.version,v.label
 ), expected(action,school,resource,actor_role,n) as (
  select 'academic.subject-group.created',g.school_id,g.id,'ad910000-0000-4000-8000-000000000002'::uuid,1 from exact_groups g
  union all select 'academic.subject-group.updated',g.school_id,g.id,'ad910000-0000-4000-8000-000000000002',1
      from exact_groups g where g.state='RETIRED'
  union all select 'academic.subject-group.retired',g.school_id,g.id,'ad910000-0000-4000-8000-000000000002',1
      from exact_groups g where g.state='RETIRED'
  union all select 'school.module.subject_groups.enabled','ab100000-0000-4000-8000-000000000001',
       'ab100000-0000-4000-8000-000000000001','ad910000-0000-4000-8000-000000000001',2
  union all select 'school.module.subject_groups.disabled','ab100000-0000-4000-8000-000000000001',
       'ab100000-0000-4000-8000-000000000001','ad910000-0000-4000-8000-000000000001',1
  union all select 'school.module.subject_groups.enabled','ab100000-0000-4000-8000-000000000002',
       'ab100000-0000-4000-8000-000000000002','ad910000-0000-4000-8000-000000000001',1
 )
 select case when (select contents from public.qa_v91_groups_before)=public.qa_v91_subject_groups_baseline()
  and (select count(*) from school_subject_group)=2 and (select count(*) from exact_groups)=2
  and (select count(*) from school_subject_group_version)=3 and (select count(*) from school_subject_group_member)=5
  and (select count(*) from manifests)=3
  and (select count(*) from manifests where (school_id,version,label,subjects) in (
   ('ab100000-0000-4000-8000-000000000001'::uuid,1,'QA Café Group',
     array['ad910000-0000-4000-8004-000000000002','ad910000-0000-4000-8004-000000000001']::uuid[]),
   ('ab100000-0000-4000-8000-000000000001',2,'QA Café Group',
     array['ad910000-0000-4000-8004-000000000001','ad910000-0000-4000-8004-000000000002']::uuid[]),
   ('ab100000-0000-4000-8000-000000000002',1,'QA Willow Group',
     array['ad910000-0000-4000-8004-000000000005']::uuid[])
  ))=3
  and (select count(*) from audit_event)=8 and (select count(*) from expected)=7
  and not exists(select 1 from expected e where (select count(*) from audit_event a join membership_role m
    on (a.school_id,a.actor_subject)=(m.school_id,m.subject)
    where (a.school_id,a.resource_id,a.action,m.role_id)=(e.school,e.resource,e.action,e.actor_role)
      and a.target_resource_id is null and a.target_subject is null)<>e.n)
  and not has_table_privilege('edu_app','school_subject_group_member','UPDATE,DELETE')
  and not has_table_privilege('edu_app','school_subject_group_version','UPDATE,DELETE')
  then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v91_subject_groups_audit() from public,edu_app;
commit;
