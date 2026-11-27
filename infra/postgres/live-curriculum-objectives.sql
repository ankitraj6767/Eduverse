-- V82+ signed private curriculum objectives acceptance; disposable local synthetic DB only.
-- Apply after demo-school.sql. Bind registrar_subject, reviewer_subject, publisher_subject,
-- guardian_subject and student_subject (live-report-card-fixtures.py).
--   EDUVERSE_SMOKE_CURRICULUM_OBJECTIVES_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-curriculum-objectives-live/immutable-published.test.mjs
-- Verify afterward as disposable owner: select public.qa_v82_curriculum_objectives_audit(); expect 'unchanged'.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'guardian_subject');
create temporary table qa_objective_roles(role_id uuid,label varchar(100),subject varchar(255),permissions text[]) on commit drop;
insert into qa_objective_roles values
 ('ad820000-0000-4000-8000-000000000001','Synthetic Module Operator', :'registrar_subject',
   array['schools.modules.manage','curriculum_objectives.read']),
 ('ad820000-0000-4000-8000-000000000002','Synthetic Objective Dual Grant Author', :'reviewer_subject',
   array['academics.read','curriculum_objectives.draft','curriculum_objectives.publish']),
 ('ad820000-0000-4000-8000-000000000003','Synthetic Objective Reviewer Publisher', :'publisher_subject',
   array['academics.read','curriculum_objectives.publish']),
 ('ad820000-0000-4000-8000-000000000004','Synthetic Published Reader', :'guardian_subject',
   array['academics.read','curriculum_objectives.read']),
 ('ad820000-0000-4000-8000-000000000005','Synthetic Academic Directory Only', :'student_subject',
   array['academics.read']);
insert into school_role(school_id,id,label)
select m.school_id,f.role_id,f.label from qa_objective_roles f join school_membership m on m.subject=f.subject;
insert into role_permission(school_id,role_id,permission)
select r.school_id,r.id,p.permission from school_role r join qa_objective_roles f on r.id=f.role_id
cross join lateral unnest(f.permissions) p(permission);
insert into membership_role(school_id,subject,role_id)
select r.school_id,f.subject,r.id from school_role r join qa_objective_roles f on r.id=f.role_id;

-- Exact year/term/class/subject keys in two schools and one second configured Cedar year.
-- No allocations, learner outcomes or directory records are required or seeded.
insert into academic_year(school_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad820000-0000-4000-8001-000000000001','QA Curriculum Year','2020-01-01','2020-12-31'),
 ('ab100000-0000-4000-8000-000000000001','ad820000-0000-4000-8001-000000000002','QA Other Cedar Year','2021-01-01','2021-12-31'),
 ('ab100000-0000-4000-8000-000000000002','ad820000-0000-4000-8001-000000000003','QA Other School Year','2020-01-01','2020-12-31');
insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad820000-0000-4000-8001-000000000001','ad820000-0000-4000-8002-000000000001','QA Curriculum Term','2020-01-01','2020-05-31'),
 ('ab100000-0000-4000-8000-000000000001','ad820000-0000-4000-8001-000000000002','ad820000-0000-4000-8002-000000000002','QA Other Cedar Term','2021-01-01','2021-05-31'),
 ('ab100000-0000-4000-8000-000000000002','ad820000-0000-4000-8001-000000000003','ad820000-0000-4000-8002-000000000003','QA Other School Term','2020-01-01','2020-05-31');
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','ad820000-0000-4000-8001-000000000001','ad820000-0000-4000-8003-000000000001','QA Cedar Class','A'),
 ('ab100000-0000-4000-8000-000000000001','ad820000-0000-4000-8001-000000000002','ad820000-0000-4000-8003-000000000002','QA Other Cedar Class','B'),
 ('ab100000-0000-4000-8000-000000000002','ad820000-0000-4000-8001-000000000003','ad820000-0000-4000-8003-000000000003','QA Willow Class','C');
insert into academic_subject(school_id,year_id,id,code,label) values
 ('ab100000-0000-4000-8000-000000000001','ad820000-0000-4000-8001-000000000001','ad820000-0000-4000-8004-000000000001','QA-RATES','QA Rates'),
 ('ab100000-0000-4000-8000-000000000001','ad820000-0000-4000-8001-000000000002','ad820000-0000-4000-8004-000000000002','QA-OTHER','QA Other Cedar Subject'),
 ('ab100000-0000-4000-8000-000000000002','ad820000-0000-4000-8001-000000000003','ad820000-0000-4000-8004-000000000003','QA-SERIES','QA Other School Subject');

-- Two immutable contents; withdraw version one without exposing or rewriting version two.
create function public.qa_v82_curriculum_objectives_audit() returns text language sql stable as $qa$
 with pointer as (
  select p.* from school_objective_pointer p where (p.school_id,p.year_id,p.term_id,p.class_id,p.subject_id)
   =('ab100000-0000-4000-8000-000000000001','ad820000-0000-4000-8001-000000000001','ad820000-0000-4000-8002-000000000001',
     'ad820000-0000-4000-8003-000000000001','ad820000-0000-4000-8004-000000000001')
     and p.revision=4 and p.published_id is null
 ), snapshots as (
  select s.*,s.id=p.draft_id as current_draft from school_objective_snapshot s join pointer p
   on (p.school_id,p.year_id,p.term_id,p.class_id,p.subject_id)=(s.school_id,s.year_id,s.term_id,s.class_id,s.subject_id)
   join membership_role ar on (s.school_id,s.author_subject)=(ar.school_id,ar.subject)
   where ar.role_id='ad820000-0000-4000-8000-000000000002'
   and ((s.id=p.draft_id and s.objectives='["Compare weighted averages","Explain the chosen units"]'::jsonb)
     or (s.id<>p.draft_id and s.objectives='["Model a café inventory","Compare unit rates"]'::jsonb))
 ), expected(action,role_id,school,subject_id,snapshot_id) as (
  select 'curriculum.objectives.drafted','ad820000-0000-4000-8000-000000000002'::uuid,school_id,subject_id,id from snapshots
  union all select 'curriculum.objectives.published','ad820000-0000-4000-8000-000000000003',school_id,subject_id,id
      from snapshots where not current_draft
  union all select 'curriculum.objectives.withdrawn','ad820000-0000-4000-8000-000000000003',school_id,subject_id,id
      from snapshots where not current_draft
 )
 select case when (select count(*) from school_objective_pointer)=1 and (select count(*) from pointer)=1
   and (select count(*) from school_objective_snapshot)=2 and (select count(*) from snapshots)=2
   and (select count(*) from audit_event where action like 'curriculum.objectives.%')=4
   and (select count(*) from expected)=4
   and not exists (select 1 from expected e where (select count(*) from audit_event a
     join membership_role m on (a.school_id,a.actor_subject)=(m.school_id,m.subject)
     where (a.school_id,a.resource_id,a.target_resource_id,a.action,m.role_id)
          =(e.school,e.snapshot_id,e.subject_id,e.action,e.role_id))<>1)
   and not has_table_privilege('edu_app','school_objective_snapshot','UPDATE,DELETE')
   and not has_column_privilege('edu_app','school_objective_pointer','subject_id','UPDATE')
   and (select count(*) from student)=0 and (select count(*) from student_placement)=0
  then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v82_curriculum_objectives_audit() from public, edu_app;
commit;
