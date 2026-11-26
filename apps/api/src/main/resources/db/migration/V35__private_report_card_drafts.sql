create table school_report_card (
 school_id uuid not null,
 id uuid not null,
 year_id uuid not null,
 term_id uuid not null,
 class_id uuid not null,
 student_id uuid not null,
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,id),
 unique(school_id,year_id,term_id,student_id),
 foreign key(school_id,year_id,term_id) references academic_term(school_id,year_id,id),
 foreign key(school_id,year_id,student_id,class_id) references student_placement(school_id,year_id,student_id,class_id)
);
create table school_report_card_revision (
 school_id uuid not null,
 card_id uuid not null,
 version bigint not null check(version between 1 and 9007199254740991),
 template_id uuid not null,
 snapshot jsonb not null check(jsonb_typeof(snapshot)='object'),
 created_at timestamptz not null default now(),
 primary key(school_id,card_id,version),
 foreign key(school_id,card_id) references school_report_card(school_id,id),
 foreign key(school_id,template_id) references report_card_template(school_id,id)
);
do $$
declare entity text;
begin
    foreach entity in array array['school_report_card','school_report_card_revision'] loop
        execute format('alter table %I enable row level security',entity);
        execute format('alter table %I force row level security',entity);
        execute format('create policy report_card_tenant on %I using (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid) with check (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid)',entity);
    end loop;
end $$;
grant select,insert on school_report_card,school_report_card_revision to edu_app;
grant update(revision) on school_report_card to edu_app;
