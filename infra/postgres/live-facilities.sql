-- Optional V66+ signed Facilities smoke; apply after demo-school.sql in a disposable database.
-- After local synthetic Keycloak setup, scripts/lib/live-report-card-fixtures.py prints the
-- registrar_subject, reviewer_subject, publisher_subject, guardian_subject, student_subject
-- UUIDs in that order. Bind them here with psql -v. The file with their short-lived tokens is "$tokens".
-- On the isolated API at 127.0.0.1:8080, from this checkout run:
--   EDUVERSE_SMOKE_FACILITIES_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-facilities-live/facility-lifecycle.test.mjs
-- No facilities, bookings, or module preferences are seeded.
begin;
insert into school_membership(school_id,subject) values
  ('ab100000-0000-4000-8000-000000000002', :'registrar_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
  ('ab100000-0000-4000-8000-000000000002', :'reviewer_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
  ('ab100000-0000-4000-8000-000000000002', :'publisher_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
  ('ab100000-0000-4000-8000-000000000002', :'guardian_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'student_subject');
-- Each separately seeded actor has only the capabilities needed for the proof.
create temporary table qa_facilities_roles(role_id uuid,label varchar(100),subject varchar(255),permissions text[]) on commit drop;
insert into qa_facilities_roles values
 ('abd00000-0000-4000-8000-000000000001','Synthetic Facilities catalog admin', :'registrar_subject',
   array['schools.modules.manage','facilities.catalog.manage']),
 ('abd00000-0000-4000-8000-000000000002','Synthetic Facilities catalog reader', :'reviewer_subject',
   array['facilities.catalog.read']),
 ('abd00000-0000-4000-8000-000000000003','Synthetic Facilities scheduler', :'publisher_subject',
   array['facilities.reservations.read','facilities.reservations.manage']),
 ('abd00000-0000-4000-8000-000000000004','Synthetic Facilities booker', :'guardian_subject',
   array['facilities.reservations.book']),
 ('abd00000-0000-4000-8000-000000000005','Synthetic Facilities peer booker', :'student_subject',
   array['facilities.reservations.book']);
insert into school_role(school_id,id,label)
select m.school_id,f.role_id,f.label from qa_facilities_roles f
join school_membership m on m.subject=f.subject
where m.school_id in ('ab100000-0000-4000-8000-000000000001','ab100000-0000-4000-8000-000000000002');
insert into role_permission(school_id,role_id,permission)
select r.school_id,r.id,permission from qa_facilities_roles f join school_role r on r.id=f.role_id
cross join lateral unnest(f.permissions) as capability(permission);
insert into membership_role(school_id,subject,role_id)
select r.school_id,f.subject,r.id from qa_facilities_roles f join school_role r on r.id=f.role_id;
commit;
