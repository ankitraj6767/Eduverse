-- No student data or automatic grants. The table intentionally has no update or delete grants.
insert into school_module_catalog(module_key,default_enabled) values ('class_activities',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('class_activities.read','Class activities','Read class activity categories for an assigned class',true),
 ('class_activities.record','Class activities','Record class activity categories for an assigned class',true);

create table school_class_activity (
    school_id uuid not null,
    year_id uuid not null,
    class_id uuid not null,
    activity_on date not null check (activity_on between date '1900-01-01' and date '9999-12-31'),
    category varchar(24) not null check (category in
        ('ART','GROUP_PLAY','MOVEMENT','MUSIC','OUTDOOR_PLAY','STORY_TIME')),
    id uuid not null,
    primary key(school_id,year_id,class_id,activity_on,category),
    unique(school_id,id),
    foreign key(school_id,year_id,class_id) references academic_class(school_id,year_id,id)
);
alter table school_class_activity enable row level security;
alter table school_class_activity force row level security;
create policy class_activity_school on school_class_activity
    using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_class_activity to edu_app;
