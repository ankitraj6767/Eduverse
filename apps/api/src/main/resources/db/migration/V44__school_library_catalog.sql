insert into school_module_catalog(module_key,default_enabled) values('library',true);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('library.read','Library','View and search school library inventory',true),
 ('library.manage','Library','Manage library books and physical copies',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in ('library.read','library.manage')
    on conflict do nothing;
 end loop;
end $$;
create table library_book (
 school_id uuid not null references school(id),
 id uuid not null,
 title varchar(180) not null,
 author varchar(160),
 isbn varchar(13) check(isbn ~ '^97[89][0-9]{10}$'),
 state varchar(12) not null default 'DRAFT' check(state in ('DRAFT','PUBLISHED','ARCHIVED')),
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,id)
);
create unique index library_isbn_once on library_book(school_id,isbn) where isbn is not null;
create table library_copy (
 school_id uuid not null,
 book_id uuid not null,
 id uuid not null,
 accession_code varchar(40) not null check(accession_code ~ '^[A-Z0-9][A-Z0-9.-]{0,39}$'),
 status varchar(12) not null default 'ACTIVE' check(status in ('ACTIVE','RETIRED')),
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 primary key(school_id,id),
 unique(school_id,accession_code),
 foreign key(school_id,book_id) references library_book(school_id,id)
);
create index library_copy_by_book on library_copy(school_id,book_id,id);
do $$
declare entity text;
begin
 foreach entity in array array['library_book','library_copy'] loop
    execute format('alter table %I enable row level security',entity);
    execute format('alter table %I force row level security',entity);
    execute format('create policy library_tenant on %I using (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid) with check (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid)',entity);
 end loop;
end $$;
grant select,insert on library_book,library_copy to edu_app;
grant update(state,revision) on library_book to edu_app;
grant update(status,revision) on library_copy to edu_app;
