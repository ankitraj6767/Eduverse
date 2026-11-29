-- Inactive original-submission pin only. No writer, role, lookup, or backfill.
-- V14 and V21 already make the shorter identity keys unique. These covering
-- indexes permit exact FK equality including the original form and pipeline.
create unique index admission_case_review_identity
    on admission_case(school_id,id,pipeline_id);
create unique index public_admission_submission_review_identity
    on public_admission_submission(school_id,case_id,form_id);
create unique index admission_review_form_choice_case_identity
    on admission_review_form_choice(school_id,form_id,choice_revision,pipeline_id);

create table admission_review_case_basis (
    school_id uuid not null,
    case_id uuid not null,
    pipeline_id uuid not null,
    form_id uuid not null,
    choice_revision bigint not null,
    pinned_at timestamptz not null default statement_timestamp() check(isfinite(pinned_at)),
    primary key(school_id,case_id),
    constraint ar_case_basis_case_fk foreign key(school_id,case_id,pipeline_id) references admission_case(school_id,id,pipeline_id),
    constraint ar_case_basis_original_fk foreign key(school_id,case_id,form_id) references public_admission_submission(school_id,case_id,form_id),
    -- Resolve the checklist version only through this immutable exact choice.
    constraint ar_case_basis_choice_fk foreign key(school_id,form_id,choice_revision,pipeline_id)
        references admission_review_form_choice(school_id,form_id,choice_revision,pipeline_id),
    check(case_id<>'00000000-0000-0000-0000-000000000000'::uuid)
);

create trigger admission_review_case_basis_immutable
before update or delete or truncate on admission_review_case_basis
for each statement execute function reject_admission_review_checklist_change();

alter table admission_review_case_basis enable row level security;
alter table admission_review_case_basis force row level security;
revoke all on admission_review_case_basis from public,edu_app;

do $$
begin
    if has_table_privilege('edu_app','admission_review_case_basis','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
        or has_any_column_privilege('edu_app','admission_review_case_basis','SELECT,INSERT,UPDATE,REFERENCES') then
        raise exception 'Admission review case bases must not be accessible to edu_app';
    end if;
end $$;
