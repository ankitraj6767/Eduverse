-- Preview reads exactly one synthetic row via the runtime role and forced RLS.
begin;
do $$ begin
 if current_database()<>'drill_backup' or current_setting('listen_addresses')<>'' then
    raise exception 'expected disposable backup copy';
 end if;
end $$;
set local role edu_app;
set local eduverse.school_id='ab100000-0000-4000-8000-000000000001';
copy (
 select school_id,card_id,version,template_id,snapshot,created_at from school_report_card_revision
 where school_id='ab100000-0000-4000-8000-000000000001' and card_id='ab760000-0000-4000-8000-000000000001' and version=1
) to stdout with(format csv);
rollback;
