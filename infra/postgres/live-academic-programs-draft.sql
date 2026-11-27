-- Local disposable V116+ signed QA only. Use fresh Flyway schema, demo-school.sql
-- and the normal verified synthetic realm. Owner/BYPASSRLS seed and final check;
-- the real signed API runs as edu_app. No public publication route is invoked.
-- Bind the same four verified synthetic issuer subjects as the test's token file.
-- Final owner query: SELECT public.qa_v116_programs_draft_audit(); => unchanged.
begin;
create table public.qa_v116_signers(slot text primary key,subject text not null unique);
insert into public.qa_v116_signers values
 ('cedarAuthor',(:'registrar_subject')::uuid::text), ('willowAuthor',(:'reviewer_subject')::uuid::text),
 ('legacy',(:'publisher_subject')::uuid::text), ('operator',(:'guardian_subject')::uuid::text);
revoke all on table public.qa_v116_signers from public,edu_app;

do $qa$
begin
 if (select count(*) from school)<>2 or (select count(*) from school_membership)<>1
    or not exists(select 1 from school where slug='cedar-school' and active and public_enabled
                  and id='ab100000-0000-4000-8000-000000000001')
    or not exists(select 1 from school where slug='willow-school' and active and public_enabled
                  and id='ab100000-0000-4000-8000-000000000002')
    or exists(select 1 from school_homepage_pointer) or exists(select 1 from public_admission_form)
    or exists(select 1 from school_academic_programs_draft) or exists(select 1 from school_module_setting)
    or (select default_enabled from school_module_catalog where module_key='website') is distinct from false then
   raise exception 'Expected only the fresh disposable two-school baseline and default-off website.';
 end if;
end $qa$;

create temporary table qa116_roles(school_id uuid,role_id uuid,label varchar(100),slot text,grants text[]) on commit drop;
insert into qa116_roles values
 ('ab100000-0000-4000-8000-000000000001','ae160000-0000-4000-8001-000000000001','Synthetic Cedar programs author',
   'cedarAuthor',array['website.pages.draft']),
 ('ab100000-0000-4000-8000-000000000002','ae160000-0000-4000-8001-000000000002','Synthetic Willow programs author',
   'willowAuthor',array['website.pages.draft']),
 ('ab100000-0000-4000-8000-000000000001','ae160000-0000-4000-8001-000000000003','Synthetic Cedar legacy website actor',
   'legacy',array['website.homepage.draft','website.homepage.publish','schools.brand.configure']),
 ('ab100000-0000-4000-8000-000000000002','ae160000-0000-4000-8001-000000000004','Synthetic Willow legacy website actor',
   'legacy',array['website.homepage.draft']),
 ('ab100000-0000-4000-8000-000000000002','ae160000-0000-4000-8001-000000000005','Synthetic Willow homepage-only peer',
   'cedarAuthor',array['website.homepage.draft']),
 ('ab100000-0000-4000-8000-000000000001','ae160000-0000-4000-8001-000000000006','Synthetic Cedar module operator',
   'operator',array['schools.modules.manage']),
 ('ab100000-0000-4000-8000-000000000002','ae160000-0000-4000-8001-000000000007','Synthetic Willow module operator',
   'operator',array['schools.modules.manage']);
insert into school_membership(school_id,subject)
 select r.school_id,s.subject from qa116_roles r join public.qa_v116_signers s using(slot) on conflict do nothing;
insert into school_role(school_id,id,label) select school_id,role_id,label from qa116_roles;
insert into role_permission(school_id,role_id,permission)
 select r.school_id,r.role_id,x.permission from qa116_roles r cross join lateral unnest(r.grants) as x(permission);
insert into membership_role(school_id,subject,role_id)
 select r.school_id,s.subject,r.role_id from qa116_roles r join public.qa_v116_signers s using(slot);

-- Already-published V75 content and V21 admissions are deliberate nonempty
-- controls. Owner seeds were not actions taken by V116 or real schools.
create temporary table qa116_schools(school_id uuid,label text) on commit drop;
insert into qa116_schools values
 ('ab100000-0000-4000-8000-000000000001','Cedar'), ('ab100000-0000-4000-8000-000000000002','Willow');
insert into school_homepage_snapshot(school_id,id,author_subject,blocks)
 select c.school_id,'ae160000-0000-4000-8002-000000000001',u.subject,
  jsonb_build_array(jsonb_build_object('kind','ABOUT','heading','Existing '||c.label||' homepage',
                                     'body','Independent public introduction.'))
 from qa116_schools c join public.qa_v116_signers u on u.slot='legacy';
insert into school_homepage_pointer(school_id,draft_id,published_id,revision)
 select school_id,'ae160000-0000-4000-8002-000000000001','ae160000-0000-4000-8002-000000000001',1 from qa116_schools;
insert into admission_pipeline(school_id,id,label)
 select school_id,'ae160000-0000-4000-8003-000000000001','Synthetic '||label||' baseline' from qa116_schools;
insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order)
 select school_id,'ae160000-0000-4000-8003-000000000001','start','Inquiry',true,'OPEN',0 from qa116_schools;
insert into public_admission_form(school_id,id,pipeline_id,form_key,title,guidance,questions,enabled)
 select school_id,'ae160000-0000-4000-8004-000000000001','ae160000-0000-4000-8003-000000000001',
  'qa-programs-intake','Existing '||label||' intake','Independent public admission form.',
  '[{"key":"program","label":"Program","required":true,"options":["One","Two"]}]'::jsonb,true
 from qa116_schools;

create function public.qa_v116_programs_controls() returns jsonb language sql stable as $qa$
 select jsonb_build_array(
  (select jsonb_agg(to_jsonb(t) order by id) from school t),
  (select jsonb_agg(to_jsonb(t) order by school_id,id) from school_homepage_snapshot t),
  (select jsonb_agg(to_jsonb(t) order by school_id) from school_homepage_pointer t),
  (select jsonb_agg(to_jsonb(t) order by school_id,id) from public_admission_form t),
  (select jsonb_agg(to_jsonb(t) order by school_id,id) from admission_pipeline t),
  (select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from admission_stage t),
  (select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from admission_transition t),
  (select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from public_admission_submission t),
  (select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from admission_case t),
  (select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from admission_case_history t),
  (select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from admission_enrollment t),
  (select jsonb_agg(to_jsonb(t) order by school_id,subject) from school_membership t),
  (select jsonb_agg(to_jsonb(t) order by school_id,id) from school_role t),
  (select jsonb_agg(to_jsonb(t) order by school_id,role_id,permission) from role_permission t),
  (select jsonb_agg(to_jsonb(t) order by school_id,subject,role_id) from membership_role t),
  (select jsonb_agg(to_jsonb(t) order by school_id,module_key) from school_module_setting t where module_key<>'website'),
  (select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from academic_year t),
  (select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from academic_term t),
  (select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from academic_class t),
  (select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from student t),
  (select jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text) from student_placement t)
 );
$qa$;
revoke all on function public.qa_v116_programs_controls() from public,edu_app;
create table public.qa_v116_programs_before as select public.qa_v116_programs_controls() contents;
create table public.qa_v116_audit_before as select * from audit_event;
revoke all on table public.qa_v116_programs_before,public.qa_v116_audit_before from public,edu_app;

create function public.qa_v116_programs_draft_audit() returns text language sql stable as $qa$
with scopes as (
 select 'ab100000-0000-4000-8000-000000000001'::uuid cedar,'ab100000-0000-4000-8000-000000000002'::uuid willow,
        (select subject from public.qa_v116_signers where slot='cedarAuthor') first_author,
        (select subject from public.qa_v116_signers where slot='willowAuthor') second_author,
        (select subject from public.qa_v116_signers where slot='operator') operator_subject
), expected_documents as (
 select e.cedar school_id,1::bigint revision,e.first_author author_subject, array[$doc$
  {"title":"Private Cedar composition","blocks":[
    {"kind":"LEARNING_APPROACH","heading":"Shared learning","body":"Explore a broad curriculum."},
    {"kind":"PROGRAMS","heading":"Program summaries","items":[
      {"title":"Café studies","summary":"A neutral overview"},
      {"title":"B.Tech Computer Science","summary":"A neutral overview"}]},
    {"kind":"OVERVIEW","heading":"Learning pathways","body":"Independent project exploration."}
  ]}$doc$::jsonb] allowed_documents from scopes e
 union all
 select s.school_id,s.revision,s.author_subject,array(
   select jsonb_build_object('title',t.title,'blocks','[{"kind":"PROGRAMS","heading":"Program summaries",
     "items":[{"title":"Program overview","summary":"A neutral overview"}]}]'::jsonb) from unnest(s.titles) t(title)
 ) from scopes e cross join lateral (values
   (e.cedar,2::bigint,e.first_author,array['Private Cedar studio edition','Private Cedar seminar edition']),
   (e.willow,1::bigint,e.second_author,array['Private Willow composition'])
 ) s(school_id,revision,author_subject,titles)
), valid_drafts as (
 select d.* from school_academic_programs_draft d join expected_documents e
  on (d.school_id,d.revision,d.author_subject)=(e.school_id,e.revision,e.author_subject)
 where d.document=any(e.allowed_documents)
), wanted as (
 select d.school_id,d.author_subject actor_subject,'website.academic-programs.drafted'::varchar action,d.id resource_id
 from valid_drafts d
 union all
 select t.id,e.operator_subject,'school.module.website.enabled',t.id
 from scopes e cross join lateral (values(e.cedar),(e.willow)) t(id)
), seen as (
 select a.* from audit_event a where not exists(select 1 from public.qa_v116_audit_before b where b.id=a.id)
), actual as (
 select school_id,actor_subject,action,resource_id from seen
)
select case when (select contents from public.qa_v116_programs_before)=public.qa_v116_programs_controls()
 and (select count(*) from school_academic_programs_draft)=3
 and (select count(*) from valid_drafts)=3
 and (select count(*) from seen)=5
 and not exists(select * from public.qa_v116_audit_before except all select * from audit_event)
 and not exists((select * from wanted except all select * from actual)
                union all (select * from actual except all select * from wanted))
 and not exists(select 1 from seen a where jsonb_strip_nulls(to_jsonb(a))-
    array['id','school_id','actor_subject','action','resource_id','occurred_at']<>'{}'::jsonb)
 and (select count(*) from school_module_setting where module_key='website')=2
 and not exists(select 1 from scopes e cross join lateral (values(e.cedar),(e.willow)) t(id)
   where not exists(select 1 from school_module_setting m where m.school_id=t.id and m.module_key='website'
     and m.enabled and m.revision=1))
 then 'unchanged' else 'unexpected change' end;
$qa$;
revoke all on function public.qa_v116_programs_draft_audit() from public,edu_app;
commit;
