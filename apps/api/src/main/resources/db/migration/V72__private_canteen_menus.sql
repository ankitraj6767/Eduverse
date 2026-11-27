insert into school_module_catalog(module_key,default_enabled) values('canteen',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('canteen.read','School canteen','Read private school canteen drafts and categories',true),
 ('canteen.categories.manage','School canteen','Configure the school meal categories',true),
 ('canteen.menus.manage','School canteen','Draft or abandon exact meal menu records',true),
 ('canteen.menus.publish','School canteen','Review, publish, and withdraw exact meal menus',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in (
      'canteen.read','canteen.categories.manage','canteen.menus.manage','canteen.menus.publish')
    on conflict do nothing;
 end loop;
end $$;
create table school_canteen_category (
 school_id uuid not null references school(id),
 id uuid not null,
 code varchar(32) not null check(code ~ '^[A-Z0-9][A-Z0-9_-]{0,31}$'),
 label varchar(100) not null check(length(trim(label))>0),
 enabled boolean not null default true,
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,id),
 unique(school_id,code)
);
create table school_canteen_menu (
 school_id uuid not null,
 id uuid not null,
 category_id uuid not null,
 category_label varchar(100) not null,
 serving_on date not null,
 starts_at time not null,
 ends_at time not null,
 timezone varchar(64) not null,
 starts_instant timestamptz not null,
 ends_instant timestamptz not null,
 foods jsonb not null check(jsonb_typeof(foods)='array' and jsonb_array_length(foods) between 1 and 12),
 author_subject varchar(255) not null,
 editor_subject varchar(255) not null,
 publisher_subject varchar(255),
 state varchar(12) not null default 'DRAFT' check(state in ('DRAFT','PUBLISHED','WITHDRAWN')),
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,id),
 foreign key(school_id,category_id) references school_canteen_category(school_id,id),
 foreign key(school_id,author_subject) references school_membership(school_id,subject),
 foreign key(school_id,editor_subject) references school_membership(school_id,subject),
 foreign key(school_id,publisher_subject) references school_membership(school_id,subject),
 check(publisher_subject is null or (publisher_subject<>author_subject and publisher_subject<>editor_subject)),
 check(ends_at>starts_at and extract(second from starts_at)=0 and extract(second from ends_at)=0),
 check(ends_instant-starts_instant between interval '1 minute' and interval '8 hours'),
 check((state='DRAFT' and publisher_subject is null) or
       (state='PUBLISHED' and publisher_subject is not null) or state='WITHDRAWN')
);
create unique index school_canteen_one_live_menu on school_canteen_menu(school_id,category_id,serving_on) where state<>'WITHDRAWN';
create index school_canteen_published_window on school_canteen_menu(school_id,serving_on,id) where state='PUBLISHED';
create index school_canteen_category_menus on school_canteen_menu(school_id,category_id,id);
create function guard_canteen_menu_snapshot() returns trigger language plpgsql as $$
begin
 if new.revision<>old.revision+1 or old.state='WITHDRAWN' or
    (old.state='PUBLISHED' and new.state<>'WITHDRAWN') or
    ((old.state='PUBLISHED' or (old.state='DRAFT' and new.state<>'DRAFT')) and
       ((to_jsonb(new)-array['category_label','publisher_subject','state','revision'])
          is distinct from (to_jsonb(old)-array['category_label','publisher_subject','state','revision']))) or
    (new.state='WITHDRAWN' and (new.category_label<>old.category_label or new.publisher_subject is distinct from old.publisher_subject)) then
   raise exception 'Canteen publication snapshot is immutable' using errcode='23514';
 end if;
 return new;
end $$;
create trigger guard_canteen_menu_snapshot before update on school_canteen_menu for each row execute function guard_canteen_menu_snapshot();
alter table school_canteen_category enable row level security;
alter table school_canteen_category force row level security;
alter table school_canteen_menu enable row level security;
alter table school_canteen_menu force row level security;
create policy school_canteen_category_tenant on school_canteen_category
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
create policy school_canteen_menu_tenant on school_canteen_menu
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_canteen_category to edu_app;
grant update(label,enabled,revision) on school_canteen_category to edu_app;
grant select on school_canteen_menu to edu_app;
grant insert(school_id,id,category_id,category_label,serving_on,starts_at,ends_at,timezone,starts_instant,ends_instant,foods,author_subject,editor_subject)
 on school_canteen_menu to edu_app;
grant update(category_label,starts_at,ends_at,timezone,starts_instant,ends_instant,foods,editor_subject,publisher_subject,state,revision)
 on school_canteen_menu to edu_app;
