-- Disposable owner QA only. Prepare inside a fresh REPEATABLE READ, READ ONLY
-- transaction; execute once, discard the transaction immediately after reading
-- the closed scalar. No locks, raw row output, or evidence/receipt issuance.
-- Bind exact school/case/pipeline/form, committed V119 choice/checklist/member,
-- current case/selection revisions, document ID and pre-captured V123 fingerprint.
prepare qa_current_admission_officer_basis(uuid, uuid, uuid, uuid, bigint, bigint,
    uuid, bigint, bigint, uuid, bytea) as
select case when
      current_database()='eduverse_admission_case_qa'
      and session_user='edu_migrate' and current_user='edu_migrate'
      and current_setting('server_version_num')='170012'
      and current_setting('transaction_isolation')='repeatable read'
      and current_setting('transaction_read_only')='on'
      and $8 between 0 and 9007199254740991
      and $9 between 1 and 9007199254740991
      and octet_length($11)=32
      and exists (
        select from public.admission_case as c
        join public.admission_review_case_basis as b
          on (b.school_id,b.case_id,b.pipeline_id)=(c.school_id,c.id,c.pipeline_id)
        join public.public_admission_submission as s
          on (s.school_id,s.case_id,s.form_id)=(b.school_id,b.case_id,b.form_id)
        join public.public_admission_form as f
          on (f.school_id,f.id,f.pipeline_id)=(s.school_id,s.form_id,b.pipeline_id)
        join public.admission_review_form_choice as x
          on (x.school_id,x.form_id,x.pipeline_id,x.choice_revision)
           =(f.school_id,f.id,b.pipeline_id,b.choice_revision)
        join public.admission_review_checklist as k
          on (k.school_id,k.pipeline_id,k.checklist_version)=(x.school_id,x.pipeline_id,x.checklist_version)
        join public.admission_review_requirement as r
          on (r.school_id,r.pipeline_id,r.checklist_version)=(k.school_id,k.pipeline_id,k.checklist_version)
          and k.requirement_ids[r.requirement_position]=r.requirement_id
        join public.admission_review_slot_head as h
          on (h.school_id,h.case_id,h.pipeline_id,h.checklist_version,h.requirement_id)
           =(c.school_id,c.id,r.pipeline_id,r.checklist_version,r.requirement_id)
        join public.admission_document as d
          on (d.school_id,d.case_id,d.id)=(h.school_id,h.case_id,h.document_id)
        where (c.school_id,c.id,c.pipeline_id,f.id,x.choice_revision,k.checklist_version,
               r.requirement_id,c.revision,h.generation,d.id,h.object_fingerprint)
             =($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)
          and d.object_version is not null and d.object_version<>''
          and d.sha256 is not null
          and h.object_fingerprint=sha256(convert_to(jsonb_build_array('eduverse-admission-review-slot/v1',
                d.school_id,d.case_id,d.id,d.object_version,d.sha256)::text,'UTF8'))
      )
    then 'basis_matches' else 'basis_unavailable' end as verdict;
