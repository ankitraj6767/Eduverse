-- Independent same-guardian two-school signed synthetic browser fixture. Fresh disposable loopback database only.
\set ON_ERROR_STOP on
begin;
create temporary table qa_same_signers(registrar text, cedar text, willow text);
insert into qa_same_signers values (:'registrar_subject',:'cedar_guardian_subject',:'willow_guardian_subject');
do $guard$
begin
 if current_user <> 'edu_migrate' or current_database() <> 'eduverse' or
    inet_server_addr() is null or inet_server_addr() not in ('127.0.0.1'::inet,'::1'::inet) or
    current_setting('server_version_num')::int <> 170012 or
    not exists(select 1 from qa_same_signers where registrar=registrar::uuid::text
      and cedar=cedar::uuid::text and willow=willow::uuid::text
      and registrar<>cedar and registrar<>willow and cedar<>willow) or
    (select count(*) from school)<>2 or
    not exists(select 1 from school where id='ab100000-0000-4000-8000-000000000001' and slug='cedar-school'
      and display_name='Cedar School' and upper(brand_color)='#164E63' and active and public_enabled) or
    not exists(select 1 from school where id='ab100000-0000-4000-8000-000000000002' and slug='willow-school'
      and display_name='Willow School' and upper(brand_color)='#4C1D95' and active and public_enabled) or
    (select count(*) from school_membership)<>1 or
    not exists(select 1 from school_membership m join qa_same_signers s on m.subject=s.registrar
       where m.school_id='ab100000-0000-4000-8000-000000000001' and m.active) or
    exists(select 1 from student) or exists(select 1 from guardian_relationship) or
    exists(select 1 from school_member_invite) or exists(select 1 from audit_event) or
    exists(select 1 from school_module_setting) or exists(select 1 from academic_year) or
    exists(select 1 from class_homework) or exists(select 1 from fee_plan) or exists(select 1 from fee_invoice) then
   raise exception 'Expected exact fresh independent synthetic fixture';
 end if;
end $guard$;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001',:'cedar_guardian_subject'),
 ('ab100000-0000-4000-8000-000000000002',:'cedar_guardian_subject');
insert into role_permission(school_id,role_id,permission) values
 ('ab100000-0000-4000-8000-000000000001','ab200000-0000-4000-8000-000000000001','students.guardians.manage');
insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','af220000-0000-4000-8000-000000000001','QA-DUAL-C1','Synthetic Cedar Linked Learner'),
 ('ab100000-0000-4000-8000-000000000001','af220000-0000-4000-8000-000000000002','QA-DUAL-C2','Synthetic Cedar Unlinked Peer'),
 ('ab100000-0000-4000-8000-000000000002','af220000-0000-4000-8000-000000000003','QA-DUAL-W1','Synthetic Willow Linked Learner'),
 ('ab100000-0000-4000-8000-000000000002','af220000-0000-4000-8000-000000000004','QA-DUAL-W2','Synthetic Willow Unlinked Peer');
insert into guardian_relationship(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','af220000-0000-4000-8000-000000000001',:'cedar_guardian_subject'),
 ('ab100000-0000-4000-8000-000000000002','af220000-0000-4000-8000-000000000003',:'cedar_guardian_subject');
-- Same account gets only two existing linked child scopes; Willow identity
-- provisioned by the retained helper remains a separate unlinked control.
create temporary table qa_same_children on commit drop as
select st.school_id,st.id as student_id,st.display_name,st.student_number,
  case when s.slug='cedar-school' then 'Cedar' else 'Willow' end as school_label,
  case when st.student_number in ('QA-DUAL-C1','QA-DUAL-W1') then 'Linked' else 'Peer' end as scope_label,
  (clock_timestamp() at time zone s.timezone)::date as today,
  case when s.slug='cedar-school' then 'INR' else 'GBP' end as currency,
  'af230000-0000-4000-8000-000000000001'::uuid as year_id,
  'af230000-0000-4000-8000-000000000002'::uuid as term_id,
  'af230000-0000-4000-8000-000000000003'::uuid as subject_id,
  'af230000-0000-4000-8000-000000000004'::uuid as plan_id,
  case when st.student_number in ('QA-DUAL-C1','QA-DUAL-W1')
       then 'af230000-0000-4000-8000-000000000005'::uuid else 'af230000-0000-4000-8000-000000000006'::uuid end as class_id,
  case when st.student_number in ('QA-DUAL-C1','QA-DUAL-W1')
       then 'af230000-0000-4000-8000-000000000007'::uuid else 'af230000-0000-4000-8000-000000000008'::uuid end as task_id,
  case when st.student_number in ('QA-DUAL-C1','QA-DUAL-W1')
       then 'af230000-0000-4000-8000-000000000009'::uuid else 'af230000-0000-4000-8000-000000000010'::uuid end as invoice_id
from student st join school s on s.id=st.school_id;
insert into academic_year(school_id,id,label,starts_on,ends_on)
 select school_id,year_id,'Synthetic Same Guardian Year',today-30,today+30 from qa_same_children where scope_label='Linked';
insert into academic_term(school_id,year_id,id,label,starts_on,ends_on)
 select school_id,year_id,term_id,'Synthetic term',today-30,today+30 from qa_same_children where scope_label='Linked';
insert into academic_subject(school_id,year_id,id,code,label)
 select school_id,year_id,subject_id,'SYN','Synthetic subject' from qa_same_children where scope_label='Linked';
insert into academic_class(school_id,year_id,id,label,section)
 select school_id,year_id,class_id,school_label||' '||scope_label||' class','A' from qa_same_children;
insert into student_placement(school_id,year_id,student_id,class_id)
 select school_id,year_id,student_id,class_id from qa_same_children;
insert into class_homework(school_id,year_id,class_id,term_id,subject_id,id,title,instructions,due_on,published,revision)
 select school_id,year_id,class_id,term_id,subject_id,task_id,school_label||' '||scope_label||' synthetic homework',
 'Synthetic practice instructions',today+4,true,1 from qa_same_children;
insert into fee_plan(school_id,id,year_id,label,currency,published,revision)
 select school_id,plan_id,year_id,'Synthetic same guardian plan',currency,true,1 from qa_same_children where scope_label='Linked';
insert into fee_plan_line(school_id,plan_id,position,label,amount_minor,due_on)
 select school_id,plan_id,1,'Synthetic installment',1000,today+4 from qa_same_children where scope_label='Linked';
insert into fee_invoice(school_id,id,plan_id,student_id,reference,currency,state,created_at,revision,issued_at)
 select school_id,invoice_id,plan_id,student_id,upper(school_label)||'-'||upper(scope_label)||'-SYNTHETIC-INVOICE',currency,'ISSUED',
 now()-interval '2 days',1,now()-interval '1 day' from qa_same_children;
insert into fee_invoice_line(school_id,invoice_id,position,label,amount_minor,due_on)
 select school_id,invoice_id,1,'Synthetic installment',1000,today+4 from qa_same_children;
insert into school_module_setting(school_id,module_key,enabled,revision)
 select school_id,'transport',school_label='Cedar',1 from qa_same_children where scope_label='Linked';
-- Compare every seeded authorization and school/learner record, including all
-- guardian fields except the single expected Cedar revoked_at transition.
create function public.qa_same_guardians_snapshot() returns jsonb language sql stable set search_path=pg_catalog,public as $snapshot$
 select jsonb_build_object(
   'schools',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school x),
   'memberships',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_membership x),
   'roles',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_role x),
   'rolePermissions',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.role_permission x),
   'membershipRoles',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.membership_role x),
   'students',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.student x),
   'modules',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_module_setting x),
   'invites',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.school_member_invite x),
   'academic_year',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.academic_year x),
   'academic_term',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.academic_term x),
   'academic_subject',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.academic_subject x),
   'academic_class',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.academic_class x),
   'student_placement',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.student_placement x),
   'class_homework',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.class_homework x),
   'fee_plan',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.fee_plan x),
   'fee_plan_line',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.fee_plan_line x),
   'fee_invoice',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.fee_invoice x),
   'fee_invoice_line',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.fee_invoice_line x),
   'fee_recorded_payment',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.fee_recorded_payment x),
   'fee_recorded_payment_reversal',(select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from public.fee_recorded_payment_reversal x),
   'links',(select jsonb_agg(to_jsonb(x)-'revoked_at' order by school_id,student_id,subject) from public.guardian_relationship x));
$snapshot$;
revoke all on function public.qa_same_guardians_snapshot() from public,edu_app;
create table public.qa_same_guardians_before as
 select public.qa_same_guardians_snapshot() as contents,registrar,cedar,willow from qa_same_signers;
revoke all on table public.qa_same_guardians_before from public,edu_app;
commit;
