insert into school_module_catalog values ('operational_checklists',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('operational_checklists.read','Operational checklists','Read private routine templates and daily checklists',true),
 ('operational_checklists.configure','Operational checklists','Configure fixed-code routine checklist templates',true),
 ('operational_checklists.complete','Operational checklists','Start school-day routines and check or undo items',true),
 ('operational_checklists.close','Operational checklists','Close exact reviewed school-day routines',true);

create table school_checklist_template (
    school_id uuid not null references school(id),
    id uuid not null,
    kind varchar(24) not null check(kind in ('OPENING','CLOSING','FACILITY_READINESS','SUPPLIES_REVIEW')),
    state varchar(8) not null check(state in ('ACTIVE','RETIRED')),
    revision bigint not null check(revision between 1 and 9007199254740990),
    version bigint not null check(version>0),
    primary key(school_id,id),
    unique(school_id,kind),
    check((state='ACTIVE' and revision=version) or (state='RETIRED' and revision=version+1))
);
create table school_checklist_version (
    school_id uuid not null,
    template_id uuid not null,
    version bigint not null check(version between 1 and 9007199254740990),
    primary key(school_id,template_id,version),
    foreign key(school_id,template_id) references school_checklist_template(school_id,id)
);
alter table school_checklist_template add constraint checklist_current_manifest
    foreign key(school_id,id,version) references school_checklist_version(school_id,template_id,version)
    deferrable initially deferred;
create table school_checklist_item (
    school_id uuid not null,
    template_id uuid not null,
    version bigint not null,
    ordinal smallint not null check(ordinal between 1 and 12),
    code varchar(32) not null check(code in ('SHARED_AREAS_READY','CLASSROOM_LAYOUT_READY','LEARNING_SUPPLIES_READY',
        'EQUIPMENT_STORED','SUPPLY_COUNT_REVIEWED','PRINT_MATERIALS_READY','ROOM_BOOKINGS_REVIEWED','MATERIALS_RETURNED',
        'LOST_PROPERTY_STORED','WORKSPACE_TIDIED','SHARED_RESOURCES_RESET','NEXT_DAY_SETUP_READY')),
    primary key(school_id,template_id,version,code),
    unique(school_id,template_id,version,ordinal),
    foreign key(school_id,template_id,version) references school_checklist_version(school_id,template_id,version)
);
create table school_checklist_day (
    school_id uuid not null,
    template_id uuid not null,
    on_day date not null,
    id uuid not null,
    template_version bigint not null,
    state varchar(8) not null check(state in ('OPEN','CLOSED')),
    revision bigint not null check(revision between 1 and 9007199254740990),
    primary key(school_id,template_id,on_day),
    unique(school_id,id),
    unique(school_id,template_id,on_day,template_version),
    foreign key(school_id,template_id,template_version) references school_checklist_version(school_id,template_id,version),
    check(state='OPEN' or (state='CLOSED' and revision>=2))
);
create table school_checklist_change (
    school_id uuid not null,
    template_id uuid not null,
    on_day date not null,
    template_version bigint not null,
    code varchar(32) not null,
    revision bigint not null check(revision between 2 and 9007199254740990),
    checked boolean not null,
    primary key(school_id,template_id,on_day,revision),
    foreign key(school_id,template_id,on_day,template_version)
        references school_checklist_day(school_id,template_id,on_day,template_version),
    foreign key(school_id,template_id,template_version,code)
        references school_checklist_item(school_id,template_id,version,code)
);
create index checklist_current_item on school_checklist_change(school_id,template_id,on_day,code,revision desc);

do $$
declare t text;
begin
    foreach t in array array['school_checklist_template','school_checklist_version','school_checklist_item',
        'school_checklist_day','school_checklist_change']
    loop
        execute format('alter table %I enable row level security',t);
        execute format('alter table %I force row level security',t);
        execute format('create policy checklist_exact_school on %I using (
            school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid) with check (
            school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid)',t);
        execute format('grant select,insert on %I to edu_app',t);
    end loop;
end $$;
grant update(state,revision,version) on school_checklist_template to edu_app;
grant update(state,revision) on school_checklist_day to edu_app;
