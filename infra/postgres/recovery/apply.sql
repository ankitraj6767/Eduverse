-- One reviewed synthetic record, insert-only. No restore of old live policies.
begin;
do $$ begin
 if current_database()<>'drill_current' or current_setting('listen_addresses')<>'' then
    raise exception 'expected disposable current-state copy';
 end if;
end $$;
set local role edu_app;
set local eduverse.school_id='ab100000-0000-4000-8000-000000000001';
create temporary table recovery_candidate(
 school_id uuid not null,card_id uuid not null,version bigint not null,
 template_id uuid not null,snapshot jsonb not null,created_at timestamptz not null
) on commit drop;
\copy recovery_candidate from 'cedar-preview.csv' with(format csv)
do $$ begin
 if (select count(*) from recovery_candidate)<>1 or not exists (
   select 1 from recovery_candidate where school_id='ab100000-0000-4000-8000-000000000001'
   and card_id='ab760000-0000-4000-8000-000000000001' and version=1
   and template_id='ab750000-0000-4000-8000-000000000001'
   and snapshot='{"syntheticOnly":true,"revision":1}'::jsonb and created_at='2025-05-31T12:00:00Z'::timestamptz
 ) then raise exception 'preview outside reviewed synthetic scope'; end if;
end $$;
insert into school_report_card_revision(school_id,card_id,version,template_id,snapshot,created_at)
select school_id,card_id,version,template_id,snapshot,created_at from recovery_candidate;
-- Check the persisted target while a mismatch can still abort this transaction.
do $$ begin
 if not exists (
   select 1 from recovery_candidate c join school_report_card_revision r
    using(school_id,card_id,version)
   where r.template_id=c.template_id and r.snapshot=c.snapshot and r.created_at=c.created_at
 ) then raise exception 'historical revision was not restored exactly'; end if;
end $$;
commit;
