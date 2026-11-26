-- Postconditions for a fresh optional library run; psql -qAt -v registrar_subject=...
with positive as (
  select id, school_id, student_id from library_loan
  where school_id='ab100000-0000-4000-8000-000000000001'
    and (book_id,copy_id,student_id)=('ab640000-0000-4000-8000-000000000001','ab650000-0000-4000-8000-000000000001',
        'ab610000-0000-4000-8000-000000000001')
    and returned_at is not null and returned_on >= issued_on
), audit as (
  select a.* from audit_event a where a.action in ('library.loan.issued','library.loan.returned')
)
select case when
  (select count(*) from positive)=1 and (select count(*) from library_loan)=3
  and (select count(*) from library_loan where returned_at is null and issued_on='2025-02-01'
      and due_on='2025-02-10' and
      ((school_id,id,book_id,copy_id,student_id,operation_id)=
       ('ab100000-0000-4000-8000-000000000001','ab660000-0000-4000-8000-000000000002','ab640000-0000-4000-8000-000000000002',
        'ab650000-0000-4000-8000-000000000002','ab610000-0000-4000-8000-000000000002','ab670000-0000-4000-8000-000000000002')
       or (school_id,id,book_id,copy_id,student_id,operation_id)=
       ('ab100000-0000-4000-8000-000000000002','ab660000-0000-4000-8000-000000000003','ab640000-0000-4000-8000-000000000003',
        'ab650000-0000-4000-8000-000000000003','ab610000-0000-4000-8000-000000000003','ab670000-0000-4000-8000-000000000003')))=2
  and (select count(*) from audit)=2
  and (select count(distinct a.action) from audit a join positive p
       on (a.school_id,a.resource_id,a.target_resource_id)=(p.school_id,p.id,p.student_id)
       where a.actor_subject=:'registrar_subject')=2
then 'unchanged' else 'unexpected change' end;
