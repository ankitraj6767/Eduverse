-- Optional V73+ exact Teacher Cover proof: fresh disposable PostgreSQL only after demo-school.sql.
-- Bind registrar_subject, reviewer_subject, publisher_subject, guardian_subject, student_subject
-- in order from live-report-card-fixtures.py. The last token slots represent staff, not family.
--   EDUVERSE_SMOKE_TEACHER_COVER_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-teacher-cover-live/selected-occurrence.test.mjs
-- Then select public.qa_v73_teacher_cover_audit() on the same disposable migration owner connection.
-- Expect 'unchanged'. All periods are synthetic; no cover profiles, grants to academic writes, or substitutions seeded for cover teachers.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject');
create temporary table qa_cover_roles(role_id uuid,label varchar(100),subject varchar(255),permissions text[]) on commit drop;
insert into qa_cover_roles values
 ('ad730000-0000-4000-8000-000000000001','Synthetic cover scheduler', :'registrar_subject',
  array['schools.modules.manage','academics.manage','academics.read','timetable_substitutions.read','timetable_substitutions.draft','timetable_substitutions.publish']),
 ('ad730000-0000-4000-8000-000000000002','Synthetic independent cover publisher', :'reviewer_subject',
  array['timetable_substitutions.read','timetable_substitutions.publish']),
 ('ad730000-0000-4000-8000-000000000003','Synthetic exact own cover teacher', :'publisher_subject',
  array['timetable_substitutions.cover']),
 ('ad730000-0000-4000-8000-000000000004','Synthetic coverage volunteer outside class', :'guardian_subject',
  array['timetable_substitutions.cover']),
 ('ad730000-0000-4000-8000-000000000005','Synthetic original timetable teacher', :'student_subject',
  array['timetable_substitutions.cover']);
insert into school_role(school_id,id,label)
select m.school_id,f.role_id,f.label from qa_cover_roles f join school_membership m on m.subject=f.subject;
insert into role_permission(school_id,role_id,permission)
select r.school_id,r.id,x.permission from qa_cover_roles f join school_role r on r.id=f.role_id
cross join lateral unnest(f.permissions) as x(permission);
insert into membership_role(school_id,subject,role_id)
select r.school_id,f.subject,r.id from qa_cover_roles f join school_role r on r.id=f.role_id;
insert into academic_year(school_id,id,label,starts_on,ends_on)
 values ('ab100000-0000-4000-8000-000000000001','ad731000-0000-4000-8000-000000000001','Synthetic cover year',current_date-80,current_date+80);
insert into academic_term(school_id,year_id,id,label,starts_on,ends_on)
 values ('ab100000-0000-4000-8000-000000000001','ad731000-0000-4000-8000-000000000001','ad732000-0000-4000-8000-000000000001',
 'Synthetic cover term',current_date-60,current_date+60);
insert into academic_subject(school_id,year_id,id,code,label)
 values ('ab100000-0000-4000-8000-000000000001','ad731000-0000-4000-8000-000000000001','ad733000-0000-4000-8000-000000000001','QA-COVER',
 'Synthetic cover subject');
insert into academic_class(school_id,year_id,id,label,section)
select 'ab100000-0000-4000-8000-000000000001','ad731000-0000-4000-8000-000000000001',v.id,v.label,v.section
from (values
 ('ad734000-0000-4000-8000-000000000001'::uuid,'Synthetic Primary Class','A'),
 ('ad734000-0000-4000-8000-000000000002'::uuid,'Synthetic Overlapping Class','B'),
 ('ad734000-0000-4000-8000-000000000003'::uuid,'Synthetic Base Write Class','C'),
 ('ad734000-0000-4000-8000-000000000004'::uuid,'Synthetic Unrelated Class','D')
) v(id,label,section);
insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance)
select 'ab100000-0000-4000-8000-000000000001','ad731000-0000-4000-8000-000000000001',v.cls,v.actor,false from (values
 ('ad734000-0000-4000-8000-000000000001'::uuid,:'student_subject'),
 ('ad734000-0000-4000-8000-000000000001'::uuid,:'publisher_subject'),
 ('ad734000-0000-4000-8000-000000000002'::uuid,:'reviewer_subject'),
 ('ad734000-0000-4000-8000-000000000002'::uuid,:'publisher_subject'),
 ('ad734000-0000-4000-8000-000000000003'::uuid,:'publisher_subject')
) v(cls,actor);
insert into class_timetable_period(school_id,year_id,class_id,term_id,id,subject_id,teacher_subject,weekday,starts_minute,ends_minute)
select 'ab100000-0000-4000-8000-000000000001','ad731000-0000-4000-8000-000000000001',v.cls,'ad732000-0000-4000-8000-000000000001',
 v.id,'ad733000-0000-4000-8000-000000000001',v.actor,2,v.start_min,v.end_min
from (values
 ('ad734000-0000-4000-8000-000000000001'::uuid,'ad735000-0000-4000-8000-000000000001'::uuid,:'student_subject',600,660),
 ('ad734000-0000-4000-8000-000000000002'::uuid,'ad735000-0000-4000-8000-000000000002'::uuid,:'reviewer_subject',630,690),
 ('ad734000-0000-4000-8000-000000000001'::uuid,'ad735000-0000-4000-8000-000000000003'::uuid,:'student_subject',660,720)
) v(cls,id,actor,start_min,end_min);

-- Protect all base row contents, not just the public timetable projection.
create table public.qa_v73_base_snapshot as
 select jsonb_agg(to_jsonb(p) order by school_id,id) rows from class_timetable_period p;
revoke all on table public.qa_v73_base_snapshot from public, edu_app;
create function public.qa_v73_teacher_cover_audit() returns text language sql stable as $qa$
 with cover as (select * from school_teacher_substitution),
 actions as (select action,count(*) n from audit_event where action like 'timetable.substitution.%' group by action)
 select case when (select rows from public.qa_v73_base_snapshot)=(select jsonb_agg(to_jsonb(p) order by school_id,id) from class_timetable_period p)
   and (select count(*) from cover)=3
   and (select count(distinct cover_on) from cover)=1
   and exists(select 1 from cover where period_id='ad735000-0000-4000-8000-000000000001' and state='CANCELLED'
             and revision=2 and author_subject<>publisher_subject)
   and exists(select 1 from cover where period_id='ad735000-0000-4000-8000-000000000002' and state='CANCELLED'
             and revision=1 and publisher_subject is null)
   and exists(select 1 from cover where period_id='ad735000-0000-4000-8000-000000000003' and state='ASSIGNED'
             and revision=1 and author_subject<>publisher_subject)
   and (select count(*) from actions)=3
   and not exists(select 1 from actions where n<>case when action='timetable.substitution.drafted' then 3 else 2 end)
   and not exists(select 1 from audit_event where action='academic.timetable.period-created' or action like 'academic.attendance.%' or action like 'exams.marks.%')
   then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v73_teacher_cover_audit() from public, edu_app;
commit;
