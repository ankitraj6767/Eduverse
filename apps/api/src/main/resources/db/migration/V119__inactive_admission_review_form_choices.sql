-- Inactive form-to-checklist history only. Never infer a choice from a form's
-- enabled status, open/close revision, or any "latest" checklist.
-- V21 already guarantees (school_id,id) uniqueness and immutable pipeline
-- within the app's privileges; the covering index makes the exact FK checkable.
create unique index public_admission_form_review_identity
    on public_admission_form(school_id,id,pipeline_id);

create table admission_review_form_choice (
    school_id uuid not null,
    form_id uuid not null,
    choice_revision bigint not null check(choice_revision between 1 and 9007199254740991),
    pipeline_id uuid not null,
    checklist_version bigint not null,
    chosen_at timestamptz not null default statement_timestamp() check(isfinite(chosen_at)),
    primary key(school_id,form_id,choice_revision),
    foreign key(school_id,form_id,pipeline_id) references public_admission_form(school_id,id,pipeline_id),
    foreign key(school_id,pipeline_id,checklist_version)
        references admission_review_checklist(school_id,pipeline_id,checklist_version),
    check(form_id<>'00000000-0000-0000-0000-000000000000'::uuid)
);

create trigger admission_review_form_choice_immutable
before update or delete or truncate on admission_review_form_choice
for each statement execute function reject_admission_review_checklist_change();

alter table admission_review_form_choice enable row level security;
alter table admission_review_form_choice force row level security;
revoke all on admission_review_form_choice from public,edu_app;

do $$
begin
    if has_table_privilege('edu_app','admission_review_form_choice','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
        or has_any_column_privilege('edu_app','admission_review_form_choice','SELECT,INSERT,UPDATE,REFERENCES') then
        raise exception 'Published admission review form choices must not be accessible to edu_app';
    end if;
end $$;
