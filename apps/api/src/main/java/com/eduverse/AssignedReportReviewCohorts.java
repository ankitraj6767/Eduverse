package com.eduverse;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.Size;
import java.util.Comparator;
import java.util.List;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/assigned-report-review-cohorts")
class AssignedReportReviewCohorts {
    private final AssignedReportReviewCohortService service;
    AssignedReportReviewCohorts(AssignedReportReviewCohortService service) { this.service=service; }

    @GetMapping(produces=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<List<AssignedReportReviewCohort>> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestParam(defaultValue="20") @Min(1) @Max(25) int limit,
            @RequestParam(required=false) @Size(min=73,max=73) String after) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(service.list(SchoolDirectory.subject(jwt),school,limit,ReportCardCursor.parse(after)));
    }
}

record AssignedReportReviewCohort(UUID schoolId,String cursor,UUID yearId,String yearLabel,UUID termId,String termLabel,
        UUID classId,String classLabel,String section) {}
record AssignedReportReviewCohortClass(UUID yearId,UUID classId) {}

@Service
class AssignedReportReviewCohortService {
    private static final int APPROVER=1, PUBLISHER=2;
    private final JdbcClient db;
    private final SchoolService schools;

    AssignedReportReviewCohortService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional(readOnly=true)
    List<AssignedReportReviewCohort> list(String actor,UUID school,int limit,ReportCardCursor after) {
        if(limit<1||limit>25)throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        schools.scope(school);
        int initial=reviewGrants(actor,school);
        if(initial==0)throw forbidden();
        var page=readPage(actor,school,limit,after);
        if(!page.isEmpty()) {
            // Hold the same per-actor assignment locks as the exact status read, in a stable order.
            var classes=page.stream().map(row->new AssignedReportReviewCohortClass(row.yearId(),row.classId()))
                .distinct().sorted(Comparator.comparing(AssignedReportReviewCohortClass::yearId)
                    .thenComparing(AssignedReportReviewCohortClass::classId)).toList();
            for(var selected:classes) {
                ClassStaffService.scopedLock(db,school,selected.yearId(),selected.classId(),actor,true);
            }
            // Never fill a page with a replacement cohort whose assignment was not locked.
            boolean samePage=page.equals(readPage(actor,school,limit,after));
            if((initial&reviewGrants(actor,school))==0)throw forbidden();
            if(!samePage)throw new ResponseStatusException(HttpStatus.CONFLICT);
        } else if((initial&reviewGrants(actor,school))==0)throw forbidden();
        return page;
    }

    private List<AssignedReportReviewCohort> readPage(String actor,UUID school,int limit,ReportCardCursor after) {
        var query=db.sql("""
            select a.school_id,concat(t.id,'~',c.id) as cursor,y.id as year_id,y.label as year_label,
                   t.id as term_id,t.label as term_label,c.id as class_id,c.label as class_label,c.section
            from class_staff a
            join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
            join school s on s.id=a.school_id and s.active
            join academic_year y on y.school_id=a.school_id and y.id=a.year_id
            join academic_class c on c.school_id=a.school_id and c.year_id=a.year_id and c.id=a.class_id
            join academic_term t on t.school_id=a.school_id and t.year_id=a.year_id
            where a.school_id=:school and a.subject=:actor and exists (
                select 1 from school_report_card card
                join school_report_card_revision draft on draft.school_id=card.school_id and draft.card_id=card.id
                    and draft.version=card.revision and draft.version>0
                join student_placement p on p.school_id=card.school_id and p.year_id=card.year_id
                    and p.class_id=card.class_id and p.student_id=card.student_id
                where card.school_id=a.school_id and card.year_id=a.year_id and card.term_id=t.id and card.class_id=a.class_id)
            """+(after==null?"":" and (t.id,c.id)>(:term,:class)")+" order by t.id,c.id limit :limit")
            .param("school",school).param("actor",actor).param("limit",limit);
        if(after!=null)query.param("term",after.term()).param("class",after.cls());
        return query.query(AssignedReportReviewCohort.class).list();
    }

    private int reviewGrants(String actor,UUID school) {
        return (schools.hasPermission(actor,school,"reports.cards.approve")?APPROVER:0)
            | (schools.hasPermission(actor,school,"reports.cards.publish")?PUBLISHER:0);
    }

    private static ResponseStatusException forbidden() { return new ResponseStatusException(HttpStatus.FORBIDDEN); }
}
