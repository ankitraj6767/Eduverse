-- Optional V75+ signed CMS and anonymous viewer acceptance. Fresh disposable local DB only.
-- Apply after demo-school.sql and bind registrar_subject, reviewer_subject, publisher_subject,
-- guardian_subject, student_subject in order from live-report-card-fixtures.py.
--   EDUVERSE_SMOKE_SCHOOL_HOMEPAGE_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-school-homepage-live/publication.test.mjs
-- Then select public.qa_v75_school_homepage_audit() as migration owner; expect 'unchanged'.
-- No website settings, snapshots or publication pointers are seeded.
begin;
insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled,active)
values('ab100000-0000-4000-8000-000000000003','inactive-synthetic-school','Synthetic Inactive School','#334155','Etc/UTC','en-GB',true,false);
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'student_subject');
create temporary table qa_homepage_roles(school_id uuid,role_id uuid,label varchar(100),subject varchar(255),grants text[]) on commit drop;
insert into qa_homepage_roles values
 ('ab100000-0000-4000-8000-000000000001','ad750000-0000-4000-8000-000000000001','Synthetic Cedar author', :'registrar_subject',
  array['website.homepage.draft','website.homepage.publish','schools.modules.manage']),
 ('ab100000-0000-4000-8000-000000000001','ad750000-0000-4000-8000-000000000002','Synthetic Cedar independent publisher', :'reviewer_subject',
  array['website.homepage.publish']),
 ('ab100000-0000-4000-8000-000000000001','ad750000-0000-4000-8000-000000000003','Synthetic Cedar branding manager', :'publisher_subject',
  array['schools.brand.configure']),
 ('ab100000-0000-4000-8000-000000000002','ad750000-0000-4000-8000-000000000004','Synthetic Willow module manager', :'registrar_subject',
  array['schools.modules.manage']),
 ('ab100000-0000-4000-8000-000000000002','ad750000-0000-4000-8000-000000000005','Synthetic Willow independent publisher', :'reviewer_subject',
  array['website.homepage.publish']),
 ('ab100000-0000-4000-8000-000000000002','ad750000-0000-4000-8000-000000000006','Synthetic Willow author', :'student_subject',
  array['website.homepage.draft']);
insert into school_role(school_id,id,label)
 select school_id,role_id,label from qa_homepage_roles;
insert into role_permission(school_id,role_id,permission)
 select r.school_id,r.role_id,x.permission from qa_homepage_roles r cross join lateral unnest(r.grants) as x(permission);
insert into membership_role(school_id,subject,role_id)
 select school_id,subject,role_id from qa_homepage_roles;
insert into admission_pipeline(school_id,id,label) values
 ('ab100000-0000-4000-8000-000000000001','ad751000-0000-4000-8000-000000000001','Synthetic Cedar Intake'),
 ('ab100000-0000-4000-8000-000000000002','ad751000-0000-4000-8000-000000000002','Synthetic Willow Intake');
insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order)
 select school_id,id,'start','Inquiry',true,'OPEN',0 from admission_pipeline;
insert into public_admission_form(school_id,id,pipeline_id,form_key,title,guidance,questions,enabled) values
 ('ab100000-0000-4000-8000-000000000001','ad752000-0000-4000-8000-000000000001','ad751000-0000-4000-8000-000000000001',
  'qa-cedar-intake','Synthetic Cedar admission form','Independent form fixture.',
  '[{"key":"program","label":"Program","required":true,"options":["One","Two"]}]'::jsonb,true),
 ('ab100000-0000-4000-8000-000000000002','ad752000-0000-4000-8000-000000000002','ad751000-0000-4000-8000-000000000002',
  'qa-willow-intake','Synthetic Willow admission form','Independent form fixture.',
  '[{"key":"program","label":"Program","required":true,"options":["One","Two"]}]'::jsonb,true);
create table public.qa_v75_admissions_snapshot as
 select jsonb_agg(to_jsonb(f) order by school_id,id) forms from public_admission_form f;
create function public.qa_v75_school_homepage_audit() returns text language sql stable as $qa$
 with snapshots as (
   select school_id,id,author_subject,blocks->0->>'heading' heading from school_homepage_snapshot
 ), cedar as (
   select s.* from snapshots s where school_id='ab100000-0000-4000-8000-000000000001' and heading='Synthetic Cedar Introduction'
 ), new_draft as (
   select s.* from snapshots s join school_homepage_pointer p on (p.school_id,p.draft_id)=(s.school_id,s.id)
   where s.school_id='ab100000-0000-4000-8000-000000000001' and s.heading='Synthetic Unpublished Cedar Revision'
      and p.revision=4 and p.published_id is null
 ), willow as (
   select s.* from snapshots s join school_homepage_pointer p on (p.school_id,p.draft_id,p.published_id)=(s.school_id,s.id,s.id)
   where s.school_id='ab100000-0000-4000-8000-000000000002' and s.heading='Synthetic Willow Introduction' and p.revision=2
 ), wanted as (
   select school_id,id,'website.homepage.drafted' as action,'ad750000-0000-4000-8000-000000000001'::uuid role_id from cedar
   union all select school_id,id,'website.homepage.drafted','ad750000-0000-4000-8000-000000000001' from new_draft
   union all select school_id,id,'website.homepage.drafted','ad750000-0000-4000-8000-000000000006' from willow
   union all select school_id,id,'website.homepage.published','ad750000-0000-4000-8000-000000000002' from cedar
   union all select school_id,id,'website.homepage.published','ad750000-0000-4000-8000-000000000005' from willow
   union all select school_id,id,'website.homepage.withdrawn','ad750000-0000-4000-8000-000000000002' from cedar
 )
 select case when (select count(*) from snapshots)=3 and (select count(*) from wanted)=6
  and (select forms from public.qa_v75_admissions_snapshot)
     =(select jsonb_agg(to_jsonb(f) order by school_id,id) from public_admission_form f)
  and not exists(select 1 from public_admission_submission)
  and (select count(*) from audit_event where action like 'website.homepage.%')=6
  and not exists(select 1 from audit_event where action like 'admissions.%')
  and not exists(select 1 from wanted w where (select count(*) from audit_event a
    join membership_role mr on (mr.school_id,mr.subject)=(a.school_id,a.actor_subject) and mr.role_id=w.role_id
    where (a.school_id,a.resource_id,a.action)=(w.school_id,w.id,w.action) and a.target_resource_id is null)<>1)
  then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on table public.qa_v75_admissions_snapshot from public, edu_app;
revoke all on function public.qa_v75_school_homepage_audit() from public, edu_app;
commit;
