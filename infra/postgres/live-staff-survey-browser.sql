-- Owner-only disposable signed staff-survey browser fixture. No demo registrar grants.
begin;
do $qa$
begin
 if exists(select 1 from school) or exists(select 1 from school_staff_survey) or exists(select 1 from school_staff_survey_ballot) then
  raise exception 'Expected a fresh disposable survey database';
 end if;
end $qa$;
insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values
 ('ab100000-0000-4000-8000-000000000001','cedar-school','Cedar School','#164E63','Asia/Kolkata','en-IN',true),
 ('ab100000-0000-4000-8000-000000000002','willow-school','Willow School','#4C1D95','Europe/London','en-GB',true);
insert into school_membership(school_id,subject)
 select school.id,roles.subject from school cross join (values
 (:'survey_author'),(:'survey_reader'),(:'survey_respondent'),(:'survey_peer')) roles(subject);
insert into school_role(school_id,id,label)
 select school.id,roles.role_id,roles.label from school cross join (values
 ('ac710000-0000-4000-8000-000000000001'::uuid,'Synthetic survey author'),
 ('ac710000-0000-4000-8000-000000000002'::uuid,'Synthetic survey result reader'),
 ('ac710000-0000-4000-8000-000000000003'::uuid,'Synthetic survey respondent')) roles(role_id,label);
insert into role_permission(school_id,role_id,permission)
 select school.id,roles.role_id,roles.permission from school cross join (values
 ('ac710000-0000-4000-8000-000000000001'::uuid,'surveys.manage'),
 ('ac710000-0000-4000-8000-000000000002'::uuid,'surveys.results.read'),
 ('ac710000-0000-4000-8000-000000000003'::uuid,'surveys.respond')) roles(role_id,permission);
insert into membership_role(school_id,subject,role_id)
 select school.id,roles.subject,roles.role_id from school cross join (values
 (:'survey_author','ac710000-0000-4000-8000-000000000001'::uuid),
 (:'survey_reader','ac710000-0000-4000-8000-000000000002'::uuid),
 (:'survey_respondent','ac710000-0000-4000-8000-000000000003'::uuid),
 (:'survey_peer','ac710000-0000-4000-8000-000000000003'::uuid)) roles(subject,role_id);
insert into school_module_setting(school_id,module_key,enabled,revision)
 select id,'surveys',true,1 from school;
-- No survey or ballot seeded. Snapshot all exact setup state without exporting it.
create table public.qa_signed_staff_survey_baseline as
 select
 (select jsonb_agg(to_jsonb(s) order by to_jsonb(s)::text) from school s) schools,
 (select jsonb_agg(to_jsonb(m) order by to_jsonb(m)::text) from school_membership m) members,
 (select jsonb_agg(to_jsonb(r) order by to_jsonb(r)::text) from school_role r) roles,
 (select jsonb_agg(to_jsonb(p) order by to_jsonb(p)::text) from role_permission p) permissions,
 (select jsonb_agg(to_jsonb(r) order by to_jsonb(r)::text) from membership_role r) membership_roles,
 (select jsonb_agg(to_jsonb(m) order by to_jsonb(m)::text) from school_module_setting m) modules,
 (select count(*) from audit_event) audits;
revoke all on table public.qa_signed_staff_survey_baseline from public,edu_app;
commit;
