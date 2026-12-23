package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.Valid;
import jakarta.servlet.http.HttpServletResponse;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import java.io.IOException;
import java.time.OffsetDateTime;
import java.util.UUID;
import java.util.Optional;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.HttpStatus;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpHeaders;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/admission-cases/{id}/enrollment")
class AdmissionEnrollments {
    static final String SCOPE_HEADER="X-Eduverse-Enrollment-Scope", SCOPE_VERSION="current-v1";
    private final AdmissionEnrollmentService service;
    AdmissionEnrollments(AdmissionEnrollmentService service) { this.service=service; }

    @GetMapping
    ResponseEntity<AdmissionEnrollment> enrollment(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id,
            HttpServletResponse response) {
        response.setHeader(HttpHeaders.CACHE_CONTROL,CacheControl.noStore().getHeaderValue());
        var receipt=service.enrollment(SchoolDirectory.subject(jwt),school,id);
        if(receipt.isEmpty()){
            // Only a current authorized, extant case with an observed absent
            // receipt receives the marker on 404, never a generic missing scope.
            response.setHeader(SCOPE_HEADER,SCOPE_VERSION);
            throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        }
        return privateBody(receipt.get());
    }

    @PutMapping
    ResponseEntity<AdmissionEnrollment> enroll(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id,
            @Valid @RequestBody EnrollAdmission body,HttpServletResponse response) {
        response.setHeader(HttpHeaders.CACHE_CONTROL,CacheControl.noStore().getHeaderValue());
        try { return privateBody(service.enroll(SchoolDirectory.subject(jwt),school,id,body)); }
        catch(DuplicateKeyException error) { throw new ResponseStatusException(HttpStatus.CONFLICT,"Student number already exists"); }
    }

    private static ResponseEntity<AdmissionEnrollment> privateBody(AdmissionEnrollment receipt) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).header(SCOPE_HEADER,SCOPE_VERSION).body(receipt);
    }
}

record AdmissionEnrollment(UUID caseId,UUID studentId,String studentNumber,OffsetDateTime enrolledAt) {}
record EnrollAdmission(@NotBlank @Pattern(regexp="^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$") String studentNumber,
                       @JsonDeserialize(using=EnrollAdmission.RevisionToken.class)
                       @NotNull @Min(0) @Max(9007199254740991L) Long expectedRevision) {
    @Override public String toString(){return "EnrollAdmission[studentNumber=REDACTED, expectedRevision="+expectedRevision+"]";}
    static final class RevisionToken extends JsonDeserializer<Long> {
        @Override public Long deserialize(JsonParser parser,DeserializationContext context) throws IOException {
            if(!parser.hasToken(JsonToken.VALUE_NUMBER_INT))
                return context.reportInputMismatch(Long.class,"Expected a JSON integer for expectedRevision");
            return parser.getLongValue();
        }
    }
}
record EnrollmentCandidate(String applicantName,long revision,String outcome) {}

@Service
class AdmissionEnrollmentService {
    private static final String SELECT="""
        select e.case_id,e.student_id,s.student_number,e.enrolled_at
        from admission_enrollment e join student s on s.school_id=e.school_id and s.id=e.student_id
        where e.school_id=:school and e.case_id=:id
        """;
    private final JdbcClient db;
    private final SchoolService schools;

    AdmissionEnrollmentService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    Optional<AdmissionEnrollment> enrollment(String actor,UUID school,UUID id) {
        schools.scope(school);
        requireCurrent(actor,school,false);
        // Case existence and an absent or recorded receipt are observed in
        // the same exact school statement. A missing case is not an empty
        // receipt and cannot receive the upgraded version marker.
        var lookup=db.sql("""
            select c.id as case_id,e.student_id,s.student_number,e.enrolled_at
            from admission_case c
            left join admission_enrollment e on e.school_id=c.school_id and e.case_id=c.id
            left join student s on s.school_id=e.school_id and s.id=e.student_id
            where c.school_id=:school and c.id=:id
            """).param("school",school).param("id",id).query(AdmissionEnrollment.class).optional();
        // Loss of either current read grant after a potentially waiting
        // receipt observation cannot disclose the learner or capability.
        requireCurrent(actor,school,false);
        var row=lookup.orElseThrow(AdmissionEnrollmentService::notFound);
        if(row.studentId()==null){
            if(row.studentNumber()!=null||row.enrolledAt()!=null)throw conflict();
            return Optional.empty();
        }
        if(row.studentNumber()==null||row.enrolledAt()==null)throw conflict();
        return Optional.of(row);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    AdmissionEnrollment enroll(String actor,UUID school,UUID id,EnrollAdmission body) {
        schools.scope(school);
        requireCurrent(actor,school,true);
        // Lock only the case row, before observing the joined stage outcome.
        // A joined SELECT FOR UPDATE can keep the old stage tuple if a waiting
        // case row was concurrently moved. Native transitions use this same case key.
        if(db.sql("select id from admission_case where school_id=:school and id=:id for update")
            .param("school",school).param("id",id).query(UUID.class).optional().isEmpty()) {
            requireCurrent(actor,school,true);
            throw notFound();
        }
        requireCurrent(actor,school,true);
        var candidate=candidate(school,id);
        requireCurrent(actor,school,true);
        if (candidate.revision()!=body.expectedRevision()) throw conflict();
        if (!candidate.outcome().equals("ADMITTED")) throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY);
        var prior=existing(school,id);
        requireCurrent(actor,school,true);
        if (prior.isPresent()) {
            if (!prior.get().studentNumber().equals(body.studentNumber()))
                throw new ResponseStatusException(HttpStatus.CONFLICT,"Case already enrolled");
            return checkedReceipt(actor,school,id,candidate,prior.get());
        }
        var student=schools.add(actor,school,new CreateStudent(body.studentNumber(),candidate.applicantName()));
        // The retained receipt records linking this learner after the exact admitted case was checked,
        // not the earlier start of the transaction.
        OffsetDateTime enrolled=db.sql("""
            insert into admission_enrollment(school_id,case_id,student_id,enrolled_at)
            values(:school,:id,:student,statement_timestamp())
            returning enrolled_at
            """).param("school",school).param("id",id).param("student",student.id())
            .query(OffsetDateTime.class).single();
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,'admissions.case.enrolled',:case,:student)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("case",id).param("student",student.id()).update();
        return checkedReceipt(actor,school,id,candidate,new AdmissionEnrollment(id,student.id(),student.studentNumber(),enrolled));
    }

    private EnrollmentCandidate candidate(UUID school,UUID id){
        return db.sql("""
            select a.applicant_name,a.revision,s.outcome
            from admission_case a join admission_stage s on s.school_id=a.school_id and s.pipeline_id=a.pipeline_id
                and s.stage_key=a.stage_key
            where a.school_id=:school and a.id=:id
            """).param("school",school).param("id",id).query(EnrollmentCandidate.class).optional()
            .orElseThrow(AdmissionEnrollmentService::notFound);
    }

    private AdmissionEnrollment checkedReceipt(String actor,UUID school,UUID id,EnrollmentCandidate basis,AdmissionEnrollment expected){
        // No new role or domain locks after waiting writes. Re-read the exact
        // immutable case/receipt and current effective grants after DML/audits.
        var current=candidate(school,id);
        var saved=existing(school,id);
        requireCurrent(actor,school,true);
        if(!basis.equals(current)||saved.isEmpty()||!saved.get().equals(expected))throw conflict();
        return saved.get();
    }

    private void requireCurrent(String actor,UUID school,boolean writing) {
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        // The legacy grants must coexist in one current active member/school
        // observation, including the normal module-availability semantics.
        if(!db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active and (
                    select count(distinct rp.permission) from membership_role mr
                    join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    where mr.school_id=m.school_id and mr.subject=m.subject
                    and (rp.permission='admissions.read' or
                        (:writing and rp.permission in ('admissions.enroll','students.create')) or
                        (not :writing and rp.permission='students.read'))
                    and not exists(select 1 from school_module_catalog mod
                        left join school_module_setting pref on pref.school_id=m.school_id and pref.module_key=mod.module_key
                        where mod.module_key=split_part(rp.permission,'.',1) and not coalesce(pref.enabled,mod.default_enabled))
                )=:required)
            """).param("school",school).param("actor",actor).param("writing",writing).param("required",writing?3:2)
            .query(Boolean.class).single()) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}

    private java.util.Optional<AdmissionEnrollment> existing(UUID school,UUID id) {
        return db.sql(SELECT).param("school",school).param("id",id).query(AdmissionEnrollment.class).optional();
    }
}
