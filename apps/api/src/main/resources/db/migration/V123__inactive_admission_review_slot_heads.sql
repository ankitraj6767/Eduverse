-- HOLD: inactive prospective selection head only. No issuer, app grant,
-- policy activation, role change, backfill, case mutation or durable receipt.
create table admission_review_slot_head (
    school_id uuid not null,
    case_id uuid not null,
    pipeline_id uuid not null,
    checklist_version bigint not null,
    requirement_id uuid not null,
    generation bigint not null check(generation between 1 and 9007199254740991),
    document_id uuid,
    object_fingerprint bytea,
    primary key(school_id,case_id,requirement_id),
    foreign key(school_id,case_id) references admission_review_case_basis(school_id,case_id),
    foreign key(school_id,pipeline_id,checklist_version,requirement_id)
       references admission_review_requirement(school_id,pipeline_id,checklist_version,requirement_id),
    check((document_id is null)=(object_fingerprint is null)),
    check(document_id is null or (document_id<>'00000000-0000-0000-0000-000000000000'::uuid
        and octet_length(object_fingerprint)=32))
);

-- Existing completeness policy treats reuse of the same current document
-- across different requirement slots on one case as inconsistent.
create unique index admission_review_slot_head_document_once
    on admission_review_slot_head(school_id,case_id,document_id) where document_id is not null;

-- Exact tuple, not a cryptographic admission/receipt or a storage identifier.
-- Keep version, digest, raw body, object key, scanner, and user out of this row.
create function admission_review_guard_slot_head()
returns trigger language plpgsql security invoker set search_path=pg_catalog as $guard$
begin
    if tg_op='INSERT' then
        if new.generation<>1 or new.document_id is null then
            raise exception 'Initial review selection generation required' using errcode='23514';
        end if;
    elsif (new.school_id,new.case_id,new.pipeline_id,new.checklist_version,new.requirement_id)
              is distinct from (old.school_id,old.case_id,old.pipeline_id,old.checklist_version,old.requirement_id)
        or new.generation is distinct from old.generation+1
        or (old.document_id is null and new.document_id is null) then
        raise exception 'Exact next review selection generation required' using errcode='23514';
    end if;

    -- Case pin chooses the old exact immutable choice, never a latest form,
    -- enabled status, or the current case revision. FK targets unchanged.
    perform from public.admission_review_case_basis pin
    join public.admission_review_form_choice choice
      on (choice.school_id,choice.form_id,choice.pipeline_id,choice.choice_revision)
       =(pin.school_id,pin.form_id,pin.pipeline_id,pin.choice_revision)
    where (pin.school_id,pin.case_id,choice.pipeline_id,choice.checklist_version)
        =(new.school_id,new.case_id,new.pipeline_id,new.checklist_version);
    if not found then raise exception 'Exact review selection scope unavailable' using errcode='23514'; end if;

    -- Clearing loses the object link but retains a generation tombstone.
    -- No V20 foreign key or retained previous head blocks document removal.
    if new.document_id is not null then
        perform from public.admission_document doc
        where (doc.school_id,doc.case_id,doc.id)=(new.school_id,new.case_id,new.document_id)
          and doc.object_version is not null and doc.sha256 is not null
          and doc.object_version<>''
          and sha256(convert_to(jsonb_build_array('eduverse-admission-review-slot/v1',
              doc.school_id,doc.case_id,doc.id,doc.object_version,doc.sha256)::text,'UTF8'))=new.object_fingerprint
        for share of doc;
        if not found then raise exception 'Exact review selection object unavailable' using errcode='23514'; end if;
    end if;
    return new;
end
$guard$;

create trigger admission_review_slot_head_guard
before insert or update on admission_review_slot_head
for each row execute function admission_review_guard_slot_head();
create trigger admission_review_slot_head_keep
before delete or truncate on admission_review_slot_head
for each statement execute function reject_admission_review_checklist_change();

alter table admission_review_slot_head enable row level security;
alter table admission_review_slot_head force row level security;
revoke all on table public.admission_review_slot_head from public,edu_app;
revoke all on function public.admission_review_guard_slot_head() from public,edu_app;

do $private$
begin
    if has_table_privilege('edu_app','public.admission_review_slot_head',
            'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
       or has_any_column_privilege('edu_app','public.admission_review_slot_head','SELECT,INSERT,UPDATE,REFERENCES')
       or has_function_privilege('edu_app','public.admission_review_guard_slot_head()','EXECUTE') then
        raise exception 'Private review selection is not accessible by edu_app';
    end if;
end
$private$;
