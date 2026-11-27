insert into permission_catalog(permission,group_name,label,delegable) values
 ('inventory.stock.alerts.read','Inventory','Read internal school low-stock alerts',true),
 ('inventory.stock.alerts.manage','Inventory','Configure exact school stock alert thresholds',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null
      and p.permission in ('inventory.stock.alerts.read','inventory.stock.alerts.manage')
    on conflict do nothing;
 end loop;
end $$;

-- Missing row means never configured (revision zero). A disabled row is a
-- nullable threshold with a positive revision, never deleted or reset.
create table school_stock_alert_threshold (
 school_id uuid not null,
 item_id uuid not null,
 threshold integer check (threshold between 0 and 1000000000),
 revision bigint not null check (revision between 1 and 9007199254740991),
 primary key(school_id,item_id),
 foreign key(school_id,item_id) references school_stock_item(school_id,id)
);
create index stock_alert_configured_key on school_stock_alert_threshold(school_id,item_id) where threshold is not null;
alter table school_stock_alert_threshold enable row level security;
alter table school_stock_alert_threshold force row level security;
create policy stock_alert_threshold_tenant on school_stock_alert_threshold
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_stock_alert_threshold to edu_app;
grant update(threshold,revision) on school_stock_alert_threshold to edu_app;
