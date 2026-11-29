-- Inactive persistence only. No case binding, policy, writer, grant, or backfill.
create function admission_review_requirements_exact(requirements uuid[])
returns boolean language sql immutable strict set search_path = pg_catalog as $$
    select case
        when cardinality(requirements) between 1 and 50
            and array_ndims(requirements)=1 and array_lower(requirements,1)=1
        then (select count(distinct requirement) from unnest(requirements) as item(requirement)
                where requirement<>'00000000-0000-0000-0000-000000000000'::uuid)=cardinality(requirements)
        else false
    end
$$;

-- Publish the whole definition atomically; there are no later member inserts
-- that could silently change the requirements of a published revision.
create table admission_review_checklist (
    school_id uuid not null,
    pipeline_id uuid not null,
    checklist_version bigint not null check(checklist_version between 1 and 9007199254740991),
    requirement_ids uuid[] not null check(admission_review_requirements_exact(requirement_ids)),
    published_at timestamptz not null default statement_timestamp() check(isfinite(published_at)),
    primary key(school_id,pipeline_id,checklist_version),
    foreign key(school_id,pipeline_id) references admission_pipeline(school_id,id),
    check(school_id<>'00000000-0000-0000-0000-000000000000'::uuid
        and pipeline_id<>'00000000-0000-0000-0000-000000000000'::uuid)
);

create function reject_admission_review_checklist_change()
returns trigger language plpgsql set search_path = pg_catalog as $$
begin
    raise exception 'Published admission review checklist revisions are immutable' using errcode='55000';
end;
$$;
create trigger admission_review_checklist_immutable
before update or delete or truncate on admission_review_checklist
for each statement execute function reject_admission_review_checklist_change();

alter table admission_review_checklist enable row level security;
alter table admission_review_checklist force row level security;
revoke all on admission_review_checklist from public,edu_app;
revoke all on function admission_review_requirements_exact(uuid[]) from public,edu_app;
revoke all on function reject_admission_review_checklist_change() from public,edu_app;

-- Catch broader privileges inherited through roles or migration defaults.
do $$
begin
    if has_table_privilege('edu_app','admission_review_checklist','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
        or has_any_column_privilege('edu_app','admission_review_checklist','SELECT,INSERT,UPDATE,REFERENCES')
        or has_function_privilege('edu_app','admission_review_requirements_exact(uuid[])','EXECUTE')
        or has_function_privilege('edu_app','reject_admission_review_checklist_change()','EXECUTE') then
        raise exception 'Published admission review checklists must not be accessible to edu_app';
    end if;
end $$;
