-- Dedicated no-auth mechanics fixture, never load through the app custody workflow.
begin;
set local search_path=pg_catalog,public;
do $qa$
declare
 s constant uuid := 'ec000000-0000-4000-8000-000000000001';
 p constant uuid := 'ec000000-0000-4000-8000-000000000002';
 c constant uuid := 'ec000000-0000-4000-8000-000000000003';
 f constant uuid := 'ec000000-0000-4000-8000-000000000004';
 r1 constant uuid := 'ec000000-0000-4000-8000-000000000005';
 r2 constant uuid := 'ec000000-0000-4000-8000-000000000006';
 d1 constant uuid := 'ec000000-0000-4000-8000-000000000007';
 d2 constant uuid := 'ec000000-0000-4000-8000-000000000008';
begin
 if current_user<>'edu_migrate' or session_user<>'edu_migrate' or current_database()<>'eduverse_admission_case_qa'
   or current_setting('server_version_num')::int<>170012
   or exists(select from public.school) or exists(select from public.admission_case)
   or exists(select from public.admission_document) or exists(select from public.admission_review_slot_head) then
   raise exception 'Expected empty private selection fixture';
 end if;
 insert into public.school(id,slug,display_name,brand_color,timezone,locale)
 values(s,'held-slot-main','Inert fixture A','#226688','UTC','en-IN'),
       ('ec000000-0000-4000-8000-000000000009','held-slot-other','Inert fixture B','#226688','UTC','en-IN');
 insert into public.admission_pipeline(school_id,id,label) values(s,p,'Inert pipeline');
 insert into public.admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order)
 values(s,p,'review','Inert stage',true,'OPEN',0);
 insert into public.admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key,revision)
 values(s,c,p,'HELD-SLOT-1','Inert fictional name','review',1);
 insert into public.public_admission_form(school_id,id,pipeline_id,form_key,title,guidance,questions,enabled,revision)
 values(s,f,p,'held-slot','Inert form','No real data','[]'::jsonb,false,1);
 insert into public.public_admission_submission(school_id,form_id,case_id,applicant_subject,answers)
 values(s,f,c,'inert-fixture-subject','{}'::jsonb);
 insert into public.admission_review_checklist(school_id,pipeline_id,checklist_version,requirement_ids)
 values(s,p,1,array[r1,r2]);
 insert into public.admission_review_requirement(school_id,pipeline_id,checklist_version,requirement_id,requirement_position)
 values(s,p,1,r1,1),(s,p,1,r2,2);
 insert into public.admission_review_form_choice(school_id,form_id,choice_revision,pipeline_id,checklist_version)
 values(s,f,1,p,1);
 insert into public.admission_review_case_basis(school_id,case_id,pipeline_id,form_id,choice_revision)
 values(s,c,p,f,1);
 insert into public.admission_document(school_id,case_id,id,label,object_key,object_version,sha256,size_bytes,state)
 values(s,c,d1,'Inert metadata A','held-fixture/a','Inert Version A',repeat('a',64),1,'SCANNING'),
       (s,c,d2,'Inert metadata B','held-fixture/b','Inert Version B',repeat('b',64),1,'SCANNING');
end
$qa$;
commit;
select 'held_slot_fixture_ready';
