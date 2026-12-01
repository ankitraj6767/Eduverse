-- Private school-owned team catalogue only. No existing role backfill and no
-- student/team membership, public sports pages, schedules or cross-module state.
insert into school_module_catalog(module_key,default_enabled) values ('sports',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('sports.teams.read','Sports','Read the private school sports team catalogue',true),
 ('sports.teams.manage','Sports','Register a school sports team when catalogue read is also granted',true);

create table school_sports_team (
 school_id uuid not null references school(id),
 id uuid not null,
 code varchar(32) not null check (code ~ '^[A-Z0-9][A-Z0-9_-]{0,31}$'),
 label varchar(100) not null check (length(trim(label)) between 1 and 100 and label !~ '[[:cntrl:]<>]'),
 revision bigint not null default 0 check (revision = 0),
 primary key (school_id,id),
 unique (school_id,code)
);

alter table school_sports_team enable row level security;
alter table school_sports_team force row level security;
create policy sports_team_school on school_sports_team
 using (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select on school_sports_team to edu_app;
grant insert(school_id,id,code,label) on school_sports_team to edu_app;
