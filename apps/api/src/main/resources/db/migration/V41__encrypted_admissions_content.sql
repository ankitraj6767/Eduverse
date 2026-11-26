-- Private development/test storage. External production scanning and retention
-- gates are still required before any school is invited to submit real files.
create table admission_document_blob (
 school_id uuid not null,
 document_id uuid not null,
 object_version varchar(256) not null,
 media_type varchar(32) not null check(media_type in ('application/pdf','image/png','image/jpeg')),
 nonce bytea not null check(octet_length(nonce)=12),
 ciphertext bytea not null check(octet_length(ciphertext) between 17 and 10485776),
 primary key(school_id,document_id),
 foreign key(school_id,document_id) references admission_document(school_id,id)
);
alter table admission_document_blob enable row level security;
alter table admission_document_blob force row level security;
create policy admission_content_tenant on admission_document_blob
 using(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)
 with check(school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid);
grant select,insert on admission_document_blob to edu_app;
