package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import java.io.IOException;
import java.time.OffsetDateTime;
import java.util.UUID;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/admission-cases/{id}/enrollment")
class AdmissionEnrollments {
    private final AdmissionEnrollmentService service;
    AdmissionEnrollments(AdmissionEnrollmentService service) { this.service=service; }

    @GetMapping
    AdmissionEnrollment enrollment(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id) {
        return service.enrollment(SchoolDirectory.subject(jwt),school,id);
    }

    @PutMapping
    AdmissionEnrollment enroll(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id,
            @Valid @RequestBody EnrollAdmission body) {
        try { return service.enroll(SchoolDirectory.subject(jwt),school,id,body); }
        catch(DuplicateKeyException error) { throw new ResponseStatusException(HttpStatus.CONFLICT,"Student number already exists"); }
    }
}

record AdmissionEnrollment(UUID caseId,UUID studentId,String studentNumber,OffsetDateTime enrolledAt) {}
record EnrollAdmission(@NotBlank @Pattern(regexp="^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$") String studentNumber,
                       @JsonDeserialize(using=EnrollAdmission.RevisionToken.class)
                       @NotNull @Min(0) @Max(9007199254740991L) Long expectedRevision) {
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

    @Transactional
    AdmissionEnrollment enrollment(String actor,UUID school,UUID id) {
        schools.require(actor,school,"admissions.read");
        schools.require(actor,school,"students.read");
        schools.scope(school);
        return existing(school,id).orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    @Transactional
    AdmissionEnrollment enroll(String actor,UUID school,UUID id,EnrollAdmission body) {
        requireEnrollment(actor,school);
        schools.scope(school);
        var candidate=db.sql("""
            select a.applicant_name,a.revision,s.outcome
            from admission_case a join admission_stage s on s.school_id=a.school_id and s.pipeline_id=a.pipeline_id
                and s.stage_key=a.stage_key
            where a.school_id=:school and a.id=:id for update of a
            """).param("school",school).param("id",id).query(EnrollmentCandidate.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        // The exact case read can wait. Reauthorize before using its state or returning a receipt.
        requireEnrollment(actor,school);
        if (candidate.revision()!=body.expectedRevision()) throw new ResponseStatusException(HttpStatus.CONFLICT);
        if (!candidate.outcome().equals("ADMITTED")) throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY);
        var prior=existing(school,id);
        if (prior.isPresent()) {
            if (!prior.get().studentNumber().equals(body.studentNumber()))
                throw new ResponseStatusException(HttpStatus.CONFLICT,"Case already enrolled");
            return prior.get();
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
        return new AdmissionEnrollment(id,student.id(),student.studentNumber(),enrolled);
    }

    private void requireEnrollment(String actor,UUID school) {
        schools.require(actor,school,"admissions.read");
        schools.require(actor,school,"admissions.enroll");
        schools.require(actor,school,"students.create");
    }

    private java.util.Optional<AdmissionEnrollment> existing(UUID school,UUID id) {
        return db.sql(SELECT).param("school",school).param("id",id).query(AdmissionEnrollment.class).optional();
    }
}
