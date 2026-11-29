\set ON_ERROR_STOP on
\if :{?qa_guardian_intent_v124}
\else
\echo 'Refused: exact disposable V124 rollback opt-in required.'
\quit
\endif

SELECT (:'qa_guardian_intent_v124'='disposable-e7f1264-rollback-only'
        AND session_user='edu_migrate' AND current_user='edu_migrate'
        AND current_database()='eduverse' AND inet_server_addr() IS NULL AND inet_client_addr() IS NULL
        AND current_setting('server_version_num')='170012'
        AND (SELECT rolsuper FROM pg_catalog.pg_roles WHERE rolname=current_user)
        AND to_regclass('public.fee_invoice') IS NOT NULL
        AND to_regclass('public.admission_review_human_receipt') IS NOT NULL
        AND to_regclass('public.guardian_payment_intent') IS NULL
        AND to_regprocedure('public.reject_inactive_guardian_payment_intent_change()') IS NULL
       ) AS qa_ready \gset
\if :qa_ready
\else
\echo 'Refused: exact fresh disposable PG17 owner database required.'
\quit
\endif

BEGIN;
SET LOCAL search_path=pg_catalog,public;
SET LOCAL lock_timeout='1s';
SET LOCAL statement_timeout='10s';
\ir V124__inactive_guardian_payment_intents.sql
DO $verify$
declare
 guarded integer := 0;
begin
 if not exists(select from pg_catalog.pg_class c join pg_catalog.pg_namespace n on n.oid=c.relnamespace
       where n.nspname='public' and c.relname='guardian_payment_intent'
             and c.relrowsecurity and c.relforcerowsecurity)
    or exists(select from pg_catalog.pg_constraint
             where conrelid='public.guardian_payment_intent'::regclass and contype='f')
    or exists(select from pg_catalog.pg_policies
             where schemaname='public' and tablename='guardian_payment_intent')
    or has_table_privilege('edu_app','public.guardian_payment_intent',
        'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
    or has_any_column_privilege('edu_app','public.guardian_payment_intent','SELECT,INSERT,UPDATE,REFERENCES')
    or has_function_privilege('edu_app','public.reject_inactive_guardian_payment_intent_change()','EXECUTE')
 then raise exception 'Unexpected V124 persistence or permission shape'; end if;

 begin
   insert into public.guardian_payment_intent(
     school_id,id,client_operation_id,original_case_id,learner_id,invoice_id,guardian_subject,
     invoice_revision,guardian_link_verified_at,fee_authority_generation,currency,currency_minor_digits,
     intended_minor,reviewed_remaining_minor,recorded_at,expires_at)
   values('ad124000-0000-4000-8000-000000000001','ad124000-0000-4000-8000-000000000002',
     'ad124000-0000-4000-8000-000000000003','ad124000-0000-4000-8000-000000000004',
     'ad124000-0000-4000-8000-000000000005','ad124000-0000-4000-8000-000000000006',
     'fictional-original-guardian',1,'2026-11-28T13:03:04.100001Z',
     'ad124000-0000-4000-8000-000000000007','INR',2,100,100,
     '2026-11-28T13:04:04.100021Z','2026-11-28T13:05:04.100031Z');
 exception when sqlstate '55000' then guarded:=guarded+1;
 end;
 begin
   update public.guardian_payment_intent set expires_at=expires_at where false;
 exception when sqlstate '55000' then guarded:=guarded+1;
 end;
 begin
   delete from public.guardian_payment_intent where false;
 exception when sqlstate '55000' then guarded:=guarded+1;
 end;
 begin
   truncate table public.guardian_payment_intent;
 exception when sqlstate '55000' then guarded:=guarded+1;
 end;
 if guarded<>4 or exists(select from public.guardian_payment_intent)
 then raise exception 'Inactive V124 writes or empty state did not fail closed'; end if;
end
$verify$;
ROLLBACK;
SELECT CASE WHEN to_regclass('public.guardian_payment_intent') IS NULL
                 AND to_regprocedure('public.reject_inactive_guardian_payment_intent_change()') IS NULL
       THEN 'verified_rollback_only_v124_inactive'
       ELSE 'unverified' END;
