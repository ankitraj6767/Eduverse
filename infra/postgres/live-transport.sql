-- Optional signed transport acceptance. Apply after demo-school.sql on a disposable migrated database.
-- Use scripts/lib/live-report-card-fixtures.py after the normal synthetic Keycloak helper.
-- Its stdout provides registrar_subject, reviewer_subject, publisher_subject, guardian_subject,
-- and student_subject, in that order; pass these as psql variables. Point
-- EDUVERSE_SMOKE_TRANSPORT_FIXTURE at its private token file before invoking
-- node --test apps/web/qa-transport-live/transport-lifecycle.test.mjs from repo root.
-- No route grants, transport assignments, trips, or marks are seeded; the smoke uses production APIs.
begin;
insert into school_module_setting(school_id,module_key,enabled,revision) values
  ('ab100000-0000-4000-8000-000000000001','transport',true,1),
  ('ab100000-0000-4000-8000-000000000002','transport',true,1);
insert into school_membership(school_id,subject) values
  ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
  ('ab100000-0000-4000-8000-000000000002', :'publisher_subject');
insert into school_role(school_id,id,label) values
  ('ab100000-0000-4000-8000-000000000001','ab800000-0000-4000-8000-000000000001','Synthetic transport manager A'),
  ('ab100000-0000-4000-8000-000000000001','ab800000-0000-4000-8000-000000000002','Synthetic exact route supervisor'),
  ('ab100000-0000-4000-8000-000000000002','ab800000-0000-4000-8000-000000000003','Synthetic transport manager B');
insert into role_permission(school_id,role_id,permission)
select 'ab100000-0000-4000-8000-000000000001','ab800000-0000-4000-8000-000000000001',permission
from (values ('transport.routes.read'),('transport.trips.manage'),('transport.assignments.manage'),
    ('transport.supervisors.manage'),('students.guardians.manage')) permissions(permission);
insert into role_permission(school_id,role_id,permission) values
  ('ab100000-0000-4000-8000-000000000001','ab800000-0000-4000-8000-000000000002','transport.routes.assigned'),
  ('ab100000-0000-4000-8000-000000000001','ab800000-0000-4000-8000-000000000002','transport.trips.assigned'),
  ('ab100000-0000-4000-8000-000000000002','ab800000-0000-4000-8000-000000000003','transport.trips.manage');
insert into membership_role(school_id,subject,role_id) values
  ('ab100000-0000-4000-8000-000000000001', :'registrar_subject','ab800000-0000-4000-8000-000000000001'),
  ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject','ab800000-0000-4000-8000-000000000002'),
  ('ab100000-0000-4000-8000-000000000002', :'publisher_subject','ab800000-0000-4000-8000-000000000003');

insert into student(school_id,id,student_number,display_name) values
  ('ab100000-0000-4000-8000-000000000001','ab810000-0000-4000-8000-000000000001','QA-XPT-01','Synthetic Assigned Rider'),
  ('ab100000-0000-4000-8000-000000000001','ab810000-0000-4000-8000-000000000002','QA-XPT-02','Synthetic Other Rider');
insert into academic_year(school_id,id,label,starts_on,ends_on) values
  ('ab100000-0000-4000-8000-000000000001','ab820000-0000-4000-8000-000000000001','Synthetic transport year',current_date-30,current_date+30);
insert into academic_class(school_id,year_id,id,label,section) values
  ('ab100000-0000-4000-8000-000000000001','ab820000-0000-4000-8000-000000000001','ab830000-0000-4000-8000-000000000001','Synthetic transport class','A');
insert into student_placement(school_id,year_id,student_id,class_id) values
  ('ab100000-0000-4000-8000-000000000001','ab820000-0000-4000-8000-000000000001','ab810000-0000-4000-8000-000000000001','ab830000-0000-4000-8000-000000000001'),
  ('ab100000-0000-4000-8000-000000000001','ab820000-0000-4000-8000-000000000001','ab810000-0000-4000-8000-000000000002','ab830000-0000-4000-8000-000000000001');
insert into student_account(school_id,student_id,subject) values
  ('ab100000-0000-4000-8000-000000000001','ab810000-0000-4000-8000-000000000001', :'student_subject');
insert into guardian_relationship(school_id,student_id,subject) values
  ('ab100000-0000-4000-8000-000000000001','ab810000-0000-4000-8000-000000000001', :'guardian_subject');

insert into transport_route(school_id,id,code,label,state) values
  ('ab100000-0000-4000-8000-000000000001','ab840000-0000-4000-8000-000000000001','QA-OLD','Synthetic Old Route','PUBLISHED'),
  ('ab100000-0000-4000-8000-000000000001','ab840000-0000-4000-8000-000000000002','QA-OTHER','Synthetic Other Route','PUBLISHED'),
  ('ab100000-0000-4000-8000-000000000002','ab840000-0000-4000-8000-000000000003','QA-WILLOW','Synthetic Willow Route','PUBLISHED');
insert into transport_stop(school_id,route_id,id,position,label,pickup,drop_off) values
  ('ab100000-0000-4000-8000-000000000001','ab840000-0000-4000-8000-000000000001','ab850000-0000-4000-8000-000000000001',1,'Synthetic Old Stop','07:15','15:15'),
  ('ab100000-0000-4000-8000-000000000001','ab840000-0000-4000-8000-000000000002','ab850000-0000-4000-8000-000000000002',1,'Synthetic Reassigned Stop','07:50','15:45'),
  ('ab100000-0000-4000-8000-000000000002','ab840000-0000-4000-8000-000000000003','ab850000-0000-4000-8000-000000000003',1,'Synthetic Willow Stop','07:55','15:55');
commit;
