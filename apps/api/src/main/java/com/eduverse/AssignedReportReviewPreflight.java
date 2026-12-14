package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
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
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/terms/{term}/classes/{classId}/students/{student}/report-review-status/preflight")
class AssignedReportReviewPreflight {
    private final AssignedReportReviewPreflightService service;
    AssignedReportReviewPreflight(AssignedReportReviewPreflightService service) { this.service=service; }

    @GetMapping(produces=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<ReportReviewPreflightResult> read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID classId,@PathVariable UUID student,
            HttpServletRequest request) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(service.read(SchoolDirectory.subject(jwt),school,year,term,classId,student,
                ReportReviewIntentSelection.from(request)));
    }
}

enum ReportReviewIntent {
    APPROVE("reports.cards.approve"), RELEASE("reports.cards.publish");
    final String permission;
    ReportReviewIntent(String permission) { this.permission=permission; }

    ReportReviewObservedState observe(AssignedReportReviewStatus status) {
        Long current=status.currentDraftVersion();
        boolean matches=switch(this) {
            case APPROVE -> !current.equals(status.approvedVersion());
            case RELEASE -> current.equals(status.approvedVersion())&&!current.equals(status.releasedVersion());
        };
        return matches?ReportReviewObservedState.MATCHES_RECORDED_STATE:
            ReportReviewObservedState.DOES_NOT_MATCH_RECORDED_STATE;
    }
}
enum ReportReviewObservedState { MATCHES_RECORDED_STATE, DOES_NOT_MATCH_RECORDED_STATE }

record ReportReviewIntentSelection(ReportReviewIntent intent,UUID card,long version,long revision) {
    private static final long MAX=9007199254740991L;

    static ReportReviewIntentSelection from(HttpServletRequest request) {
        try {
            var intent=ReportReviewIntent.valueOf(single(request,"X-Eduverse-Report-Review-Intent"));
            String cardText=single(request,"X-Eduverse-Report-Card");
            if(cardText.length()!=36)throw badInput();
            UUID card=UUID.fromString(cardText);
            if(!card.toString().equals(cardText))throw badInput();
            long version=integer(single(request,"X-Eduverse-Report-Version"),1,MAX);
            long revision=integer(single(request,"X-Eduverse-Review-Revision"),0,MAX-1);
            return new ReportReviewIntentSelection(intent,card,version,revision);
        } catch(IllegalArgumentException error) { throw badInput(); }
    }

    private static long integer(String text,long min,long max) {
        if(!text.matches("0|[1-9][0-9]{0,15}"))throw badInput();
        long number=Long.parseLong(text);
        if(number<min||number>max)throw badInput();
        return number;
    }

    private static String single(HttpServletRequest request,String name) {
        var values=request.getHeaders(name);
        if(values==null||!values.hasMoreElements())throw badInput();
        String value=values.nextElement();
        if(values.hasMoreElements())throw badInput();
        return value;
    }

    private static ResponseStatusException badInput() { return new ResponseStatusException(HttpStatus.BAD_REQUEST); }
}

record ReportReviewPreflightResult(UUID schoolId,UUID yearId,UUID termId,UUID classId,UUID studentId,
        UUID cardId,long currentDraftVersion,long reviewRevision,ReportReviewIntent intent,
        ReportReviewObservedState observedState) {}

@Service
class AssignedReportReviewPreflightService {
    private final SchoolService schools;
    private final ExactReportReviewStatusService statuses;
    AssignedReportReviewPreflightService(SchoolService schools,ExactReportReviewStatusService statuses) {
        this.schools=schools;
        this.statuses=statuses;
    }

    @Transactional(readOnly=true)
    ReportReviewPreflightResult read(String actor,UUID school,UUID year,UUID term,UUID cls,UUID student,
            ReportReviewIntentSelection selection) {
        schools.scope(school);
        schools.require(actor,school,selection.intent().permission);
        // The existing point read joins this transaction and keeps the exact
        // assignment lock alive. It obtains the card and pointers in one snapshot.
        var status=statuses.read(actor,school,year,term,cls,student);
        schools.require(actor,school,selection.intent().permission);
        if(!selection.card().equals(status.cardId())||selection.version()!=status.currentDraftVersion()||
                selection.revision()!=status.reviewRevision())throw new ResponseStatusException(HttpStatus.CONFLICT);
        // This is recorded version state, never a source-freshness check, permit, or write receipt.
        return new ReportReviewPreflightResult(status.schoolId(),status.yearId(),status.termId(),status.classId(),
            status.studentId(),status.cardId(),status.currentDraftVersion(),status.reviewRevision(),
            selection.intent(),selection.intent().observe(status));
    }
}
