package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.util.List;
import java.util.Locale;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.HttpHeaders;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}")
class ReportCardReleases {
    private final ReportCardReleaseService reports;
    ReportCardReleases(ReportCardReleaseService reports) { this.reports=reports; }

    @GetMapping("/academic-years/{year}/terms/{term}/students/{student}/report-card/review")
    ResponseEntity<ReviewedReportCard> review(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID student) {
        return response(reports.review(SchoolDirectory.subject(jwt),school,year,term,student));
    }

    @GetMapping("/academic-years/{year}/terms/{term}/students/{student}/report-card/source-review")
    ResponseEntity<ReleasedReportSourceReview> sourceReview(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID student,
            @RequestParam @Min(1) @Max(9007199254740991L) long version,HttpServletRequest request) {
        var compare=request.getParameterValues("compareAttendance");
        if(compare!=null&&(compare.length!=1||!List.of("true","false").contains(compare[0])))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return response(reports.sourceReview(SchoolDirectory.subject(jwt),school,year,term,student,version,
            compare!=null&&compare[0].equals("true")));
    }

    @PutMapping("/academic-years/{year}/terms/{term}/students/{student}/report-card/review")
    ResponseEntity<ReviewedReportCard> change(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID student,@Valid @RequestBody ReviewReportCard input) {
        return response(reports.change(SchoolDirectory.subject(jwt),school,year,term,student,input));
    }

    @GetMapping("/my-report-cards")
    ResponseEntity<List<FamilyReportSummary>> listOwn(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return response(reports.listReleased(SchoolDirectory.subject(jwt),school,null,limit,after));
    }

    @GetMapping("/my-report-cards/children/{child}")
    ResponseEntity<List<FamilyReportSummary>> listChild(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID child,@RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,
            @RequestParam(required=false) UUID after) {
        return response(reports.listReleased(SchoolDirectory.subject(jwt),school,child,limit,after));
    }

    @GetMapping("/academic-years/{year}/terms/{term}/my-report-card")
    ResponseEntity<FamilyReportCard> mine(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID term) {
        return response(reports.released(SchoolDirectory.subject(jwt),school,year,term,null));
    }

    // A separate path prevents an older server from silently ignoring the exact read precondition.
    @GetMapping("/academic-years/{year}/terms/{term}/my-report-card/exact")
    ResponseEntity<FamilyReportCard> exactOwn(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID term,HttpServletRequest request,HttpServletResponse output) {
        output.setHeader(HttpHeaders.CACHE_CONTROL,CacheControl.noStore().getHeaderValue());
        var expected=ExactOwnReportSelection.from(request);
        return response(reports.releasedOwnExact(SchoolDirectory.subject(jwt),school,year,term,expected));
    }

    @GetMapping("/academic-years/{year}/terms/{term}/my-report-card/children/{child}")
    ResponseEntity<FamilyReportCard> child(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID child,HttpServletResponse output) {
        output.setHeader(HttpHeaders.CACHE_CONTROL,CacheControl.noStore().getHeaderValue());
        return response(reports.released(SchoolDirectory.subject(jwt),school,year,term,child));
    }

    // The listed selection must still be current for this exact linked child, not a newer report.
    @GetMapping("/academic-years/{year}/terms/{term}/my-report-card/children/{child}/exact")
    ResponseEntity<FamilyReportCard> exactChild(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID child,
            HttpServletRequest request,HttpServletResponse output) {
        output.setHeader(HttpHeaders.CACHE_CONTROL,CacheControl.noStore().getHeaderValue());
        var expected=ExactOwnReportSelection.from(request);
        return response(reports.releasedChildExact(SchoolDirectory.subject(jwt),school,year,term,child,expected));
    }

    private static <T> ResponseEntity<T> response(T body) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(body);
    }
}

record ReviewReportCard(@NotBlank @Pattern(regexp="APPROVE|RELEASE|WITHDRAW") String action,
                        @NotNull @Min(0) @Max(9007199254740990L) Long expectedReviewRevision,
                        @NotNull @Min(1) @Max(9007199254740991L) Long version) {}
enum ReportExamSources { NOT_INCLUDED, NO_CAPTURED_REFERENCES, UNAVAILABLE, WITHDRAWN_REFERENCE,
    NEWER_RELEASED_REFERENCE, CAPTURED_REFERENCES_DELIVERABLE }
enum ReportAttendanceSources { NOT_INCLUDED, NOT_VERSIONED, UNAVAILABLE, CAPTURED_ROWS_MATCH, CAPTURED_ROWS_DIFFER }
record ReleasedReportSourceReview(long version,ReportExamSources examSources,ReportAttendanceSources attendanceSources) {}
record ReleasedReportSourceSections(boolean exams,boolean attendance) {}

record ReportReviewStatus(long reviewRevision,Long approvedVersion,Long releasedVersion) {}
record ReportChangeAuthority(boolean permitted,boolean placed,boolean scoped) {}
record ReviewedReportCard(ReportReviewStatus review,ReportCardDraft current) {}
record FamilyExamMark(String examTitle,String subjectLabel,String status,java.math.BigDecimal points,
                      java.math.BigDecimal maximumPoints,String gradeLabel) {}
record FamilyReportCard(long version,String studentName,String classLabel,String section,String termLabel,String templateLabel,
                        List<ReportTemplateSection> sections,List<FamilyExamMark> exams,List<DraftAttendance> attendance,
                        String teacherRemarks,String principalRemarks) {}
record FamilyReportSummary(UUID cursor,UUID yearId,UUID termId,String termLabel,String templateLabel,long version) {}
record ExactOwnReportSelection(UUID cursor,long version) {
    private static final String CURSOR_HEADER="X-Eduverse-Report-Cursor";
    private static final String VERSION_HEADER="X-Eduverse-Report-Version";

    static ExactOwnReportSelection from(HttpServletRequest request) {
        String cursorText=single(request,CURSOR_HEADER), versionText=single(request,VERSION_HEADER);
        if(cursorText.length()!=36||!versionText.matches("[1-9][0-9]{0,15}"))throw badInput();
        try {
            UUID cursor=UUID.fromString(cursorText);
            long version=Long.parseLong(versionText);
            if(!cursor.toString().equals(cursorText)||version>9_007_199_254_740_991L)throw badInput();
            return new ExactOwnReportSelection(cursor,version);
        } catch(IllegalArgumentException invalid) { throw badInput(); }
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
record CardReleaseIdentity(UUID studentId,UUID id,long revision,long releasedVersion) {}

@Service
class ReportCardReleaseService {
    // Keep the same exact historical mark identity and exam-published basis as approval and family delivery.
    private static final String PINNED_DELIVERY="""
        delivery.school_id=m.school_id and delivery.exam_id=m.exam_id and delivery.student_id=m.student_id
          and delivery.mark_version=selected."markVersion"
        """;
    private static final String PUBLISHED_EXAM="e.state='PUBLISHED'";
    private static final String ORIGINAL_REPORT_EXAM_SCOPE="e.year_id=card.year_id and e.term_id=card.term_id and e.class_id=card.class_id";
    private static final String EXACT_SOURCE_REVIEW="""
        select card.school_id,card.year_id,card.term_id,card.class_id,card.student_id,card.id as card_id,revision.version,
             revision.snapshot->'sections' as sections,revision.snapshot->'exams' as exam_refs
        from school_report_card card
        join school_report_card_review review on review.school_id=card.school_id and review.card_id=card.id
        join school_report_card_revision revision on revision.school_id=review.school_id and revision.card_id=review.card_id
            and revision.version=review.released_version
        join student_placement p on p.school_id=card.school_id and p.year_id=card.year_id
            and p.class_id=card.class_id and p.student_id=card.student_id
        join academic_term t on t.school_id=card.school_id and t.year_id=card.year_id and t.id=card.term_id
        where card.school_id=:school and card.year_id=:year and card.term_id=:term and card.student_id=:student
            and review.released_version=:version
        """;
    static final String FAMILY_LIST_DELIVERY="""
                and (:attendance or not jsonb_path_exists(revision.snapshot,'$.sections[*] ? (@.kind == "ATTENDANCE_SUMMARY")'))
                and (:exams or not jsonb_path_exists(revision.snapshot,'$.sections[*] ? (@.kind == "EXAM_RESULTS")'))
                and not exists (
                    select 1 from jsonb_to_recordset(revision.snapshot->'exams') as selected("examId" uuid,"markVersion" bigint)
                    where not exists (
                        select 1 from exam_mark_delivery delivery
                        join exam_session e on e.school_id=delivery.school_id and e.id=delivery.exam_id and e.state='PUBLISHED'
                        where delivery.school_id=card.school_id and delivery.student_id=card.student_id
                            and delivery.exam_id=selected."examId" and delivery.mark_version=selected."markVersion"
                            and delivery.withdrawn_at is null and
            """+ORIGINAL_REPORT_EXAM_SCOPE+"\n"+"""
                        ))
            """;
    private final JdbcClient db;
    private final SchoolService schools;
    private final ReportCardDraftService drafts;
    private final ReportCardAvailabilityService availability;

    ReportCardReleaseService(JdbcClient db,SchoolService schools,ReportCardDraftService drafts,ReportCardAvailabilityService availability) {
        this.db=db; this.schools=schools; this.drafts=drafts; this.availability=availability;
    }

    @Transactional
    ReviewedReportCard review(String actor,UUID school,UUID year,UUID term,UUID student) {
        var scope=drafts.scope(actor,school,year,term,student,null);
        // Observe the exact current draft and its review pointers in one statement.
        // A prior approved or released version can legitimately remain visible beside a newer draft.
        return db.sql("""
            select card.id as card_id,card.revision,current_draft.template_id,current_draft.version,
                   current_draft.snapshot::text as content,coalesce(review.review_revision,0::bigint) as review_revision,
                   review.approved_version,review.released_version
            from school_report_card card
            join school_report_card_revision current_draft on current_draft.school_id=card.school_id
                and current_draft.card_id=card.id and current_draft.version=card.revision
            left join school_report_card_review review on review.school_id=card.school_id and review.card_id=card.id
            where card.school_id=:school and card.year_id=:year and card.term_id=:term
                and card.student_id=:student and card.class_id=:class
            """).param("school",school).param("year",year).param("term",term)
            .param("student",student).param("class",scope.classId())
            .query((r,n)->new ReviewedReportCard(
                new ReportReviewStatus(r.getLong("review_revision"),r.getObject("approved_version",Long.class),
                    r.getObject("released_version",Long.class)),
                new ReportCardDraft(r.getObject("card_id",UUID.class),r.getObject("template_id",UUID.class),
                    r.getLong("revision"),r.getLong("version"),drafts.decode(r.getString("content")))))
            .optional().orElseThrow(ReportCardReleaseService::notFound);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ReviewedReportCard change(String actor,UUID school,UUID year,UUID term,UUID student,ReviewReportCard input) {
        String permission=input.action().equals("APPROVE")?"reports.cards.approve":"reports.cards.publish";
        var originalScope=drafts.scope(actor,school,year,term,student,permission);
        var card=drafts.card(school,year,term,student,true);
        schools.require(actor,school,permission);
        var previous=status(school,card.id());
        if(previous.reviewRevision()!=input.expectedReviewRevision()) throw conflict();
        var snapshot=drafts.version(school,card,null);
        String update;
        Long signalVersion=null;
        switch(input.action()) {
            case "APPROVE" -> {
                if(card.revision()!=input.version()||input.version().equals(previous.approvedVersion())) throw conflict();
                if(!sourcesCurrent(school,card.id(),student,snapshot,true)) throw conflict();
                // Exact source locks can wait; approval still needs current authority before writing.
                schools.require(actor,school,permission);
                update="approved_version=:version";
            }
            case "RELEASE" -> {
                if(card.revision()!=input.version()||!input.version().equals(previous.approvedVersion())
                    ||input.version().equals(previous.releasedVersion())) throw conflict();
                if(!sourcesCurrent(school,card.id(),student,snapshot,true)) throw conflict();
                signalVersion=availability.captureFirstRelease(school,card.id(),student,input.version());
                schools.require(actor,school,permission);
                update="released_version=:version,signal_version=:signal";
            }
            case "WITHDRAW" -> {
                if(!input.version().equals(previous.releasedVersion())) throw conflict();
                update="released_version=null,signal_version=null";
            }
            default -> throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        }
        key("""
            insert into school_report_card_review(school_id,card_id) values(:school,:card) on conflict do nothing
            """,school,card.id()).update();
        var change=key("update school_report_card_review set "+update+
            ",review_revision=review_revision+1 where school_id=:school and card_id=:card",school,card.id());
        if(!input.action().equals("WITHDRAW")) change.param("version",input.version());
        if(input.action().equals("RELEASE")) change.param("signal",signalVersion,java.sql.Types.BIGINT);
        change.update();
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,:action,:card,:student)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action","reports.cards."+input.action().toLowerCase(Locale.ROOT))
            .param("card",card.id()).param("student",student).update();
        var current=status(school,card.id());
        // State DML, first release capture, audit and final status may have
        // waited after the earlier grant checks. Re-observe current authority
        // and the exact original placed class without acquiring new locks.
        requireCurrentChange(actor,school,year,term,student,originalScope.classId(),permission);
        return new ReviewedReportCard(current,snapshot);
    }

    private void requireCurrentChange(String actor,UUID school,UUID year,UUID term,UUID student,UUID cls,String permission) {
        var current=db.sql("""
            with active_member as materialized (
                select m.school_id,m.subject from school_membership m
                join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active
            ), effective_grants as materialized (
                select distinct rp.permission from active_member m
                join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                where rp.permission in (:permission,'academics.manage')
                  and not exists (
                    select 1 from school_module_catalog mod
                    left join school_module_setting pref on pref.school_id=m.school_id and pref.module_key=mod.module_key
                    where mod.module_key=split_part(rp.permission,'.',1) and not coalesce(pref.enabled,mod.default_enabled)
                  )
            ), exact_placement as materialized (
                select p.school_id,p.year_id,p.class_id from student_placement p
                join academic_class c on c.school_id=p.school_id and c.year_id=p.year_id and c.id=p.class_id
                join student s on s.school_id=p.school_id and s.id=p.student_id
                join academic_term t on t.school_id=p.school_id and t.year_id=p.year_id and t.id=:term
                where p.school_id=:school and p.year_id=:year and p.student_id=:student and p.class_id=:class
            )
            select exists(select 1 from effective_grants where permission=:permission) permitted,
                exists(select 1 from exact_placement) placed,
                (exists(select 1 from effective_grants where permission='academics.manage') or
                 exists(select 1 from class_staff a
                    join active_member m on m.school_id=a.school_id and m.subject=a.subject
                    join exact_placement p on p.school_id=a.school_id and p.year_id=a.year_id and p.class_id=a.class_id
                    where a.subject=:actor)) scoped
            """).param("actor",actor).param("school",school).param("year",year).param("term",term)
            .param("student",student).param("class",cls).param("permission",permission).query(ReportChangeAuthority.class).single();
        if(!current.permitted())throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(!current.placed()||!current.scoped())throw notFound();
    }

    @Transactional
    List<FamilyReportSummary> listReleased(String actor,UUID school,UUID child,int limit,UUID after) {
        schools.scope(school);
        String relation=child==null?"student_account":"guardian_relationship";
        String linkFilter=child==null?"":" and relation.student_id=:child";
        var link=db.sql("""
            select relation.student_id from
            """+relation+"""
             relation join school s on s.id=relation.school_id and s.active
             join school_membership member on member.school_id=relation.school_id and member.subject=:actor and member.active
             where relation.school_id=:school and relation.subject=:actor and relation.revoked_at is null
            """+linkFilter).param("school",school).param("actor",actor);
        if(child!=null) link.param("child",child);
        UUID student=link.query(UUID.class).optional().orElseThrow(ReportCardReleaseService::notFound);
        boolean attendance=moduleEnabled(school,"attendance");
        boolean exams=moduleEnabled(school,"exams");
        var sql="""
            select card.id as cursor,card.year_id,card.term_id,revision.snapshot->>'termLabel' as term_label,
                revision.snapshot->>'templateLabel' as template_label,revision.version
            from school_report_card card
            join school_report_card_review review on review.school_id=card.school_id and review.card_id=card.id
            join school_report_card_revision revision on revision.school_id=card.school_id and revision.card_id=card.id
                and revision.version=review.released_version
            join school s on s.id=card.school_id and s.active
            join school_membership member on member.school_id=card.school_id and member.subject=:actor and member.active
            where card.school_id=:school and card.student_id=:student
                and exists(select 1 from
            """+relation+"""
             link where link.school_id=card.school_id and link.student_id=card.student_id
                    and link.subject=:actor and link.revoked_at is null)
            """;
        var query=db.sql(sql+FAMILY_LIST_DELIVERY+(after==null?"":" and card.id>:after")+" order by card.id limit :limit")
            .param("school",school).param("student",student).param("actor",actor).param("attendance",attendance)
            .param("exams",exams).param("limit",limit);
        if(after!=null) query.param("after",after);
        return query.query(FamilyReportSummary.class).list();
    }

    // Internal only: the card ID and learner ID are not part of the public projection.
    record DeliveryProjection(UUID studentId,UUID cardId,FamilyReportCard card) {}

    @Transactional
    FamilyReportCard released(String actor,UUID school,UUID year,UUID term,UUID child) {
        var selected=releasedForDelivery(actor,school,year,term,child);
        if(child!=null) {
            // Re-check the same linked child's current release after reading its snapshot and sources.
            // No fallback to a replacement report, and a newer draft alone does not change this release.
            findReleased(actor,school,year,term,child,
                new ExactOwnReportSelection(selected.cardId(),selected.card().version()));
        }
        return selected.card();
    }

    @Transactional
    FamilyReportCard releasedOwnExact(String actor,UUID school,UUID year,UUID term,ExactOwnReportSelection expected) {
        return readReleased(actor,school,year,term,null,java.util.Objects.requireNonNull(expected)).card();
    }

    @Transactional
    FamilyReportCard releasedChildExact(String actor,UUID school,UUID year,UUID term,UUID child,
            ExactOwnReportSelection expected) {
        return readReleased(actor,school,year,term,java.util.Objects.requireNonNull(child),
            java.util.Objects.requireNonNull(expected)).card();
    }

    @Transactional
    DeliveryProjection releasedForDelivery(String actor,UUID school,UUID year,UUID term,UUID child) {
        return readReleased(actor,school,year,term,child,null);
    }

    private DeliveryProjection readReleased(String actor,UUID school,UUID year,UUID term,UUID child,ExactOwnReportSelection expected) {
        schools.scope(school);
        var ref=findReleased(actor,school,year,term,child,expected);
        var version=drafts.version(school,new ReportCardIdentity(ref.id(),ref.revision()),ref.releasedVersion());
        if(!sourcesCurrent(school,ref.id(),ref.studentId(),version,false)) throw notFound();
        // Reading the immutable snapshot and the source settings must not replace current authority.
        if(expected!=null)findReleased(actor,school,year,term,child,expected);
        var content=version.content();
        var exams=content.exams().stream().map(e->new FamilyExamMark(e.examTitle(),e.subjectLabel(),e.status(),e.points(),
            e.maximumPoints(),e.gradeLabel())).toList();
        var card=new FamilyReportCard(version.version(),content.studentName(),content.classLabel(),content.section(),
            content.termLabel(),content.templateLabel(),content.sections(),exams,content.attendance(),content.teacherRemarks(),content.principalRemarks());
        return new DeliveryProjection(ref.studentId(),ref.id(),card);
    }

    private CardReleaseIdentity findReleased(String actor,UUID school,UUID year,UUID term,UUID child,ExactOwnReportSelection expected) {
        String link=child==null
            ? " and exists(select 1 from student_account a where a.school_id=c.school_id and a.student_id=c.student_id and a.subject=:actor and a.revoked_at is null)"
            : " and c.student_id=:child and exists(select 1 from guardian_relationship a where a.school_id=c.school_id and a.student_id=c.student_id and a.subject=:actor and a.revoked_at is null)";
        var query=db.sql("""
            select c.student_id,c.id,c.revision,r.released_version from school_report_card c
            join school s on s.id=c.school_id and s.active
            join school_membership m on m.school_id=c.school_id and m.subject=:actor and m.active
            join school_report_card_review r on r.school_id=c.school_id and r.card_id=c.id and r.released_version is not null
            where c.school_id=:school and c.year_id=:year and c.term_id=:term
            """+link+(expected==null?"":" and c.id=:expectedCard and r.released_version=:expectedVersion"))
            .param("school",school).param("year",year).param("term",term).param("actor",actor);
        if(child!=null) query.param("child",child);
        if(expected!=null) query.param("expectedCard",expected.cursor()).param("expectedVersion",expected.version());
        return query.query(CardReleaseIdentity.class).optional().orElseThrow(ReportCardReleaseService::notFound);
    }

    @Transactional(readOnly=true)
    ReleasedReportSourceReview sourceReview(String actor,UUID school,UUID year,UUID term,UUID student,long version,
            boolean compareAttendance) {
        schools.scope(school);
        requireSourceReview(actor,school);
        var sections=sourceSections(school,year,term,student,version);
        requireSourceReview(actor,school);
        ReportAttendanceSources attendance=sections.attendance()?ReportAttendanceSources.NOT_VERSIONED:ReportAttendanceSources.NOT_INCLUDED;
        boolean attendanceLocked=false;
        if(compareAttendance&&sections.attendance()&&hasAttendanceEvidence(school,year,term,student,version)) {
            attendance=ReportAttendanceSources.UNAVAILABLE;
            if(canReviewAttendance(actor,school)) attendanceLocked=moduleEnabled(school,"attendance");
        }
        // Acquire settings in legacy attendance -> exam order; no card, mark, or attendance row locks.
        boolean examsEnabled=sections.exams()&&moduleEnabled(school,"exams");
        requireSourceReview(actor,school);
        if(attendanceLocked&&canReviewAttendance(actor,school))
            attendance=compareAttendanceEvidence(school,year,term,student,version);
        ReportExamSources exams=sections.exams()?ReportExamSources.UNAVAILABLE:ReportExamSources.NOT_INCLUDED;
        if(examsEnabled&&canReviewExamSources(actor,school))
            exams=examinePinnedSources(school,year,term,student,version);

        // Exact pointer and active report and independently required source grants after the waits.
        requireSourceReview(actor,school);
        sourceSections(school,year,term,student,version);
        requireSourceReview(actor,school);
        if(sections.exams()&&exams!=ReportExamSources.UNAVAILABLE&&!canReviewExamSources(actor,school))
            exams=ReportExamSources.UNAVAILABLE;
        if(attendanceLocked&&!canReviewAttendance(actor,school))
            attendance=ReportAttendanceSources.UNAVAILABLE;
        return new ReleasedReportSourceReview(version,exams,attendance);
    }

    private boolean hasAttendanceEvidence(UUID school,UUID year,UUID term,UUID student,long version) {
        return sourceKey("""
            with exact as (
            """+EXACT_SOURCE_REVIEW+"""
            ) select exists(select 1 from school_report_attendance_evidence evidence
                where evidence.school_id=exact.school_id and evidence.card_id=exact.card_id
                  and evidence.report_version=exact.version) from exact
            """,school,year,term,student,version).query(Boolean.class).optional()
            .orElseThrow(ReportCardReleaseService::notFound);
    }

    private boolean canReviewAttendance(String actor,UUID school) {
        // current school-wide attendance.read, not an inferred staff-assignment fallback.
        return schools.hasPermission(actor,school,"attendance.read");
    }

    private ReportAttendanceSources compareAttendanceEvidence(UUID school,UUID year,UUID term,UUID student,long version) {
        return sourceKey("""
            with exact as (
            """+EXACT_SOURCE_REVIEW+"""
            ), evidence_basis as materialized (
                select exact.*,ev.term_start,ev.term_end,ev.salt,ev.digest from exact
                join school_report_attendance_evidence ev on ev.school_id=exact.school_id
                    and ev.card_id=exact.card_id and ev.report_version=exact.version
                where ev.format_version=1 and ev.term_end-ev.term_start between 0 and 365 and octet_length(ev.digest)=32
            ), attendance_rows as materialized (
            """+ReportAttendanceEvidenceFormat.ROWS+"""
            )
            select basis.digest =
            """+ReportAttendanceEvidenceFormat.DIGEST+"""
            from evidence_basis basis
            """,school,year,term,student,version).query(Boolean.class).optional()
            .map(same->same?ReportAttendanceSources.CAPTURED_ROWS_MATCH:ReportAttendanceSources.CAPTURED_ROWS_DIFFER)
            .orElse(ReportAttendanceSources.UNAVAILABLE);
    }

    private ReleasedReportSourceSections sourceSections(UUID school,UUID year,UUID term,UUID student,long version) {
        return sourceKey("""
            with exact as (
            """+EXACT_SOURCE_REVIEW+"""
            ) select coalesce(jsonb_path_exists(sections,'$[*] ? (@.kind == "EXAM_RESULTS")'),false) as exams,
                coalesce(jsonb_path_exists(sections,'$[*] ? (@.kind == "ATTENDANCE_SUMMARY")'),false) as attendance from exact
            """,school,year,term,student,version).query(ReleasedReportSourceSections.class).optional()
            .orElseThrow(ReportCardReleaseService::notFound);
    }

    private ReportExamSources examinePinnedSources(UUID school,UUID year,UUID term,UUID student,long version) {
        return sourceKey("""
            with exact as (
            """+EXACT_SOURCE_REVIEW+"""
            ), bounded as (
                select *,case when jsonb_typeof(exam_refs)='array'
                    then case when jsonb_array_length(exam_refs)<=100 then exam_refs end end as pins from exact
            ), selected as (
                select b.school_id,b.year_id,b.term_id,b.class_id,b.student_id,
                    case when item->>'examId' ~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
                        then (item->>'examId')::uuid end as "examId",
                    case when jsonb_typeof(item->'markVersion')='number' and item->>'markVersion' ~ '^[1-9][0-9]{0,15}$'
                        then (item->>'markVersion')::bigint end as "markVersion"
                from bounded b cross join lateral jsonb_array_elements(b.pins) as items(item)
            ), facts as (
                select selected."examId",selected."markVersion",delivery.withdrawn_at,
                    delivery.mark_version is not null and coalesce(
            """+PUBLISHED_EXAM+"""
                    ,false) as deliverable,
                    coalesce(latest.mark_version>selected."markVersion" and latest.withdrawn_at is null,false) as newer
                from selected
                left join exam_mark m on m.school_id=selected.school_id and m.exam_id=selected."examId"
                    and m.student_id=selected.student_id and m.year_id=selected.year_id and m.class_id=selected.class_id
                left join exam_session e on e.school_id=m.school_id and e.id=m.exam_id
                    and e.year_id=selected.year_id and e.term_id=selected.term_id and e.class_id=selected.class_id
                left join exam_mark_delivery delivery on e.id is not null and
            """+PINNED_DELIVERY+"""
                left join exam_mark_delivery latest on latest.school_id=m.school_id and latest.exam_id=m.exam_id
                    and latest.student_id=m.student_id and latest.mark_version=m.released_version
            )
            select case
                when pins is null or exists(select 1 from facts where "examId" is null or "markVersion" is null
                      or "markVersion">9007199254740991) then 'UNAVAILABLE'
                when not exists(select 1 from facts) then 'NO_CAPTURED_REFERENCES'
                when exists(select 1 from facts where withdrawn_at is not null) then 'WITHDRAWN_REFERENCE'
                when exists(select 1 from facts where not deliverable) then 'UNAVAILABLE'
                when exists(select 1 from facts where newer) then 'NEWER_RELEASED_REFERENCE'
                else 'CAPTURED_REFERENCES_DELIVERABLE'
                end from bounded
            """,school,year,term,student,version).query(String.class).optional().map(ReportExamSources::valueOf)
            .orElseThrow(ReportCardReleaseService::notFound);
    }

    private void requireSourceReview(String actor,UUID school) {
        schools.require(actor,school,"reports.cards.publish");
        schools.require(actor,school,"academics.manage");
    }

    private boolean canReviewExamSources(String actor,UUID school) {
        return schools.hasPermission(actor,school,"exams.manage")&&schools.hasPermission(actor,school,"exams.marks.publish");
    }

    private JdbcClient.StatementSpec sourceKey(String sql,UUID school,UUID year,UUID term,UUID student,long version) {
        return db.sql(sql).param("school",school).param("year",year).param("term",term)
            .param("student",student).param("version",version);
    }

    private boolean sourcesCurrent(UUID school,UUID card,UUID student,ReportCardDraft draft,boolean lock) {
        var kinds=draft.content().sections().stream().map(ReportTemplateSection::kind).toList();
        if(kinds.contains("ATTENDANCE_SUMMARY")&&!moduleEnabled(school,"attendance")) return false;
        if(kinds.contains("EXAM_RESULTS")&&!moduleEnabled(school,"exams")) return false;
        if(draft.content().exams().isEmpty()) return true;
        long matched=key("""
            with accepted as (
                select m.exam_id from school_report_card_revision revision
                join school_report_card card on card.school_id=revision.school_id and card.id=revision.card_id
                cross join lateral jsonb_to_recordset(revision.snapshot->'exams') as selected("examId" uuid,"markVersion" bigint)
                join exam_mark m on m.school_id=revision.school_id and m.exam_id=selected."examId"
                    and m.student_id=card.student_id
                join exam_mark_delivery delivery on
            """+PINNED_DELIVERY+"""
                    and delivery.withdrawn_at is null
                join exam_session e on e.school_id=m.school_id and e.id=m.exam_id and
            """+PUBLISHED_EXAM+"\n"+"""
                where revision.school_id=:school and revision.card_id=:card and revision.version=:version
                    and card.student_id=:student and
            """+ORIGINAL_REPORT_EXAM_SCOPE+"\n"+"""
                    and (not :requireLatest or m.released_version=selected."markVersion")
                order by m.exam_id
            """+(lock?" for share of m,e,delivery":"")+"""
            ) select count(*) from accepted
            """,school,card).param("student",student).param("version",draft.version()).param("requireLatest",lock).query(Long.class).single();
        return matched==draft.content().exams().size();
    }

    private boolean moduleEnabled(UUID school,String module) {
        SchoolModuleService.lock(db,school,module,true);
        return db.sql("""
            select coalesce(setting.enabled,catalog.default_enabled) from school_module_catalog catalog
            left join school_module_setting setting on setting.school_id=:school and setting.module_key=catalog.module_key
            where catalog.module_key=:module
            """).param("school",school).param("module",module).query(Boolean.class).single();
    }

    private ReportReviewStatus status(UUID school,UUID card) {
        return key("select review_revision,approved_version,released_version from school_report_card_review where school_id=:school and card_id=:card",
            school,card).query(ReportReviewStatus.class).optional().orElse(new ReportReviewStatus(0,null,null));
    }

    private JdbcClient.StatementSpec key(String sql,UUID school,UUID card) {
        return db.sql(sql).param("school",school).param("card",card);
    }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
    private static ResponseStatusException conflict() { return new ResponseStatusException(HttpStatus.CONFLICT); }
}
