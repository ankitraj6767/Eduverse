create table student_promotion (
    school_id uuid not null,
    student_id uuid not null,
    source_year_id uuid not null,
    target_year_id uuid not null,
    target_class_id uuid not null,
    promoted_at timestamptz not null default now(),
    check(source_year_id<>target_year_id),
    primary key(school_id,source_year_id,student_id),
    foreign key(school_id,source_year_id,student_id)
        references student_placement(school_id,year_id,student_id),
    foreign key(school_id,target_year_id,student_id,target_class_id)
        references student_placement(school_id,year_id,student_id,class_id)
);
alter table student_promotion enable row level security;
alter table student_promotion force row level security;
create policy academic_promotion_access on student_promotion for all using
    (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on student_promotion to edu_app;
