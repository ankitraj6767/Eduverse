-- Inactive storage foundation. No writer, policy, backfill, provider, or permission.
-- This empty table deliberately has no foreign key or trigger on legacy relations.
-- A separately authorized future command must prove all inter-record relationships
-- and current fee-specific authority inside one locked transaction before activation.
create table public.guardian_payment_intent (
 school_id uuid not null,
 id uuid not null,
 client_operation_id uuid not null,
 original_case_id uuid not null,
 learner_id uuid not null,
 invoice_id uuid not null,
 guardian_subject varchar(255) not null,
 invoice_revision bigint not null,
 guardian_link_verified_at timestamptz not null,
 fee_authority_generation uuid not null,
 currency varchar(3) not null,
 currency_minor_digits smallint not null,
 intended_minor bigint not null,
 reviewed_remaining_minor bigint not null,
 recorded_at timestamptz not null,
 expires_at timestamptz not null,
 primary key(school_id,id),
 unique(school_id,client_operation_id),
 check (not ('00000000-0000-0000-0000-000000000000'::uuid = any(
   array[school_id,id,client_operation_id,original_case_id,learner_id,invoice_id,fee_authority_generation]))),
 check (char_length(guardian_subject) between 1 and 255 and guardian_subject=btrim(guardian_subject)
        and guardian_subject !~ '[[:cntrl:]]'),
 check (invoice_revision between 1 and 9007199254740991),
 check (currency ~ '^[A-Z]{3}$' and currency_minor_digits between 0 and 3),
 check (reviewed_remaining_minor between 1 and 200000000000
        and intended_minor between 1 and reviewed_remaining_minor),
 check (isfinite(guardian_link_verified_at) and isfinite(recorded_at) and isfinite(expires_at)),
 check (guardian_link_verified_at<=recorded_at
        and expires_at>recorded_at and expires_at-recorded_at<=interval '15 minutes')
);
alter table public.guardian_payment_intent enable row level security;
alter table public.guardian_payment_intent force row level security;
revoke all on table public.guardian_payment_intent from public,edu_app;

-- Reject normal DML even for the table owner. Application logs must never
-- interpret this dormant table as a ledger or payment evidence. No rows exist.
create function public.reject_inactive_guardian_payment_intent_change() returns trigger
language plpgsql set search_path=pg_catalog,public as $inactive$
begin
 raise exception 'Guardian payment intent storage is inactive' using errcode='55000';
end
$inactive$;
revoke all on function public.reject_inactive_guardian_payment_intent_change() from public,edu_app;
create trigger guardian_payment_intent_inactive
before insert or update or delete or truncate on public.guardian_payment_intent
for each statement execute function public.reject_inactive_guardian_payment_intent_change();

do $verify$
begin
 if has_table_privilege('edu_app','public.guardian_payment_intent',
       'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
    or has_any_column_privilege('edu_app','public.guardian_payment_intent','SELECT,INSERT,UPDATE,REFERENCES')
    or has_function_privilege('edu_app','public.reject_inactive_guardian_payment_intent_change()','EXECUTE')
    or exists(select from pg_catalog.pg_policies
              where schemaname='public' and tablename='guardian_payment_intent')
    or exists(select from public.guardian_payment_intent)
 then raise exception 'Inactive guardian payment intent security boundary not established';
 end if;
end
$verify$;
