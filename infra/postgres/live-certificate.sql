-- Optional synthetic certificate smoke: apply after demo-school.sql to a new migrated database.
-- scripts/lib/live-report-card-fixtures.py prints registrar_subject, reviewer_subject, publisher_subject,
-- guardian_subject and student_subject, in that order. Pass these as psql variables.
-- Start the local API with its trusted read-only Noto directory. Set EDUVERSE_SMOKE_CERTIFICATE_FIXTURE
-- to the helper's private token file. With pdftotext installed, run:
-- node --test apps/web/qa-certificate-live/certificate-lifecycle.test.mjs
-- No certificate is seeded or written to disk. All labels identify synthetic data.
begin;
insert into school_module_setting(school_id,module_key,enabled,revision) values
  ('ab100000-0000-4000-8000-000000000001','certificates',true,1),
  ('ab100000-0000-4000-8000-000000000002','certificates',true,1);
insert into school_membership(school_id,subject) values
  ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'student_subject');
insert into school_role(school_id,id,label) values
  ('ab100000-0000-4000-8000-000000000001','ab900000-0000-4000-8000-000000000001','Synthetic certificate drafter'),
  ('ab100000-0000-4000-8000-000000000001','ab900000-0000-4000-8000-000000000002','Synthetic certificate reviewer'),
  ('ab100000-0000-4000-8000-000000000001','ab900000-0000-4000-8000-000000000003','Synthetic certificate publisher');
-- Deliberately overlapping synthetic grants prove that same-actor denials are not merely role checks.
insert into role_permission(school_id,role_id,permission)
select 'ab100000-0000-4000-8000-000000000001','ab900000-0000-4000-8000-000000000001',permission
from (values ('certificates.draft'),('certificates.review'),('certificates.publish'),
  ('students.guardians.manage')) permissions(permission);
insert into role_permission(school_id,role_id,permission) values
  ('ab100000-0000-4000-8000-000000000001','ab900000-0000-4000-8000-000000000002','certificates.review'),
  ('ab100000-0000-4000-8000-000000000001','ab900000-0000-4000-8000-000000000002','certificates.publish'),
  ('ab100000-0000-4000-8000-000000000001','ab900000-0000-4000-8000-000000000003','certificates.publish');
insert into membership_role(school_id,subject,role_id) values
  ('ab100000-0000-4000-8000-000000000001', :'registrar_subject','ab900000-0000-4000-8000-000000000001'),
  ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject','ab900000-0000-4000-8000-000000000002'),
  ('ab100000-0000-4000-8000-000000000001', :'publisher_subject','ab900000-0000-4000-8000-000000000003');

insert into student(school_id,id,student_number,display_name) values
  ('ab100000-0000-4000-8000-000000000001','ab910000-0000-4000-8000-000000000001','QA-PRIVATE-001','Synthetic Certificate Learner'),
  ('ab100000-0000-4000-8000-000000000001','ab910000-0000-4000-8000-000000000002','QA-PRIVATE-002','Synthetic Unlinked Learner'),
  ('ab100000-0000-4000-8000-000000000002','ab910000-0000-4000-8000-000000000003','QA-PRIVATE-003','Synthetic Foreign Learner');
insert into academic_year(school_id,id,label,starts_on,ends_on) values
  ('ab100000-0000-4000-8000-000000000001','ab920000-0000-4000-8000-000000000001','Synthetic academic year',current_date-30,current_date+30);
insert into academic_class(school_id,year_id,id,label,section) values
  ('ab100000-0000-4000-8000-000000000001','ab920000-0000-4000-8000-000000000001','ab930000-0000-4000-8000-000000000001','Synthetic class','A');
insert into student_placement(school_id,year_id,student_id,class_id) values
  ('ab100000-0000-4000-8000-000000000001','ab920000-0000-4000-8000-000000000001','ab910000-0000-4000-8000-000000000001','ab930000-0000-4000-8000-000000000001'),
  ('ab100000-0000-4000-8000-000000000001','ab920000-0000-4000-8000-000000000001','ab910000-0000-4000-8000-000000000002','ab930000-0000-4000-8000-000000000001');
insert into student_account(school_id,student_id,subject) values
  ('ab100000-0000-4000-8000-000000000001','ab910000-0000-4000-8000-000000000001', :'student_subject');
insert into guardian_relationship(school_id,student_id,subject) values
  ('ab100000-0000-4000-8000-000000000001','ab910000-0000-4000-8000-000000000001', :'guardian_subject');
commit;
