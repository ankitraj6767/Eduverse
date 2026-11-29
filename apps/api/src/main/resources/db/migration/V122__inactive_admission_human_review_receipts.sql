-- Inactive owner-only storage. No issuer, synthetic/real backfill, app role,
-- public reader, policy, transition, retention promise, or delivered-byte proof.
-- Owner rows alone cannot attest a verified human reviewed anything.
create table admission_review_officer_authority (
    school_id uuid not null,
    id uuid not null,
    case_id uuid not null,
    case_revision bigint not null check(case_revision between 1 and 9007199254740991),
    pipeline_id uuid not null,
    form_id uuid not null,
    choice_revision bigint not null check(choice_revision between 1 and 9007199254740991),
    checklist_version bigint not null check(checklist_version between 1 and 9007199254740991),
    requirement_id uuid not null,
    officer_subject varchar(255) collate "C" not null check(officer_subject<>''),
    valid_from timestamptz not null check(isfinite(valid_from)),
    expires_at timestamptz not null check(isfinite(expires_at) and expires_at>valid_from),
    revoked_at timestamptz check(isfinite(revoked_at)),
    primary key(school_id,id),
    check(id<>'00000000-0000-0000-0000-000000000000'::uuid)
);

-- Only an independently trusted future observer may produce a completion
-- reference. Its opaque value and the real request audit are different.
-- No content/keys/contact, transport headers, or caller-supplied explanation.
-- No hard FK to applicant or document identities: new legal deletion paths
-- must not be blocked by retention of raw application rows.
create table admission_review_delivery_witness (
    school_id uuid not null,
    id uuid not null,
    authority_id uuid not null,
    document_id uuid not null,
    object_version varchar(256) collate "C" not null check(object_version<>''),
    sha256 varchar(64) collate "C" not null check(sha256 ~ '^[a-f0-9]{64}$'),
    byte_length bigint not null check(byte_length between 1 and 10485760),
    scan_event_id varchar(128) collate "C" not null check(scan_event_id<>''),
    request_audit_id uuid not null,
    completion_reference uuid not null,
    completed_at timestamptz not null check(isfinite(completed_at)),
    expires_at timestamptz not null check(isfinite(expires_at) and expires_at>completed_at),
    primary key(school_id,id),
    unique(school_id,request_audit_id),
    unique(school_id,completion_reference),
    foreign key(school_id,authority_id) references admission_review_officer_authority(school_id,id),
    check(id<>'00000000-0000-0000-0000-000000000000'::uuid
       and completion_reference<>'00000000-0000-0000-0000-000000000000'::uuid
       and completion_reference<>request_audit_id)
);

-- The immutable outcome inherits exact scope/identity via the private
-- witness and authority. Do not duplicate actors, doc metadata or payload.
create table admission_review_human_receipt (
    school_id uuid not null,
    id uuid not null,
    witness_id uuid not null,
    outcome varchar(8) collate "C" not null check(outcome in ('VERIFIED','REJECTED')),
    recorded_at timestamptz not null check(isfinite(recorded_at)),
    primary key(school_id,id),
    unique(school_id,witness_id),
    foreign key(school_id,witness_id) references admission_review_delivery_witness(school_id,id),
    check(id<>'00000000-0000-0000-0000-000000000000'::uuid)
);

create function admission_review_exact_authority(a public.admission_review_officer_authority)
returns void language plpgsql security invoker set search_path=pg_catalog as $guard$
begin
    -- Lock the current school/case/member facts, without deriving officer
    -- authority from existing operator or admission-management permissions.
    perform from public.school s join public.admission_case c on c.school_id=s.id
    join public.admission_stage stage on (stage.school_id,stage.pipeline_id,stage.stage_key)
       =(c.school_id,c.pipeline_id,c.stage_key)
    join public.public_admission_submission sub on (sub.school_id,sub.case_id,sub.form_id)=(c.school_id,c.id,a.form_id)
    join public.admission_case_history opener on (opener.school_id,opener.case_id,opener.revision)
       =(c.school_id,c.id,1::bigint)
    join public.admission_review_case_basis basis on (basis.school_id,basis.case_id,basis.pipeline_id,basis.form_id,basis.choice_revision)
       =(c.school_id,c.id,c.pipeline_id,sub.form_id,a.choice_revision)
    join public.admission_review_form_choice choice on (choice.school_id,choice.form_id,choice.pipeline_id,choice.choice_revision,choice.checklist_version)
       =(basis.school_id,basis.form_id,basis.pipeline_id,basis.choice_revision,a.checklist_version)
    join public.admission_review_requirement req on (req.school_id,req.pipeline_id,req.checklist_version,req.requirement_id)
       =(choice.school_id,choice.pipeline_id,choice.checklist_version,a.requirement_id)
    join public.school_membership officer on (officer.school_id,officer.subject)=(s.id,a.officer_subject)
    where (s.id,c.id,c.revision,c.pipeline_id)=(a.school_id,a.case_id,a.case_revision,a.pipeline_id)
      and s.active and officer.active and stage.outcome='OPEN'
      and sub.applicant_subject collate "C"<>a.officer_subject and opener.actor_subject collate "C"<>a.officer_subject
      and not exists(select 1 from public.admission_enrollment e where (e.school_id,e.case_id)=(c.school_id,c.id))
    for share of s,c,officer;
    if not found then raise exception 'Independent review authority scope is unavailable' using errcode='23514'; end if;
end
$guard$;

create function admission_review_record_authority()
returns trigger language plpgsql security invoker set search_path=pg_catalog as $guard$
begin
    if tg_op='INSERT' then
        if new.revoked_at is not null then
            raise exception 'New review authority must not be pre-revoked' using errcode='55000';
        end if;
        perform public.admission_review_exact_authority(new);
    elsif old.revoked_at is not null or new.revoked_at is null or
            (to_jsonb(new)-'revoked_at') is distinct from (to_jsonb(old)-'revoked_at') then
        raise exception 'Only one-way review authority revocation is permitted' using errcode='55000';
    else
        new.revoked_at:=clock_timestamp();
    end if;
    return new;
end
$guard$;

create function admission_review_exact_delivery(w public.admission_review_delivery_witness)
returns void language plpgsql security invoker set search_path=pg_catalog as $guard$
declare
    a public.admission_review_officer_authority%rowtype;
    observed_at timestamptz;
    requested_at timestamptz;
begin
    select * into a from public.admission_review_officer_authority auth
        where (auth.school_id,auth.id)=(w.school_id,w.authority_id) for share;
    if not found then raise exception 'Independent review witness scope is unavailable' using errcode='23514'; end if;
    perform public.admission_review_exact_authority(a);

    select requested.occurred_at into requested_at
    from public.admission_document doc
    join public.admission_document_blob blob on (blob.school_id,blob.document_id,blob.object_version)
       =(doc.school_id,doc.id,doc.object_version)
    join public.admission_document_verdict scan on (scan.school_id,scan.document_id,scan.event_id)
       =(doc.school_id,doc.id,w.scan_event_id)
    join public.audit_event requested on (requested.school_id,requested.id,requested.resource_id,requested.actor_subject,requested.action)
       =(doc.school_id,w.request_audit_id,doc.id,a.officer_subject,'admissions.document.clean-download-requested')
    where (doc.school_id,doc.case_id,doc.id)=(a.school_id,a.case_id,w.document_id)
      and doc.object_version collate "C"=w.object_version and doc.sha256 collate "C"=w.sha256
      and doc.size_bytes=w.byte_length and doc.state='CLEAN'
      and scan.object_version collate "C"=w.object_version and scan.sha256 collate "C"=w.sha256
      and scan.verdict='CLEAN' and scan.scanner_subject is not null and scan.scanner_subject<>'' and scan.scanner_subject collate "C"<>a.officer_subject
      and isfinite(scan.created_at) and isfinite(requested.occurred_at)
      and scan.created_at<requested.occurred_at
      and requested.target_subject is null and requested.target_resource_id is null
      and (select count(*) from public.audit_event event where (event.school_id,event.resource_id,event.action,event.actor_subject,event.occurred_at)
           =(doc.school_id,doc.id,'admissions.document.clean',scan.scanner_subject,scan.created_at))=1
      and (select count(*) from public.audit_event uploader where (uploader.school_id,uploader.resource_id,uploader.action)
           =(doc.school_id,doc.id,'admissions.document.encrypted-bytes-bound'))=1
      and exists(select 1 from public.audit_event uploader where (uploader.school_id,uploader.resource_id,uploader.action)
           =(doc.school_id,doc.id,'admissions.document.encrypted-bytes-bound')
           and uploader.actor_subject collate "C"<>a.officer_subject
           and isfinite(uploader.occurred_at) and uploader.occurred_at<scan.created_at)
      and not exists(select 1 from public.admission_document_verdict earlier
           where (earlier.school_id,earlier.document_id)=(doc.school_id,doc.id)
             and earlier.object_version collate "C"=w.object_version and earlier.sha256 collate "C"=w.sha256
             and earlier.event_id collate "C"<>w.scan_event_id and earlier.created_at<=scan.created_at)
      and not exists(select 1 from public.admission_document_verdict other
           where (other.school_id,other.document_id)=(doc.school_id,doc.id)
             and other.object_version collate "C"=w.object_version and other.sha256 collate "C"=w.sha256
             and other.verdict<>'CLEAN')
    for share of doc;
    -- Real current wall clock, after the checked authority/case/document locks.
    observed_at:=clock_timestamp();
    if requested_at is null or a.revoked_at is not null
      or not (a.valid_from<=requested_at and requested_at<=w.completed_at and w.completed_at<=observed_at
           and observed_at<a.expires_at and observed_at<w.expires_at and w.expires_at<=a.expires_at) then
        raise exception 'Exact review witness scope or freshness is unavailable' using errcode='23514';
    end if;
end
$guard$;

create function admission_review_record_witness()
returns trigger language plpgsql security invoker set search_path=pg_catalog as $guard$
begin
    perform public.admission_review_exact_delivery(new);
    return new;
end
$guard$;

create function admission_review_record_human_receipt()
returns trigger language plpgsql security invoker set search_path=pg_catalog as $guard$
declare
    witness public.admission_review_delivery_witness%rowtype;
begin
    select * into witness from public.admission_review_delivery_witness w
        where (w.school_id,w.id)=(new.school_id,new.witness_id) for share;
    if not found then raise exception 'Exact review witness is unavailable' using errcode='23514'; end if;
    perform public.admission_review_exact_delivery(witness);
    -- AFTER reproof covers any constraint wait. Only BEFORE changes the
    -- immutable accepted attempt timestamp; AFTER never overwrites it.
    if tg_when='BEFORE' then
        new.recorded_at:=clock_timestamp();
    end if;
    -- Recheck the actual INSERT event instant, never accept a backdated value.
    if clock_timestamp()>=witness.expires_at or new.recorded_at>=witness.expires_at then
        raise exception 'Exact review witness expired' using errcode='23514';
    end if;
    return new;
end
$guard$;

create trigger admission_review_officer_authority_guard
before insert or update on admission_review_officer_authority
for each row execute function admission_review_record_authority();
create trigger admission_review_officer_authority_keep
before delete or truncate on admission_review_officer_authority
for each statement execute function reject_admission_review_checklist_change();
create trigger admission_review_delivery_recorded
before insert on admission_review_delivery_witness
for each row execute function admission_review_record_witness();
create trigger admission_review_delivery_still_current
after insert on admission_review_delivery_witness
for each row execute function admission_review_record_witness();
create trigger admission_review_delivery_immutable
before update or delete or truncate on admission_review_delivery_witness
for each statement execute function reject_admission_review_checklist_change();
create trigger admission_review_human_recorded
before insert on admission_review_human_receipt
for each row execute function admission_review_record_human_receipt();
create trigger admission_review_human_still_current
after insert on admission_review_human_receipt
for each row execute function admission_review_record_human_receipt();
create trigger admission_review_human_immutable
before update or delete or truncate on admission_review_human_receipt
for each statement execute function reject_admission_review_checklist_change();

do $private$
declare t text;
        f text;
begin
 for t in select unnest(array['admission_review_officer_authority','admission_review_delivery_witness','admission_review_human_receipt']) loop
    execute format('alter table public.%I enable row level security',t);
    execute format('alter table public.%I force row level security',t);
    execute format('revoke all on table public.%I from public,edu_app',t);
    if has_table_privilege('edu_app','public.'||t,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
        or has_any_column_privilege('edu_app','public.'||t,'SELECT,INSERT,UPDATE,REFERENCES') then
        raise exception 'Independent review storage must not be accessible to edu_app';
    end if;
 end loop;
 for f in select unnest(array[
     'admission_review_exact_authority(public.admission_review_officer_authority)',
     'admission_review_record_authority()',
     'admission_review_exact_delivery(public.admission_review_delivery_witness)',
     'admission_review_record_witness()',
     'admission_review_record_human_receipt()']) loop
    execute format('revoke all on function public.%s from public,edu_app',f);
    if has_function_privilege('edu_app','public.'||f,'EXECUTE') then
        raise exception 'Independent review DML guards must not be executable by edu_app';
    end if;
 end loop;
end
$private$;
