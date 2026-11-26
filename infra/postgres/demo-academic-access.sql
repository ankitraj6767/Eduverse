-- Synthetic acceptance tests only. Run after demo-school.sql as the local migration user.
-- This fixture is not an example of production role composition.
begin;
insert into role_permission(school_id,role_id,permission)
select 'ab100000-0000-4000-8000-000000000001','ab200000-0000-4000-8000-000000000001',key
from (values ('academics.read'),('academics.manage'),('attendance.read'),('attendance.manage'),('schools.roles.manage'),('schools.modules.manage'),('students.update')) access(key)
on conflict do nothing;
commit;
