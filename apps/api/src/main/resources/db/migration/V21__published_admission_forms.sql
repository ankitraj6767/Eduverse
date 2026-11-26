create table public_admission_form (
    school_id uuid not null,
    id uuid not null,
    pipeline_id uuid not null,
    form_key varchar(48) not null check(form_key ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
    title varchar(100) not null,
    guidance varchar(600) not null,
    questions jsonb not null check(jsonb_typeof(questions)='array' and jsonb_array_length(questions)<=8),
    enabled boolean not null default false,
    revision bigint not null default 0 check(revision between 0 and 9007199254740991),
    primary key(school_id,id),
    unique(school_id,form_key),
    foreign key(school_id,pipeline_id) references admission_pipeline(school_id,id)
);
create table public_admission_submission (
    school_id uuid not null,
    form_id uuid not null,
    case_id uuid not null,
    applicant_subject varchar(255) not null,
    answers jsonb not null check(jsonb_typeof(answers)='object'),
    submitted_at timestamptz not null default now(),
    primary key(school_id,form_id,applicant_subject),
    unique(school_id,case_id),
    foreign key(school_id,form_id) references public_admission_form(school_id,id),
    foreign key(school_id,case_id) references admission_case(school_id,id)
);
do $$
declare relation text;
begin
    foreach relation in array array['public_admission_form','public_admission_submission'] loop
        execute format('alter table %I enable row level security',relation);
        execute format('alter table %I force row level security',relation);
        execute format(
            'create policy school_admission_form_data on %I for all using (
                school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid
             ) with check (
                school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid
             )',relation);
        execute format('grant select,insert on %I to edu_app',relation);
    end loop;
end $$;
grant update(enabled,revision) on public_admission_form to edu_app;
