alter table role_permission drop constraint role_permission_permission_check;
alter table role_permission add constraint role_permission_permission_check
    check (permission in ('students.read','students.create','students.update','schools.brand.configure',
        'schools.roles.manage','schools.modules.manage','academics.read','academics.manage','attendance.read','attendance.manage'));

create table school_module_setting (
    school_id uuid not null references school(id),
    module_key varchar(40) not null check (module_key in ('attendance')),
    enabled boolean not null,
    revision bigint not null check (revision between 1 and 9007199254740991),
    primary key(school_id,module_key)
);
alter table school_module_setting enable row level security;
alter table school_module_setting force row level security;
-- Authorization must resolve effective capabilities before tenant-scoped queries are possible.
create policy module_resolution on school_module_setting for select using (true);
create policy module_insert on school_module_setting for insert with check
    (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid);
create policy module_update on school_module_setting for update
    using (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (school_id = nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_module_setting to edu_app;
grant update(enabled,revision) on school_module_setting to edu_app;
