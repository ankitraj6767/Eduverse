-- Optional standalone acceptance; run against migrated disposable PostgreSQL after demo-school.sql.
-- Supply psql -v registrar_subject=... -v reviewer_subject=... -v publisher_subject=...
--             -v guardian_subject=... -v student_subject=... from the local Keycloak fixture.
begin;
insert into school_membership(school_id,subject) values
  ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'student_subject');
insert into school_role(school_id,id,label) values
  ('ab100000-0000-4000-8000-000000000001','ab700000-0000-4000-8000-000000000001','QA card preparer'),
  ('ab100000-0000-4000-8000-000000000001','ab700000-0000-4000-8000-000000000002','QA card reviewer'),
  ('ab100000-0000-4000-8000-000000000001','ab700000-0000-4000-8000-000000000003','QA card publisher');
insert into role_permission(school_id,role_id,permission)
select 'ab100000-0000-4000-8000-000000000001','ab700000-0000-4000-8000-000000000001',p
from (values ('reports.cards.template'),('reports.cards.draft'),('academics.manage'),('academics.read'),
  ('students.guardians.manage'),('attendance.manage'),('attendance.read')) perms(p);
insert into role_permission(school_id,role_id,permission) values
  ('ab100000-0000-4000-8000-000000000001','ab700000-0000-4000-8000-000000000002','reports.cards.approve'),
  ('ab100000-0000-4000-8000-000000000001','ab700000-0000-4000-8000-000000000003','reports.cards.publish');
insert into membership_role(school_id,subject,role_id) values
  ('ab100000-0000-4000-8000-000000000001', :'registrar_subject','ab700000-0000-4000-8000-000000000001'),
  ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject','ab700000-0000-4000-8000-000000000002'),
  ('ab100000-0000-4000-8000-000000000001', :'publisher_subject','ab700000-0000-4000-8000-000000000003');

insert into student(school_id,id,student_number,display_name) values
  ('ab100000-0000-4000-8000-000000000001','ab710000-0000-4000-8000-000000000001','QA-CARD','Synthetic Card Student'),
  ('ab100000-0000-4000-8000-000000000001','ab710000-0000-4000-8000-000000000002','QA-CARD-UNLINKED','Synthetic Unlinked Class Student'),
  ('ab100000-0000-4000-8000-000000000002','ab710000-0000-4000-8000-000000000003','QA-CARD-OTHER','Synthetic Other Tenant Student');
insert into academic_year(school_id,id,label,starts_on,ends_on) values
  ('ab100000-0000-4000-8000-000000000001','ab720000-0000-4000-8000-000000000001','QA first year','2025-01-01','2025-12-31'),
  ('ab100000-0000-4000-8000-000000000001','ab720000-0000-4000-8000-000000000002','QA next year','2026-01-01','2026-12-31'),
  ('ab100000-0000-4000-8000-000000000002','ab720000-0000-4000-8000-000000000003','QA other year','2025-01-01','2025-12-31');
insert into academic_class(school_id,year_id,id,label,section) values
  ('ab100000-0000-4000-8000-000000000001','ab720000-0000-4000-8000-000000000001','ab730000-0000-4000-8000-000000000001','QA source class','A'),
  ('ab100000-0000-4000-8000-000000000001','ab720000-0000-4000-8000-000000000002','ab730000-0000-4000-8000-000000000002','QA promoted class','B'),
  ('ab100000-0000-4000-8000-000000000002','ab720000-0000-4000-8000-000000000003','ab730000-0000-4000-8000-000000000003','QA other tenant class','A'),
  ('ab100000-0000-4000-8000-000000000001','ab720000-0000-4000-8000-000000000001','ab730000-0000-4000-8000-000000000004','QA unassigned class','C');
insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values
  ('ab100000-0000-4000-8000-000000000001','ab720000-0000-4000-8000-000000000001','ab740000-0000-4000-8000-000000000001','QA first term','2025-01-01','2025-06-30'),
  ('ab100000-0000-4000-8000-000000000002','ab720000-0000-4000-8000-000000000003','ab740000-0000-4000-8000-000000000002','QA other term','2025-01-01','2025-06-30');
insert into student_placement(school_id,year_id,student_id,class_id) values
  ('ab100000-0000-4000-8000-000000000001','ab720000-0000-4000-8000-000000000001','ab710000-0000-4000-8000-000000000001','ab730000-0000-4000-8000-000000000001'),
  ('ab100000-0000-4000-8000-000000000001','ab720000-0000-4000-8000-000000000001','ab710000-0000-4000-8000-000000000002','ab730000-0000-4000-8000-000000000004'),
  ('ab100000-0000-4000-8000-000000000002','ab720000-0000-4000-8000-000000000003','ab710000-0000-4000-8000-000000000003','ab730000-0000-4000-8000-000000000003');
insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values
  ('ab100000-0000-4000-8000-000000000001','ab720000-0000-4000-8000-000000000001','ab730000-0000-4000-8000-000000000001', :'reviewer_subject',false),
  ('ab100000-0000-4000-8000-000000000001','ab720000-0000-4000-8000-000000000001','ab730000-0000-4000-8000-000000000001', :'publisher_subject',false);
insert into student_account(school_id,student_id,subject) values
  ('ab100000-0000-4000-8000-000000000001','ab710000-0000-4000-8000-000000000001', :'student_subject');
insert into guardian_relationship(school_id,student_id,subject) values
  ('ab100000-0000-4000-8000-000000000001','ab710000-0000-4000-8000-000000000001', :'guardian_subject');
commit;
