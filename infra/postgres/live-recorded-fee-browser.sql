-- Fresh owner-only synthetic internal receipt browser fixture, no real money or providers.
\echo QA_RECORDED_FEE_FIXTURE_PHASE=fresh
begin;
do $qa$
begin
 if exists(select 1 from school) or exists(select 1 from fee_invoice) or exists(select 1 from fee_recorded_payment) then
  raise exception 'Expected fresh disposable recorded fee database';
 end if;
end $qa$;
\echo QA_RECORDED_FEE_FIXTURE_PHASE=school
insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values
 ('ab100000-0000-4000-8000-000000000001','cedar-school','Cedar School','#164E63','Asia/Kolkata','en-IN',true),
 ('ab100000-0000-4000-8000-000000000002','willow-school','Willow School','#4C1D95','Europe/London','en-GB',true);
\echo QA_RECORDED_FEE_FIXTURE_PHASE=membership
insert into school_membership(school_id,subject) values
 ('ab100000-0000-4000-8000-000000000001',:'fee_recorder'),('ab100000-0000-4000-8000-000000000001',:'fee_reverser'),('ab100000-0000-4000-8000-000000000001',:'fee_family'),
 ('ab100000-0000-4000-8000-000000000001',:'fee_peer'),('ab100000-0000-4000-8000-000000000002',:'fee_peer');
\echo QA_RECORDED_FEE_FIXTURE_PHASE=role
insert into school_role(school_id,id,label) values
 ('ab100000-0000-4000-8000-000000000001','af720000-0000-4000-8000-000000000001','Synthetic recorder'),('ab100000-0000-4000-8000-000000000001','af720000-0000-4000-8000-000000000002','Synthetic reverser');
insert into role_permission(school_id,role_id,permission) values
 ('ab100000-0000-4000-8000-000000000001','af720000-0000-4000-8000-000000000001','fees.read'),('ab100000-0000-4000-8000-000000000001','af720000-0000-4000-8000-000000000001','fees.payments.record'),
 ('ab100000-0000-4000-8000-000000000001','af720000-0000-4000-8000-000000000002','fees.read'),('ab100000-0000-4000-8000-000000000001','af720000-0000-4000-8000-000000000002','fees.payments.reverse');
insert into membership_role(school_id,subject,role_id) values
 ('ab100000-0000-4000-8000-000000000001',:'fee_recorder','af720000-0000-4000-8000-000000000001'),('ab100000-0000-4000-8000-000000000001',:'fee_reverser','af720000-0000-4000-8000-000000000002');
\echo QA_RECORDED_FEE_FIXTURE_PHASE=module
-- Recorded fee authority uses existing literal grants, not a configurable fees module.
do $qa$
begin
 if exists(select 1 from school_module_setting where module_key='fees') then
  raise exception 'Unexpected synthetic fees module setting';
 end if;
end $qa$;
\echo QA_RECORDED_FEE_FIXTURE_PHASE=academic-year
insert into academic_year(school_id,id,label,starts_on,ends_on)
 select id,'af720000-0000-4000-8000-000000000003','Synthetic year',(clock_timestamp() at time zone timezone)::date-60,(clock_timestamp() at time zone timezone)::date+60 from school;
\echo QA_RECORDED_FEE_FIXTURE_PHASE=student
insert into student(school_id,id,student_number,display_name) values
 ('ab100000-0000-4000-8000-000000000001','af720000-0000-4000-8000-000000000004','SYN-FEE-A','Synthetic primary fee learner'),
 ('ab100000-0000-4000-8000-000000000001','af720000-0000-4000-8000-000000000005','SYN-FEE-B','Synthetic sibling fee learner'),
 ('ab100000-0000-4000-8000-000000000001','af720000-0000-4000-8000-000000000006','SYN-FEE-C','Synthetic peer fee learner'),
 ('ab100000-0000-4000-8000-000000000002','af720000-0000-4000-8000-000000000004','SYN-FEE-W','Synthetic Willow fee learner');
\echo QA_RECORDED_FEE_FIXTURE_PHASE=guardian
insert into guardian_relationship(school_id,student_id,subject) values
 ('ab100000-0000-4000-8000-000000000001','af720000-0000-4000-8000-000000000004',:'fee_family'),('ab100000-0000-4000-8000-000000000001','af720000-0000-4000-8000-000000000005',:'fee_family'),
 ('ab100000-0000-4000-8000-000000000001','af720000-0000-4000-8000-000000000006',:'fee_peer'),('ab100000-0000-4000-8000-000000000002','af720000-0000-4000-8000-000000000004',:'fee_peer');
\echo QA_RECORDED_FEE_FIXTURE_PHASE=plan
create temporary table qa_fee_browser_invoices(school_id uuid,student_id uuid,plan_id uuid,invoice_id uuid,currency text,amount bigint,reference text) on commit drop;
insert into qa_fee_browser_invoices values
 ('ab100000-0000-4000-8000-000000000001','af720000-0000-4000-8000-000000000004','af720000-0000-4000-8000-000000000007','af720000-0000-4000-8000-000000000010','KWD',1234,'FEE-00000000000000000000000000000001'),
 ('ab100000-0000-4000-8000-000000000001','af720000-0000-4000-8000-000000000005','af720000-0000-4000-8000-000000000008','af720000-0000-4000-8000-000000000011','KWD',700,'FEE-00000000000000000000000000000002'),
 ('ab100000-0000-4000-8000-000000000001','af720000-0000-4000-8000-000000000006','af720000-0000-4000-8000-000000000009','af720000-0000-4000-8000-000000000012','KWD',900,'FEE-00000000000000000000000000000003'),
 ('ab100000-0000-4000-8000-000000000002','af720000-0000-4000-8000-000000000004','af720000-0000-4000-8000-000000000007','af720000-0000-4000-8000-000000000010','GBP',800,'FEE-00000000000000000000000000000004');
insert into fee_plan(school_id,id,year_id,label,currency,published,revision)
 select school_id,plan_id,'af720000-0000-4000-8000-000000000003','Synthetic issued fee plan '||right(plan_id::text,4),currency,true,1 from qa_fee_browser_invoices;
insert into fee_plan_line(school_id,plan_id,position,label,amount_minor,due_on)
 select f.school_id,f.plan_id,1,'Synthetic line',f.amount,(now() at time zone s.timezone)::date-1
 from qa_fee_browser_invoices f join school s on s.id=f.school_id;
\echo QA_RECORDED_FEE_FIXTURE_PHASE=invoice
insert into fee_invoice(school_id,id,plan_id,student_id,reference,currency,state,created_at,revision,issued_at)
 select school_id,invoice_id,plan_id,student_id,reference,currency,'ISSUED',now()-interval '2 days',1,now()-interval '1 day' from qa_fee_browser_invoices;
insert into fee_invoice_line(school_id,invoice_id,position,label,amount_minor,due_on)
 select f.school_id,f.invoice_id,1,'Synthetic line',f.amount,(now() at time zone s.timezone)::date-1
 from qa_fee_browser_invoices f join school s on s.id=f.school_id;
\echo QA_RECORDED_FEE_FIXTURE_PHASE=baseline
create table public.qa_signed_recorded_fee_baseline as select
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school x) school,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_membership x) school_membership,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_role x) school_role,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from role_permission x) role_permission,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from membership_role x) membership_role,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_module_setting x) school_module_setting,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from academic_year x) academic_year,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from academic_class x) academic_class,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from class_staff x) class_staff,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from student x) student,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from student_placement x) student_placement,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from guardian_relationship x) guardian_relationship,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from student_account x) student_account,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from class_attendance x) class_attendance,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from fee_plan x) fee_plan,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from fee_plan_line x) fee_plan_line,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from fee_invoice x) fee_invoice,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from fee_invoice_line x) fee_invoice_line,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from admission_case x) admission_case,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from admission_document x) admission_document,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_report_release_signal x) school_report_release_signal,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from school_report_signal_recipient x) school_report_signal_recipient,
 (select jsonb_agg(to_jsonb(x) order by to_jsonb(x)::text) from audit_event x) audits;
revoke all on table public.qa_signed_recorded_fee_baseline from public,edu_app;
\echo QA_RECORDED_FEE_FIXTURE_PHASE=commit
commit;
