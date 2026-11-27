-- Preview reads exactly one synthetic row via the runtime role and forced RLS.
begin isolation level repeatable read read only;
do $$ begin
 if current_database()<>'drill_backup' or current_setting('listen_addresses')<>'' then
    raise exception 'expected disposable backup copy';
 end if;
end $$;
set local role edu_app;
set local eduverse.school_id='ab100000-0000-4000-8000-000000000001';
-- Match every field that apply.sql validates. The read-only repeatable-read
-- snapshot binds this check to the subsequent export of the same primary key.
do $$ begin
 if not exists (
   select 1 from school_report_card_revision
   where school_id='ab100000-0000-4000-8000-000000000001'
   and card_id='ab760000-0000-4000-8000-000000000001' and version=1
   and template_id='ab750000-0000-4000-8000-000000000001'
   and snapshot='{"syntheticOnly":true,"revision":1}'::jsonb and created_at='2025-05-31T12:00:00Z'::timestamptz
 ) then raise exception 'preview outside reviewed synthetic scope'; end if;
end $$;
copy (
 select school_id,card_id,version,template_id,snapshot,created_at from school_report_card_revision
 where school_id='ab100000-0000-4000-8000-000000000001' and card_id='ab760000-0000-4000-8000-000000000001' and version=1
) to stdout with(format csv);
rollback;
