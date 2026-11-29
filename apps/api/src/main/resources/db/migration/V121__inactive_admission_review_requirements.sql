-- Inactive normalized membership only. No backfill, writer, policy, or
-- selection. A future publisher must supply the full committed V118 set.
create table admission_review_requirement (
    school_id uuid not null,
    pipeline_id uuid not null,
    checklist_version bigint not null,
    requirement_id uuid not null check(requirement_id<>'00000000-0000-0000-0000-000000000000'::uuid),
    requirement_position smallint not null check(requirement_position between 1 and 50),
    primary key(school_id,pipeline_id,checklist_version,requirement_id),
    unique(school_id,pipeline_id,checklist_version,requirement_position),
    foreign key(school_id,pipeline_id,checklist_version)
        references admission_review_checklist(school_id,pipeline_id,checklist_version)
);

create function verify_admission_review_requirement_projection()
returns trigger language plpgsql security invoker set search_path = pg_catalog as $$
declare expected uuid[];
begin
    select c.requirement_ids into expected
    from public.admission_review_checklist c
    where c.school_id=new.school_id and c.pipeline_id=new.pipeline_id and c.checklist_version=new.checklist_version;
    if expected is null or (
        select array_agg(r.requirement_id order by r.requirement_position)
        from public.admission_review_requirement r
        where r.school_id=new.school_id and r.pipeline_id=new.pipeline_id and r.checklist_version=new.checklist_version
    ) is distinct from expected or exists (
        select 1 from public.admission_review_requirement r
        where r.school_id=new.school_id and r.pipeline_id=new.pipeline_id and r.checklist_version=new.checklist_version
            and r.requirement_id is distinct from expected[r.requirement_position]
    ) then
        raise exception 'Checklist member projection must match the exact published definition' using errcode='23514';
    end if;
    return null;
end;
$$;

-- A future trusted publisher can insert the whole definition in one
-- transaction. A partial projection never commits; absent stays absent.
create constraint trigger admission_review_requirement_complete
after insert on admission_review_requirement
deferrable initially deferred for each row execute function verify_admission_review_requirement_projection();

create trigger admission_review_requirement_immutable
before update or delete or truncate on admission_review_requirement
for each statement execute function reject_admission_review_checklist_change();

alter table admission_review_requirement enable row level security;
alter table admission_review_requirement force row level security;
revoke all on admission_review_requirement from public,edu_app;
revoke all on function verify_admission_review_requirement_projection() from public,edu_app;

do $$
begin
    if has_table_privilege('edu_app','admission_review_requirement','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
        or has_any_column_privilege('edu_app','admission_review_requirement','SELECT,INSERT,UPDATE,REFERENCES')
        or has_function_privilege('edu_app','verify_admission_review_requirement_projection()','EXECUTE') then
        raise exception 'Published admission review requirements must not be accessible to edu_app';
    end if;
end $$;
