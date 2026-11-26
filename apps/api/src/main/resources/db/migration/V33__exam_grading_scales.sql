create table exam_grading_scale (
    school_id uuid not null references school(id),
    id uuid not null,
    scale_key varchar(40) not null check(scale_key ~ '^[a-z][a-z0-9-]{0,39}$'),
    label varchar(100) not null,
    version bigint not null check(version between 1 and 9007199254740991),
    primary key(school_id,id),
    unique(school_id,scale_key,version)
);
create table exam_grading_band (
    school_id uuid not null,
    scale_id uuid not null,
    minimum_percent numeric(5,2) not null check(minimum_percent between 0 and 100),
    grade_label varchar(24) not null,
    primary key(school_id,scale_id,minimum_percent),
    foreign key(school_id,scale_id) references exam_grading_scale(school_id,id)
);
alter table exam_mark_policy add column grading_scale_id uuid,
    add constraint exam_policy_grading_scale foreign key(school_id,grading_scale_id) references exam_grading_scale(school_id,id);
do $$
declare entity text;
begin
    foreach entity in array array['exam_grading_scale','exam_grading_band'] loop
        execute format('alter table %I enable row level security',entity);
        execute format('alter table %I force row level security',entity);
        execute format('create policy grading_scale_tenant on %I using (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid) with check (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid)',entity);
    end loop;
end $$;
grant select,insert on exam_grading_scale,exam_grading_band to edu_app;
