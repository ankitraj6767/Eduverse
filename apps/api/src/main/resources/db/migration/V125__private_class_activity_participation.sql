insert into school_module_catalog(module_key,default_enabled) values ('class_activity_participation',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('class_activity_participation.read','Class activity participation','Read one assigned learner’s exact activity marker for today',true),
 ('class_activity_participation.record','Class activity participation','Record one assigned learner’s exact activity marker for today',true);

-- Presence is one positive observation, not attendance, achievement or assessment.
create table school_class_activity_participation (
    school_id uuid not null,
    year_id uuid not null,
    class_id uuid not null,
    activity_on date not null,
    category varchar(24) not null,
    student_id uuid not null,
    id uuid not null,
    primary key(school_id,year_id,class_id,activity_on,category,student_id),
    unique(school_id,id),
    foreign key(school_id,year_id,class_id,activity_on,category)
        references school_class_activity(school_id,year_id,class_id,activity_on,category),
    foreign key(school_id,year_id,student_id,class_id)
        references student_placement(school_id,year_id,student_id,class_id)
);
alter table school_class_activity_participation enable row level security;
alter table school_class_activity_participation force row level security;
create policy exact_activity_participation_school on school_class_activity_participation
    using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_class_activity_participation to edu_app;
