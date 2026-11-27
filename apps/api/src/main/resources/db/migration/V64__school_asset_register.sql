insert into permission_catalog(permission,group_name,label,delegable) values
 ('inventory.assets.read','Inventory','Read authorized school asset categories and state history',true),
 ('inventory.assets.manage','Inventory','Configure asset categories and operate the private asset register',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in ('inventory.assets.read','inventory.assets.manage')
    on conflict do nothing;
 end loop;
end $$;
create table school_asset_category (
 school_id uuid not null references school(id),
 id uuid not null,
 code varchar(32) not null check(code ~ '^[A-Z0-9][A-Z0-9_-]{0,31}$'),
 label varchar(120) not null check(length(trim(label))>0),
 enabled boolean not null default true,
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,id),
 unique(school_id,code)
);
create table school_asset (
 school_id uuid not null,
 category_id uuid not null,
 id uuid not null,
 tag varchar(40) not null check(tag ~ '^[A-Z0-9][A-Z0-9._-]{0,39}$'),
 label varchar(120) not null check(length(trim(label))>0),
 category_label varchar(120) not null check(length(trim(category_label))>0),
 state varchar(16) not null default 'AVAILABLE' check(state in ('AVAILABLE','OUT_OF_SERVICE','RETIRED')),
 registered_on date not null,
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,category_id,id),
 unique(school_id,tag),
 foreign key(school_id,category_id) references school_asset_category(school_id,id)
);
create table school_asset_state_event (
 school_id uuid not null,
 category_id uuid not null,
 asset_id uuid not null,
 id uuid not null,
 operation_id uuid not null,
 actor_subject varchar(255) not null,
 asset_revision bigint not null check(asset_revision between 1 and 9007199254740991),
 before_state varchar(16) not null,
 after_state varchar(16) not null,
 changed_on date not null,
 changed_at timestamptz not null default clock_timestamp(),
 primary key(school_id,category_id,asset_id,asset_revision),
 unique(school_id,category_id,asset_id,id),
 unique(school_id,category_id,asset_id,operation_id),
 foreign key(school_id,category_id,asset_id) references school_asset(school_id,category_id,id),
 foreign key(school_id,actor_subject) references school_membership(school_id,subject),
 check((before_state='AVAILABLE' and after_state='OUT_OF_SERVICE')
    or (before_state='OUT_OF_SERVICE' and after_state in ('AVAILABLE','RETIRED')))
);
do $$
declare entity text;
begin
 foreach entity in array array['school_asset_category','school_asset','school_asset_state_event'] loop
    execute format('alter table %I enable row level security',entity);
    execute format('alter table %I force row level security',entity);
    execute format('create policy asset_tenant on %I using (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid) with check (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid)',entity);
 end loop;
end $$;
grant select,insert on school_asset_category,school_asset,school_asset_state_event to edu_app;
grant update(label,enabled,revision) on school_asset_category to edu_app;
grant update(label,state,revision) on school_asset to edu_app;
