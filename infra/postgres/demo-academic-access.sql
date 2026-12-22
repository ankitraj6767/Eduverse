-- Synthetic acceptance tests only. Run after demo-school.sql as the local migration user.
-- This fixture is not an example of production role composition.
begin;
insert into role_permission(school_id,role_id,permission)
select 'ab100000-0000-4000-8000-000000000001','ab200000-0000-4000-8000-000000000001',key
from (values ('academics.read'),('academics.manage'),('attendance.read'),('attendance.manage'),('schools.roles.manage'),('schools.modules.manage'),('students.update'),
    ('admissions.read'),('admissions.configure'),('admissions.intake'),('admissions.transition'),
    ('admissions.decide'),('admissions.enroll')) access(key)
on conflict do nothing;
insert into admission_pipeline(school_id,id,label)
values('ab100000-0000-4000-8000-000000000001','ab300000-0000-4000-8000-000000000001','Synthetic admissions pipeline')
on conflict do nothing;
insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order)
select 'ab100000-0000-4000-8000-000000000001','ab300000-0000-4000-8000-000000000001',key,label,entry,outcome,position
from (values ('start','Inquiry',true,'OPEN',0),('review','Family meeting',false,'OPEN',1),
    ('accepted','Offer approved',false,'ADMITTED',2)) as fixture(key,label,entry,outcome,position)
on conflict do nothing;
insert into admission_transition(school_id,pipeline_id,from_stage,to_stage)
select 'ab100000-0000-4000-8000-000000000001','ab300000-0000-4000-8000-000000000001',origin,destination
from (values ('start','review'),('review','accepted')) as fixture(origin,destination)
on conflict do nothing;
insert into public_admission_form(school_id,id,pipeline_id,form_key,title,guidance,questions,enabled)
values ('ab100000-0000-4000-8000-000000000001','ab310000-0000-4000-8000-000000000001',
    'ab300000-0000-4000-8000-000000000001','grade-five','Grade 5 synthetic applications',
    'Use the verified synthetic applicant account.',
    '[{"key":"program","label":"Preferred program","required":true,"options":["Day","Boarding"]}]'::jsonb,true)
on conflict do nothing;
commit;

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

-- Canonical public-only locale fixture. No members, profiles, or admissions records.
insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
values ('ab100000-0000-4000-8000-000000000003','hindi-demo-school',
        'Synthetic Hindi School','#78350F','Asia/Kolkata','hi-IN',true);
