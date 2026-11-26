create table class_timetable_period (
    school_id uuid not null,
    year_id uuid not null,
    class_id uuid not null,
    term_id uuid not null,
    id uuid not null,
    subject_id uuid not null,
    teacher_subject varchar(255),
    room varchar(100),
    room_key varchar(100),
    weekday smallint not null check(weekday between 1 and 7),
    starts_minute smallint not null check(starts_minute between 0 and 1439),
    ends_minute smallint not null check(ends_minute between 1 and 1439 and ends_minute > starts_minute),
    primary key(school_id,id),
    foreign key(school_id,year_id,class_id) references academic_class(school_id,year_id,id),
    foreign key(school_id,year_id,term_id) references academic_term(school_id,year_id,id),
    foreign key(school_id,year_id,subject_id) references academic_subject(school_id,year_id,id),
    foreign key(school_id,teacher_subject) references school_membership(school_id,subject),
    check ((room is null)=(room_key is null))
);
create index timetable_class_time ON class_timetable_period(school_id,class_id,weekday,starts_minute);
create index timetable_teacher_time ON class_timetable_period(school_id,teacher_subject,weekday,starts_minute)
    where teacher_subject is not null;
create index timetable_room_time ON class_timetable_period(school_id,room_key,weekday,starts_minute)
    where room_key is not null;
alter table class_timetable_period enable row level security;
alter table class_timetable_period force row level security;
create policy school_timetable_access on class_timetable_period for all using
    (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on class_timetable_period to edu_app;
