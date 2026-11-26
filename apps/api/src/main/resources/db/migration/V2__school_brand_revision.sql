alter table school add column brand_revision bigint not null default 0 check (brand_revision >= 0);
alter table role_permission drop constraint role_permission_permission_check;
alter table role_permission add constraint role_permission_permission_check
    check (permission in ('students.read','students.create','schools.brand.configure'));

alter table school enable row level security;
alter table school force row level security;
-- Public projection and membership joins already perform their access checks in the API.
create policy school_directory_read on school for select using (true);
create policy school_brand_write on school for update using
    (id = nullif(current_setting('eduverse.school_id',true),'')::uuid)
    with check (id = nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant update (display_name,brand_color,timezone,locale,public_enabled,brand_revision) on school to edu_app;
