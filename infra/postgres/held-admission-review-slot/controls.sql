begin;
set local search_path=pg_catalog,public;
do $qa$
declare
 s constant uuid := 'ec000000-0000-4000-8000-000000000001';
 p constant uuid := 'ec000000-0000-4000-8000-000000000002';
 c constant uuid := 'ec000000-0000-4000-8000-000000000003';
 r1 constant uuid := 'ec000000-0000-4000-8000-000000000005';
 r2 constant uuid := 'ec000000-0000-4000-8000-000000000006';
 d1 constant uuid := 'ec000000-0000-4000-8000-000000000007';
 d2 constant uuid := 'ec000000-0000-4000-8000-000000000008';
 fingerprint1 bytea;
 fingerprint2 bytea;
 constraint_hit text;
begin
 if exists(select from public.admission_review_slot_head)
   or not exists(select from pg_catalog.pg_class where oid='public.admission_review_slot_head'::regclass
                 and relrowsecurity and relforcerowsecurity)
   or exists(select from pg_catalog.pg_policy where polrelid='public.admission_review_slot_head'::regclass)
   or has_table_privilege('edu_app','public.admission_review_slot_head',
                     'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
   or has_any_column_privilege('edu_app','public.admission_review_slot_head','SELECT,INSERT,UPDATE,REFERENCES')
   or has_function_privilege('edu_app','public.admission_review_guard_slot_head()','EXECUTE') then
    raise exception 'Expected private forced RLS shape without app ACL';
 end if;
 select sha256(convert_to(jsonb_build_array('eduverse-admission-review-slot/v1',
   school_id,case_id,id,object_version,sha256)::text,'UTF8')) into strict fingerprint1
   from public.admission_document where (school_id,case_id,id)=(s,c,d1);
 select sha256(convert_to(jsonb_build_array('eduverse-admission-review-slot/v1',
   school_id,case_id,id,object_version,sha256)::text,'UTF8')) into strict fingerprint2
   from public.admission_document where (school_id,case_id,id)=(s,c,d2);

 begin
    insert into public.admission_review_slot_head values(s,c,p,1,r1,2,d1,fingerprint1);
    raise exception 'Incorrect first generation accepted';
 exception when check_violation then null;
 end;
 begin
    insert into public.admission_review_slot_head values(s,c,p,2,r1,1,d1,fingerprint1);
    raise exception 'Wrong checklist revision accepted';
 exception when check_violation then null;
 end;
 begin
    insert into public.admission_review_slot_head values('ec000000-0000-4000-8000-000000000009',c,p,1,r1,1,d1,fingerprint1);
    raise exception 'Other school accepted';
 exception when check_violation then null;
 end;
 begin
    insert into public.admission_review_slot_head values(s,c,p,1,r1,1,d1,fingerprint2);
    raise exception 'Wrong fingerprint accepted';
 exception when check_violation then null;
 end;

 insert into public.admission_review_slot_head values(s,c,p,1,r1,1,d1,fingerprint1);
 begin
    insert into public.admission_review_slot_head values(s,c,p,1,r2,1,d1,fingerprint1);
    raise exception 'Duplicate document accepted';
 exception when unique_violation then
    get stacked diagnostics constraint_hit = CONSTRAINT_NAME;
    if constraint_hit <> 'admission_review_slot_head_document_once' then raise; end if;
 end;
 insert into public.admission_review_slot_head values(s,c,p,1,r2,1,d2,fingerprint2);
 begin
    update public.admission_review_slot_head set generation=3 where (school_id,case_id,requirement_id)=(s,c,r1);
    raise exception 'Skipped generation accepted';
 exception when check_violation then null;
 end;
 update public.admission_review_slot_head set generation=2,document_id=null,object_fingerprint=null
 where (school_id,case_id,requirement_id)=(s,c,r1) and generation=1;
 begin
    delete from public.admission_review_slot_head where (school_id,case_id,requirement_id)=(s,c,r1);
    raise exception 'Removed tombstone';
 exception when sqlstate '55000' then null;
 end;
 begin
    truncate public.admission_review_slot_head;
    raise exception 'Truncated heads';
 exception when sqlstate '55000' then null;
 end;
 update public.admission_review_slot_head set generation=2,document_id=d1,object_fingerprint=fingerprint1
 where (school_id,case_id,requirement_id)=(s,c,r2) and generation=1;
 if (select count(*) from public.admission_review_slot_head where generation=2)<>2
    or not exists(select from public.admission_review_slot_head where (school_id,case_id,requirement_id)=(s,c,r1)
                 and document_id is null and object_fingerprint is null)
    or not exists(select from public.admission_review_slot_head where (school_id,case_id,requirement_id)=(s,c,r2)
                 and document_id=d1 and object_fingerprint=fingerprint1) then
    raise exception 'Select, clear and transfer mismatch';
 end if;
end
$qa$;
rollback;
begin isolation level repeatable read read only;
do $qa$
begin
 if (select count(*) from public.admission_review_requirement)<>2 or (select count(*) from public.admission_document)<>2
   or exists(select from public.admission_review_slot_head) or exists(select from public.admission_review_delivery_witness)
   or exists(select from public.admission_review_officer_authority) or exists(select from public.admission_review_human_receipt)
   or exists(select from public.audit_event) or exists(select from public.admission_enrollment) then
   raise exception 'Selection verification did not roll back';
 end if;
end
$qa$;
commit;
select 'held_slots_and_rollback_ok';
