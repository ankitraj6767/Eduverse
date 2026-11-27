insert into school_module_catalog values ('staff_terminology',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('staff_terminology.read','Private staff terminology','Use a school’s approved staff presentation labels',true),
 ('staff_terminology.configure','Private staff terminology','Configure approved private staff presentation labels',true);
create table school_staff_terminology (
    school_id uuid primary key references school(id),
    class_term varchar(12) not null check(class_term in ('CLASS','GRADE','YEAR_GROUP','COHORT')),
    section_term varchar(12) not null check(section_term in ('SECTION','DIVISION','GROUP')),
    revision bigint not null check(revision between 1 and 9007199254740991)
);
alter table school_staff_terminology enable row level security;
alter table school_staff_terminology force row level security;
create policy staff_terminology_school on school_staff_terminology
    using (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_staff_terminology to edu_app;
grant update(class_term,section_term,revision) on school_staff_terminology to edu_app;
