-- Optional V67+ signed Library FIFO smoke. Apply after demo-school.sql on a disposable database.
-- Bind registrar_subject, reviewer_subject, publisher_subject, guardian_subject, student_subject
-- from scripts/lib/live-report-card-fixtures.py, and use its private "$tokens" output file.
-- Launch from the repo root:
--   EDUVERSE_SMOKE_LIBRARY_RESERVATIONS_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-library-reservations-live/reservation-race.test.mjs
-- After the HTTP proof, as migration owner in the SAME disposable database:
--   select public.qa_v67_library_race_audit();
-- Required result: unchanged. No loan, hold, or module setting is seeded.
begin;
insert into school_membership(school_id,subject) values
  ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'student_subject');
insert into school_role(school_id,id,label) values
  ('ab100000-0000-4000-8000-000000000001','abe00000-0000-4000-8000-000000000001','Synthetic circulation first staff'),
  ('ab100000-0000-4000-8000-000000000001','abe00000-0000-4000-8000-000000000002','Synthetic queue read-only'),
  ('ab100000-0000-4000-8000-000000000001','abe00000-0000-4000-8000-000000000003','Synthetic circulation second staff');
insert into role_permission(school_id,role_id,permission) values
  ('ab100000-0000-4000-8000-000000000001','abe00000-0000-4000-8000-000000000001','schools.modules.manage'),
  ('ab100000-0000-4000-8000-000000000001','abe00000-0000-4000-8000-000000000001','library.loans.manage'),
  ('ab100000-0000-4000-8000-000000000001','abe00000-0000-4000-8000-000000000002','library_reservations.staff.read'),
  ('ab100000-0000-4000-8000-000000000001','abe00000-0000-4000-8000-000000000003','library.loans.manage');
insert into membership_role(school_id,subject,role_id) values
  ('ab100000-0000-4000-8000-000000000001', :'registrar_subject','abe00000-0000-4000-8000-000000000001'),
  ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject','abe00000-0000-4000-8000-000000000002'),
  ('ab100000-0000-4000-8000-000000000001', :'publisher_subject','abe00000-0000-4000-8000-000000000003');
insert into student(school_id,id,student_number,display_name) values
  ('ab100000-0000-4000-8000-000000000001','abe10000-0000-4000-8000-000000000001','QA-QUEUE-01','Synthetic Queue Holder'),
  ('ab100000-0000-4000-8000-000000000001','abe10000-0000-4000-8000-000000000002','QA-QUEUE-02','Synthetic Queue Outsider');
insert into academic_year(school_id,id,label,starts_on,ends_on) values
  ('ab100000-0000-4000-8000-000000000001','abe20000-0000-4000-8000-000000000001','Synthetic FIFO academic year',current_date-30,current_date+30);
insert into academic_class(school_id,year_id,id,label,section) values
  ('ab100000-0000-4000-8000-000000000001','abe20000-0000-4000-8000-000000000001','abe30000-0000-4000-8000-000000000001','Synthetic FIFO class','A');
insert into student_placement(school_id,year_id,student_id,class_id) values
  ('ab100000-0000-4000-8000-000000000001','abe20000-0000-4000-8000-000000000001','abe10000-0000-4000-8000-000000000001','abe30000-0000-4000-8000-000000000001'),
  ('ab100000-0000-4000-8000-000000000001','abe20000-0000-4000-8000-000000000001','abe10000-0000-4000-8000-000000000002','abe30000-0000-4000-8000-000000000001');
insert into student_account(school_id,student_id,subject) values
  ('ab100000-0000-4000-8000-000000000001','abe10000-0000-4000-8000-000000000001', :'student_subject');
insert into guardian_relationship(school_id,student_id,subject) values
  ('ab100000-0000-4000-8000-000000000001','abe10000-0000-4000-8000-000000000001', :'guardian_subject');
insert into library_book(school_id,id,title,state) values
  ('ab100000-0000-4000-8000-000000000001','abe40000-0000-4000-8000-000000000001','Synthetic Single-Copy Queue Book','PUBLISHED'),
  ('ab100000-0000-4000-8000-000000000001','abe40000-0000-4000-8000-000000000002','Synthetic Ordinary Loan Book','PUBLISHED');
insert into library_copy(school_id,book_id,id,accession_code) values
  ('ab100000-0000-4000-8000-000000000001','abe40000-0000-4000-8000-000000000001','abe50000-0000-4000-8000-000000000001','QA-FIFO-ONE'),
  ('ab100000-0000-4000-8000-000000000001','abe40000-0000-4000-8000-000000000002','abe50000-0000-4000-8000-000000000002','QA-FIFO-NORMAL');

-- Deliberately not callable by the web/API role. This fixture-only SQL function is
-- run through the trusted disposable migration-owner connection after the HTTP smoke.
create function public.qa_v67_library_race_audit() returns text language sql stable as $qa$
 with linked as (
   select l.id,l.school_id,l.student_id,r.id reservation_id
     from library_loan l join library_reservation r on (r.school_id,r.book_id,r.student_id,r.fulfilled_loan_id)
         =(l.school_id,l.book_id,l.student_id,l.id)
    where (l.school_id,l.book_id,l.copy_id,l.student_id)=
       ('ab100000-0000-4000-8000-000000000001','abe40000-0000-4000-8000-000000000001',
        'abe50000-0000-4000-8000-000000000001','abe10000-0000-4000-8000-000000000001')
    and l.operation_id='abe60000-0000-4000-8000-000000000001' and l.returned_at is null
    and r.operation_id='abe60000-0000-4000-8000-000000000004' and r.state='FULFILLED' and r.revision=1
 ), ordinary as (
   select id,school_id,student_id from library_loan
    where (school_id,book_id,copy_id,student_id)=
       ('ab100000-0000-4000-8000-000000000001','abe40000-0000-4000-8000-000000000002',
        'abe50000-0000-4000-8000-000000000002','abe10000-0000-4000-8000-000000000002')
    and operation_id='abe60000-0000-4000-8000-000000000003' and returned_at is not null
 ), wanted_events as (
   select school_id,id resource_id,student_id target_id,'library.loan.issued' action from linked
   union all select school_id,reservation_id,'abe40000-0000-4000-8000-000000000001'::uuid,'library.reservation.requested' from linked
   union all select school_id,id,student_id,'library.loan.issued' from ordinary
   union all select school_id,id,student_id,'library.loan.returned' from ordinary
 )
 select case when (select count(*) from library_loan)=2 and (select count(*) from library_reservation)=1
     and (select count(*) from linked)=1 and (select count(*) from ordinary)=1
     and (select count(*) from audit_event where action like 'library.loan.%' or action like 'library.reservation.%')=4
     and not exists (select 1 from wanted_events w where (
       select count(*) from audit_event a where (a.school_id,a.resource_id,a.target_resource_id,a.action)
          =(w.school_id,w.resource_id,w.target_id,w.action)
     )<>1)
   then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v67_library_race_audit() from public, edu_app;
commit;
