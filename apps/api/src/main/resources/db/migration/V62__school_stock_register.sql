insert into school_module_catalog(module_key,default_enabled) values('inventory',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('inventory.stock.read','Inventory','Read authorized school stock and movement records',true),
 ('inventory.stock.manage','Inventory','Configure school stock and record authorized movements',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in ('inventory.stock.read','inventory.stock.manage')
    on conflict do nothing;
 end loop;
end $$;
create table school_stock_item (
 school_id uuid not null references school(id),
 id uuid not null,
 code varchar(40) not null check(code ~ '^[A-Z0-9][A-Z0-9._-]{0,39}$'),
 label varchar(120) not null check(length(trim(label))>0),
 unit_label varchar(32) not null check(length(trim(unit_label))>0),
 quantity integer not null default 0 check(quantity between 0 and 1000000000),
 active boolean not null default true,
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,id),
 unique(school_id,code),
 check(active or quantity=0)
);
create table school_stock_movement (
 school_id uuid not null,
 item_id uuid not null,
 id uuid not null,
 operation_id uuid not null,
 actor_subject varchar(255) not null,
 item_revision bigint not null check(item_revision between 1 and 9007199254740991),
 direction varchar(12) not null check(direction in ('RECEIPT','USED')),
 amount integer not null check(amount between 1 and 1000000),
 previous_quantity integer not null check(previous_quantity between 0 and 1000000000),
 resulting_quantity integer not null check(resulting_quantity between 0 and 1000000000),
 moved_on date not null,
 moved_at timestamptz not null default clock_timestamp(),
 primary key(school_id,item_id,item_revision),
 unique(school_id,item_id,id),
 unique(school_id,item_id,operation_id),
 foreign key(school_id,item_id) references school_stock_item(school_id,id),
 foreign key(school_id,actor_subject) references school_membership(school_id,subject),
 check(resulting_quantity=case direction when 'RECEIPT' then previous_quantity+amount else previous_quantity-amount end)
);
alter table school_stock_item enable row level security;
alter table school_stock_item force row level security;
alter table school_stock_movement enable row level security;
alter table school_stock_movement force row level security;
create policy stock_item_tenant on school_stock_item
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
create policy stock_movement_tenant on school_stock_movement
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_stock_item,school_stock_movement to edu_app;
grant update(label,active,quantity,revision) on school_stock_item to edu_app;
