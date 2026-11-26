-- Disposable live JWT and tenancy matrix records. Run after demo-school.sql.
begin;
insert into school_membership(school_id,subject) values
  ('ab100000-0000-4000-8000-000000000002', :'willow_subject');
insert into school_role(school_id,id,label) values
  ('ab100000-0000-4000-8000-000000000002','ab200000-0000-4000-8000-000000000002','Synthetic Willow Registrar');
insert into role_permission(school_id,role_id,permission) values
  ('ab100000-0000-4000-8000-000000000002','ab200000-0000-4000-8000-000000000002','students.read'),
  ('ab100000-0000-4000-8000-000000000002','ab200000-0000-4000-8000-000000000002','students.update');
insert into membership_role(school_id,subject,role_id) values
  ('ab100000-0000-4000-8000-000000000002', :'willow_subject','ab200000-0000-4000-8000-000000000002');
insert into student(school_id,id,student_number,display_name) values
  ('ab100000-0000-4000-8000-000000000001','ab410000-0000-4000-8000-000000000001','QA-JWT-CEDAR','Synthetic JWT Cedar'),
  ('ab100000-0000-4000-8000-000000000002','ab410000-0000-4000-8000-000000000002','QA-JWT-WILLOW','Synthetic JWT Willow');
commit;
