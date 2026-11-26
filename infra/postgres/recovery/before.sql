-- Only used by the private synthetic recovery rehearsal.
begin;
do $$ begin
 if current_database()<>'drill_source' or current_setting('listen_addresses')<>'' then
    raise exception 'expected disposable source';
 end if;
end $$;
insert into role_permission(school_id,role_id,permission) values
 ('ab100000-0000-4000-8000-000000000001','ab700000-0000-4000-8000-000000000001','admissions.read'),
 ('ab100000-0000-4000-8000-000000000001','ab700000-0000-4000-8000-000000000001','admissions.documents.manage');
insert into school_membership(school_id,subject)
 values('ab100000-0000-4000-8000-000000000002','qa-restore-willow');
insert into school_role(school_id,id,label) values
 ('ab100000-0000-4000-8000-000000000002','ab700000-0000-4000-8000-000000000004','Synthetic Willow attendance');
insert into role_permission(school_id,role_id,permission) values
 ('ab100000-0000-4000-8000-000000000002','ab700000-0000-4000-8000-000000000004','attendance.read');
insert into membership_role(school_id,subject,role_id)
 values('ab100000-0000-4000-8000-000000000002','qa-restore-willow','ab700000-0000-4000-8000-000000000004');
insert into report_card_template(school_id,id,template_key,label,version)
values('ab100000-0000-4000-8000-000000000001','ab750000-0000-4000-8000-000000000001','qa-disaster-recovery','Recovery QA',1);
insert into school_report_card(school_id,id,year_id,term_id,class_id,student_id,revision)
values('ab100000-0000-4000-8000-000000000001','ab760000-0000-4000-8000-000000000001',
       'ab720000-0000-4000-8000-000000000001','ab740000-0000-4000-8000-000000000001',
       'ab730000-0000-4000-8000-000000000001','ab710000-0000-4000-8000-000000000001',2);
insert into school_report_card_revision(school_id,card_id,version,template_id,snapshot,created_at)
select 'ab100000-0000-4000-8000-000000000001','ab760000-0000-4000-8000-000000000001',
       v,'ab750000-0000-4000-8000-000000000001',jsonb_build_object('syntheticOnly',true,'revision',v),
       '2025-05-31T12:00:00Z'::timestamptz
from (values (1),(2)) as versions(v);
insert into school_report_card_review(school_id,card_id,review_revision,approved_version,released_version)
values('ab100000-0000-4000-8000-000000000001','ab760000-0000-4000-8000-000000000001',4,2,2);
insert into admission_pipeline(school_id,id,label)
values('ab100000-0000-4000-8000-000000000001','ab770000-0000-4000-8000-000000000001','Synthetic recovery intake');
insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order)
values('ab100000-0000-4000-8000-000000000001','ab770000-0000-4000-8000-000000000001','opened','Opened',true,'OPEN',0);
insert into admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key)
values('ab100000-0000-4000-8000-000000000001','ab780000-0000-4000-8000-000000000001',
       'ab770000-0000-4000-8000-000000000001','QA-RESTORE','Synthetic applicant','opened');
insert into admission_document(school_id,case_id,id,label,object_key,object_version,sha256,size_bytes,state)
values('ab100000-0000-4000-8000-000000000001','ab780000-0000-4000-8000-000000000001',
       'ab790000-0000-4000-8000-000000000001','Synthetic fixture',
       'staging/ab790000-0000-4000-8000-000000000001','pblob:ab790000-0000-4000-8000-000000000001',repeat('a',64),1,'CLEAN');
-- Opaque synthetic placeholder, NOT decryptable content. The drill covers
-- restored metadata/authorization filters, not key or scanner recovery.
insert into admission_document_blob(school_id,document_id,object_version,media_type,nonce,ciphertext)
values('ab100000-0000-4000-8000-000000000001','ab790000-0000-4000-8000-000000000001',
       'pblob:ab790000-0000-4000-8000-000000000001','application/pdf',decode(repeat('00',12),'hex'),decode(repeat('00',17),'hex'));
insert into admission_document_verdict(school_id,document_id,event_id,object_version,sha256,verdict)
values('ab100000-0000-4000-8000-000000000001','ab790000-0000-4000-8000-000000000001',
       'qa-backup-clean','pblob:ab790000-0000-4000-8000-000000000001',repeat('a',64),'CLEAN');
commit;
