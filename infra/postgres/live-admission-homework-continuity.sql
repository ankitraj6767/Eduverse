-- Optional V103 continuation on the same disposable local stack only, with no feature deployment.
-- First run frozen V101 signed bridge + owner audit, then frozen V102 attendance/promotion + owner audit.
-- This fixture verifies V102 before any difference is seeded. Do not rerun earlier proofs afterward.
-- Create a distinct verified learner in the same local disposable test realm via
--   learner_subject=$(python scripts/lib/live-admission-homework-learner.py "$learner_signers")
-- Pass learner_subject to this SQL as an owner-only prepared runner variable, never expose bearer material.
-- Then use trusted Node 24 and the same fresh legacy signer file plus the new private learner signer file:
--   env -u NODE_OPTIONS -u NODE_DEBUG -u NODE_DEBUG_NATIVE -u NODE_V8_COVERAGE \
--     EDUVERSE_SMOKE_ADMISSION_HOMEWORK_PRIOR_FIXTURE="$prior_signers" \
--     EDUVERSE_SMOKE_ADMISSION_HOMEWORK_LEARNER_FIXTURE="$learner_signers" \
--     node --test --test-concurrency=1 apps/web/qa-admission-homework-continuity-live/retained-source.test.mjs
-- Owner verifies SELECT public.qa_v103_admission_homework_continuity_audit(); expect 'unchanged'.
-- This is a retained source-class assignment checked AFTER promotion and before due date, not evidence
-- of active source enrollment or the full Scenario B sequence. No messages, payments or providers.
begin;
do $prior$
begin
 if public.qa_v102_admission_invoice_continuity_audit() is distinct from 'unchanged'
    or exists(select 1 from class_homework)
    or exists(select 1 from homework_submission)
    or exists(select 1 from student_account) then
  raise exception 'Complete the exact V102 continuation and owner audit before this isolated phase';
 end if;
 if (clock_timestamp() at time zone 'Asia/Kolkata')::date>date '2027-09-25'
    or (select timezone from school where id='ab100000-0000-4000-8000-000000000001')<>'Asia/Kolkata' then
  raise exception 'Expected the original disposable timezone and still-open synthetic due date';
 end if;
end
$prior$;

create table public.qa_v103_actors(actor text primary key,subject text not null unique);
insert into public.qa_v103_actors
 select actor,subject from public.qa_v101_actors;
insert into public.qa_v103_actors values ('learner',(:'learner_subject')::uuid::text);
revoke all on table public.qa_v103_actors from public,edu_app;
do $net_new$
begin
 if (select count(*) from public.qa_v103_actors)<>6
    or exists(select 1 from school_membership m where m.subject=(select subject from public.qa_v103_actors where actor='learner'))
    or exists(select 1 from school_member_invite i where i.redeemed_subject=(select subject from public.qa_v103_actors where actor='learner'))
 then raise exception 'Six distinct subjects with a net-new learner outside the school required'; end if;
end
$net_new$;

create temporary table qa_v103_roles(id uuid,label text,actor text,permissions text[]) on commit drop;
insert into qa_v103_roles values
 ('ae030000-0000-4000-8010-000000000001','Synthetic V103 student-account authority','registrar',
    array['students.accounts.manage']),
 ('ae030000-0000-4000-8010-000000000002','Synthetic V103 scoped homework authority','decision',
    array['academics.assignments.manage','academics.submissions.read']);
insert into school_role(school_id,id,label)
 select 'ab100000-0000-4000-8000-000000000001',id,label from qa_v103_roles;
insert into membership_role(school_id,subject,role_id)
 select 'ab100000-0000-4000-8000-000000000001',a.subject,r.id from qa_v103_roles r join public.qa_v103_actors a using(actor);
insert into role_permission(school_id,role_id,permission)
 select 'ab100000-0000-4000-8000-000000000001',id,p from qa_v103_roles cross join lateral unnest(permissions) u(p);
insert into academic_term(school_id,year_id,id,label,starts_on,ends_on)
 values('ab100000-0000-4000-8000-000000000001','ae010000-0000-4000-8001-000000000001',
 'ae030000-0000-4000-8001-000000000001','Synthetic retained-source period','2027-01-01','2027-12-31');
insert into academic_subject(school_id,year_id,id,code,label)
 values('ab100000-0000-4000-8000-000000000001','ae010000-0000-4000-8001-000000000001',
 'ae030000-0000-4000-8002-000000000001','QA103','Synthetic retained-source subject');

-- Valid linked learner as a negative control only. Existing V101 'wrong' fixture
-- keeps its guardian/invoice controls and has an unrelated exact class for this check.
-- The subject has no target qualification; no target invite/link/homework is preseeded.
insert into student_placement(school_id,year_id,student_id,class_id)
 values('ab100000-0000-4000-8000-000000000001','ae010000-0000-4000-8001-000000000001',
 'ae010000-0000-4000-8003-000000000001','ae020000-0000-4000-8002-000000000002');
insert into student_account(school_id,student_id,subject)
 select 'ab100000-0000-4000-8000-000000000001','ae010000-0000-4000-8003-000000000001',subject
 from public.qa_v103_actors where actor='wrong';

create function public.qa_v103_protected_rows() returns jsonb language sql stable as $qa$
 select jsonb_build_object(
  'prior_controls_except_new_member',public.qa_v101_controls()-'memberships',
  'prior_case_and_source',public.qa_v102_protected_rows()-'prior_controls'-'memberships'-'invites',
  'members', (select jsonb_agg(to_jsonb(m) order by m.school_id,m.subject) from school_membership m
    where not exists(select 1 from public.qa_v102_identity x join public.qa_v103_actors a on a.actor='learner'
        where m.school_id=x.school_id and m.subject=a.subject)),
  'original_invites', (select jsonb_agg(to_jsonb(r) order by r.school_id,r.id) from school_member_invite r
    where not exists(select 1 from public.qa_v102_identity x join public.qa_v103_actors a on a.actor='learner'
      where r.school_id=x.school_id and r.student_account_student_id=x.student_id and r.redeemed_subject=a.subject)),
  'original_accounts', (select jsonb_agg(to_jsonb(r) order by r.school_id,r.student_id) from student_account r
    where not exists(select 1 from public.qa_v102_identity x join public.qa_v103_actors a on a.actor='learner'
      where r.school_id=x.school_id and r.student_id=x.student_id and r.subject=a.subject)),
  'academic_controls', (select jsonb_agg(to_jsonb(t) order by school_id,year_id,id) from academic_term t),
  'subject_controls', (select jsonb_agg(to_jsonb(t) order by school_id,year_id,id) from academic_subject t),
  'all_retained_placements', (select jsonb_agg(to_jsonb(t) order by school_id,year_id,student_id) from student_placement t),
  'attendance', (select jsonb_agg(to_jsonb(t) order by school_id,year_id,class_id,session_date,student_id) from class_attendance t),
  'promotions', (select jsonb_agg(to_jsonb(t) order by school_id,source_year_id,student_id) from student_promotion t)
 )
$qa$;
revoke all on function public.qa_v103_protected_rows() from public,edu_app;
create table public.qa_v103_before as select public.qa_v103_protected_rows() contents;
create table public.qa_v103_audits_before as select * from audit_event;
revoke all on table public.qa_v103_before,public.qa_v103_audits_before from public,edu_app;

create function public.qa_v103_admission_homework_continuity_audit() returns text language sql stable as $qa$
 with r as (
   select (select subject from public.qa_v103_actors where actor='registrar') registrar,
          (select subject from public.qa_v103_actors where actor='decision') teacher,
          (select subject from public.qa_v103_actors where actor='learner') learner
 ), exact as (
   select x.school_id,x.student_id,i.id invite_id,h.id homework_id,h.class_id
   from public.qa_v102_identity x cross join r
   join school_member_invite i on i.school_id=x.school_id and i.student_account_student_id=x.student_id
      and i.redeemed_subject=r.learner and i.redeemed_at is not null and i.revoked_at is null
      and i.guardian_student_id is null and i.bootstrap_owner_role_id is null
      and i.email ~ '^synthetic-v103-learner-[a-f0-9]{12}@example[.]test$'
   join school_membership m on m.school_id=x.school_id and m.subject=r.learner and m.active
   join student_account a on a.school_id=x.school_id and a.student_id=x.student_id and a.subject=r.learner and a.revoked_at is null
   join student_placement p on p.school_id=x.school_id and p.student_id=x.student_id
     and p.year_id='ae010000-0000-4000-8001-000000000001' and p.class_id='ae010000-0000-4000-8002-000000000001'
   join class_homework h on (h.school_id,h.year_id,h.class_id)=(p.school_id,p.year_id,p.class_id)
     and h.term_id='ae030000-0000-4000-8001-000000000001' and h.subject_id='ae030000-0000-4000-8002-000000000001'
     and h.published and h.revision=1 and h.due_on=date '2027-09-25'
     and h.title='Synthetic V103 retained-source homework' and h.instructions='Synthetic source-class exercise.'
   join homework_submission s on s.school_id=x.school_id and s.student_id=x.student_id and s.homework_id=h.id
     and s.revision=1 and s.answer='Synthetic linked learner answer.'
   where not exists(select 1 from membership_role g where g.school_id=x.school_id and g.subject=r.learner)
 ), expected as (
   select x.school_id,e.actor_subject,e.action,e.resource_id,e.target_resource_id,e.target_subject
   from exact x cross join r cross join lateral (values
      (r.registrar,'school.student-account.invite-issued',x.invite_id,null::uuid,null::text),
      (r.learner,'school.student-account.linked',x.student_id,null,r.learner),
      (r.learner,'school.invite.redeemed',x.invite_id,null,r.learner),
      (r.teacher,'academic.homework.created',x.homework_id,x.class_id,null),
      (r.teacher,'academic.homework.published',x.homework_id,x.class_id,null),
      (r.learner,'academic.homework.submitted',x.homework_id,x.student_id,null)
   ) e(actor_subject,action,resource_id,target_resource_id,target_subject)
 ), added as (
   select school_id,actor_subject,action,resource_id,target_resource_id,target_subject
   from audit_event a where not exists(select 1 from public.qa_v103_audits_before b where a.id=b.id)
 )
 select case when
       (select count(*) from exact)=1
   and (select count(*) from class_homework)=1
   and (select count(*) from homework_submission)=1
   and (select count(*) from public.qa_v103_audits_before)=16
   and (select count(*) from audit_event)=22
   and not exists(select * from public.qa_v103_audits_before except all select * from audit_event)
   and not exists((select * from expected except all select * from added)
                union all (select * from added except all select * from expected))
   and (select contents from public.qa_v103_before)=public.qa_v103_protected_rows()
   then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v103_admission_homework_continuity_audit() from public,edu_app;
commit;
