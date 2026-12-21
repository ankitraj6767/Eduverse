-- Canonical live browser acceptance only; never load into a shared database.
-- The existing disposable Cedar login receives an exact non-attendance assignment.
begin;
insert into academic_year(school_id,id,label,starts_on,ends_on)
values ('ab100000-0000-4000-8000-000000000001','ac240000-0000-4000-8000-000000000001',
        'Synthetic activity year','2024-01-01','2024-12-31');
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','ac240000-0000-4000-8000-000000000001',
  'ac240000-0000-4000-8000-000000000002','Synthetic activity class','A'),
 ('ab100000-0000-4000-8000-000000000001','ac240000-0000-4000-8000-000000000001',
  'ac240000-0000-4000-8000-000000000003','Synthetic unassigned activity class','B');
insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance)
values ('ab100000-0000-4000-8000-000000000001','ac240000-0000-4000-8000-000000000001',
        'ac240000-0000-4000-8000-000000000002', :'registrar_subject', false);
insert into school_module_setting(school_id,module_key,enabled,revision)
values ('ab100000-0000-4000-8000-000000000001','class_activities',true,1);
insert into role_permission(school_id,role_id,permission) values
 ('ab100000-0000-4000-8000-000000000001','ab200000-0000-4000-8000-000000000001','class_activities.read'),
 ('ab100000-0000-4000-8000-000000000001','ab200000-0000-4000-8000-000000000001','class_activities.record');
commit;
