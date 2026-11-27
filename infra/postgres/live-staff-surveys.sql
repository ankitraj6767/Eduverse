-- Optional V70+ confidential staff survey proof. After demo-school.sql, apply only
-- on a fresh disposable local DB with private synthetic UUIDs from live-report-card-fixtures.py:
-- registrar_subject, reviewer_subject, publisher_subject, guardian_subject, student_subject.
-- The helper's last two actor labels are token slots only: both are synthetic staff here,
-- with no learner account or guardian link. No ballot, survey, or module setting is seeded.
--   EDUVERSE_SMOKE_STAFF_SURVEYS_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-staff-surveys-live/confidentiality.test.mjs
-- After the HTTP proof, select public.qa_v70_staff_survey_audit() from the same
-- disposable migration-owner connection. Only 'unchanged' means success.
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
create temporary table qa_survey_roles(role_id uuid,label varchar(100),subject varchar(255),permission text) on commit drop;
insert into qa_survey_roles values
 ('ac700000-0000-4000-8000-000000000001','Synthetic school module admin', :'registrar_subject','schools.modules.manage'),
 ('ac700000-0000-4000-8000-000000000002','Synthetic survey results reader', :'reviewer_subject','surveys.results.read'),
 ('ac700000-0000-4000-8000-000000000003','Synthetic survey author', :'publisher_subject','surveys.manage'),
 ('ac700000-0000-4000-8000-000000000004','Synthetic survey primary respondent', :'guardian_subject','surveys.respond'),
 ('ac700000-0000-4000-8000-000000000005','Synthetic survey peer respondent', :'student_subject','surveys.respond');
insert into school_role(school_id,id,label)
select m.school_id,f.role_id,f.label from qa_survey_roles f
join school_membership m on m.subject=f.subject
where m.school_id in ('ab100000-0000-4000-8000-000000000001','ab100000-0000-4000-8000-000000000002');
insert into role_permission(school_id,role_id,permission)
select r.school_id,r.id,f.permission from qa_survey_roles f join school_role r on r.id=f.role_id;
insert into membership_role(school_id,subject,role_id)
select r.school_id,f.subject,r.id from qa_survey_roles f join school_role r on r.id=f.role_id;

-- Fixture-only, non-exporting invariant: no separate ballot event, identity or stored
-- replay beyond the one private source row. Only the synthetic owner may execute.
create function public.qa_v70_staff_survey_audit() returns text language sql stable as $qa$
 with exact_survey as (
  select school_id,id from school_staff_survey where school_id='ab100000-0000-4000-8000-000000000001'
     and title='Synthetic School Work Survey' and state='CLOSED' and revision=2
 ), roles as (
  select subject,school_id,role_id from membership_role
   where role_id in ('ac700000-0000-4000-8000-000000000003','ac700000-0000-4000-8000-000000000004','ac700000-0000-4000-8000-000000000005')
 ), matching_ballot as (
  select b.survey_id from school_staff_survey_ballot b
   join exact_survey s on (b.school_id,b.survey_id)=(s.school_id,s.id)
   join roles p on (p.school_id,p.subject)=(b.school_id,b.respondent_subject)
   where p.role_id='ac700000-0000-4000-8000-000000000004'
     and b.operation_id='ac701000-0000-4000-8000-000000000001' and b.picks='[0,2]'::jsonb
 ), matching_audit as (
  select a.action from audit_event a
   join exact_survey s on (a.school_id,a.resource_id)=(s.school_id,s.id)
   join roles p on (p.school_id,p.subject)=(a.school_id,a.actor_subject)
   where p.role_id='ac700000-0000-4000-8000-000000000003' and a.target_resource_id is null
     and a.action in ('survey.draft.created','survey.published','survey.closed')
 )
 select case when (select count(*) from exact_survey)=1 and (select count(*) from matching_ballot)=1
   and (select count(*) from school_staff_survey_ballot)=1
   and (select count(*) from audit_event where action like 'survey.%')=3
   and (select count(distinct action) from matching_audit)=3
   and not exists (select 1 from audit_event a join roles p on (p.school_id,p.subject)=(a.school_id,a.actor_subject)
       where p.role_id in ('ac700000-0000-4000-8000-000000000004','ac700000-0000-4000-8000-000000000005'))
   then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v70_staff_survey_audit() from public, edu_app;
commit;
