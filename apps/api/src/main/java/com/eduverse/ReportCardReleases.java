package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.util.List;
import java.util.Locale;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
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

    @GetMapping("/academic-years/{year}/terms/{term}/my-report-card/children/{child}")
    ResponseEntity<FamilyReportCard> child(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID child) {
        return response(reports.released(SchoolDirectory.subject(jwt),school,year,term,child));
    }

    private static <T> ResponseEntity<T> response(T body) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(body);
    }
}

record ReviewReportCard(@NotBlank @Pattern(regexp="APPROVE|RELEASE|WITHDRAW") String action,
                        @NotNull @Min(0) @Max(9007199254740990L) Long expectedReviewRevision,
                        @NotNull @Min(1) @Max(9007199254740991L) Long version) {}
record ReportReviewStatus(long reviewRevision,Long approvedVersion,Long releasedVersion) {}
record ReviewedReportCard(ReportReviewStatus review,ReportCardDraft current) {}
record FamilyExamMark(String examTitle,String subjectLabel,String status,java.math.BigDecimal points,
                      java.math.BigDecimal maximumPoints,String gradeLabel) {}
record FamilyReportCard(long version,String studentName,String classLabel,String section,String termLabel,String templateLabel,
                        List<ReportTemplateSection> sections,List<FamilyExamMark> exams,List<DraftAttendance> attendance,
                        String teacherRemarks,String principalRemarks) {}
record FamilyReportSummary(UUID cursor,UUID yearId,UUID termId,String termLabel,String templateLabel,long version) {}
record CardReleaseIdentity(UUID studentId,UUID id,long revision,long releasedVersion) {}

@Service
class ReportCardReleaseService {
    private final JdbcClient db;
    private final SchoolService schools;
    private final ReportCardDraftService drafts;

    ReportCardReleaseService(JdbcClient db,SchoolService schools,ReportCardDraftService drafts) {
        this.db=db; this.schools=schools; this.drafts=drafts;
    }

    @Transactional
    ReviewedReportCard review(String actor,UUID school,UUID year,UUID term,UUID student) {
        drafts.scope(actor,school,year,term,student,null);
        var card=drafts.card(school,year,term,student,false);
        return new ReviewedReportCard(status(school,card.id()),drafts.version(school,card,null));
    }

    @Transactional
    ReviewedReportCard change(String actor,UUID school,UUID year,UUID term,UUID student,ReviewReportCard input) {
        String permission=input.action().equals("APPROVE")?"reports.cards.approve":"reports.cards.publish";
        drafts.scope(actor,school,year,term,student,permission);
        var card=drafts.card(school,year,term,student,true);
        schools.require(actor,school,permission);
        var previous=status(school,card.id());
        if(previous.reviewRevision()!=input.expectedReviewRevision()) throw conflict();
        var snapshot=drafts.version(school,card,null);
        String update;
        switch(input.action()) {
            case "APPROVE" -> {
                if(card.revision()!=input.version()||input.version().equals(previous.approvedVersion())) throw conflict();
                if(!sourcesCurrent(school,card.id(),student,snapshot,true)) throw conflict();
                update="approved_version=:version";
            }
            case "RELEASE" -> {
                if(card.revision()!=input.version()||!input.version().equals(previous.approvedVersion())
                    ||input.version().equals(previous.releasedVersion())) throw conflict();
                if(!sourcesCurrent(school,card.id(),student,snapshot,true)) throw conflict();
                update="released_version=:version";
            }
            case "WITHDRAW" -> {
                if(!input.version().equals(previous.releasedVersion())) throw conflict();
                update="released_version=null";
            }
            default -> throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        }
        key("""
            insert into school_report_card_review(school_id,card_id) values(:school,:card) on conflict do nothing
            """,school,card.id()).update();
        var change=key("update school_report_card_review set "+update+
            ",review_revision=review_revision+1 where school_id=:school and card_id=:card",school,card.id());
        if(!input.action().equals("WITHDRAW")) change.param("version",input.version());
        change.update();
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,:action,:card,:student)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action","reports.cards."+input.action().toLowerCase(Locale.ROOT))
            .param("card",card.id()).param("student",student).update();
        return new ReviewedReportCard(status(school,card.id()),snapshot);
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
                and (:attendance or not jsonb_path_exists(revision.snapshot,'$.sections[*] ? (@.kind == "ATTENDANCE_SUMMARY")'))
                and (:exams or not jsonb_path_exists(revision.snapshot,'$.sections[*] ? (@.kind == "EXAM_RESULTS")'))
                and not exists (
                    select 1 from jsonb_to_recordset(revision.snapshot->'exams') as selected("examId" uuid,"markVersion" bigint)
                    where not exists (
                        select 1 from exam_mark_delivery delivery
                        join exam_session e on e.school_id=delivery.school_id and e.id=delivery.exam_id and e.state='PUBLISHED'
                        where delivery.school_id=card.school_id and delivery.student_id=card.student_id
                            and delivery.exam_id=selected."examId" and delivery.mark_version=selected."markVersion"
                            and delivery.withdrawn_at is null))
            """;
        var query=db.sql(sql+(after==null?"":" and card.id>:after")+" order by card.id limit :limit")
            .param("school",school).param("student",student).param("actor",actor).param("attendance",attendance)
            .param("exams",exams).param("limit",limit);
        if(after!=null) query.param("after",after);
        return query.query(FamilyReportSummary.class).list();
    }

    @Transactional
    FamilyReportCard released(String actor,UUID school,UUID year,UUID term,UUID child) {
        schools.scope(school);
        String link=child==null
            ? " and exists(select 1 from student_account a where a.school_id=c.school_id and a.student_id=c.student_id and a.subject=:actor and a.revoked_at is null)"
            : " and c.student_id=:child and exists(select 1 from guardian_relationship a where a.school_id=c.school_id and a.student_id=c.student_id and a.subject=:actor and a.revoked_at is null)";
        var query=db.sql("""
            select c.student_id,c.id,c.revision,r.released_version from school_report_card c
            join school s on s.id=c.school_id and s.active
            join school_membership m on m.school_id=c.school_id and m.subject=:actor and m.active
            join school_report_card_review r on r.school_id=c.school_id and r.card_id=c.id and r.released_version is not null
            where c.school_id=:school and c.year_id=:year and c.term_id=:term
            """+link).param("school",school).param("year",year).param("term",term).param("actor",actor);
        if(child!=null) query.param("child",child);
        var ref=query.query(CardReleaseIdentity.class).optional().orElseThrow(ReportCardReleaseService::notFound);
        var version=drafts.version(school,new ReportCardIdentity(ref.id(),ref.revision()),ref.releasedVersion());
        if(!sourcesCurrent(school,ref.id(),ref.studentId(),version,false)) throw notFound();
        var content=version.content();
        var exams=content.exams().stream().map(e->new FamilyExamMark(e.examTitle(),e.subjectLabel(),e.status(),e.points(),
            e.maximumPoints(),e.gradeLabel())).toList();
        return new FamilyReportCard(version.version(),content.studentName(),content.classLabel(),content.section(),
            content.termLabel(),content.templateLabel(),content.sections(),exams,content.attendance(),content.teacherRemarks(),content.principalRemarks());
    }

    private boolean sourcesCurrent(UUID school,UUID card,UUID student,ReportCardDraft draft,boolean lock) {
        var kinds=draft.content().sections().stream().map(ReportTemplateSection::kind).toList();
        if(kinds.contains("ATTENDANCE_SUMMARY")&&!moduleEnabled(school,"attendance")) return false;
        if(kinds.contains("EXAM_RESULTS")&&!moduleEnabled(school,"exams")) return false;
        if(draft.content().exams().isEmpty()) return true;
        long matched=key("""
            with accepted as (
                select m.exam_id from school_report_card_revision revision
                cross join lateral jsonb_to_recordset(revision.snapshot->'exams') as selected("examId" uuid,"markVersion" bigint)
                join exam_mark m on m.school_id=revision.school_id and m.exam_id=selected."examId"
                    and m.student_id=:student
                join exam_mark_delivery delivery on delivery.school_id=m.school_id and delivery.exam_id=m.exam_id
                    and delivery.student_id=m.student_id and delivery.mark_version=selected."markVersion" and delivery.withdrawn_at is null
                join exam_session e on e.school_id=m.school_id and e.id=m.exam_id and e.state='PUBLISHED'
                where revision.school_id=:school and revision.card_id=:card and revision.version=:version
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
