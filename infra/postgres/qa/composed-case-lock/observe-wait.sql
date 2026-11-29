-- Fixed local observer; only exact named disposable sessions and one wait marker.
begin read only;
\ir guard.sql
select case when exists(
    select from pg_catalog.pg_stat_activity waiter
    join pg_catalog.pg_stat_activity holder on holder.datname=waiter.datname
    where waiter.datname=current_database() and waiter.pid<>holder.pid
      and waiter.usename=current_user and holder.usename=current_user
      and waiter.wait_event_type='Lock' and holder.pid=any(pg_catalog.pg_blocking_pids(waiter.pid))
      and case :'wait_direction'
          when 'manager' then waiter.application_name='held_composed_manager' and holder.application_name='held_composed_officer'
          when 'officer' then waiter.application_name='held_composed_officer' and holder.application_name='held_composed_manager'
          else false end
  ) then 'EXACT_WAIT_OBSERVED' else 'WAIT_NOT_OBSERVED' end;
rollback;
