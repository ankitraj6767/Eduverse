-- Optional V68+ signed Facility Maintenance smoke for a fresh disposable database.
-- Apply demo-school.sql first, then this fixture. The five subject UUIDs from
-- scripts/lib/live-report-card-fixtures.py output, in order, are bound with psql -v:
-- registrar_subject, reviewer_subject, publisher_subject, guardian_subject, student_subject.
-- Point the signed proof at only the synthetic API on localhost:
--   EDUVERSE_SMOKE_FACILITY_MAINTENANCE_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-facility-maintenance-live/maintenance-lifecycle.test.mjs
-- No facilities, booking, maintenance tickets, or module preferences are seeded.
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
create temporary table qa_maintenance_roles(role_id uuid,label varchar(100),subject varchar(255),permissions text[]) on commit drop;
insert into qa_maintenance_roles values
 ('abf00000-0000-4000-8000-000000000001','Synthetic Facilities catalog admin', :'registrar_subject',
   array['schools.modules.manage','facilities.catalog.manage']),
 ('abf00000-0000-4000-8000-000000000002','Synthetic Maintenance reader', :'reviewer_subject',
   array['facilities.maintenance.read']),
 ('abf00000-0000-4000-8000-000000000003','Synthetic Maintenance manager', :'publisher_subject',
   array['facilities.maintenance.manage','facilities.reservations.read']),
 ('abf00000-0000-4000-8000-000000000004','Synthetic Maintenance reporter and room booker', :'guardian_subject',
   array['facilities.maintenance.report','facilities.reservations.book']),
 ('abf00000-0000-4000-8000-000000000005','Synthetic Maintenance peer reporter', :'student_subject',
   array['facilities.maintenance.report']);
insert into school_role(school_id,id,label)
select m.school_id,f.role_id,f.label from qa_maintenance_roles f
join school_membership m on m.subject=f.subject
where m.school_id in ('ab100000-0000-4000-8000-000000000001','ab100000-0000-4000-8000-000000000002');
insert into role_permission(school_id,role_id,permission)
select r.school_id,r.id,permission from qa_maintenance_roles f join school_role r on r.id=f.role_id
cross join lateral unnest(f.permissions) as capability(permission);
insert into membership_role(school_id,subject,role_id)
select r.school_id,f.subject,r.id from qa_maintenance_roles f join school_role r on r.id=f.role_id;
commit;
