insert into permission_catalog(permission,group_name,label,delegable) values
 ('reports.cards.template','Report cards','Configure report-card templates',true),
 ('reports.cards.draft','Report cards','Draft report cards for authorized students',true),
 ('reports.cards.approve','Report cards','Approve a report-card revision',true),
 ('reports.cards.publish','Report cards','Publish or withdraw an approved report card',true);
do $$
declare tenant uuid;
begin
 for tenant in select id from school loop
    perform set_config('eduverse.school_id',tenant::text,true);
    insert into role_permission(school_id,role_id,permission)
    select distinct tenant,i.bootstrap_owner_role_id,p.permission from school_member_invite i
    cross join permission_catalog p
    where i.school_id=tenant and i.bootstrap_owner_role_id is not null and p.permission in
        ('reports.cards.template','reports.cards.draft','reports.cards.approve','reports.cards.publish')
    on conflict do nothing;
 end loop;
end $$;
create table report_card_template (
    school_id uuid not null references school(id),
    id uuid not null,
    template_key varchar(40) not null check(template_key ~ '^[a-z][a-z0-9-]{0,39}$'),
    label varchar(120) not null,
    version bigint not null check(version between 1 and 9007199254740991),
    primary key(school_id,id),
    unique(school_id,template_key,version)
);
create table report_card_template_section (
    school_id uuid not null,
    template_id uuid not null,
    position smallint not null check(position between 1 and 10),
    section_key varchar(24) not null check(section_key in ('EXAM_RESULTS','ATTENDANCE_SUMMARY','TEACHER_REMARKS','PRINCIPAL_REMARKS')),
    heading varchar(90) not null,
    primary key(school_id,template_id,position),
    unique(school_id,template_id,section_key),
    foreign key(school_id,template_id) references report_card_template(school_id,id)
);
do $$
declare entity text;
begin
    foreach entity in array array['report_card_template','report_card_template_section'] loop
        execute format('alter table %I enable row level security',entity);
        execute format('alter table %I force row level security',entity);
        execute format('create policy report_template_tenant on %I using (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid) with check (school_id=nullif(current_setting(''eduverse.school_id'',true),'''')::uuid)',entity);
    end loop;
end $$;
grant select,insert on report_card_template,report_card_template_section to edu_app;
