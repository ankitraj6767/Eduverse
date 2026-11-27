-- Optional V62+ signed stock/inventory smoke. Apply after demo-school.sql in a disposable database.
-- Supply registrar_subject, reviewer_subject, publisher_subject, guardian_subject, student_subject
-- from the five synthetic UUIDs printed by scripts/lib/live-report-card-fixtures.py.
-- With the migrated API listening only on 127.0.0.1:8080 and the private token file in "$tokens":
--   EDUVERSE_SMOKE_INVENTORY_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-inventory-live/stock-discovery.test.mjs
-- No inventory settings, delegated roles, stock items, or movements are seeded.
begin;
insert into school_membership(school_id,subject) values
  ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
  ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
  ('ab100000-0000-4000-8000-000000000002', :'publisher_subject'),
  ('ab100000-0000-4000-8000-000000000002', :'reviewer_subject'),
  ('ab100000-0000-4000-8000-000000000002', :'guardian_subject');
insert into school_role(school_id,id,label) values
  ('ab100000-0000-4000-8000-000000000001','abc00000-0000-4000-8000-000000000001','Synthetic Cedar inventory supervisor'),
  ('ab100000-0000-4000-8000-000000000002','abc00000-0000-4000-8000-000000000002','Synthetic Willow inventory supervisor');
insert into role_permission(school_id,role_id,permission)
select school_id,id,permission from school_role
cross join (values ('schools.modules.manage'),('schools.roles.manage'),('inventory.stock.read'),
  ('inventory.stock.manage')) as roles(permission)
where id in ('abc00000-0000-4000-8000-000000000001','abc00000-0000-4000-8000-000000000002');
insert into membership_role(school_id,subject,role_id) values
  ('ab100000-0000-4000-8000-000000000001', :'registrar_subject','abc00000-0000-4000-8000-000000000001'),
  ('ab100000-0000-4000-8000-000000000002', :'publisher_subject','abc00000-0000-4000-8000-000000000002');
commit;
