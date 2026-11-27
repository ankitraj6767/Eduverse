insert into school_module_catalog(module_key,default_enabled) values('certificates',false);
insert into permission_catalog(permission,group_name,label,delegable) values
 ('certificates.draft','Certificates','Draft a certificate from an exact eligible student record',true),
 ('certificates.review','Certificates','Review another educator’s exact certificate draft',true),
 ('certificates.publish','Certificates','Release or withdraw an independently reviewed certificate',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in ('certificates.draft','certificates.review','certificates.publish')
    on conflict do nothing;
 end loop;
end $$;
create table school_certificate (
 school_id uuid not null references school(id),
 student_id uuid not null,
 academic_year_id uuid not null,
 class_id uuid not null,
 id uuid not null,
 reference varchar(40) not null check(reference ~ '^[A-Z0-9][A-Z0-9./_-]{0,39}$'),
 kind varchar(16) not null check(kind='BONAFIDE'),
 school_label varchar(160) not null,
 student_label varchar(160) not null,
 academic_year_label varchar(100) not null,
 class_label varchar(100) not null,
 section varchar(80) not null,
 captured_on date not null,
 state varchar(12) not null default 'DRAFT' check(state in ('DRAFT','APPROVED','RELEASED','WITHDRAWN')),
 revision bigint not null default 0 check(revision between 0 and 9007199254740991),
 creator_subject varchar(255) not null,
 approved_by varchar(255),
 released_by varchar(255),
 issued_on date,
 released_at timestamptz,
 withdrawn_at timestamptz,
 primary key(school_id,student_id,id),
 unique(school_id,reference),
 foreign key(school_id,student_id) references student(school_id,id),
 foreign key(school_id,academic_year_id,class_id) references academic_class(school_id,year_id,id),
 check((state='DRAFT')=(approved_by is null)),
 check(approved_by is null or approved_by<>creator_subject),
 check(released_by is null or (released_by<>creator_subject and released_by<>approved_by)),
 check((state in ('DRAFT','APPROVED'))=(released_by is null)),
 check((released_by is null)=(issued_on is null) and (released_by is null)=(released_at is null)),
 check((state='WITHDRAWN')=(withdrawn_at is not null)),
 check(withdrawn_at is null or withdrawn_at>=released_at)
);
create index certificate_private_student on school_certificate(school_id,student_id,id) where state='RELEASED';
alter table school_certificate enable row level security;
alter table school_certificate force row level security;
create policy certificate_tenant on school_certificate
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_certificate to edu_app;
grant update(state,revision,approved_by,released_by,issued_on,released_at,withdrawn_at) on school_certificate to edu_app;
