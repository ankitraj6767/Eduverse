-- V84+ signed class agenda acceptance; fresh isolated disposable local PostgreSQL only.
-- Apply after demo-school.sql, binding the five signed live-report-card-fixtures.py actors.
--   EDUVERSE_SMOKE_CLASS_AGENDA_FIXTURE="$tokens" node --test --test-concurrency=1 apps/web/qa-class-agenda-live/independent-sources.test.mjs
-- Then select public.qa_v84_class_agenda_audit() as disposable owner; expect 'unchanged'.
begin;
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001', :'reviewer_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'publisher_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'guardian_subject'),
 ('ab100000-0000-4000-8000-000000000001', :'student_subject'),
 ('ab100000-0000-4000-8000-000000000002', :'registrar_subject');
create temporary table qa_agenda_roles(role_id uuid,label varchar(100),subject varchar(255),permissions text[]) on commit drop;
insert into qa_agenda_roles values
 ('ad840000-0000-4000-8000-000000000001','Synthetic Source and Module Manager', :'registrar_subject',
   array['schools.modules.manage','academics.read','calendar.manage','exams.manage']),
 ('ad840000-0000-4000-8000-000000000002','Synthetic Calendar-only Reader', :'reviewer_subject',
   array['academics.read','calendar.read']),
 ('ad840000-0000-4000-8000-000000000003','Synthetic Exams-only Reader', :'publisher_subject',
   array['academics.read','exams.read']),
 ('ad840000-0000-4000-8000-000000000004','Synthetic Academic-only Reader', :'guardian_subject',array['academics.read']),
 ('ad840000-0000-4000-8000-000000000005','Synthetic Assigned Teacher Without Academic Read', :'student_subject',
   array['calendar.read','exams.read']);
insert into school_role(school_id,id,label)
select m.school_id,f.role_id,f.label from qa_agenda_roles f join school_membership m on m.subject=f.subject;
insert into role_permission(school_id,role_id,permission)
select r.school_id,r.id,p.permission from school_role r join qa_agenda_roles f on r.id=f.role_id
cross join lateral unnest(f.permissions) p(permission);
insert into membership_role(school_id,subject,role_id)
select r.school_id,f.subject,r.id from school_role r join qa_agenda_roles f on r.id=f.role_id;

insert into academic_year(school_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8001-000000000001','QA Target Year','2025-01-01','2025-12-31'),
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8001-000000000002','QA Other Year','2025-01-01','2025-12-31'),
 ('ab100000-0000-4000-8000-000000000002','ad840000-0000-4000-8001-000000000003','QA Foreign Year','2025-01-01','2025-12-31');
insert into academic_class(school_id,year_id,id,label,section) values
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8001-000000000001','ad840000-0000-4000-8002-000000000001','QA Target Class','A'),
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8001-000000000001','ad840000-0000-4000-8002-000000000002','QA Sibling Class','B'),
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8001-000000000002','ad840000-0000-4000-8002-000000000003','QA Other Year Class','C'),
 ('ab100000-0000-4000-8000-000000000002','ad840000-0000-4000-8001-000000000003','ad840000-0000-4000-8002-000000000004','QA Foreign Class','D');
insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8001-000000000001','ad840000-0000-4000-8003-000000000001','QA Target Term','2025-01-01','2025-06-30'),
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8001-000000000002','ad840000-0000-4000-8003-000000000002','QA Other Term','2025-01-01','2025-06-30'),
 ('ab100000-0000-4000-8000-000000000002','ad840000-0000-4000-8001-000000000003','ad840000-0000-4000-8003-000000000003','QA Foreign Term','2025-01-01','2025-06-30');
insert into academic_subject(school_id,year_id,id,code,label) values
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8001-000000000001','ad840000-0000-4000-8004-000000000001','QA-TARGET','QA Target Subject'),
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8001-000000000002','ad840000-0000-4000-8004-000000000002','QA-OTHER','QA Other Subject'),
 ('ab100000-0000-4000-8000-000000000002','ad840000-0000-4000-8001-000000000003','ad840000-0000-4000-8004-000000000003','QA-FOREIGN','QA Foreign Subject');
insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8001-000000000001','ad840000-0000-4000-8002-000000000001', :'student_subject',false);

-- Exact same title and UUID across source types, plus sibling/year/tenant and nonpublished controls.
insert into school_calendar_event(school_id,id,year_id,class_id,title,event_kind,starts_on,ends_on,state,revision) values
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8005-000000000001','ad840000-0000-4000-8001-000000000001',null,
   'QA Shared Agenda Title','EVENT','2025-03-08','2025-03-11','PUBLISHED',1),
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8005-000000000002','ad840000-0000-4000-8001-000000000001',
   'ad840000-0000-4000-8002-000000000001','QA Exact Closure','CLOSURE','2025-03-10','2025-03-10','PUBLISHED',1),
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8005-000000000003','ad840000-0000-4000-8001-000000000001',
   'ad840000-0000-4000-8002-000000000001','QA Exact Event','EVENT','2025-03-12','2025-03-14','PUBLISHED',1),
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8005-000000000004','ad840000-0000-4000-8001-000000000001',
   'ad840000-0000-4000-8002-000000000001','QA Hidden Draft','EVENT','2025-03-10','2025-03-10','DRAFT',0),
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8005-000000000005','ad840000-0000-4000-8001-000000000001',
   'ad840000-0000-4000-8002-000000000001','QA Hidden Cancelled','EVENT','2025-03-10','2025-03-10','CANCELLED',2),
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8005-000000000006','ad840000-0000-4000-8001-000000000001',
   'ad840000-0000-4000-8002-000000000002','QA Sibling Event','EVENT','2025-03-11','2025-03-11','PUBLISHED',1),
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8005-000000000007','ad840000-0000-4000-8001-000000000002',null,
   'QA Other Year Event','EVENT','2025-03-10','2025-03-12','PUBLISHED',1),
 ('ab100000-0000-4000-8000-000000000002','ad840000-0000-4000-8005-000000000001','ad840000-0000-4000-8001-000000000003',null,
   'QA Willow Event','EVENT','2025-03-10','2025-03-10','PUBLISHED',1);

insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute,room,room_key,state,revision) values
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8001-000000000001','ad840000-0000-4000-8003-000000000001',
  'ad840000-0000-4000-8002-000000000001','ad840000-0000-4000-8004-000000000001','ad840000-0000-4000-8005-000000000001',
  'QA Shared Agenda Title','2025-03-11',540,600,'QA Internal Room Cedar','qa internal room cedar','PUBLISHED',1),
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8001-000000000001','ad840000-0000-4000-8003-000000000001',
  'ad840000-0000-4000-8002-000000000001','ad840000-0000-4000-8004-000000000001','ad840000-0000-4000-8005-000000000009',
  'QA Other Exact Exam','2025-03-11',510,535,null,null,'PUBLISHED',1),
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8001-000000000001','ad840000-0000-4000-8003-000000000001',
  'ad840000-0000-4000-8002-000000000001','ad840000-0000-4000-8004-000000000001','ad840000-0000-4000-8005-000000000010',
  'QA Hidden Exam Draft','2025-03-11',600,620,null,null,'DRAFT',0),
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8001-000000000001','ad840000-0000-4000-8003-000000000001',
  'ad840000-0000-4000-8002-000000000001','ad840000-0000-4000-8004-000000000001','ad840000-0000-4000-8005-000000000011',
  'QA Hidden Exam Cancelled','2025-03-11',600,620,null,null,'CANCELLED',2),
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8001-000000000001','ad840000-0000-4000-8003-000000000001',
  'ad840000-0000-4000-8002-000000000002','ad840000-0000-4000-8004-000000000001','ad840000-0000-4000-8005-000000000012',
  'QA Sibling Exam','2025-03-11',600,620,null,null,'PUBLISHED',1),
 ('ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8001-000000000002','ad840000-0000-4000-8003-000000000002',
  'ad840000-0000-4000-8002-000000000003','ad840000-0000-4000-8004-000000000002','ad840000-0000-4000-8005-000000000013',
  'QA Other Year Exam','2025-03-11',600,620,null,null,'PUBLISHED',1),
 ('ab100000-0000-4000-8000-000000000002','ad840000-0000-4000-8001-000000000003','ad840000-0000-4000-8003-000000000003',
  'ad840000-0000-4000-8002-000000000004','ad840000-0000-4000-8004-000000000003','ad840000-0000-4000-8005-000000000001',
  'QA Willow Exam','2025-03-12',820,870,'QA Internal Room Willow','qa internal room willow','PUBLISHED',1);

-- Separate date with exactly 51 authorized rows in each source, same date/time tie ordering.
insert into school_calendar_event(school_id,year_id,class_id,id,title,event_kind,starts_on,ends_on,state,revision)
select 'ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8001-000000000001','ad840000-0000-4000-8002-000000000001',
 ('ad840000-0000-4000-8006-'||lpad(n::text,12,'0'))::uuid,'QA Calendar Bound '||n,'EVENT','2025-03-19','2025-03-19','PUBLISHED',1
from generate_series(1,51) n;
insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute,state,revision)
select 'ab100000-0000-4000-8000-000000000001','ad840000-0000-4000-8001-000000000001','ad840000-0000-4000-8003-000000000001',
 'ad840000-0000-4000-8002-000000000001','ad840000-0000-4000-8004-000000000001',('ad840000-0000-4000-8007-'||lpad(n::text,12,'0'))::uuid,
 'QA Exam Bound '||n,'2025-03-19',600,630,'PUBLISHED',1
from generate_series(1,51) n;

create table public.qa_v84_agenda_source_baseline as
select 'calendar' source, jsonb_agg(to_jsonb(e) order by e.school_id,e.id) contents from school_calendar_event e
union all select 'exams',jsonb_agg(to_jsonb(e) order by e.school_id,e.id) from exam_session e;
revoke all on table public.qa_v84_agenda_source_baseline from public,edu_app;

create function public.qa_v84_class_agenda_audit() returns text language sql stable as $qa$
 with current_sources as (
  select 'calendar' source, jsonb_agg(to_jsonb(e) order by e.school_id,e.id) contents from school_calendar_event e
  union all select 'exams',jsonb_agg(to_jsonb(e) order by e.school_id,e.id) from exam_session e
 ), expected_actions(action) as (values ('school.module.calendar.disabled'),('school.module.calendar.enabled'),
                                        ('school.module.exams.disabled'),('school.module.exams.enabled'))
 select case when not exists(select source,contents from public.qa_v84_agenda_source_baseline except select source,contents from current_sources)
  and (select count(*) from school_calendar_event)=59 and (select count(*) from exam_session)=58
  and (select count(*) from audit_event)=4
  and not exists(select 1 from expected_actions e where (select count(*) from audit_event a
     join membership_role m on (a.school_id,a.actor_subject)=(m.school_id,m.subject)
     where a.action=e.action and a.school_id='ab100000-0000-4000-8000-000000000001'
       and m.role_id='ad840000-0000-4000-8000-000000000001' and a.resource_id=a.school_id
       and a.target_resource_id is null and a.target_subject is null)<>1)
  and (select count(*) from school_module_setting where school_id='ab100000-0000-4000-8000-000000000001'
    and module_key in ('calendar','exams') and enabled and revision=2)=2
  and not exists(select 1 from student) and not exists(select 1 from student_placement)
  then 'unchanged' else 'unexpected change' end
$qa$;
revoke all on function public.qa_v84_class_agenda_audit() from public,edu_app;
commit;
