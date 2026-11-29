-- Held owner-only fixture. No approval/review, no authority or case mutation.
-- case_id,applicant,opener are prepared selectors from a genuine signed run.
begin isolation level repeatable read;
set local search_path=pg_catalog,public;
create temporary table qa_fresh_custody_pin on commit drop as
select :'case_id'::uuid case_id, :'applicant'::uuid::text applicant, :'opener'::uuid::text opener,
 'ab100000-0000-4000-8000-000000000001'::uuid school,
 'ae010000-0000-4000-8006-000000000001'::uuid pipeline,
 'ae010000-0000-4000-8007-000000000001'::uuid form,
 'ae0d0000-0000-4000-8001-000000000001'::uuid requirement;
do $qa$
declare x record;
begin
  if current_database()<>'eduverse' or current_user<>'edu_migrate' or session_user<>'edu_migrate' then
    raise exception 'Document custody setup requires the separate disposable owner';
  end if;
  select * into strict x from pg_temp.qa_fresh_custody_pin;
  perform from public.admission_case c where (c.school_id,c.id)=(x.school,x.case_id) for update;
  if not found or x.applicant=x.opener or (select count(*) from public.admission_case)<>1
     or (select count(*) from public.public_admission_submission)<>1
     or (select count(*) from public.admission_case_history)<>2
     or (select count(*) from public.audit_event)<>2
     or exists(select from public.admission_document) or exists(select from public.admission_enrollment)
     or exists(select from public.admission_review_case_basis) or exists(select from public.admission_review_checklist)
     or exists(select from public.admission_review_requirement) or exists(select from public.admission_review_form_choice)
     or not exists(
        select from public.admission_case c
        join public.public_admission_submission sub on (sub.school_id,sub.case_id,sub.form_id,sub.applicant_subject)
         =(c.school_id,c.id,x.form,x.applicant) and sub.answers='{"program":"Day"}'::jsonb
        join public.public_admission_form f on (f.school_id,f.id,f.pipeline_id)=(sub.school_id,sub.form_id,c.pipeline_id)
         and f.enabled and f.form_key='qa-admission-invoice'
        join public.admission_case_history orig on (orig.school_id,orig.case_id,orig.revision,orig.next_stage,orig.actor_subject)
         =(c.school_id,c.id,0,'start',x.applicant) and orig.previous_stage is null and orig.occurred_at=sub.submitted_at
        join public.admission_case_history opened on (opened.school_id,opened.case_id,opened.revision,opened.previous_stage,opened.next_stage,opened.actor_subject)
         =(c.school_id,c.id,1,'start','review',x.opener) and isfinite(opened.occurred_at) and orig.occurred_at<opened.occurred_at
        where (c.school_id,c.id,c.pipeline_id,c.stage_key,c.revision)=(x.school,x.case_id,x.pipeline,'review',1)
          and c.applicant_name='Synthetic V101 New Applicant'
          and (select count(*) from public.audit_event a where (a.school_id,a.resource_id,a.actor_subject,a.action,a.occurred_at)
                 =(c.school_id,c.id,x.applicant,'admissions.application.submitted',orig.occurred_at))=1
          and (select count(*) from public.audit_event a where (a.school_id,a.resource_id,a.actor_subject,a.action,a.occurred_at)
                 =(c.school_id,c.id,x.opener,'admissions.case.moved',opened.occurred_at))=1
       ) then raise exception 'Document custody requires exact fresh case, original public form and opener'; end if;
end
$qa$;
insert into public.admission_review_checklist(school_id,pipeline_id,checklist_version,requirement_ids)
 select school,pipeline,1,array[requirement] from pg_temp.qa_fresh_custody_pin;
insert into public.admission_review_requirement(school_id,pipeline_id,checklist_version,requirement_id,requirement_position)
 select school,pipeline,1,requirement,1 from pg_temp.qa_fresh_custody_pin;
insert into public.admission_review_form_choice(school_id,form_id,choice_revision,pipeline_id,checklist_version)
 select school,form,1,pipeline,1 from pg_temp.qa_fresh_custody_pin;
insert into public.admission_review_case_basis(school_id,case_id,pipeline_id,form_id,choice_revision)
 select school,case_id,pipeline,form,1 from pg_temp.qa_fresh_custody_pin;
set constraints admission_review_requirement_complete immediate;
commit;
select 'case_submission_bound';
