-- Simulate changes in the current-state COPY. Never operate on the backup DB.
begin;
do $$ begin
 if current_database()<>'drill_current' or current_setting('listen_addresses')<>'' then
    raise exception 'expected disposable current-state copy';
 end if;
end $$;
update guardian_relationship set revoked_at='2025-06-01T09:30:00Z'
where school_id='ab100000-0000-4000-8000-000000000001' and subject='qa-restore-guardian';
insert into admission_document_verdict(school_id,document_id,event_id,object_version,sha256,verdict)
values('ab100000-0000-4000-8000-000000000001','ab790000-0000-4000-8000-000000000001',
       'qa-current-quarantine','pblob:ab790000-0000-4000-8000-000000000001',repeat('a',64),'UNSUPPORTED');
update admission_document set state='QUARANTINED'
where school_id='ab100000-0000-4000-8000-000000000001' and id='ab790000-0000-4000-8000-000000000001';
insert into class_attendance(school_id,year_id,class_id,student_id,session_date,status,revision)
values('ab100000-0000-4000-8000-000000000002','ab720000-0000-4000-8000-000000000003',
       'ab730000-0000-4000-8000-000000000003','ab710000-0000-4000-8000-000000000003','2025-05-30','EXCUSED',7);
-- Simulate loss of historical draft v1, not current approved/released v2.
delete from school_report_card_revision
where school_id='ab100000-0000-4000-8000-000000000001' and card_id='ab760000-0000-4000-8000-000000000001' and version=1;
commit;
