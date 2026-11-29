-- Exact synthetic read-only owner request bracket; never a byte, review or
-- admission disposition verdict. Keep the salted anchor private.
begin isolation level repeatable read read only;
set local search_path=pg_catalog,public;
set local timezone='UTC';

with input as (
 select :'checkpoint'::text checkpoint, :'case_id'::uuid id, :'document_id'::uuid doc,
   :'object_version'::text version, :'digest'::text digest, :'byte_length'::bigint bytes,
   :'verdict_event'::text event, :'applicant'::uuid::text applicant, :'opener'::uuid::text opener,
   :'custodian'::uuid::text custodian, :'scanner'::uuid::text scanner, :'officer'::uuid::text officer,
   :'salt'::text salt, :'expected_anchor'::text expected_anchor,
   'ab100000-0000-4000-8000-000000000001'::uuid school,
   'ae010000-0000-4000-8006-000000000001'::uuid pipeline,
   'ae010000-0000-4000-8007-000000000001'::uuid form,
   'ae0d0000-0000-4000-8001-000000000001'::uuid requirement
), exact as (
 select i.*, sub.submitted_at, opened.occurred_at opened_at, b.pinned_at, matched.created_at scanned_at,
        blob.nonce,blob.ciphertext
 from input i
 join public.school s on s.id=i.school and s.active and s.public_enabled and s.slug='cedar-school'
 join public.admission_case c on (c.school_id,c.id,c.pipeline_id)=(i.school,i.id,i.pipeline)
   and c.stage_key='review' and c.revision=1 and c.applicant_name='Synthetic V101 New Applicant'
 join public.public_admission_submission sub on (sub.school_id,sub.case_id,sub.form_id,sub.applicant_subject)
   =(i.school,i.id,i.form,i.applicant) and sub.answers='{"program":"Day"}'::jsonb
 join public.admission_case_history h on (h.school_id,h.case_id,h.revision,h.actor_subject,h.next_stage)
   =(i.school,i.id,0,i.applicant,'start') and h.previous_stage is null and h.occurred_at=sub.submitted_at
 join public.admission_case_history opened on (opened.school_id,opened.case_id,opened.revision,opened.actor_subject,opened.previous_stage,opened.next_stage)
   =(i.school,i.id,1,i.opener,'start','review')
 join public.admission_review_case_basis b on (b.school_id,b.case_id,b.pipeline_id,b.form_id,b.choice_revision)
   =(i.school,i.id,i.pipeline,i.form,1)
 join public.admission_review_form_choice choice on (choice.school_id,choice.form_id,choice.pipeline_id,
          choice.choice_revision,choice.checklist_version)=(b.school_id,b.form_id,b.pipeline_id,b.choice_revision,1)
 join public.admission_review_checklist cl on (cl.school_id,cl.pipeline_id,cl.checklist_version)
   =(choice.school_id,choice.pipeline_id,choice.checklist_version) and cl.requirement_ids=array[i.requirement]
 join public.admission_review_requirement rq on (rq.school_id,rq.pipeline_id,rq.checklist_version,rq.requirement_id,rq.requirement_position)
   =(cl.school_id,cl.pipeline_id,cl.checklist_version,i.requirement,1)
 join public.admission_document d on (d.school_id,d.case_id,d.id)=(i.school,i.id,i.doc)
   and d.object_version collate "C"=i.version collate "C" and d.sha256 collate "C"=i.digest collate "C"
   and d.size_bytes=i.bytes and d.state='CLEAN' and d.label='Synthetic 1x1 Color Sample'
 join public.admission_document_blob blob on (blob.school_id,blob.document_id,blob.object_version)=(d.school_id,d.id,d.object_version)
   and blob.media_type='image/png' and octet_length(blob.nonce)=12 and octet_length(blob.ciphertext)=i.bytes+16
 join public.admission_document_verdict matched on (matched.school_id,matched.document_id)=(d.school_id,d.id)
   and matched.event_id collate "C"=i.event collate "C" and matched.object_version collate "C"=d.object_version collate "C"
   and matched.sha256 collate "C"=d.sha256 collate "C" and matched.scanner_subject=i.scanner and matched.verdict='CLEAN'
 where current_database()='eduverse' and current_user='edu_migrate' and session_user='edu_migrate'
   and i.salt ~ '^[a-f0-9]{64}$' and i.version ~ '^pblob:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
   and i.digest='1432c6765dea9d78715445ac73e83e158cfc3fce8e9d94db16228c933ef7440b' and i.bytes=70
   and i.event='qa.same-case.clean.original'
   and (select count(distinct actor) from unnest(array[i.applicant,i.opener,i.custodian,i.scanner,i.officer]) actor)=5
   and (select count(*) from public.school_membership m where m.school_id=i.school and m.active and m.subject in(i.opener,i.custodian,i.officer))=3
   and not exists(select from public.school_membership m where m.subject in(i.scanner,i.applicant))
   and not exists(select from (values(i.custodian),(i.officer)) staff(subject) where
     array(select rp.permission::text from public.membership_role mr join public.role_permission rp
       on (rp.school_id,rp.role_id)=(mr.school_id,mr.role_id) where mr.school_id=i.school and mr.subject=staff.subject
       order by rp.permission) is distinct from array['admissions.documents.manage','admissions.read'])
   and isfinite(sub.submitted_at) and isfinite(opened.occurred_at) and isfinite(b.pinned_at) and isfinite(matched.created_at)
   and sub.submitted_at<opened.occurred_at and opened.occurred_at<b.pinned_at and b.pinned_at<matched.created_at
   and (select count(*) from public.admission_review_requirement r where (r.school_id,r.pipeline_id,r.checklist_version)
        =(cl.school_id,cl.pipeline_id,cl.checklist_version))=1
   and (select count(*) from public.admission_document)=1
   and (select count(*) from public.admission_document_blob)=1
   and (select count(*) from public.admission_document_verdict)=1
   and (select count(*) from public.admission_case)=1
   and (select count(*) from public.admission_case_history)=2
   and not exists(select from public.admission_enrollment)
), expected as (
 select x.school, e.*
 from exact x cross join lateral (values
   (x.applicant,'admissions.application.submitted',x.id,x.submitted_at),
   (x.opener,'admissions.case.moved',x.id,x.opened_at),
   (x.custodian,'admissions.document.intent-created',x.doc,null::timestamptz),
   (x.custodian,'admissions.document.encrypted-bytes-bound',x.doc,null),
   (x.scanner,'admissions.document.clean',x.doc,x.scanned_at),
   (x.officer,'admissions.document.clean-download-requested',x.doc,null)
 ) e(actor,action,resource,at)
 where e.action<>'admissions.document.clean-download-requested' or x.checkpoint='after_download_request'
), actual as (
 select a.* from public.audit_event a join expected e on (a.school_id,a.actor_subject,a.action,a.resource_id)
  =(e.school,e.actor,e.action,e.resource)
 where (e.at is null or a.occurred_at=e.at) and isfinite(a.occurred_at)
   and a.target_subject is null and a.target_resource_id is null
   and a.attendance_session_date is null and a.attendance_status is null and a.attendance_revision is null
), phase as (
 select count(*) total,count(distinct action) distinct_actions,
   min(occurred_at) filter(where action='admissions.document.intent-created') intent_at,
   min(occurred_at) filter(where action='admissions.document.encrypted-bytes-bound') bound_at,
   min(occurred_at) filter(where action='admissions.document.clean-download-requested') requested_at
 from actual
), fingerprint as (
 select encode(sha256(convert_to(jsonb_build_array(
   'eduverse-held-exact-custody-bracket/v1',x.salt,x.school,x.id,x.pipeline,x.form,x.requirement,
   x.doc,x.version,x.digest,x.bytes,x.event,x.applicant,x.opener,x.custodian,x.scanner,x.officer,
   x.submitted_at,x.opened_at,x.pinned_at,x.scanned_at,encode(sha256(x.nonce||x.ciphertext),'hex'),
   (select jsonb_agg(to_jsonb(a) order by id) from actual a where a.action<>'admissions.document.clean-download-requested')
 )::text,'UTF8')),'hex') anchor
 from exact x
)
select case when (select count(*) from exact)=1 and exists (
 select from exact x cross join phase p cross join fingerprint f
 where p.total=p.distinct_actions and p.total=(select count(*) from public.audit_event)
   and x.pinned_at<p.intent_at and p.intent_at<p.bound_at and p.bound_at<x.scanned_at
   and ((x.checkpoint='before_download' and x.expected_anchor='none' and p.total=5 and p.requested_at is null)
      or (x.checkpoint='after_download_request' and x.expected_anchor ~ '^[a-f0-9]{64}$'
        and x.expected_anchor=f.anchor and p.total=6 and x.scanned_at<p.requested_at))
) then (select case when checkpoint='before_download' then 'clean_binding_ready:'||anchor
              else 'authorized_request_only' end from exact cross join fingerprint)
 else 'unverified' end;
commit;
