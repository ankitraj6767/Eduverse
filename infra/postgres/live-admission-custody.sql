-- Optional V76+ local synthetic admission document custody smoke; no provider/storage service.
-- Apply after demo-school.sql to a new disposable DB. Bind registrar_subject,
-- reviewer_subject, publisher_subject, guardian_subject, student_subject in that
-- order from scripts/lib/live-report-card-fixtures.py. Before minting disposable
-- real tokens, bind Keycloak realm role eduverse-document-scanner to reviewer and
-- guardian and role eduverse-document-ingest to publisher in this realm ONLY.
-- Start API with EDUVERSE_ADMISSIONS_TEST_BLOB_STORE=true and a fresh independent
-- 32-byte base64 EDU_ADMISSIONS_TEST_BLOB_KEY. Allowlist reviewer and student via
-- EDU_DOCUMENT_SCANNER_SUBJECTS and publisher via EDU_DOCUMENT_INGEST_SUBJECTS.
-- The two one-factor controls (role without allowlist; allowlist without role)
-- must stay unauthorized for any document transition, despite having normal JWTs.
--   EDUVERSE_SMOKE_ADMISSION_CUSTODY_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-admission-custody-live/ordered-scan.test.mjs
-- Then select public.qa_v76_admission_custody_audit() as the disposable migration
-- owner; expect 'unchanged'. This does not simulate external storage or a scanner.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject');
insert into school_role(school_id,id,label) values
 ('ab100000-0000-4000-8000-000000000001','ad760000-0000-4000-8000-000000000001','Synthetic Cedar exact document staff'),
 ('ab100000-0000-4000-8000-000000000002','ad760000-0000-4000-8000-000000000001','Synthetic Willow exact document staff');
insert into role_permission(school_id,role_id,permission)
 select r.school_id,r.id,v.permission from school_role r
 cross join (values('admissions.read'),('admissions.documents.manage')) v(permission)
 where r.id='ad760000-0000-4000-8000-000000000001';
insert into membership_role(school_id,subject,role_id)
 select school_id,:'registrar_subject',id from school_role where id='ad760000-0000-4000-8000-000000000001';
insert into admission_pipeline(school_id,id,label) values
 ('ab100000-0000-4000-8000-000000000001','ad761000-0000-4000-8000-000000000001','Synthetic Cedar Intake'),
 ('ab100000-0000-4000-8000-000000000002','ad761000-0000-4000-8000-000000000002','Synthetic Willow Intake');
insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order)
 select school_id,id,'start','Inquiry',true,'OPEN',0 from admission_pipeline;
insert into admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key) values
 ('ab100000-0000-4000-8000-000000000001','ad762000-0000-4000-8000-000000000001','ad761000-0000-4000-8000-000000000001','QA-DOC-01','Synthetic Intake Case','start'),
 ('ab100000-0000-4000-8000-000000000001','ad762000-0000-4000-8000-000000000002','ad761000-0000-4000-8000-000000000001','QA-DOC-02','Synthetic Unrelated Case','start'),
 ('ab100000-0000-4000-8000-000000000002','ad762000-0000-4000-8000-000000000003','ad761000-0000-4000-8000-000000000002','QA-DOC-03','Synthetic Other Tenant Case','start');

create function public.qa_v76_admission_custody_audit() returns text language sql stable as $qa$
 with meta as (
   select * from admission_document where school_id='ab100000-0000-4000-8000-000000000001'
     and case_id='ad762000-0000-4000-8000-000000000001' and label='Synthetic External Metadata Only'
     and state='CLEAN' and object_version='synthetic-admission-metadata-version' and repeat('a',64)=sha256 and size_bytes=1
 ), blob as (
   select d.* from admission_document d join admission_document_blob b
    on (b.school_id,b.document_id,b.object_version)=(d.school_id,d.id,d.object_version)
   where d.school_id='ab100000-0000-4000-8000-000000000001' and d.case_id='ad762000-0000-4000-8000-000000000001'
     and d.label='Synthetic 1x1 Color Sample' and d.state='QUARANTINED'
     and d.object_version like 'pblob:%' and d.sha256='1432c6765dea9d78715445ac73e83e158cfc3fce8e9d94db16228c933ef7440b'
     and d.size_bytes=70 and b.media_type='image/png' and octet_length(b.nonce)=12 and octet_length(b.ciphertext)=86
     and position(decode('89504e470d0a1a0a','hex') in b.ciphertext)=0
 ), wanted_verdicts as (
   select school_id,id,object_version,sha256,'qa.ordered.matched' as event_id,'CLEAN' as verdict from meta
   union all select school_id,id,object_version,sha256,'qa.blob.clean','CLEAN' from blob
   union all select school_id,id,object_version,sha256,'qa.blob.unsupported','UNSUPPORTED' from blob
 ), wanted_audit as (
   select school_id,id,'admissions.document.intent-created' as action from meta
   union all select school_id,id,'admissions.document.version-bound' from meta
   union all select school_id,id,'admissions.document.clean' from meta
   union all select school_id,id,'admissions.document.intent-created' from blob
   union all select school_id,id,'admissions.document.encrypted-bytes-bound' from blob
   union all select school_id,id,'admissions.document.clean' from blob
   union all select school_id,id,'admissions.document.clean-download-requested' from blob
   union all select school_id,id,'admissions.document.quarantined' from blob
 )
 select case when (select count(*) from meta)=1 and (select count(*) from blob)=1
   and (select count(*) from admission_document)=2 and (select count(*) from admission_document_blob)=1
   and (select count(*) from admission_document_verdict)=3
   and not exists(select 1 from wanted_verdicts w where (select count(*) from admission_document_verdict v where
      (v.school_id,v.document_id,v.object_version,v.sha256,v.event_id,v.verdict)=(w.school_id,w.id,w.object_version,w.sha256,w.event_id,w.verdict))<>1)
   and (select count(*) from audit_event where action like 'admissions.document.%')=8
   and not exists(select 1 from wanted_audit w where (select count(*) from audit_event a
      where (a.school_id,a.resource_id,a.action)=(w.school_id,w.id,w.action))<>1)
   and not exists(select 1 from audit_event where school_id='ab100000-0000-4000-8000-000000000002')
   then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v76_admission_custody_audit() from public, edu_app;
commit;
