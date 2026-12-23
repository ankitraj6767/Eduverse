-- Exact owner-only comparison; never print ballot values, subjects or private rows.
with target as (
 select school_id,id from school_staff_survey
 where school_id='ab100000-0000-4000-8000-000000000001'
 and title='Synthetic Staff Work Survey' and state='CLOSED' and revision=2
 and definition='[{"prompt":"Which training time is preferable?","choices":["Early","Late"]},{"prompt":"Which workshop format is preferable?","choices":["Written","Live","Recorded"]}]'::jsonb
), good_ballot as (
 select 1 from school_staff_survey_ballot b join target t on (b.school_id,b.survey_id)=(t.school_id,t.id)
 where b.respondent_subject=:'survey_respondent' and b.picks='[0,2]'::jsonb
 and b.operation_id::text ~ '^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$'
), good_audit as (
 select a.action from audit_event a join target t on (a.school_id,a.resource_id)=(t.school_id,t.id)
 where a.actor_subject=:'survey_author' and a.target_resource_id is null
 and a.action in ('survey.draft.created','survey.published','survey.closed')
), current_setup as (
 select
 (select jsonb_agg(to_jsonb(s) order by to_jsonb(s)::text) from school s) schools,
 (select jsonb_agg(to_jsonb(m) order by to_jsonb(m)::text) from school_membership m) members,
 (select jsonb_agg(to_jsonb(r) order by to_jsonb(r)::text) from school_role r) roles,
 (select jsonb_agg(to_jsonb(p) order by to_jsonb(p)::text) from role_permission p) permissions,
 (select jsonb_agg(to_jsonb(r) order by to_jsonb(r)::text) from membership_role r) membership_roles,
 (select jsonb_agg(to_jsonb(m) order by to_jsonb(m)::text) from school_module_setting m) modules,
 (select count(*)-3 from audit_event) audits
)
select case when
 (select count(*) from school_staff_survey)=1 and (select count(*) from target)=1
 and (select count(*) from school_staff_survey_ballot)=1 and (select count(*) from good_ballot)=1
 and (select count(*) from good_audit)=3 and (select count(distinct action) from good_audit)=3
 and (select count(*) from audit_event where action like 'survey.%')=3
 and not exists(select 1 from audit_event where actor_subject in (:'survey_respondent',:'survey_peer',:'survey_reader'))
 and (select count(*) from public.qa_signed_staff_survey_baseline)=1
 and (select to_jsonb(x) from current_setup x)=(select to_jsonb(b) from public.qa_signed_staff_survey_baseline b)
 then 'unchanged' else 'unexpected change' end;
