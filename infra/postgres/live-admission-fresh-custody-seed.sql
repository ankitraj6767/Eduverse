-- Optional exact detached synthetic fixture. Run after demo-school.sql on the
-- same disposable owner DB, before any genuine application. No case, document,
-- learner, enrollment, disposition capability, scanner read role or byte proof.
begin isolation level repeatable read;
set local search_path=pg_catalog,public;
create temporary table qa_fresh_custody_seed on commit drop as
 select 'ab100000-0000-4000-8000-000000000001'::uuid school,
   'ae010000-0000-4000-8006-000000000001'::uuid pipeline,
   'ae010000-0000-4000-8007-000000000001'::uuid form,
   :'registrar_subject'::uuid::text opener, :'reviewer_subject'::uuid::text custodian,
   :'publisher_subject'::uuid::text scanner, :'guardian_subject'::uuid::text applicant,
   :'student_subject'::uuid::text officer;
do $qa$
begin
 if current_database()<>'eduverse' or current_user<>'edu_migrate' or session_user<>'edu_migrate'
   or (select count(*) from public.school where active and public_enabled and
      (id,slug) in(('ab100000-0000-4000-8000-000000000001'::uuid,'cedar-school'),
                   ('ab100000-0000-4000-8000-000000000002'::uuid,'willow-school')))<>2
   or not exists(select from pg_temp.qa_fresh_custody_seed x
     where (select count(distinct subject) from unnest(array[x.opener,x.custodian,x.scanner,x.applicant,x.officer]) a(subject))=5
       and exists(select from public.school_membership m where (m.school_id,m.subject)=(x.school,x.opener) and m.active)
       and not exists(select from public.school_membership m
         where m.subject in(x.custodian,x.scanner,x.applicant,x.officer)))
   or exists(select from public.admission_pipeline)
   or exists(select from public.admission_case)
   or exists(select from public.admission_document)
   or exists(select from public.admission_enrollment)
   or exists(select from public.audit_event) then
  raise exception 'Fresh synthetic custody requires only original disposable school setup';
 end if;
end
$qa$;

insert into public.school_membership(school_id,subject)
 select school,subject from pg_temp.qa_fresh_custody_seed x
 cross join lateral (values (x.custodian),(x.officer)) members(subject);
insert into public.school_role(school_id,id,label)
 select school,roles.id,roles.label from pg_temp.qa_fresh_custody_seed
 cross join (values
    ('ae0d0000-0000-4000-8010-000000000001'::uuid,'Synthetic custody case opener'),
    ('ae0d0000-0000-4000-8010-000000000002'::uuid,'Synthetic encrypted blob custodian'),
    ('ae0d0000-0000-4000-8010-000000000003'::uuid,'Synthetic exact byte recipient')) roles(id,label);
insert into public.membership_role(school_id,subject,role_id)
 select school,roles.subject,roles.id from pg_temp.qa_fresh_custody_seed x
 cross join lateral (values (x.opener,'ae0d0000-0000-4000-8010-000000000001'::uuid),
      (x.custodian,'ae0d0000-0000-4000-8010-000000000002'::uuid),
      (x.officer,'ae0d0000-0000-4000-8010-000000000003'::uuid)) roles(subject,id);
insert into public.role_permission(school_id,role_id,permission)
 select school,roles.id,u.permission from pg_temp.qa_fresh_custody_seed
 cross join (values
    ('ae0d0000-0000-4000-8010-000000000001'::uuid,array['admissions.read','admissions.transition']),
    ('ae0d0000-0000-4000-8010-000000000002'::uuid,array['admissions.read','admissions.documents.manage']),
    ('ae0d0000-0000-4000-8010-000000000003'::uuid,array['admissions.read','admissions.documents.manage'])) roles(id,permissions)
 cross join lateral unnest(roles.permissions) u(permission);

insert into public.admission_pipeline(school_id,id,label)
 select school,pipeline,'QA V101 Admission Workflow' from pg_temp.qa_fresh_custody_seed;
insert into public.admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order)
 select school,pipeline,s.key,s.label,s.entry,'OPEN',s.ord from pg_temp.qa_fresh_custody_seed
 cross join (values ('start','QA V101 Intake',true,0),('review','QA V101 Review',false,1)) s(key,label,entry,ord);
insert into public.admission_transition(school_id,pipeline_id,from_stage,to_stage)
 select school,pipeline,'start','review' from pg_temp.qa_fresh_custody_seed;
insert into public.public_admission_form(school_id,id,pipeline_id,form_key,title,guidance,questions,enabled,revision)
 select school,form,pipeline,'qa-admission-invoice','QA V101 Admission Form','Synthetic only',
  '[{"key":"program","label":"QA V101 Program","required":true,"options":["Day","Other"]}]'::jsonb,true,1
 from pg_temp.qa_fresh_custody_seed;
commit;
