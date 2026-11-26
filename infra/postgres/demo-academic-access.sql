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
