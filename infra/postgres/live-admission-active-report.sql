-- Optional active original-class branch; only the disposable, signed V101 stack.
-- Must follow actual V101 signed tests and owner 'unchanged', before any V102.
-- Execute as edu_migrate via psql -X -v ON_ERROR_STOP=1
--   -v active_report_local_day=YYYY-MM-DD < this file.
-- The helper resolves the same genuine Asia/Kolkata day in Node. No provider
-- or product configuration changes; the existing V102–V104 mode is separate.
begin;
set local search_path = pg_catalog, public;

-- Parsed with psql's quoted literal substitution, not dynamic SQL. Keep the
-- raw value for the canonical date check; timezone comes from the exact school.
create temporary table qa_active_report_day(day_text text not null) on commit drop;
insert into pg_temp.qa_active_report_day values (:'active_report_local_day');

do $basis$
declare
    school_id_fixture constant uuid := 'ab100000-0000-4000-8000-000000000001';
    year_id_fixture constant uuid := 'ae010000-0000-4000-8001-000000000001';
    class_id_fixture constant uuid := 'ae010000-0000-4000-8002-000000000001';
    reviewed_text text;
    reviewed_day date;
    source_zone text;
begin
    if current_user <> 'edu_migrate' or session_user <> 'edu_migrate'
       or current_database() <> 'eduverse' then
        raise exception 'Active report setup requires the disposable migration owner session';
    end if;
    if to_regclass('public.qa_v102_identity') is not null
       or to_regprocedure('public.qa_v103_admission_homework_continuity_audit()') is not null
       or to_regprocedure('public.qa_v104_admission_exam_report_continuity_audit()') is not null
       or to_regprocedure('public.qa_v101_admission_invoice_bridge_audit()') is null then
        raise exception 'Active report setup is only the distinct post-V101 branch';
    end if;
    if public.qa_v101_admission_invoice_bridge_audit() is distinct from 'unchanged'
       or (select array_agg(actor order by actor) from public.qa_v101_actors)
         is distinct from array['decision','finance','guardian','registrar','wrong']
       or (select count(*) from public.school_membership m join public.qa_v101_actors a using(subject)
           where m.school_id=school_id_fixture and m.active and a.actor in ('decision','finance','guardian','registrar'))<>4 then
        raise exception 'Complete authentic V101 and unchanged owner audit with the exact original actors first';
    end if;

    select s.timezone into source_zone from public.school s
      where s.id=school_id_fixture and s.active and s.public_enabled
        and s.slug='cedar-school' and s.timezone='Asia/Kolkata';
    if source_zone is null
       or not exists (select 1 from public.academic_year y where y.school_id=school_id_fixture
          and y.id=year_id_fixture and y.label='QA V101 Billing Year'
          and y.starts_on=date '2027-01-01' and y.ends_on=date '2027-12-31')
       or not exists (select 1 from public.academic_class c where c.school_id=school_id_fixture
          and c.year_id=year_id_fixture and c.id=class_id_fixture
          and c.label='QA V101 Receiving Class' and c.section='A')
       or not exists (select 1 from public.school_module_catalog
          where module_key='exams' and default_enabled)
       or not exists (select 1 from public.school_module_catalog
          where module_key='report_availability' and not default_enabled)
       or exists (select 1 from public.school_module_setting
          where school_id=school_id_fixture and module_key in ('exams','report_availability')) then
        raise exception 'Active report setup requires exact original school, class, year and unchanged module defaults';
    end if;

    select day_text into strict reviewed_text from pg_temp.qa_active_report_day;
    if reviewed_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
        raise exception 'Active report setup requires a canonical reviewed school-local date';
    end if;
    reviewed_day := reviewed_text::date;
    if reviewed_day is distinct from (clock_timestamp() at time zone source_zone)::date
       or reviewed_day not between date '2026-11-20' and date '2027-09-25' then
        raise exception 'Active report setup requires the genuine current school-local day in the V101 fixture window';
    end if;

    if exists (select 1 from public.academic_term)
       or exists (select 1 from public.academic_subject)
       or exists (select 1 from public.class_staff)
       or exists (select 1 from public.class_attendance)
       or exists (select 1 from public.student_promotion)
       or exists (select 1 from public.exam_session)
       or exists (select 1 from public.exam_mark_policy)
       or exists (select 1 from public.exam_mark)
       or exists (select 1 from public.exam_mark_version)
       or exists (select 1 from public.exam_mark_delivery)
       or exists (select 1 from public.exam_grading_scale)
       or exists (select 1 from public.report_card_template)
       or exists (select 1 from public.report_card_template_section)
       or exists (select 1 from public.school_report_card)
       or exists (select 1 from public.school_report_card_revision)
       or exists (select 1 from public.school_report_card_review)
       or exists (select 1 from public.school_report_attendance_evidence)
       or exists (select 1 from public.school_report_release_signal)
       or exists (select 1 from public.school_report_signal_recipient) then
        raise exception 'Active report setup requires untouched class and academic evidence';
    end if;

    -- Never rewrite trusted application, placement, invoice or audit clocks.
    -- Existing year date is preserved once the genuine current day is in it.
    if reviewed_day<date '2027-01-01' then
        update public.academic_year set starts_on=reviewed_day
        where school_id=school_id_fixture and id=year_id_fixture
          and starts_on=date '2027-01-01' and ends_on=date '2027-12-31';
        if not found then raise exception 'Original synthetic year changed at setup'; end if;
    end if;

    insert into public.academic_term(school_id,year_id,id,label,starts_on,ends_on)
      values (school_id_fixture,year_id_fixture,'ae0b0000-0000-4000-8001-000000000001',
        'Synthetic active source term',reviewed_day,reviewed_day);
    insert into public.academic_subject(school_id,year_id,id,code,label)
      values(school_id_fixture,year_id_fixture,'ae0b0000-0000-4000-8002-000000000001',
        'ACTIVE_REPORT','Synthetic active-source subject');
end
$basis$;

create temporary table qa_active_report_roles(
    id uuid primary key, label text not null, actor text not null unique, permissions text[] not null
) on commit drop;
insert into pg_temp.qa_active_report_roles values
 ('ae0b0000-0000-4000-8010-000000000001','Synthetic active exam scheduler and reviewer','registrar',
   array['exams.manage','exams.marks.approve','reports.cards.template','reports.cards.approve']),
 ('ae0b0000-0000-4000-8010-000000000002','Synthetic active assigned mark and report author','decision',
   array['exams.marks.enter','reports.cards.draft']),
 ('ae0b0000-0000-4000-8010-000000000003','Synthetic active original-class publisher','finance',
   array['exams.marks.publish','reports.cards.publish']);
insert into public.school_role(school_id,id,label)
 select 'ab100000-0000-4000-8000-000000000001',id,label from pg_temp.qa_active_report_roles;
insert into public.role_permission(school_id,role_id,permission)
 select 'ab100000-0000-4000-8000-000000000001',id,p
 from pg_temp.qa_active_report_roles cross join lateral unnest(permissions) u(p);
insert into public.membership_role(school_id,subject,role_id)
 select 'ab100000-0000-4000-8000-000000000001',a.subject,r.id
 from pg_temp.qa_active_report_roles r join public.qa_v101_actors a using(actor);
insert into public.class_staff(school_id,year_id,class_id,subject,can_mark_attendance)
 select 'ab100000-0000-4000-8000-000000000001','ae010000-0000-4000-8001-000000000001',
   'ae010000-0000-4000-8002-000000000001',subject,false
 from public.qa_v101_actors where actor in ('decision','finance');

-- Recheck readiness before commit; no report/signed acceptance is implied.
-- Emits nothing with psql -qAt and persists no extra actor or audit table.
do $ready$
begin
    if (select count(*) from public.membership_role m
       join pg_temp.qa_active_report_roles r on m.role_id=r.id
       join public.qa_v101_actors a on (a.actor,a.subject)=(r.actor,m.subject)
       where m.school_id='ab100000-0000-4000-8000-000000000001')<>3
       or (select count(*) from public.role_permission p
           join pg_temp.qa_active_report_roles r on p.role_id=r.id and p.permission=any(r.permissions)
           where p.school_id='ab100000-0000-4000-8000-000000000001')<>8
       or (select count(*) from public.class_staff c join public.qa_v101_actors a using(subject)
          where (c.school_id,c.year_id,c.class_id)=('ab100000-0000-4000-8000-000000000001'::uuid,
            'ae010000-0000-4000-8001-000000000001'::uuid,'ae010000-0000-4000-8002-000000000001'::uuid)
            and not c.can_mark_attendance and a.actor in ('decision','finance'))<>2 then
        raise exception 'Active report setup could not verify the exact distinct scoped fixture roles';
    end if;
end
$ready$;
commit;
