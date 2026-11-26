alter table audit_event add column target_resource_id uuid;
alter table academic_class add constraint academic_class_year_identity unique (school_id,year_id,id);
create table student_placement (
    school_id uuid not null,
    year_id uuid not null,
    student_id uuid not null,
    class_id uuid not null,
    placed_at timestamptz not null default now(),
    primary key(school_id,year_id,student_id),
    foreign key(school_id,student_id) references student(school_id,id),
    foreign key(school_id,year_id,class_id) references academic_class(school_id,year_id,id)
);
create index student_placement_by_class on student_placement(school_id,year_id,class_id,student_id);
alter table student_placement enable row level security;
alter table student_placement force row level security;
create policy placement_access on student_placement for all using
    (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on student_placement to edu_app;
