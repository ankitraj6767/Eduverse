-- Optional synthetic library acceptance, on a fresh local stack only.
-- After demo-school.sql, seed after scripts/lib/live-report-card-fixtures.py.
-- After the token helper, run scripts/lib/live-library-browser-student.py with a fresh 64-hex
-- EDUVERSE_SMOKE_LIBRARY_STUDENT_PASSWORD; keep that variable for the browser.
-- Bind registrar_subject, reviewer_subject, publisher_subject, guardian_subject, student_subject
-- in the helper's stdout order. Run playwright.library.config.ts with the private JSON path
-- in EDUVERSE_SMOKE_LIBRARY_FIXTURE, then run live-library-audit.sql as migration owner.
begin;
insert into school_membership(school_id,subject) values
  ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
  ('ab100000-0000-4000-8000-000000000002', :'publisher_subject');
insert into school_role(school_id,id,label) values
  ('ab100000-0000-4000-8000-000000000001','ab600000-0000-4000-8000-000000000001','Synthetic Cedar Circulation'),
  ('ab100000-0000-4000-8000-000000000001','ab600000-0000-4000-8000-000000000002','Synthetic Cedar Read-only'),
  ('ab100000-0000-4000-8000-000000000002','ab600000-0000-4000-8000-000000000003','Synthetic Willow Circulation');
insert into role_permission(school_id,role_id,permission) values
  ('ab100000-0000-4000-8000-000000000001','ab600000-0000-4000-8000-000000000001','library.loans.manage'),
  ('ab100000-0000-4000-8000-000000000001','ab600000-0000-4000-8000-000000000002','library.loans.read'),
  ('ab100000-0000-4000-8000-000000000002','ab600000-0000-4000-8000-000000000003','library.loans.manage');
insert into membership_role(school_id,subject,role_id) values
  ('ab100000-0000-4000-8000-000000000001', :'registrar_subject','ab600000-0000-4000-8000-000000000001'),
  ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject','ab600000-0000-4000-8000-000000000002'),
  ('ab100000-0000-4000-8000-000000000002', :'publisher_subject','ab600000-0000-4000-8000-000000000003');

insert into student(school_id,id,student_number,display_name) values
  ('ab100000-0000-4000-8000-000000000001','ab610000-0000-4000-8000-000000000001','QA-LIB-01','Synthetic Library Learner'),
  ('ab100000-0000-4000-8000-000000000001','ab610000-0000-4000-8000-000000000002','QA-LIB-02','Synthetic Unlinked Learner'),
  ('ab100000-0000-4000-8000-000000000002','ab610000-0000-4000-8000-000000000003','QA-LIB-03','Synthetic Willow Learner');
insert into academic_year(school_id,id,label,starts_on,ends_on) values
  ('ab100000-0000-4000-8000-000000000001','ab620000-0000-4000-8000-000000000001','Synthetic Cedar library year',current_date-30,current_date+30),
  ('ab100000-0000-4000-8000-000000000002','ab620000-0000-4000-8000-000000000002','Synthetic Willow library year',current_date-30,current_date+30);
insert into academic_class(school_id,year_id,id,label,section) values
  ('ab100000-0000-4000-8000-000000000001','ab620000-0000-4000-8000-000000000001','ab630000-0000-4000-8000-000000000001','Synthetic Cedar library class','A'),
  ('ab100000-0000-4000-8000-000000000002','ab620000-0000-4000-8000-000000000002','ab630000-0000-4000-8000-000000000002','Synthetic Willow library class','A');
insert into student_placement(school_id,year_id,student_id,class_id) values
  ('ab100000-0000-4000-8000-000000000001','ab620000-0000-4000-8000-000000000001','ab610000-0000-4000-8000-000000000001','ab630000-0000-4000-8000-000000000001'),
  ('ab100000-0000-4000-8000-000000000001','ab620000-0000-4000-8000-000000000001','ab610000-0000-4000-8000-000000000002','ab630000-0000-4000-8000-000000000001'),
  ('ab100000-0000-4000-8000-000000000002','ab620000-0000-4000-8000-000000000002','ab610000-0000-4000-8000-000000000003','ab630000-0000-4000-8000-000000000002');
insert into student_account(school_id,student_id,subject) values
  ('ab100000-0000-4000-8000-000000000001','ab610000-0000-4000-8000-000000000001', :'student_subject');
insert into guardian_relationship(school_id,student_id,subject) values
  ('ab100000-0000-4000-8000-000000000001','ab610000-0000-4000-8000-000000000001', :'guardian_subject');
insert into library_book(school_id,id,title,author,state) values
  ('ab100000-0000-4000-8000-000000000001','ab640000-0000-4000-8000-000000000001','Synthetic Rivers Guide','Synthetic Author','PUBLISHED'),
  ('ab100000-0000-4000-8000-000000000001','ab640000-0000-4000-8000-000000000002','Synthetic Unlinked Volume',null,'PUBLISHED'),
  ('ab100000-0000-4000-8000-000000000002','ab640000-0000-4000-8000-000000000003','Synthetic Willow Volume',null,'PUBLISHED');
insert into library_copy(school_id,book_id,id,accession_code) values
  ('ab100000-0000-4000-8000-000000000001','ab640000-0000-4000-8000-000000000001','ab650000-0000-4000-8000-000000000001','QA-RIVER-ONE'),
  ('ab100000-0000-4000-8000-000000000001','ab640000-0000-4000-8000-000000000002','ab650000-0000-4000-8000-000000000002','QA-CEDAR-OTHER'),
  ('ab100000-0000-4000-8000-000000000002','ab640000-0000-4000-8000-000000000003','ab650000-0000-4000-8000-000000000003','QA-WILLOW-OTHER');
insert into library_loan(school_id,id,book_id,copy_id,student_id,operation_id,issued_on,due_on) values
  ('ab100000-0000-4000-8000-000000000001','ab660000-0000-4000-8000-000000000002','ab640000-0000-4000-8000-000000000002','ab650000-0000-4000-8000-000000000002','ab610000-0000-4000-8000-000000000002','ab670000-0000-4000-8000-000000000002','2025-02-01','2025-02-10'),
  ('ab100000-0000-4000-8000-000000000002','ab660000-0000-4000-8000-000000000003','ab640000-0000-4000-8000-000000000003','ab650000-0000-4000-8000-000000000003','ab610000-0000-4000-8000-000000000003','ab670000-0000-4000-8000-000000000003','2025-02-01','2025-02-10');
commit;
