package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.DeserializationFeature;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.servlet.http.HttpServletRequest;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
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
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/terms/{term}/classes/{classId}/students/{student}/report-review-status/draft-preview")
class AssignedReportDraftPreview {
    private final AssignedReportDraftPreviewService service;
    AssignedReportDraftPreview(AssignedReportDraftPreviewService service) { this.service=service; }

    @GetMapping(produces=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<AssignedReportDraftPreviewResponse> preview(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID classId,@PathVariable UUID student,
            HttpServletRequest request) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(service.read(SchoolDirectory.subject(jwt),school,year,term,classId,student,
                AssignedReportDraftSelection.from(request)));
    }
}

record AssignedReportDraftSelection(UUID card,long version,long revision) {
    private static final long MAX=9007199254740991L;

    static AssignedReportDraftSelection from(HttpServletRequest request) {
        try {
            String cardValue=single(request,"X-Eduverse-Report-Card");
            if(cardValue.length()!=36)throw badInput();
            UUID card=UUID.fromString(cardValue);
            if(!card.toString().equals(cardValue))throw badInput();
            return new AssignedReportDraftSelection(card,number(single(request,"X-Eduverse-Report-Version"),1),
                number(single(request,"X-Eduverse-Review-Revision"),0));
        } catch(IllegalArgumentException error) { throw badInput(); }
    }

    private static long number(String text,long min) {
        if(!text.matches("0|[1-9][0-9]{0,15}"))throw badInput();
        long number=Long.parseLong(text);
        if(number<min||number>MAX)throw badInput();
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

record ReviewerExamPreview(String examTitle,String subjectLabel,String status,
        @JsonInclude(JsonInclude.Include.ALWAYS) BigDecimal points,
        BigDecimal maximumPoints,@JsonInclude(JsonInclude.Include.ALWAYS) String gradeLabel) {}
record ReviewerPreviewSection(String kind,String heading) {}
record ReviewerAttendancePreview(String status,int recordedDays) {}
record ReviewerDraftContent(String templateLabel,List<ReviewerPreviewSection> sections,
        List<ReviewerExamPreview> exams,List<ReviewerAttendancePreview> attendance,
        @JsonInclude(JsonInclude.Include.ALWAYS) String teacherRemarks,
        @JsonInclude(JsonInclude.Include.ALWAYS) String principalRemarks) {}
record AssignedReportDraftPreviewResponse(UUID schoolId,UUID yearId,UUID termId,UUID classId,UUID studentId,
        UUID cardId,long currentDraftVersion,long reviewRevision,ReviewerDraftContent content) {}
record AssignedReviewerDraftRow(UUID cardId,long version,long reviewRevision,String snapshot) {}

@Service
class AssignedReportDraftPreviewService {
    private static final String APPROVE="reports.cards.approve";
    private final JdbcClient db;
    private final SchoolService schools;
    private final ClassStaffService staff;
    private final ObjectMapper json;
    AssignedReportDraftPreviewService(JdbcClient db,SchoolService schools,ClassStaffService staff,ObjectMapper json) {
        this.db=db;
        this.schools=schools;
        this.staff=staff;
        this.json=json;
    }

    @Transactional(readOnly=true)
    AssignedReportDraftPreviewResponse read(String actor,UUID school,UUID year,UUID term,UUID cls,UUID student,
            AssignedReportDraftSelection selected) {
        schools.scope(school);
        schools.require(actor,school,APPROVE);
        ClassStaffService.scopedLock(db,school,year,cls,actor,true);
        requireAssigned(actor,school,year,cls);
        var exact=db.sql("""
            select card.id as card_id,draft.version,coalesce(review.review_revision,0::bigint) as review_revision,
                   case when card.id=:expectedCard and draft.version=:expectedVersion
                         and coalesce(review.review_revision,0::bigint)=:expectedRevision
                         and octet_length(draft.snapshot::text)<=262144
                        then draft.snapshot::text end as snapshot
            from school_report_card card
            join academic_term t on t.school_id=card.school_id and t.year_id=card.year_id and t.id=card.term_id
            join student_placement p on p.school_id=card.school_id and p.year_id=card.year_id
                and p.class_id=card.class_id and p.student_id=card.student_id
            join school_report_card_revision draft on draft.school_id=card.school_id and draft.card_id=card.id
                and draft.version=card.revision and draft.version>0
            left join school_report_card_review review on review.school_id=card.school_id and review.card_id=card.id
            where card.school_id=:school and card.year_id=:year and card.term_id=:term
                and card.class_id=:class and card.student_id=:student
            """).param("school",school).param("year",year).param("term",term).param("class",cls).param("student",student)
            .param("expectedCard",selected.card()).param("expectedVersion",selected.version()).param("expectedRevision",selected.revision())
            .query(AssignedReviewerDraftRow.class).optional();
        requireAssigned(actor,school,year,cls);
        var row=exact.orElseThrow(AssignedReportDraftPreviewService::notFound);
        if(!row.cardId().equals(selected.card())||row.version()!=selected.version()||row.reviewRevision()!=selected.revision())
            throw new ResponseStatusException(HttpStatus.CONFLICT);
        if(row.snapshot()==null)throw notFound();
        final ReviewerDraftContent content;
        try { content=project(json.reader().with(DeserializationFeature.USE_BIG_DECIMAL_FOR_FLOATS).readTree(row.snapshot())); }
        catch(JsonProcessingException|IllegalArgumentException invalidSnapshot) { throw notFound(); }
        requireAssigned(actor,school,year,cls);
        return new AssignedReportDraftPreviewResponse(school,year,term,cls,student,row.cardId(),row.version(),
            row.reviewRevision(),content);
    }

    static ReviewerDraftContent project(JsonNode snapshot) {
        if(snapshot==null||!snapshot.isObject())throw invalid();
        var sections=new ArrayList<ReviewerPreviewSection>();
        var kinds=new HashSet<String>();
        for(var node:array(snapshot,"sections",4)) {
            String kind=choice(node,"kind",Set.of("EXAM_RESULTS","ATTENDANCE_SUMMARY","TEACHER_REMARKS","PRINCIPAL_REMARKS"));
            if(!kinds.add(kind))throw invalid();
            sections.add(new ReviewerPreviewSection(kind,text(node,"heading",90,false)));
        }
        if(sections.isEmpty())throw invalid();
        var exams=new ArrayList<ReviewerExamPreview>();
        var examIds=new HashSet<UUID>();
        for(var node:array(snapshot,"exams",100)) {
            if(!kinds.contains("EXAM_RESULTS"))throw invalid();
            String pin=text(node,"examId",36,false);
            UUID exam=UUID.fromString(pin);
            if(!exam.toString().equals(pin)||!examIds.add(exam))throw invalid();
            var version=node.get("markVersion");
            if(version==null||!version.isIntegralNumber()||!version.canConvertToLong()||
                    version.longValue()<1||version.longValue()>9007199254740991L)throw invalid();
            String state=choice(node,"status",Set.of("SCORED","ABSENT","EXEMPT"));
            BigDecimal points=amount(node,"points",true);
            BigDecimal maximum=amount(node,"maximumPoints",false);
            String grade=text(node,"gradeLabel",80,true);
            if(maximum.signum()==0||(state.equals("SCORED")?
                    points==null||points.compareTo(maximum)>0:points!=null||grade!=null))throw invalid();
            exams.add(new ReviewerExamPreview(text(node,"examTitle",140,false),text(node,"subjectLabel",100,false),
                state,points,maximum,grade));
        }
        var attendance=new ArrayList<ReviewerAttendancePreview>();
        var attendanceStates=new HashSet<String>();
        for(var node:array(snapshot,"attendance",4)) {
            if(!kinds.contains("ATTENDANCE_SUMMARY"))throw invalid();
            String state=choice(node,"status",Set.of("PRESENT","ABSENT","LATE","EXCUSED"));
            JsonNode days=node.get("recordedDays");
            if(!attendanceStates.add(state)||days==null||!days.isIntegralNumber()||
                    !days.canConvertToInt()||days.intValue()<1)throw invalid();
            attendance.add(new ReviewerAttendancePreview(state,days.intValue()));
        }
        var teacher=text(snapshot,"teacherRemarks",1600,true);
        var principal=text(snapshot,"principalRemarks",1600,true);
        if((teacher!=null&&!kinds.contains("TEACHER_REMARKS"))||
                (principal!=null&&!kinds.contains("PRINCIPAL_REMARKS")))throw invalid();
        return new ReviewerDraftContent(text(snapshot,"templateLabel",120,false),List.copyOf(sections),
            List.copyOf(exams),List.copyOf(attendance),teacher,principal);
    }

    private static JsonNode array(JsonNode node,String key,int max) {
        var value=node.get(key);
        if(value==null||!value.isArray()||value.size()>max)throw invalid();
        return value;
    }

    private static String choice(JsonNode node,String key,Set<String> allowed) {
        String value=text(node,key,32,false);
        if(!allowed.contains(value))throw invalid();
        return value;
    }

    private static String text(JsonNode node,String key,int max,boolean nullable) {
        var value=node.get(key);
        if(nullable&&(value==null||value.isNull()))return null;
        if(value==null||!value.isTextual()||value.textValue().length()>max||
                (!nullable&&value.textValue().isBlank()))throw invalid();
        return value.textValue();
    }

    private static BigDecimal amount(JsonNode node,String key,boolean nullable) {
        var value=node.get(key);
        if(nullable&&(value==null||value.isNull()))return null;
        if(value==null||!value.isNumber())throw invalid();
        var number=value.decimalValue();
        if(number.signum()<0||number.compareTo(new BigDecimal("999999.99"))>0||
                number.stripTrailingZeros().scale()>2)throw invalid();
        return number;
    }

    private static IllegalArgumentException invalid() { return new IllegalArgumentException("Invalid saved report preview"); }

    private void requireAssigned(String actor,UUID school,UUID year,UUID cls) {
        schools.require(actor,school,APPROVE);
        if(!staff.assigned(actor,school,year,cls,false))throw notFound();
    }

    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
}
