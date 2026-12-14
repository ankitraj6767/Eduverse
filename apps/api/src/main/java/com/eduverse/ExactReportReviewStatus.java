package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/terms/{term}/classes/{classId}/students/{student}/report-review-status")
class ExactReportReviewStatus {
    private final ExactReportReviewStatusService service;
    ExactReportReviewStatus(ExactReportReviewStatusService service) { this.service=service; }

    @GetMapping
    ResponseEntity<AssignedReportReviewStatus> read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID classId,@PathVariable UUID student) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(service.read(SchoolDirectory.subject(jwt),school,year,term,classId,student));
    }
}

record AssignedReportReviewStatus(UUID schoolId,UUID yearId,UUID termId,UUID classId,UUID studentId,UUID cardId,
        long currentDraftVersion,long reviewRevision,
        @JsonInclude(JsonInclude.Include.ALWAYS) Long approvedVersion,
        @JsonInclude(JsonInclude.Include.ALWAYS) Long releasedVersion) {}

@Service
class ExactReportReviewStatusService {
    private static final String APPROVE="reports.cards.approve", PUBLISH="reports.cards.publish";
    private static final int APPROVER=1, PUBLISHER=2;
    private final JdbcClient db;
    private final SchoolService schools;
    private final ClassStaffService staff;

    ExactReportReviewStatusService(JdbcClient db,SchoolService schools,ClassStaffService staff) {
        this.db=db;
        this.schools=schools;
        this.staff=staff;
    }

    @Transactional(readOnly=true)
    AssignedReportReviewStatus read(String actor,UUID school,UUID year,UUID term,UUID cls,UUID student) {
        schools.scope(school);
        int initial=reviewGrants(actor,school);
        if(initial==0)throw forbidden();
        // This opt-in path never falls back to a manager-wide or draft-author branch.
        ClassStaffService.scopedLock(db,school,year,cls,actor,true);
        recheck(actor,school,year,cls,initial);
        var exact=db.sql("""
            select card.school_id,card.year_id,card.term_id,card.class_id,card.student_id,card.id as card_id,
                   draft.version as current_draft_version,coalesce(review.review_revision,0::bigint) as review_revision,
                   review.approved_version,review.released_version
            from school_report_card card
            join academic_term term on term.school_id=card.school_id and term.year_id=card.year_id and term.id=card.term_id
            join student_placement placement on placement.school_id=card.school_id and placement.year_id=card.year_id
                and placement.class_id=card.class_id and placement.student_id=card.student_id
            join school_report_card_revision draft on draft.school_id=card.school_id and draft.card_id=card.id
                and draft.version=card.revision and draft.version>0
            left join school_report_card_review review on review.school_id=card.school_id and review.card_id=card.id
            where card.school_id=:school and card.year_id=:year and card.term_id=:term
                and card.class_id=:class and card.student_id=:student
            """).param("school",school).param("year",year).param("term",term).param("class",cls)
            .param("student",student).query(AssignedReportReviewStatus.class).optional();
        recheck(actor,school,year,cls,initial);
        return exact.orElseThrow(ExactReportReviewStatusService::notFound);
    }

    private int reviewGrants(String actor,UUID school) {
        return (schools.hasPermission(actor,school,APPROVE)?APPROVER:0)
            | (schools.hasPermission(actor,school,PUBLISH)?PUBLISHER:0);
    }

    private void recheck(String actor,UUID school,UUID year,UUID cls,int initial) {
        if((initial&reviewGrants(actor,school))==0)throw forbidden();
        if(!staff.assigned(actor,school,year,cls,false))throw notFound();
    }

    private static ResponseStatusException forbidden() {
        return new ResponseStatusException(HttpStatus.FORBIDDEN);
    }
    private static ResponseStatusException notFound() {
        return new ResponseStatusException(HttpStatus.NOT_FOUND);
    }
}
