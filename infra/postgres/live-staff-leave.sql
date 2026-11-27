-- Disposable signed Staff Leave smoke. Apply after demo-school.sql and Flyway V61+.
-- Run scripts/lib/live-report-card-fixtures.py after the synthetic local Keycloak bootstrap.
-- Its stdout is five UUIDs in order: registrar_subject, reviewer_subject, publisher_subject,
-- guardian_subject, student_subject. Bind them as psql -v values to this file. No real staff data.
-- With the migrated API listening only on 127.0.0.1:8080, run from the repo root:
--   EDUVERSE_SMOKE_STAFF_LEAVE_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-staff-leave-live/staff-leave-lifecycle.test.mjs
-- "$tokens" is the private JSON path passed to the synthetic signed helper; no secrets are printed.
begin;
insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values
  ('ab100000-0000-4000-8000-000000000003','qa-leave-default-off','Synthetic Default-Off School','#235970','Asia/Kolkata','en-IN',false);
-- Real grants in the default-off tenant, deliberately without a module setting.
insert into school_module_setting(school_id,module_key,enabled,revision) values
  ('ab100000-0000-4000-8000-000000000001','leave',true,1),
  ('ab100000-0000-4000-8000-000000000002','leave',true,1);
insert into school_membership(school_id,subject) values
  ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
  ('ab100000-0000-4000-8000-000000000002', :'publisher_subject'),
  ('ab100000-0000-4000-8000-000000000002', :'reviewer_subject'),
  ('ab100000-0000-4000-8000-000000000003', :'registrar_subject');
insert into school_role(school_id,id,label) values
  ('ab100000-0000-4000-8000-000000000001','abb00000-0000-4000-8000-000000000001','Synthetic Cedar leave admin and owner'),
  ('ab100000-0000-4000-8000-000000000001','abb00000-0000-4000-8000-000000000002','Synthetic Cedar reviewer'),
  ('ab100000-0000-4000-8000-000000000001','abb00000-0000-4000-8000-000000000003','Synthetic Cedar specific staff requester'),
  ('ab100000-0000-4000-8000-000000000002','abb00000-0000-4000-8000-000000000004','Synthetic Willow leave admin and owner'),
  ('ab100000-0000-4000-8000-000000000002','abb00000-0000-4000-8000-000000000005','Synthetic Willow reviewer'),
  ('ab100000-0000-4000-8000-000000000003','abb00000-0000-4000-8000-000000000006','Synthetic default-off admin');
insert into role_permission(school_id,role_id,permission)
select school_id,id,permission from school_role
cross join (values ('leave.categories.manage'),('leave.request'),('leave.review')) as roles(permission)
where id in ('abb00000-0000-4000-8000-000000000001','abb00000-0000-4000-8000-000000000004','abb00000-0000-4000-8000-000000000006');
insert into role_permission(school_id,role_id,permission) values
  ('ab100000-0000-4000-8000-000000000001','abb00000-0000-4000-8000-000000000002','leave.review'),
  ('ab100000-0000-4000-8000-000000000001','abb00000-0000-4000-8000-000000000003','leave.request'),
  ('ab100000-0000-4000-8000-000000000002','abb00000-0000-4000-8000-000000000005','leave.review');
insert into membership_role(school_id,subject,role_id) values
  ('ab100000-0000-4000-8000-000000000001', :'registrar_subject','abb00000-0000-4000-8000-000000000001'),
  ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject','abb00000-0000-4000-8000-000000000002'),
  ('ab100000-0000-4000-8000-000000000001', :'guardian_subject','abb00000-0000-4000-8000-000000000003'),
  ('ab100000-0000-4000-8000-000000000002', :'publisher_subject','abb00000-0000-4000-8000-000000000004'),
  ('ab100000-0000-4000-8000-000000000002', :'reviewer_subject','abb00000-0000-4000-8000-000000000005'),
  ('ab100000-0000-4000-8000-000000000003', :'registrar_subject','abb00000-0000-4000-8000-000000000006');
-- No categories, requests, decisions, or notifications are seeded.
commit;
