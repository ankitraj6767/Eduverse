insert into permission_catalog(permission,group_name,label,delegable)
 values ('website.pages.publish','School website','Review and publish exact Academic Programs drafts',true);

create table school_academic_programs_publication (
 school_id uuid not null references school(id),
 revision bigint not null check(revision between 1 and 9007199254740991),
 draft_revision bigint,
 id uuid not null,
 primary key(school_id,revision),
 unique(school_id,id),
 foreign key(school_id,draft_revision) references school_academic_programs_draft(school_id,revision)
);
alter table school_academic_programs_publication enable row level security;
alter table school_academic_programs_publication force row level security;
create policy academic_programs_publication_tenant on school_academic_programs_publication
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on school_academic_programs_publication to edu_app;
