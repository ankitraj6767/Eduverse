-- V87+ signed private staff terminology. Fresh disposable local synthetic DB only.
-- Apply after demo-school.sql with live-report-card-fixtures.py's five signed actor subjects.
--   EDUVERSE_SMOKE_STAFF_TERMINOLOGY_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-staff-terminology-live/exact-labels.test.mjs
-- Then SELECT public.qa_v87_staff_terminology_audit() as the disposable migration owner; expect 'unchanged'.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'publisher_subject');

create temporary table qa_terms_roles(role_id uuid,label varchar(100),subject varchar(255),permissions text[]) on commit drop;
insert into qa_terms_roles values
 ('ad870000-0000-4000-8000-000000000001','Synthetic Independent Branding and Module Operator', :'registrar_subject',
   array['schools.modules.manage','schools.brand.configure']),
 ('ad870000-0000-4000-8000-000000000002','Synthetic Terminology Configure Only', :'reviewer_subject',
   array['staff_terminology.configure']),
 ('ad870000-0000-4000-8000-000000000003','Synthetic Terminology Read Only', :'publisher_subject',
   array['staff_terminology.read']),
 ('ad870000-0000-4000-8000-000000000004','Synthetic Ordinary Academic Reader', :'guardian_subject',
   array['academics.read','students.read']);
insert into school_role(school_id,id,label)
select m.school_id,f.role_id,f.label from qa_terms_roles f join school_membership m on m.subject=f.subject;
insert into role_permission(school_id,role_id,permission)
select r.school_id,r.id,p.permission from school_role r join qa_terms_roles f on r.id=f.role_id
cross join lateral unnest(f.permissions) p(permission);
insert into membership_role(school_id,subject,role_id)
select r.school_id,f.subject,r.id from school_role r join qa_terms_roles f on r.id=f.role_id;

insert into academic_year(school_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad870000-0000-4000-8001-000000000001','QA Fixed Academic Year','2025-01-01','2025-12-31'),
 ('ab100000-0000-4000-8000-000000000002','ad870000-0000-4000-8001-000000000002','QA Willow Academic Year','2025-01-01','2025-12-31');
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','ad870000-0000-4000-8001-000000000001','ad870000-0000-4000-8002-000000000001','QA Original Class Name','A'),
 ('ab100000-0000-4000-8000-000000000002','ad870000-0000-4000-8001-000000000002','ad870000-0000-4000-8002-000000000002','QA Willow Class Name','B');
insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','ad870000-0000-4000-8003-000000000001','QA-TERM-01','Synthetic Private Learner');
insert into student_placement(school_id,year_id,class_id,student_id,placed_at) values
 ('ab100000-0000-4000-8000-000000000001','ad870000-0000-4000-8001-000000000001','ad870000-0000-4000-8002-000000000001',
  'ad870000-0000-4000-8003-000000000001','2025-01-05T09:00:00+05:30');
insert into student_account(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','ad870000-0000-4000-8003-000000000001', :'student_subject');
insert into guardian_relationship(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','ad870000-0000-4000-8003-000000000001', :'guardian_subject');

create function public.qa_v87_staff_terminology_baseline() returns jsonb language sql stable as $qa$
 select jsonb_build_object(
  'school',(select jsonb_agg(to_jsonb(s)-'brand_revision' order by id) from school s),
  'classes',(select jsonb_agg(to_jsonb(c) order by school_id,id) from academic_class c),
  'years',(select jsonb_agg(to_jsonb(y) order by school_id,id) from academic_year y),
  'roles',(select jsonb_agg(to_jsonb(r) order by school_id,id) from school_role r),
  'permissions',(select jsonb_agg(to_jsonb(p) order by school_id,role_id,permission) from role_permission p),
  'members',(select jsonb_agg(to_jsonb(m) order by school_id,subject) from school_membership m),
  'assignment',(select jsonb_agg(to_jsonb(a) order by school_id,subject,role_id) from membership_role a),
  'students',(select jsonb_agg(to_jsonb(s) order by school_id,id) from student s),
  'accounts',(select jsonb_agg(to_jsonb(s) order by school_id,student_id,subject) from student_account s),
  'guardians',(select jsonb_agg(to_jsonb(s) order by school_id,student_id,subject) from guardian_relationship s),
  'placement',(select jsonb_agg(to_jsonb(s) order by school_id,year_id,student_id) from student_placement s)
 )
$qa$;
revoke all on function public.qa_v87_staff_terminology_baseline() from public,edu_app;
create table public.qa_v87_terminology_before as select public.qa_v87_staff_terminology_baseline() contents;
revoke all on table public.qa_v87_terminology_before from public,edu_app;

create function public.qa_v87_staff_terminology_audit() returns text language sql stable as $qa$
 with expected(action,school,actor_role,n) as (
  values
   ('school.module.staff_terminology.enabled','ab100000-0000-4000-8000-000000000001'::uuid,'ad870000-0000-4000-8000-000000000001'::uuid,2),
   ('school.module.staff_terminology.disabled','ab100000-0000-4000-8000-000000000001','ad870000-0000-4000-8000-000000000001',1),
   ('school.module.staff_terminology.enabled','ab100000-0000-4000-8000-000000000002','ad870000-0000-4000-8000-000000000001',1),
   ('school.branding.updated','ab100000-0000-4000-8000-000000000001','ad870000-0000-4000-8000-000000000001',2),
   ('school.staff-terminology.changed','ab100000-0000-4000-8000-000000000001','ad870000-0000-4000-8000-000000000002',2)
 )
 select case when (select contents from public.qa_v87_terminology_before)=public.qa_v87_staff_terminology_baseline()
  and (select count(*) from school_staff_terminology)=1
  and (select count(*) from school_staff_terminology where school_id='ab100000-0000-4000-8000-000000000001'
        and revision=2 and class_term='YEAR_GROUP' and section_term='GROUP')=1
  and (select count(*) from school where (slug,locale,brand_revision) in (('cedar-school','en-IN',2),('willow-school','en-GB',0)))=2
  and (select count(*) from audit_event)=8
  and not exists (select 1 from expected e where (select count(*) from audit_event a join membership_role r
   on (a.school_id,a.actor_subject)=(r.school_id,r.subject)
   where (a.school_id,a.resource_id,a.action,r.role_id)=(e.school,e.school,e.action,e.actor_role)
     and a.target_resource_id is null and a.target_subject is null)<>e.n)
  then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v87_staff_terminology_audit() from public,edu_app;
commit;
