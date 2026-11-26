-- Development only. Run as local migration user AFTER Flyway.
-- Pass -v registrar_subject=<Keycloak sub for a synthetic local user>.
begin;
insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values
  ('ab100000-0000-4000-8000-000000000001','cedar-school','Cedar School','#164E63','Asia/Kolkata','en-IN',true),
  ('ab100000-0000-4000-8000-000000000002','willow-school','Willow School','#4C1D95','Europe/London','en-GB',true)
  on conflict do nothing;
insert into school_membership(school_id,subject) values
  ('ab100000-0000-4000-8000-000000000001', :'registrar_subject') on conflict do nothing;
insert into school_role(school_id,id,label) values
  ('ab100000-0000-4000-8000-000000000001','ab200000-0000-4000-8000-000000000001','Registrar') on conflict do nothing;
insert into role_permission(school_id,role_id,permission) values
  ('ab100000-0000-4000-8000-000000000001','ab200000-0000-4000-8000-000000000001','students.read'),
  ('ab100000-0000-4000-8000-000000000001','ab200000-0000-4000-8000-000000000001','students.create') on conflict do nothing;
insert into membership_role(school_id,subject,role_id) values
  ('ab100000-0000-4000-8000-000000000001', :'registrar_subject','ab200000-0000-4000-8000-000000000001') on conflict do nothing;
commit;
