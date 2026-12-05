-- Canonical disposable Live acceptance only. Do not use in production or signed lanes.
begin;
insert into role_permission(school_id,role_id,permission)
select school_id,role_id,'students.guardians.manage'
from membership_role
where school_id='ab100000-0000-4000-8000-000000000001'
  and role_id='ab200000-0000-4000-8000-000000000001'
  and subject=:'registrar_subject'
on conflict do nothing;
commit;
