-- Only for a fresh disposable V71+ synthetic PostgreSQL/Keycloak environment.
-- Apply after demo-school.sql, binding registrar_subject, reviewer_subject, publisher_subject,
-- guardian_subject, student_subject (from live-report-card-fixtures.py in that order).
--   EDUVERSE_SMOKE_RECOGNITION_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-recognition-live/private-release.test.mjs
-- Then as migration owner, select public.qa_v71_recognition_audit(); expect 'unchanged'.
-- No recognition records are seeded. The synthetic dates cover current school-local day.
begin;
insert into school_membership(school_id,subject) values
  ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
  ('ab100000-0000-4000-8000-000000000002', :'registrar_subject'),
  ('ab100000-0000-4000-8000-000000000002', :'reviewer_subject');
insert into school_role(school_id,id,label) values
  ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000001','Synthetic recognition drafter'),
  ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000002','Synthetic recognition reviewer'),
  ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000003','Synthetic recognition publisher');
-- Deliberately overlapping synthetic grants prove that same-actor denials are not merely role checks.
insert into role_permission(school_id,role_id,permission)
select 'ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000001',permission
from (values ('recognition.draft'),('recognition.review'),('recognition.publish'),
  ('students.guardians.manage'),('schools.modules.manage'),('recognition.records.read')) permissions(permission);
insert into role_permission(school_id,role_id,permission) values
  ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000002','recognition.review'),
  ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000002','recognition.records.read'),
  ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000002','recognition.publish'),
  ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000003','recognition.publish'),
  ('ab100000-0000-4000-8000-000000000001','ac710000-0000-4000-8000-000000000003','recognition.records.read');
insert into membership_role(school_id,subject,role_id) values
  ('ab100000-0000-4000-8000-000000000001', :'registrar_subject','ac710000-0000-4000-8000-000000000001'),
  ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject','ac710000-0000-4000-8000-000000000002'),
  ('ab100000-0000-4000-8000-000000000001', :'publisher_subject','ac710000-0000-4000-8000-000000000003');

insert into student(school_id,id,student_number,display_name) values
  ('ab100000-0000-4000-8000-000000000001','ac711000-0000-4000-8000-000000000001','QA-PRIVATE-001','Synthetic Recognition Learner'),
  ('ab100000-0000-4000-8000-000000000001','ac711000-0000-4000-8000-000000000002','QA-PRIVATE-002','Synthetic Unlinked Learner'),
  ('ab100000-0000-4000-8000-000000000002','ac711000-0000-4000-8000-000000000003','QA-PRIVATE-003','Synthetic Foreign Learner');
insert into academic_year(school_id,id,label,starts_on,ends_on) values
  ('ab100000-0000-4000-8000-000000000001','ac712000-0000-4000-8000-000000000001','Synthetic academic year',current_date-30,current_date+30);
insert into academic_class(school_id,year_id,id,label,section) values
  ('ab100000-0000-4000-8000-000000000001','ac712000-0000-4000-8000-000000000001','ac713000-0000-4000-8000-000000000001','Synthetic class','A');
insert into student_placement(school_id,year_id,student_id,class_id) values
  ('ab100000-0000-4000-8000-000000000001','ac712000-0000-4000-8000-000000000001','ac711000-0000-4000-8000-000000000001','ac713000-0000-4000-8000-000000000001'),
  ('ab100000-0000-4000-8000-000000000001','ac712000-0000-4000-8000-000000000001','ac711000-0000-4000-8000-000000000002','ac713000-0000-4000-8000-000000000001');
insert into student_account(school_id,student_id,subject) values
  ('ab100000-0000-4000-8000-000000000001','ac711000-0000-4000-8000-000000000001', :'student_subject');
insert into guardian_relationship(school_id,student_id,subject) values
  ('ab100000-0000-4000-8000-000000000001','ac711000-0000-4000-8000-000000000001', :'guardian_subject');
-- Reviewer also has the exact read grant in Willow, proving a foreign record denial
-- on its school/student key even when a staff grant succeeds in both tenants.
insert into school_role(school_id,id,label) values
  ('ab100000-0000-4000-8000-000000000002','ac710000-0000-4000-8000-000000000004','Synthetic other school recognition reader');
insert into role_permission(school_id,role_id,permission) values
  ('ab100000-0000-4000-8000-000000000002','ac710000-0000-4000-8000-000000000004','recognition.records.read');
insert into membership_role(school_id,subject,role_id) values
  ('ab100000-0000-4000-8000-000000000002', :'reviewer_subject','ac710000-0000-4000-8000-000000000004');
-- Willow activation is only fixture setup, unrelated to Cedar default-off assertion.
insert into school_module_setting(school_id,module_key,enabled,revision) values
  ('ab100000-0000-4000-8000-000000000002','recognition',true,1);

create function public.qa_v71_recognition_audit() returns text language sql stable as $qa$
 with exact_record as (
    select * from school_student_honour where school_id='ab100000-0000-4000-8000-000000000001'
      and student_id='ac711000-0000-4000-8000-000000000001' and title='Synthetic Science Club Service'
      and state='WITHDRAWN' and revision=3 and withdrawn_at>=released_at
 ), staff_grants as (
    select school_id,subject,role_id from membership_role
      where school_id='ab100000-0000-4000-8000-000000000001'
 ), wanted as (
    select school_id,id,author_subject actor_subject,'recognition.record.drafted' as action from exact_record
    union all select school_id,id,reviewer_subject,'recognition.record.approved' from exact_record
    union all select school_id,id,publisher_subject,'recognition.record.released' from exact_record
    union all select school_id,id,publisher_subject,'recognition.record.withdrawn' from exact_record
 ), correct_roles as (
    select e.id from exact_record e
    join staff_grants a on (e.school_id,e.author_subject)=(a.school_id,a.subject)
      and a.role_id='ac710000-0000-4000-8000-000000000001'
    join staff_grants r on (e.school_id,e.reviewer_subject)=(r.school_id,r.subject)
      and r.role_id='ac710000-0000-4000-8000-000000000002'
    join staff_grants p on (e.school_id,e.publisher_subject)=(p.school_id,p.subject)
      and p.role_id='ac710000-0000-4000-8000-000000000003'
 )
 select case when (select count(*) from exact_record)=1 and (select count(*) from school_student_honour)=1
   and (select count(*) from correct_roles)=1
   and (select count(*) from audit_event where action like 'recognition.record.%')=4
   and not exists(select 1 from wanted w where (select count(*) from audit_event a
     where (a.school_id,a.resource_id,a.actor_subject,a.action)=(w.school_id,w.id,w.actor_subject,w.action)
       and a.target_resource_id is null)<>1)
   then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v71_recognition_audit() from public, edu_app;
commit;
