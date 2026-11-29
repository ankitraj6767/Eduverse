-- Ordinary API CI only; schema-only copied database. Never execute on any
-- persistent/database used by the API or the actual signed admission flow.
begin;
do $gate$
begin
  if current_database()<>'eduverse' or current_user<>'edu_migrate' or session_user<>'edu_migrate'
     or to_regclass('public.flyway_schema_history') is null
     or exists(select from public.flyway_schema_history) then
    raise exception 'Fixture database is not the empty synthetic schema copy';
  end if;
end
$gate$;
\if :part_lineage
create table public.qa_v101_actors (actor text primary key,subject text not null unique);
insert into public.qa_v101_actors values
 ('registrar','native-fixture-registrar'),('decision','native-fixture-decision'),
 ('finance','native-fixture-issuer'),('guardian',:'guardian'),('wrong','native-fixture-control');
insert into public.school(id,slug,display_name,brand_color,timezone,locale)
values (:'school','qa-only-finance-checkpoint','Synthetic Native Finance Checkpoint','#224466','Asia/Kolkata','en-IN');
insert into public.school_membership(school_id,subject) values (:'school',:'guardian');
insert into public.academic_year(school_id,id,label,starts_on,ends_on)
values (:'school',:'year','Synthetic Original Year','2027-01-01','2027-12-31');
insert into public.academic_class(school_id,year_id,id,label,section)
values (:'school',:'year',:'class','Synthetic Original Class','A');
insert into public.admission_pipeline(school_id,id,label)
values (:'school',:'pipeline','Synthetic Pipeline');
insert into public.admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order)
values (:'school',:'pipeline','start','Synthetic Start',true,'OPEN',0),
 (:'school',:'pipeline','admitted','Synthetic Admitted',false,'ADMITTED',1);
insert into public.admission_case(school_id,id,pipeline_id,reference,applicant_name,stage_key,revision)
values (:'school',:'case_id',:'pipeline','APP-60000000000040008000000000000001','Synthetic V101 New Applicant','admitted',2);
insert into public.public_admission_form(school_id,id,pipeline_id,form_key,title,guidance,questions,enabled,revision)
values (:'school',:'form',:'pipeline','qa-native-finance','Synthetic Application','Fiction only','[]',true,1);
insert into public.public_admission_submission(school_id,form_id,case_id,applicant_subject,answers,submitted_at)
values (:'school',:'form',:'case_id',:'guardian','{}','2026-11-28 09:00:00Z');
insert into public.student(school_id,id,student_number,display_name)
values (:'school',:'learner','QA-V101-NEW-LEARNER','Synthetic V101 New Applicant');
insert into public.admission_enrollment(school_id,case_id,student_id,enrolled_at)
values (:'school',:'case_id',:'learner','2026-11-28 09:01:00Z');
insert into public.guardian_relationship(school_id,student_id,subject,verified_at)
values (:'school',:'learner',:'guardian','2026-11-28 09:02:00Z');
insert into public.student_placement(school_id,year_id,student_id,class_id,placed_at)
values (:'school',:'year',:'learner',:'class','2026-11-28 09:03:00Z');
insert into public.fee_plan(school_id,id,year_id,class_id,label,currency,published,revision)
values (:'school',:'plan',:'year',:'class','QA V101 New Fee Plan','INR',true,1);
insert into public.fee_invoice(school_id,id,plan_id,student_id,reference,currency,state,created_at,revision,issued_at)
values (:'school',:'invoice',:'plan',:'learner','FEE-60000000000040008000000000000002','INR',
 'ISSUED','2026-11-28 09:04:00Z',1,'2026-11-28 09:05:00Z');
insert into public.fee_invoice_line(school_id,invoice_id,position,label,amount_minor,due_on)
values (:'school',:'invoice',1,'Synthetic First Installment',210001,'2027-04-15'),
 (:'school',:'invoice',2,'Synthetic Second Installment',389999,'2027-09-15');
\elif :part_receipt
insert into public.fee_recorded_payment(school_id,invoice_id,id,operation_id,receipt_reference,method,received_on,amount_minor,created_at)
values (:'school',:'invoice',:'payment',:'operation','RCPT-'||upper(replace(:'payment','-','')),
 'CASH','2026-11-28',210001,'2026-11-28 09:06:00Z');
insert into public.audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,occurred_at)
values ('6d350000-0000-4000-8000-000000000008',:'school',:'recorder','fees.payment.offline-recorded',
 :'payment',:'invoice','2026-11-28 09:06:00Z');
\elif :part_attendance
insert into public.class_attendance(school_id,year_id,class_id,student_id,session_date,status,revision)
values (:'school',:'year',:'class',:'learner','2027-01-01','PRESENT',1);
\else
select 1/0;
\endif
commit;
