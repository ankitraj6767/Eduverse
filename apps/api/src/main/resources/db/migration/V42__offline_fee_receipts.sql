insert into permission_catalog(permission,group_name,label,delegable) values
 ('fees.payments.record','Fees','Record money already received outside Eduverse',true),
 ('fees.payments.reverse','Fees','Reverse an erroneous internal receipt entry',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i
    cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in ('fees.payments.record','fees.payments.reverse')
    on conflict do nothing;
 end loop;
end $$;
create table fee_recorded_payment (
 school_id uuid not null,
 invoice_id uuid not null,
 id uuid not null,
 operation_id uuid not null,
 receipt_reference varchar(40) not null,
 method varchar(16) not null check(method in ('CASH','BANK_TRANSFER','CHEQUE','OTHER')),
 received_on date not null,
 amount_minor bigint not null check(amount_minor between 1 and 9007199254740991),
 created_at timestamptz not null default now(),
 primary key(school_id,id),
 unique(school_id,id,invoice_id),
 unique(school_id,operation_id),
 unique(school_id,receipt_reference),
 foreign key(school_id,invoice_id) references fee_invoice(school_id,id)
);
create index payment_invoice_list on fee_recorded_payment(school_id,invoice_id,id);
create table fee_recorded_payment_reversal (
 school_id uuid not null,
 payment_id uuid not null,
 invoice_id uuid not null,
 reason varchar(300) not null,
 reversed_at timestamptz not null default now(),
 primary key(school_id,payment_id),
 foreign key(school_id,payment_id,invoice_id) references fee_recorded_payment(school_id,id,invoice_id)
);
do $$
declare entity text;
begin
 foreach entity in array array['fee_recorded_payment','fee_recorded_payment_reversal'] loop
    execute format('alter table %I enable row level security',entity);
    execute format('alter table %I force row level security',entity);
    execute format('create policy fee_recorded_payment_tenant on %I using (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid) with check (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid)',entity);
 end loop;
end $$;
grant select,insert on fee_recorded_payment,fee_recorded_payment_reversal to edu_app;
