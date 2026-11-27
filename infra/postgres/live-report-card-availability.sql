-- Optional signed V106 availability proof. Fresh local-only disposable PostgreSQL after V106 Flyway.
-- Apply demo-school.sql, then the UNCHANGED live-report-attendance-compare.sql V94 seed (not V94 runtime).
-- This uses its real linked academic controls, but never writes or rereleases its archived report.
-- Seed the same five verified disposable slots, then use the existing test-only
-- scripts/lib/live-admission-homework-learner.py for a sixth verified identity (here a late guardian).
-- Bind late_subject as an owner-only variable, plus all five standard signer subjects. No token vars here.
-- Node 24, loopback only, owned canonical 0700 parent and two fresh 0600 signer JSON files:
--   env -u NODE_OPTIONS -u NODE_DEBUG -u NODE_DEBUG_NATIVE -u NODE_V8_COVERAGE \
--     EDUVERSE_SMOKE_REPORT_AVAILABILITY_PRIOR_FIXTURE="$prior_signers" \
--     EDUVERSE_SMOKE_REPORT_AVAILABILITY_LATE_FIXTURE="$late_signer" \
--     node --test --test-concurrency=1 apps/web/qa-report-card-availability-live/exact-linked-release.test.mjs
-- As migration owner: select public.qa_v106_report_card_availability_audit(); expect 'unchanged'.
-- No email, SMS, push, notification address/provider, general inbox, or external data-path checks.
begin;
do $prior$
begin
 if (select count(*) from school_report_card)<>1
    or (select count(*) from school_report_card_revision)<>1
    or not exists(select 1 from school_report_card_review where card_id='ad940000-0000-4000-8006-000000000001'
        and review_revision=2 and approved_version=1 and released_version=1 and signal_version is null)
    or exists(select 1 from audit_event)
    or exists(select 1 from school_report_release_signal)
    or exists(select 1 from school_report_signal_recipient)
    or exists(select 1 from school_module_setting where module_key='report_availability') then
  raise exception 'Expected untouched V94 archival control on fresh V106';
 end if;
end
$prior$;
create table public.qa_v106_actors(actor text primary key,subject text not null unique);
insert into public.qa_v106_actors values
 ('registrar',(:'registrar_subject')::uuid::text),('approver',(:'reviewer_subject')::uuid::text),
 ('publisher',(:'publisher_subject')::uuid::text),('guardian',(:'guardian_subject')::uuid::text),
 ('learner',(:'student_subject')::uuid::text),('late',(:'late_subject')::uuid::text);
revoke all on table public.qa_v106_actors from public,edu_app;
insert into school_membership(school_id,subject)
 select school.id,a.subject from school cross join public.qa_v106_actors a
 where a.actor='late' and school.id in ('ab100000-0000-4000-8000-000000000001','ab100000-0000-4000-8000-000000000002');
insert into guardian_relationship(school_id,student_id,subject)
 select 'ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8004-000000000002',subject
 from public.qa_v106_actors where actor='late';
insert into role_permission(school_id,role_id,permission)
 values('ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8000-000000000001','students.guardians.manage');
insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad940000-0000-4000-8001-000000000001','ae060000-0000-4000-8002-000000000001',
 'Synthetic V106 exact term','2025-02-01','2025-02-28');

-- Original attendance, class, students, template and archived report are independent controls.
-- The archived report's post-migration seed is never changed; this is not a migration rehearsal.
create function public.qa_v106_protected_rows() returns jsonb language sql stable as $qa$
 select jsonb_build_object(
  'earlier',public.qa_v94_report_compare_baseline()-'guardians',
  'archived_card',(select to_jsonb(c) from school_report_card c where id='ad940000-0000-4000-8006-000000000001'),
  'archived_review',(select to_jsonb(r) from school_report_card_review r where card_id='ad940000-0000-4000-8006-000000000001'),
  'schools',(select jsonb_agg(to_jsonb(s) order by id) from school s),
  'memberships',(select jsonb_agg(to_jsonb(m) order by school_id,subject) from school_membership m),
  'terms',(select jsonb_agg(to_jsonb(t) order by school_id,year_id,id) from academic_term t),
  'attendance',(select jsonb_agg(to_jsonb(m) order by school_id,year_id,class_id,student_id,session_date) from class_attendance m),
  'other_links',(select jsonb_agg(to_jsonb(g) order by school_id,student_id,subject) from guardian_relationship g
    where g.student_id<>'ad940000-0000-4000-8004-000000000001'
       or g.subject not in (select subject from public.qa_v106_actors where actor in ('guardian','late'))),
  'lead_birth',(select to_jsonb(g)-'revoked_at' from guardian_relationship g
    where g.school_id='ab100000-0000-4000-8000-000000000001' and g.student_id='ad940000-0000-4000-8004-000000000001'
      and g.subject=(select subject from public.qa_v106_actors where actor='guardian')),
  'fees',(select count(*) from fee_invoice),
  'payments',(select count(*) from fee_recorded_payment),
  'custody',(select count(*) from admission_document)
 )
$qa$;
revoke all on function public.qa_v106_protected_rows() from public,edu_app;
create table public.qa_v106_before as select public.qa_v106_protected_rows() contents;
revoke all on table public.qa_v106_before from public,edu_app;

create function public.qa_v106_report_card_availability_audit() returns text language sql stable as $qa$
 with r as (
   select (select subject from public.qa_v106_actors where actor='registrar') registrar,
          (select subject from public.qa_v106_actors where actor='approver') approver,
          (select subject from public.qa_v106_actors where actor='publisher') publisher,
          (select subject from public.qa_v106_actors where actor='learner') learner,
          (select subject from public.qa_v106_actors where actor='guardian') guardian,
          (select subject from public.qa_v106_actors where actor='late') late
 ), exact as (
    select c.school_id,c.id card_id,c.student_id,i.id invite_id,
      g.verified_at guardian_link,g.revoked_at,l.verified_at late_link,a.linked_at learner_link
    from school_report_card c
    join school_report_card_review v on (v.school_id,v.card_id)=(c.school_id,c.id)
    cross join r
    join guardian_relationship g on (g.school_id,g.student_id,g.subject)=(c.school_id,c.student_id,r.guardian)
    join guardian_relationship l on (l.school_id,l.student_id,l.subject)=(c.school_id,c.student_id,r.late)
    join student_account a on (a.school_id,a.student_id,a.subject)=(c.school_id,c.student_id,r.learner)
    join school_member_invite i on (i.school_id,i.guardian_student_id,i.redeemed_subject)=(c.school_id,c.student_id,r.late)
    where c.school_id='ab100000-0000-4000-8000-000000000001'
      and c.year_id='ad940000-0000-4000-8001-000000000001' and c.term_id='ae060000-0000-4000-8002-000000000001'
      and c.student_id='ad940000-0000-4000-8004-000000000001' and c.class_id='ad940000-0000-4000-8003-000000000001'
      and c.revision=2 and v.review_revision=6 and v.approved_version=2 and v.released_version=2 and v.signal_version=2
      and g.revoked_at is not null and l.revoked_at is null and a.revoked_at is null and i.revoked_at is null
      and i.redeemed_at is not null and i.email ~ '^synthetic-v103-learner-[a-f0-9]{12}@example[.]test$'
 ), expected_audits as (
   select x.school_id,e.actor_subject,e.action,e.resource_id,e.target_resource_id,e.target_subject
   from exact x cross join r cross join lateral (values
    (r.registrar,'reports.cards.draft-version-created',x.card_id,x.student_id,null::text),
    (r.registrar,'reports.cards.draft-version-created',x.card_id,x.student_id,null),
    (r.approver,'reports.cards.approve',x.card_id,x.student_id,null),
    (r.approver,'reports.cards.approve',x.card_id,x.student_id,null),
    (r.publisher,'reports.cards.release',x.card_id,x.student_id,null),
    (r.publisher,'reports.cards.release',x.card_id,x.student_id,null),
    (r.publisher,'reports.cards.release',x.card_id,x.student_id,null),
    (r.publisher,'reports.cards.withdraw',x.card_id,x.student_id,null),
    (r.registrar,'school.module.report_availability.enabled',x.school_id,null,null),
    (r.registrar,'school.module.report_availability.enabled',x.school_id,null,null),
    (r.registrar,'school.module.report_availability.disabled',x.school_id,null,null),
    (r.registrar,'school.guardian-invite.issued',x.invite_id,null,null),
    (r.late,'school.guardian.linked',x.student_id,null,r.late),
    (r.late,'school.invite.redeemed',x.invite_id,null,r.late),
    (r.registrar,'school.guardian.revoked',x.student_id,null,r.guardian)
   ) e(actor_subject,action,resource_id,target_resource_id,target_subject)
 ), observed_audits as (
   select school_id,actor_subject,action,resource_id,target_resource_id,target_subject from audit_event
 ), expected_audience as (
   select x.school_id,x.card_id,e.version,e.kind,e.subject,e.link_at
   from exact x cross join r cross join lateral (values
     (1::bigint,'LEARNER',r.learner,x.learner_link),(1::bigint,'GUARDIAN',r.guardian,x.guardian_link),
     (2::bigint,'LEARNER',r.learner,x.learner_link),(2::bigint,'GUARDIAN',r.guardian,x.guardian_link),
     (2::bigint,'GUARDIAN',r.late,x.late_link)
   ) e(version,kind,subject,link_at)
 ), observed_audience as (
   select school_id,card_id,report_version,recipient_kind,recipient_subject,link_at from school_report_signal_recipient
 )
 select case when (select contents from public.qa_v106_before)=public.qa_v106_protected_rows()
   and (select count(*) from exact)=1 and (select count(*) from school_report_card)=2
   and (select count(*) from school_report_card_revision)=3
   and (select count(*) from school_report_release_signal)=2
   and exists(select 1 from school_report_release_signal s join exact x on (s.school_id,s.card_id)=(x.school_id,x.card_id)
        where s.report_version=1 and s.opt_in_revision=1 and s.captured_at>=greatest(x.learner_link,x.guardian_link)
          and s.captured_at<x.late_link)
   and exists(select 1 from school_report_release_signal s join exact x on (s.school_id,s.card_id)=(x.school_id,x.card_id)
        where s.report_version=2 and s.opt_in_revision=1 and s.captured_at>=x.late_link and s.captured_at<x.revoked_at)
   and (select count(*) from school_report_card_revision v join exact x on (v.school_id,v.card_id)=(x.school_id,x.card_id)
        where v.signal_eligible and v.template_id='ad940000-0000-4000-8005-000000000001'
          and (v.version,v.snapshot->>'teacherRemarks') in ((1,'Synthetic V106 first report'),(2,'Synthetic V106 second report')))=2
   and not exists ((select * from expected_audience except all select * from observed_audience)
                    union all (select * from observed_audience except all select * from expected_audience))
   and not exists ((select * from expected_audits except all select * from observed_audits)
                    union all (select * from observed_audits except all select * from expected_audits))
   and (select count(*) from audit_event)=15
   and (select count(*) from school_member_invite)=1
   and (select count(*) from school_module_setting)=1
   and exists(select 1 from school_module_setting m join exact x on m.school_id=x.school_id
       where module_key='report_availability' and enabled and revision=3)
   then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v106_report_card_availability_audit() from public,edu_app;
commit;
