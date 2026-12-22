package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

/** Recorded metadata only, never content, scanner approval or download authority. */
@RestController
@RequestMapping("/api/v1/schools/{school}/admission-cases/{caseId}/documents/{doc}/custody-evidence")
class AdmissionDocumentCustodyEvidence {
    private final AdmissionDocumentCustodyEvidenceService service;
    AdmissionDocumentCustodyEvidence(AdmissionDocumentCustodyEvidenceService service){this.service=service;}

    @GetMapping
    ResponseEntity<DocumentCustodyEvidence> evidence(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String caseId,@PathVariable String doc,HttpServletRequest request){
        if(!request.getParameterMap().isEmpty())throw invalid();
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(
            service.read(SchoolDirectory.subject(jwt),id(school),id(caseId),id(doc)));
    }

    private static UUID id(String input){
        if(input==null||input.length()!=36)throw invalid();
        try{
            UUID parsed=UUID.fromString(input);
            if(!parsed.toString().equals(input)||(parsed.getMostSignificantBits()==0&&parsed.getLeastSignificantBits()==0))
                throw invalid();
            return parsed;
        }catch(IllegalArgumentException malformed){throw invalid();}
    }
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
}

record DocumentCustodyEvidence(String recordedState,String bindingEvidence,String matchingVerdictEvidence,
    String syntheticMetadataEvidence){}

@Service
class AdmissionDocumentCustodyEvidenceService {
    private final JdbcClient db;
    private final SchoolService schools;
    private final boolean inspectSyntheticMetadata;

    AdmissionDocumentCustodyEvidenceService(JdbcClient db,SchoolService schools,
        @Value("${eduverse.admissions-test-blob-store:false}") boolean inspectSyntheticMetadata){
        this.db=db;this.schools=schools;this.inspectSyntheticMetadata=inspectSyntheticMetadata;
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    DocumentCustodyEvidence read(String actor,UUID school,UUID caseId,UUID document){
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        schools.scope(school);
        // One statement snapshot of current active staff authority, exact case
        // and document, and recorded matching metadata. No scan of other cases,
        // content decryption, locks that reserve access, or read audit.
        var evidence=db.sql("""
            with permitted as materialized (
                select s.id from school s join school_membership m
                    on m.school_id=s.id and m.subject=:actor and m.active
                where s.id=:school and s.active
                    and (
                        select count(distinct rp.permission) from membership_role mr
                        join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                        left join school_module_catalog mod on mod.module_key=split_part(rp.permission,'.',1)
                        left join school_module_setting pref on pref.school_id=m.school_id and pref.module_key=mod.module_key
                        where mr.school_id=m.school_id and mr.subject=m.subject
                          and rp.permission in ('admissions.read','admissions.documents.manage')
                          and coalesce(pref.enabled,mod.default_enabled,true)
                    )=2
            )
            select d.state as recorded_state,
                case when d.object_version is null then 'UNBOUND' else 'RECORDED' end as binding_evidence,
                case when d.object_version is null then 'NOT_BOUND'
                    when exists(select 1 from admission_document_verdict v where
                         v.school_id=d.school_id and v.document_id=d.id and v.object_version=d.object_version
                         and v.sha256=d.sha256 and v.verdict<>'CLEAN') then 'NON_CLEAN_PRESENT'
                    when exists(select 1 from admission_document_verdict v where
                         v.school_id=d.school_id and v.document_id=d.id and v.object_version=d.object_version
                         and v.sha256=d.sha256 and v.verdict='CLEAN') then 'CLEAN_ONLY'
                    else 'NO_MATCHING_VERDICT' end as matching_verdict_evidence,
                case when not :inspectSynthetic then 'NOT_INSPECTED'
                    when exists(select 1 from admission_document_blob b where b.school_id=d.school_id and b.document_id=d.id
                         and b.object_version=d.object_version) then 'MATCHING_VERSION'
                    when exists(select 1 from admission_document_blob b where b.school_id=d.school_id and b.document_id=d.id)
                         then 'OTHER_VERSION'
                    else 'NO_LOCAL_RECORD' end as synthetic_metadata_evidence
            from permitted p
            left join admission_case c on c.school_id=p.id and c.id=:case
            left join admission_document d on d.school_id=p.id and d.case_id=c.id and d.id=:document
            """).param("actor",actor).param("school",school).param("case",caseId).param("document",document)
            .param("inspectSynthetic",inspectSyntheticMetadata)
            .query(DocumentCustodyEvidence.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.FORBIDDEN));
        if(evidence.recordedState()==null)throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        // A legacy early matching verdict may exist while the recorded state
        // is still PENDING/SCANNING. Never interpret these separate flags as
        // authorization, fresh scanner identity, or proof of deliverable bytes.
        return evidence;
    }
}
