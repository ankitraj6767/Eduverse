-- Read like the restricted backend (SQL-level projection probes; not OIDC/HTTP).
begin;
select set_config('eduverse.drill.guardian', :'expected_guardian', true) as guard_setting,
       set_config('eduverse.drill.clean', :'expected_clean', true) as clean_setting,
       set_config('eduverse.drill.willow', :'expected_willow', true) as willow_setting,
       set_config('eduverse.drill.history', :'expected_history', true) as history_setting
\gset
\set VERBOSITY sqlstate
\warn eduverse-recovery-probe=owner-catalog
-- Each invocation uses a fresh private psql connection. Prove ownership,
-- actual nonempty fixtures and fail-closed tenant context on the restored
-- tables, not merely successful scoped reads.
do $$
declare
  relation_name text;
  cedar constant uuid:='ab100000-0000-4000-8000-000000000001';
  willow constant uuid:='ab100000-0000-4000-8000-000000000002';
  absent_school constant uuid:='00000000-0000-0000-0000-000000000000';
begin
  if current_user<>'drill_admin' or session_user<>'drill_admin'
     or current_database() not in ('drill_source','drill_backup','drill_current')
     or current_setting('listen_addresses')<>''
     or nullif(current_setting('eduverse.school_id',true),'') is not null
    then raise exception 'expected fresh private owner connection without tenant context'; end if;
  if not exists(select 1 from pg_catalog.pg_roles where rolname='edu_app'
      and rolcanlogin and not rolsuper and not rolbypassrls
      and not rolcreaterole and not rolcreatedb)
     or pg_catalog.pg_has_role('edu_app','drill_admin','MEMBER')
    then raise exception 'restored runtime role can acquire owner authority'; end if;
  foreach relation_name in array array[
      'school_report_card','school_report_card_revision','school_report_card_review',
      'admission_document','admission_document_blob','admission_document_verdict',
      'guardian_relationship','class_attendance'] loop
    if not exists(select 1 from pg_catalog.pg_class c
        join pg_catalog.pg_namespace n on n.oid=c.relnamespace
        join pg_catalog.pg_roles r on r.oid=c.relowner
        where n.nspname='public' and c.relname=relation_name and c.relkind='r'
          and c.relrowsecurity and c.relforcerowsecurity and r.rolname='drill_admin'
          and (relation_name='admission_document_verdict'
            or pg_catalog.has_table_privilege('edu_app',c.oid,'SELECT')))
      then raise exception 'restored tenant table owner/RLS/runtime ACL differs: %',relation_name; end if;
  end loop;
  if exists(select 1 from public.school where id=absent_school)
     or not exists(select 1 from public.school_report_card where school_id=cedar
         and id='ab760000-0000-4000-8000-000000000001')
     or not exists(select 1 from public.school_report_card_revision where school_id=cedar
         and card_id='ab760000-0000-4000-8000-000000000001' and version=2)
     or not exists(select 1 from public.school_report_card_review where school_id=cedar
         and card_id='ab760000-0000-4000-8000-000000000001' and released_version=2)
     or not exists(select 1 from public.admission_document where school_id=cedar
         and id='ab790000-0000-4000-8000-000000000001')
     or not exists(select 1 from public.admission_document_blob where school_id=cedar
         and document_id='ab790000-0000-4000-8000-000000000001')
     or not exists(select 1 from public.admission_document_verdict where school_id=cedar
         and document_id='ab790000-0000-4000-8000-000000000001' and event_id='qa-backup-clean')
     or not exists(select 1 from public.guardian_relationship where school_id=cedar
         and subject='qa-restore-guardian')
     or (exists(select 1 from public.class_attendance where school_id=willow
         and year_id='ab720000-0000-4000-8000-000000000003'
         and class_id='ab730000-0000-4000-8000-000000000003'
         and student_id='ab710000-0000-4000-8000-000000000003' and session_date='2025-05-30'))
         is distinct from current_setting('eduverse.drill.willow')::boolean
    then raise exception 'owner baseline or absent-school fixture differs'; end if;
end $$;
\warn eduverse-recovery-probe=owner-verdict-acl
do $$
declare
  readable text[];
begin
  -- V117 deliberately replaced verdict table SELECT with the seven original
  -- readable columns. Preserve that narrower ACL, not V20's earlier grant.
  select array_agg(a.attname::text order by a.attname::text collate "C") into readable
    from pg_catalog.pg_attribute a
    where a.attrelid='public.admission_document_verdict'::regclass and a.attnum>0 and not a.attisdropped
      and pg_catalog.has_column_privilege('edu_app',a.attrelid,a.attname::text,'SELECT');
  if pg_catalog.has_table_privilege('edu_app','public.admission_document_verdict','SELECT')
     or readable is distinct from array['created_at','document_id','event_id','object_version','school_id','sha256','verdict']
     or pg_catalog.has_column_privilege('edu_app','public.admission_document_verdict','scanner_subject','SELECT')
     or pg_catalog.has_column_privilege('edu_app','public.admission_document_verdict','scanner_subject','UPDATE')
    then raise exception 'restored verdict column ACL differs from V117'; end if;
end $$;
\warn eduverse-recovery-probe=no-scope
set local role edu_app;
do $$
declare
  relation_name text;
  tenant_context text;
  visible boolean;
  relations constant text[]:=array[
      'school_report_card','school_report_card_revision','school_report_card_review',
      'admission_document','admission_document_blob','admission_document_verdict',
      'guardian_relationship','class_attendance'];
begin
  if current_user<>'edu_app' or nullif(current_setting('eduverse.school_id',true),'') is not null
    then raise exception 'expected runtime connection without tenant context'; end if;
  -- Observe unset scope before the first assignment, then explicit empty
  -- and a valid UUID that the owner proved is not a school.
  foreach relation_name in array relations loop
    execute format('select exists(select school_id from public.%I)',relation_name) into visible;
    if visible is distinct from false then raise exception 'unset tenant context disclosed %',relation_name; end if;
  end loop;
  foreach tenant_context in array array['','00000000-0000-0000-0000-000000000000'] loop
    perform set_config('eduverse.school_id',tenant_context,true);
    foreach relation_name in array relations loop
      execute format('select exists(select school_id from public.%I)',relation_name) into visible;
      if visible is distinct from false then raise exception 'empty or unknown tenant context disclosed %',relation_name; end if;
    end loop;
  end loop;
end $$;
\warn eduverse-recovery-probe=malformed
do $$
declare
  relation_name text;
  visible boolean;
  relations constant text[]:=array[
      'school_report_card','school_report_card_revision','school_report_card_review',
      'admission_document','admission_document_blob','admission_document_verdict',
      'guardian_relationship','class_attendance'];
begin
  perform set_config('eduverse.school_id','not-a-uuid',true);
  foreach relation_name in array relations loop
    -- The source/backup may have no attendance rows. Only demand a
    -- malformed-context error when the owner proved a matching populated
    -- fixture (all other listed tables are populated in every phase).
    if relation_name='class_attendance' and not current_setting('eduverse.drill.willow')::boolean
      then continue; end if;
    begin
      execute format('select exists(select school_id from public.%I)',relation_name) into visible;
      raise exception 'malformed tenant context did not reject %',relation_name;
    exception when invalid_text_representation then
      -- Exact SQLSTATE 22P02 only: the tenant policy's UUID conversion.
      null;
    end;
  end loop;
end $$;
\warn eduverse-recovery-probe=verdict-private
set local eduverse.school_id='ab100000-0000-4000-8000-000000000001';
do $$
begin
  -- Check the real restricted projection without reading a row or emitting
  -- scanner values. A successful projection is a failure, not privacy proof.
  begin
    perform scanner_subject from public.admission_document_verdict where false;
    raise exception 'restricted scanner projection was allowed';
  exception when insufficient_privilege then
    -- Exact SQLSTATE 42501 only.
    null;
  end;
end $$;
\warn eduverse-recovery-probe=cedar
do $$
declare
  cedar constant uuid:='ab100000-0000-4000-8000-000000000001';
  willow constant uuid:='ab100000-0000-4000-8000-000000000002';
  doc constant uuid:='ab790000-0000-4000-8000-000000000001';
  card constant uuid:='ab760000-0000-4000-8000-000000000001';
  doc_version constant text:='pblob:ab790000-0000-4000-8000-000000000001';
  doc_sha constant text:=repeat('a',64);
  guardian_expected boolean:=current_setting('eduverse.drill.guardian')::boolean;
  clean_expected boolean:=current_setting('eduverse.drill.clean')::boolean;
  history_expected boolean:=current_setting('eduverse.drill.history')::boolean;
  delivery boolean;
  clean_content boolean;
begin
  if exists(select 1 from pg_roles where rolname=current_user and (rolsuper or rolbypassrls)) or current_user<>'edu_app'
    then raise exception 'expected restricted runtime role'; end if;
  if exists(select 1 from class_attendance where school_id=willow) then raise exception 'Cedar sees Willow'; end if;
  if (exists(select 1 from school_report_card_revision where school_id=cedar and card_id=card and version=1))
       is distinct from history_expected
    then raise exception 'historical report revision presence differs from expectation'; end if;
  if history_expected and not exists(select 1 from school_report_card_revision
       where school_id=cedar and card_id=card and version=1
         and template_id='ab750000-0000-4000-8000-000000000001'
         and snapshot='{"syntheticOnly":true,"revision":1}'::jsonb and created_at='2025-05-31T12:00:00Z'::timestamptz)
    then raise exception 'historical report revision does not match the reviewed tuple'; end if;
  if not exists(select 1 from school_report_card_review q
       join school_report_card_revision r on r.school_id=q.school_id and r.card_id=q.card_id and r.version=q.released_version
       join school_report_card p on p.school_id=q.school_id and p.id=q.card_id
       where q.school_id=cedar and q.card_id=card and q.review_revision=4 and q.approved_version=2 and q.released_version=2
         and p.year_id='ab720000-0000-4000-8000-000000000001' and p.term_id='ab740000-0000-4000-8000-000000000001'
         and p.class_id='ab730000-0000-4000-8000-000000000001' and p.student_id='ab710000-0000-4000-8000-000000000001'
         and p.revision=2 and r.template_id='ab750000-0000-4000-8000-000000000001'
         and r.snapshot='{"syntheticOnly":true,"revision":2}'::jsonb and r.created_at='2025-05-31T12:00:00Z'::timestamptz)
    then raise exception 'published v2 or its report binding changed'; end if;

  select exists(select 1 from school_report_card r
      join school s on s.id=r.school_id and s.active
      join school_report_card_review q on q.school_id=r.school_id and q.card_id=r.id and q.released_version=2
      join guardian_relationship g on g.school_id=r.school_id and g.student_id=r.student_id and g.revoked_at is null
      join school_membership m on m.school_id=g.school_id and m.subject=g.subject and m.active
      where r.school_id=cedar and r.id=card and g.subject='qa-restore-guardian') into delivery;
  if delivery is distinct from guardian_expected then raise exception 'guardian eligibility regressed'; end if;
  if not guardian_expected and not exists(select 1 from guardian_relationship where school_id=cedar and subject='qa-restore-guardian'
      and revoked_at='2025-06-01T09:30:00Z'::timestamptz)
    then raise exception 'current guardian revocation was modified'; end if;

  if 2<>(select count(distinct rp.permission) from school_membership m
          join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
          join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
          where m.school_id=cedar and m.subject='qa-restore-registrar' and m.active
            and rp.permission in ('admissions.read','admissions.documents.manage'))
    then raise exception 'fixture staff grants not restored'; end if;
  select exists(select 1 from admission_document d
      join admission_document_blob b on b.school_id=d.school_id and b.document_id=d.id and b.object_version=d.object_version
      join admission_case a on a.school_id=d.school_id and a.id=d.case_id
      join school s on s.id=d.school_id and s.active
      join admission_document_verdict v
        on v.school_id=d.school_id and v.document_id=d.id and v.object_version=d.object_version and v.sha256=d.sha256
      where d.school_id=cedar and d.id=doc and d.state='CLEAN'
        and d.object_version=doc_version and d.sha256=doc_sha
        and v.event_id='qa-backup-clean' and v.verdict='CLEAN') into clean_content;
  if clean_content is distinct from clean_expected then raise exception 'document eligibility regressed'; end if;
  if not clean_expected and not exists(select 1 from admission_document d join admission_document_verdict v
      on v.school_id=d.school_id and v.document_id=d.id and v.object_version=d.object_version and v.sha256=d.sha256
      where d.school_id=cedar and d.id=doc and d.state='QUARANTINED'
        and d.object_version=doc_version and d.sha256=doc_sha
        and v.event_id='qa-current-quarantine' and v.verdict='UNSUPPORTED')
    then raise exception 'current quarantine was modified'; end if;
end $$;
\warn eduverse-recovery-probe=willow
set local eduverse.school_id='ab100000-0000-4000-8000-000000000002';
do $$
declare
  willow_expected boolean:=current_setting('eduverse.drill.willow')::boolean;
  willow_preserved boolean;
begin
  if exists(select 1 from school_report_card_revision)
   or exists(select 1 from admission_document_blob)
   or exists(select 1 from guardian_relationship)
   then raise exception 'Willow sees Cedar'; end if;
  select status='EXCUSED' and revision=7 into willow_preserved
    from class_attendance where school_id='ab100000-0000-4000-8000-000000000002'
      and year_id='ab720000-0000-4000-8000-000000000003'
      and class_id='ab730000-0000-4000-8000-000000000003'
      and student_id='ab710000-0000-4000-8000-000000000003' and session_date='2025-05-30';
  -- No row yields NULL; a row at this key with changed values is FALSE.
  if (willow_preserved is not null) is distinct from willow_expected
     or (willow_expected and willow_preserved is distinct from true)
   then raise exception 'newer Willow attendance changed'; end if;
  if not exists(select 1 from school_membership m
    join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
    join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
    where m.school_id='ab100000-0000-4000-8000-000000000002' and m.subject='qa-restore-willow'
      and m.active and rp.permission='attendance.read')
   then raise exception 'Willow grant changed'; end if;
end $$;
rollback;
