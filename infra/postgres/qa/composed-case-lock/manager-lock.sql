-- Separate persistent SQL session. Structural candidate only, never a real
-- management actor, authority check, terminal transition, or write.
begin isolation level read committed;
\ir guard.sql
set local application_name='held_composed_manager';
select 'MANAGER_CASE_ATTEMPT_START';
do $lock$
begin
  perform from public.admission_case c where (c.school_id,c.id)=
    ('ec000000-0000-4000-8000-000000000001'::uuid,'ec000000-0000-4000-8000-000000000003'::uuid)
  for update of c;
  if not found then
    raise exception 'Exact case lock not acquired' using errcode='55000';
  end if;
end
$lock$;
select 'MANAGER_CASE_LOCKED';
