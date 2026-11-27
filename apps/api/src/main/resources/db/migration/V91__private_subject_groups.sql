insert into school_module_catalog(module_key,default_enabled) values ('subject_groups',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('subject_groups.read','Subject groups','Read configured groups for an exact academic year',true),
 ('subject_groups.manage','Subject groups','Review, change or retire groups for an exact academic year',true);

create table school_subject_group_version (
    school_id uuid not null,
    year_id uuid not null,
    code varchar(24) collate "C" not null check(code ~ '^[A-Z0-9][A-Z0-9_-]{0,23}$'),
    version bigint not null check(version between 1 and 9007199254740991),
    label varchar(80) not null check(length(btrim(label)) between 1 and 80 and label=btrim(label) and label !~ '[[:cntrl:]]'),
    primary key(school_id,year_id,code,version),
    foreign key(school_id,year_id) references academic_year(school_id,id)
);
create table school_subject_group_member (
    school_id uuid not null,
    year_id uuid not null,
    code varchar(24) collate "C" not null,
    version bigint not null,
    ordinal smallint not null check(ordinal between 1 and 16),
    subject_id uuid not null,
    primary key(school_id,year_id,code,version,ordinal),
    unique(school_id,year_id,code,version,subject_id),
    foreign key(school_id,year_id,code,version) references school_subject_group_version(school_id,year_id,code,version),
    foreign key(school_id,year_id,subject_id) references academic_subject(school_id,year_id,id)
);
create table school_subject_group (
    school_id uuid not null,
    year_id uuid not null,
    code varchar(24) collate "C" not null,
    id uuid not null,
    version bigint not null,
    state varchar(7) not null default 'ACTIVE',
    revision bigint not null check(revision between 1 and 9007199254740991),
    primary key(school_id,year_id,code),
    unique(school_id,id),
    foreign key(school_id,year_id,code,version) references school_subject_group_version(school_id,year_id,code,version),
    check((state='ACTIVE' and revision=version) or (state='RETIRED' and revision=version+1))
);

create function protect_subject_group_member() returns trigger language plpgsql as $$
begin
    if exists (select 1 from school_subject_group g where g.school_id=new.school_id and g.year_id=new.year_id
       and g.code=new.code and (g.version>=new.version or g.state='RETIRED')) then
        raise exception 'Cannot append to a reviewed subject group version' using errcode='23514';
    end if;
    return new;
end $$;
create trigger sealed_subject_group_member before insert on school_subject_group_member
    for each row execute function protect_subject_group_member();

create function protect_subject_group_pointer() returns trigger language plpgsql as $$
declare n integer; last_ordinal integer;
begin
    if tg_op='INSERT' then
        if new.state<>'ACTIVE' or new.revision<>1 or new.version<>1 then
            raise exception 'Invalid initial subject group state' using errcode='23514';
        end if;
    elsif old.state<>'ACTIVE' or new.revision<>old.revision+1 or
          (new.state='ACTIVE' and new.version<>old.version+1) or
          (new.state='RETIRED' and new.version<>old.version) then
        raise exception 'Invalid subject group state transition' using errcode='23514';
    end if;
    select count(*),max(ordinal) into n,last_ordinal from school_subject_group_member where
        school_id=new.school_id and year_id=new.year_id and code=new.code and version=new.version;
    if n not between 1 and 16 or n<>last_ordinal then
        raise exception 'Expected a complete ordered subject group' using errcode='23514';
    end if;
    return new;
end $$;
create trigger reviewed_subject_group_pointer before insert or update on school_subject_group
    for each row execute function protect_subject_group_pointer();

do $$
declare t text;
begin
    foreach t in array array['school_subject_group','school_subject_group_version','school_subject_group_member'] loop
        execute format('alter table %I enable row level security',t);
        execute format('alter table %I force row level security',t);
        execute format('create policy exact_subject_group_school on %I using (
            school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid
        ) with check (
            school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid
        )',t);
        execute format('grant select,insert on %I to edu_app',t);
    end loop;
end $$;
grant update(version,state,revision) on school_subject_group to edu_app;
