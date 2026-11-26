create table academic_term (
    school_id uuid not null,
    year_id uuid not null,
    id uuid not null,
    label varchar(100) not null,
    starts_on date not null,
    ends_on date not null check(ends_on >= starts_on),
    primary key(school_id,year_id,id),
    unique(school_id,year_id,label),
    foreign key(school_id,year_id) references academic_year(school_id,id)
);
create table academic_subject (
    school_id uuid not null,
    year_id uuid not null,
    id uuid not null,
    code varchar(24) not null check(code ~ '^[A-Z0-9][A-Z0-9_-]{0,23}$'),
    label varchar(100) not null,
    primary key(school_id,year_id,id),
    unique(school_id,year_id,code),
    foreign key(school_id,year_id) references academic_year(school_id,id)
);
do $$
declare relation text;
begin
    foreach relation in array array['academic_term','academic_subject'] loop
        execute format('alter table %I enable row level security',relation);
        execute format('alter table %I force row level security',relation);
        execute format(
            'create policy school_curriculum on %I for all using (
                school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid
            ) with check (
                school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid
            )',relation);
        execute format('grant select,insert on %I to edu_app',relation);
    end loop;
end $$;
