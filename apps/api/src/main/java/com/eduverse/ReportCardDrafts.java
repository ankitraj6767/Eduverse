package com.eduverse;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.temporal.ChronoUnit;
import java.util.List;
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
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/terms/{term}/students/{student}/report-card")
class ReportCardDrafts {
    private final ReportCardDraftService reports;
    ReportCardDrafts(ReportCardDraftService reports) { this.reports=reports; }

    @GetMapping("/context")
    ResponseEntity<ReportCardScope> context(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID student) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(reports.context(SchoolDirectory.subject(jwt),school,year,term,student));
    }

    @GetMapping
    ResponseEntity<ReportCardDraft> read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID student,
            @RequestParam(required=false) @Min(1) @Max(9007199254740991L) Long version) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(reports.read(SchoolDirectory.subject(jwt),school,year,term,student,version));
    }

    @PutMapping
    ResponseEntity<ReportCardDraft> draft(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID student,@RequestBody @Valid NewReportCardDraft input) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(reports.draft(SchoolDirectory.subject(jwt),school,year,term,student,input));
    }
}

record NewReportCardDraft(@NotNull UUID templateId,@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision,
                          @Size(max=1600) String teacherRemarks,@Size(max=1600) String principalRemarks) {}
record ReportCardIdentity(UUID id,long revision) {}
record ReportCardScope(UUID classId,String classLabel,String section,String studentName,String termLabel,LocalDate startsOn,LocalDate endsOn) {}
record DraftExamMark(UUID examId,long markVersion,String examTitle,String subjectLabel,String status,
                     BigDecimal points,BigDecimal maximumPoints,String gradeLabel) {}
record DraftAttendance(String status,int recordedDays) {}
record CardInputs(List<DraftExamMark> exams,List<DraftAttendance> attendance) {}
record InternalAttendanceEvidence(UUID salt,byte[] digest,OffsetDateTime capturedAt) {}
record StoredReportInput(String content,byte[] evidenceDigest,OffsetDateTime sourceCapturedAt) {}
record CapturedReportInputs(CardInputs inputs,InternalAttendanceEvidence attendanceEvidence) {}
record CardContent(String studentName,String classLabel,String section,String termLabel,String templateLabel,
                   List<ReportTemplateSection> sections,List<DraftExamMark> exams,List<DraftAttendance> attendance,
                   String teacherRemarks,String principalRemarks) {}
record ReportCardDraft(UUID id,UUID templateId,long cardRevision,long version,CardContent content) {}

@Service
class ReportCardDraftService {
    private static final String DRAFT="reports.cards.draft";
    private final JdbcClient db;
    private final SchoolService schools;
    private final ClassStaffService staff;
    private final ReportCardTemplateService templates;
    private final ObjectMapper json;
    ReportCardDraftService(JdbcClient db,SchoolService schools,ClassStaffService staff,
            ReportCardTemplateService templates,ObjectMapper json) {
        this.db=db; this.schools=schools; this.staff=staff; this.templates=templates; this.json=json;
    }

    @Transactional
    ReportCardScope context(String actor,UUID school,UUID year,UUID term,UUID student) {
        return scope(actor,school,year,term,student,DRAFT);
    }

    @Transactional
    ReportCardDraft read(String actor,UUID school,UUID year,UUID term,UUID student,Long version) {
        scope(actor,school,year,term,student,DRAFT);
        final ReportCardDraft selected;
        try {
            selected=version(school,card(school,year,term,student,false),version);
        } catch (ResponseStatusException unavailable) {
            if(unavailable.getStatusCode()==HttpStatus.NOT_FOUND) scope(actor,school,year,term,student,DRAFT);
            throw unavailable;
        }
        // The class-scoped lock or snapshot read may have waited after the
        // original grant check. Reprove before returning the same selection.
        scope(actor,school,year,term,student,DRAFT);
        return selected;
    }

    @Transactional
    ReportCardDraft draft(String actor,UUID school,UUID year,UUID term,UUID student,NewReportCardDraft input) {
        var target=scope(actor,school,year,term,student,DRAFT);
        var template=templates.get(actor,school,input.templateId());
        var kinds=template.sections().stream().map(ReportTemplateSection::kind).toList();
        String teacher=remark(input.teacherRemarks(),kinds.contains("TEACHER_REMARKS"));
        String principal=remark(input.principalRemarks(),kinds.contains("PRINCIPAL_REMARKS"));
        if(principal!=null) schools.require(actor,school,"reports.cards.approve");

        boolean examsRequested=kinds.contains("EXAM_RESULTS"), attendanceRequested=kinds.contains("ATTENDANCE_SUMMARY");
        if(attendanceRequested) requireModule(school,"attendance");
        if(examsRequested) requireModule(school,"exams");
        var captured=capture(school,year,term,student,target,examsRequested,attendanceRequested,
            attendanceRequested&&canCaptureAttendanceEvidence(actor,school,year,target.classId()));
        var inputs=captured.inputs();
        if(inputs.exams().size()>100) throw new ResponseStatusException(HttpStatus.CONFLICT,"Report-card exam count exceeds this template's supported limit");
        ReportCardIdentity identity;
        if(input.expectedRevision()==0) {
            UUID id=UUID.randomUUID();
            int count=key("""
                insert into school_report_card(school_id,id,year_id,term_id,class_id,student_id)
                values(:school,:id,:year,:term,:class,:student) on conflict do nothing
                """,school,year,term,student).param("id",id).param("class",target.classId()).update();
            if(count==0) throw conflict();
            identity=new ReportCardIdentity(id,0);
        } else {
            identity=card(school,year,term,student,true);
            if(identity.revision()!=input.expectedRevision()) throw conflict();
            String previousPrincipal=version(school,identity,null).content().principalRemarks();
            if(previousPrincipal!=null&&!schools.hasPermission(actor,school,"reports.cards.approve")) {
                if(!kinds.contains("PRINCIPAL_REMARKS")) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
                principal=previousPrincipal;
            }
        }
        var content=new CardContent(target.studentName(),target.classLabel(),target.section(),target.termLabel(),
            template.label(),template.sections(),inputs.exams(),inputs.attendance(),teacher,principal);
        long version=identity.revision()+1;
        db.sql("""
            insert into school_report_card_revision(school_id,card_id,version,template_id,snapshot)
            values(:school,:card,:version,:template,cast(:snapshot as jsonb))
            """).param("school",school).param("card",identity.id()).param("version",version)
            .param("template",template.id()).param("snapshot",encode(content)).update();
        if(captured.attendanceEvidence()!=null&&canCaptureAttendanceEvidence(actor,school,year,target.classId()))
            storeAttendanceEvidence(school,identity.id(),version,target,captured.attendanceEvidence());
        db.sql("update school_report_card set revision=:version where school_id=:school and id=:card")
            .param("version",version).param("school",school).param("card",identity.id()).update();
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,'reports.cards.draft-version-created',:card,:student)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("card",identity.id()).param("student",student).update();
        return new ReportCardDraft(identity.id(),template.id(),version,version,content);
    }

    ReportCardScope scope(String actor,UUID school,UUID year,UUID term,UUID student,String permission) {
        schools.scope(school);
        if(permission!=null) schools.require(actor,school,permission);
        else if(!schools.hasPermission(actor,school,DRAFT)&&!schools.hasPermission(actor,school,"reports.cards.approve")
            &&!schools.hasPermission(actor,school,"reports.cards.publish")) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        var placement=key("""
            select p.class_id,c.label as class_label,c.section,s.display_name as student_name,
                t.label as term_label,t.starts_on,t.ends_on
            from student_placement p join academic_class c on c.school_id=p.school_id and c.year_id=p.year_id and c.id=p.class_id
            join student s on s.school_id=p.school_id and s.id=p.student_id
            join academic_term t on t.school_id=p.school_id and t.year_id=p.year_id and t.id=:term
            where p.school_id=:school and p.year_id=:year and p.student_id=:student
            """,school,year,term,student).query(ReportCardScope.class).optional().orElseThrow(ReportCardDraftService::notFound);
        if(!schools.hasPermission(actor,school,"academics.manage")) {
            ClassStaffService.scopedLock(db,school,year,placement.classId(),actor,true);
            if(!staff.assigned(actor,school,year,placement.classId(),false)) throw notFound();
        }
        return placement;
    }

    private void requireModule(UUID school,String module) {
        SchoolModuleService.lock(db,school,module,true);
        boolean active=db.sql("""
            select coalesce(setting.enabled,catalog.default_enabled)
            from school_module_catalog catalog left join school_module_setting setting
                on setting.school_id=:school and setting.module_key=catalog.module_key
            where catalog.module_key=:module
            """).param("school",school).param("module",module).query(Boolean.class).single();
        if(!active) throw new ResponseStatusException(HttpStatus.CONFLICT);
    }

    private boolean canCaptureAttendanceEvidence(String actor,UUID school,UUID year,UUID cls) {
        // Same active report author/class authority as V35. Not a new attendance browse or review grant.
        return schools.hasPermission(actor,school,DRAFT)
            && (schools.hasPermission(actor,school,"academics.manage")||staff.assigned(actor,school,year,cls,false));
    }

    private CapturedReportInputs capture(UUID school,UUID year,UUID term,UUID student,ReportCardScope scope,
        boolean exams,boolean attendance,boolean authorizedEvidence) {
        boolean evidence=attendance&&authorizedEvidence&&ChronoUnit.DAYS.between(scope.startsOn(),scope.endsOn())<=365;
        UUID salt=UUID.randomUUID();
        var source=key("""
            with released as (
                select e.exam_on as sort_exam_on,e.starts_minute as sort_start_minute,
                    e.id as "examId",v.version as "markVersion",e.title as "examTitle",u.label as "subjectLabel",
                    v.mark_status as status,v.points,p.maximum_points as "maximumPoints",(
                        select b.grade_label from exam_grading_band b where b.school_id=m.school_id and b.scale_id=p.grading_scale_id
                            and v.mark_status='SCORED' and v.points*100>=p.maximum_points*b.minimum_percent
                        order by b.minimum_percent desc limit 1) as "gradeLabel"
                from exam_mark m join exam_session e on e.school_id=m.school_id and e.id=m.exam_id
                join academic_subject u on u.school_id=e.school_id and u.year_id=e.year_id and u.id=e.subject_id
                join exam_mark_policy p on p.school_id=m.school_id and p.exam_id=m.exam_id
                join exam_mark_version v on v.school_id=m.school_id and v.exam_id=m.exam_id and v.student_id=m.student_id and v.version=m.released_version
                where :exams and m.school_id=:school and m.year_id=:year and e.term_id=:term and m.student_id=:student and m.class_id=:class
                    and e.state='PUBLISHED'
                order by e.exam_on,e.starts_minute,e.id limit 101
            ), evidence_basis as (
                select cast(:school as uuid) school_id,cast(:year as uuid) year_id,cast(:term as uuid) term_id,
                       cast(:class as uuid) class_id,cast(:student as uuid) student_id,
                       cast(:start as date) term_start,cast(:end as date) term_end,cast(:salt as uuid) salt
            ), attendance_rows as materialized (
            """+ReportAttendanceEvidenceFormat.ROWS+"""
                where :attendance
            ), counted as (
                select status,count(*) as "recordedDays" from attendance_rows group by status order by status
            )
            select jsonb_build_object('exams',coalesce((
                    select jsonb_agg(to_jsonb(released)-array['sort_exam_on','sort_start_minute']
                        order by sort_exam_on,sort_start_minute,"examId") from released),'[]'::jsonb),
                'attendance',coalesce((
                    select jsonb_agg(to_jsonb(counted) order by status) from counted),'[]'::jsonb))::text as content,
                case when :evidence then
            """+ReportAttendanceEvidenceFormat.DIGEST+"""
                end as evidence_digest,
                statement_timestamp() as source_captured_at from evidence_basis basis
            """,school,year,term,student).param("class",scope.classId()).param("start",scope.startsOn()).param("end",scope.endsOn())
            .param("exams",exams).param("attendance",attendance).param("evidence",evidence).param("salt",salt)
            .query(StoredReportInput.class).single();
        try {
            var inputs=json.readValue(source.content(),CardInputs.class);
            var attestation=evidence?new InternalAttendanceEvidence(salt,source.evidenceDigest(),source.sourceCapturedAt()):null;
            return new CapturedReportInputs(inputs,attestation);
        } catch(JsonProcessingException problem) { throw new IllegalStateException(problem); }
    }

    private void storeAttendanceEvidence(UUID school,UUID card,long version,ReportCardScope scope,InternalAttendanceEvidence evidence) {
        db.sql("""
            insert into school_report_attendance_evidence(school_id,card_id,report_version,term_start,term_end,captured_at,salt,digest)
            values(:school,:card,:version,:start,:end,:captured,:salt,:digest)
            """).param("school",school).param("card",card).param("version",version)
            .param("start",scope.startsOn()).param("end",scope.endsOn()).param("captured",evidence.capturedAt())
            .param("salt",evidence.salt()).param("digest",evidence.digest()).update();
    }

    ReportCardIdentity card(UUID school,UUID year,UUID term,UUID student,boolean lock) {
        return key("""
            select id,revision from school_report_card where school_id=:school
                and year_id=:year and term_id=:term and student_id=:student
            """+(lock?" for update":""),school,year,term,student).query(ReportCardIdentity.class).optional()
            .orElseThrow(ReportCardDraftService::notFound);
    }

    ReportCardDraft version(UUID school,ReportCardIdentity card,Long requested) {
        var row=db.sql("""
            select template_id,version,snapshot::text as content from school_report_card_revision
            where school_id=:school and card_id=:card and version=:version
            """).param("school",school).param("card",card.id()).param("version",requested==null?card.revision():requested)
            .query((r,n)->new ReportCardDraft(card.id(),r.getObject("template_id",UUID.class),card.revision(),
                r.getLong("version"),decode(r.getString("content")))).optional();
        return row.orElseThrow(ReportCardDraftService::notFound);
    }

    private String encode(CardContent value) {
        try {return json.writeValueAsString(value);} catch(JsonProcessingException problem) {throw new IllegalStateException(problem);}
    }
    CardContent decode(String value) {
        try {return json.readValue(value,CardContent.class);} catch(JsonProcessingException problem) {throw new IllegalStateException(problem);}
    }

    private JdbcClient.StatementSpec key(String sql,UUID school,UUID year,UUID term,UUID student) {
        return db.sql(sql).param("school",school).param("year",year).param("term",term).param("student",student);
    }

    private static String remark(String input,boolean enabled) {
        if(input==null||input.isBlank()) return null;
        if(!enabled||input.codePoints().anyMatch(ch->(Character.isISOControl(ch)&&ch!='\n'&&ch!='\r')
                ||Character.getType(ch)==Character.FORMAT||Character.getType(ch)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return input.strip();
    }
    private static ResponseStatusException conflict() {return new ResponseStatusException(HttpStatus.CONFLICT);}
    private static ResponseStatusException notFound() {return new ResponseStatusException(HttpStatus.NOT_FOUND);}
}
