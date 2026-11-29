-- Scratch contract only. Current/session role names are not deployment authorization.
\set ON_ERROR_STOP on
\set VERBOSITY sqlstate
set local search_path=pg_catalog;
set local row_security=on;
set local statement_timeout='25s';
set local lock_timeout='22s';
set local idle_in_transaction_session_timeout='45s';

do $guard$
begin
  if current_database()<>'eduverse_admission_case_qa' or current_user<>'edu_migrate' or session_user<>current_user
     or current_setting('server_version_num')::int<>170012
     or to_regclass('held_review_atomic.claim') is null
     or (select count(*) from held_review_atomic.claim where mode='replay')<>1
     or (select count(*) from public.school)<>2
     or (select count(*) from public.admission_case)<>1
     or not exists(select from public.admission_case where
       (school_id,id,stage_key,revision)=('ec000000-0000-4000-8000-000000000001'::uuid,
          'ec000000-0000-4000-8000-000000000003'::uuid,'review',1::bigint))
     or (select count(*) from public.admission_review_slot_head)<>1
     or exists(select from public.admission_enrollment)
     or exists(select from held_review_atomic.consumption)
     or exists(select from held_review_atomic.review_audit) then
    raise exception 'Not the exact disposable composed case fixture' using errcode='55000';
  end if;
end
$guard$;
