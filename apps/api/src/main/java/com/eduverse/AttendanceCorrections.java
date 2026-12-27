package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.time.LocalDate;
import java.util.List;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.format.annotation.DateTimeFormat;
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

@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/classes/{cls}/attendance/{date}/corrections")
class AttendanceCorrections {
    private final AttendanceCorrectionService corrections;
    AttendanceCorrections(AttendanceCorrectionService corrections) { this.corrections=corrections; }

    @GetMapping
    ResponseEntity<List<AttendanceCorrectionView>> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID cls,@PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(corrections.list(SchoolDirectory.subject(jwt),school,year,cls,date,limit,after));
    }

    @GetMapping("/capabilities")
    ResponseEntity<AttendanceCorrectionCapabilities> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID cls,@PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(corrections.capabilities(SchoolDirectory.subject(jwt),school,year,cls,date));
    }

    @GetMapping("/source-marks")
    ResponseEntity<List<AttendanceCorrectionSource>> sourceMarks(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID cls,@PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(corrections.sourceMarks(SchoolDirectory.subject(jwt),school,year,cls,date,limit,after));
    }

    @PostMapping
    ResponseEntity<AttendanceCorrectionView> request(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID cls,@PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date,
            @Valid @RequestBody RequestAttendanceCorrection body) {
        return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore())
            .body(corrections.request(SchoolDirectory.subject(jwt),school,year,cls,date,body));
    }

    @PutMapping("/{id}/decision")
    ResponseEntity<AttendanceCorrectionView> decide(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID cls,@PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date,
            @PathVariable UUID id,@Valid @RequestBody DecideAttendanceCorrection body) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(corrections.decide(SchoolDirectory.subject(jwt),school,year,cls,date,id,body));
    }
}

record RequestAttendanceCorrection(@NotNull UUID studentId,@NotNull @Min(1) @Max(9007199254740990L) Long expectedMarkRevision,
                                   @NotBlank @Pattern(regexp="PRESENT|ABSENT|LATE|EXCUSED") String requestedStatus,
                                   @NotBlank @Size(max=400) String reason) {}
record DecideAttendanceCorrection(@NotNull @Min(0) @Max(0) Long expectedRevision,
                                  @NotBlank @Pattern(regexp="APPROVE|REJECT") String decision,
                                  @NotBlank @Size(max=400) String reason) {}
record AttendanceCorrectionView(UUID id,UUID studentId,String studentName,String originalStatus,String requestedStatus,long originalRevision,
                                String state,long revision,String reason,String decisionReason,boolean canDecide) {}
record AttendanceCorrectionOptions(boolean request,boolean decide) {}
record AttendanceCorrectionCapabilities(boolean canRequest,boolean canDecide,boolean requiresApprovalForExisting,
                                        String classLabel,String section,String yearLabel) {}
record AttendanceCorrectionContext(String classLabel,String section,String yearLabel) {}
record AttendanceCorrectionSource(UUID studentId,String studentName,String status,long revision) {}
record AttendanceCorrectionRecord(UUID studentId,String originalStatus,String requestedStatus,long originalRevision,
                                  String state,long revision,String requestSubject) {}

@Service
class AttendanceCorrectionService {
    private static final String REQUEST="attendance.corrections.request";
    private static final String DECIDE="attendance.corrections.decide";
    private static final String FIELDS="""
        id,student_id,(select s.display_name from student s where s.school_id=attendance_correction.school_id
            and s.id=attendance_correction.student_id) as student_name,
        original_status,requested_status,original_revision,state,revision,reason,decision_reason,
            (:canDecide and request_subject<>:actor and state='PENDING') as can_decide
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    private final ClassStaffService staff;
    private final AttendanceService attendance;
    @Value("${eduverse.withdrawal.attendance-guard-enabled:false}")
    private boolean withdrawalAttendanceGuardEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean withdrawalCrossDomainGatesApproved;

    AttendanceCorrectionService(JdbcClient db,SchoolService schools,ClassStaffService staff,AttendanceService attendance) {
        this.db=db; this.schools=schools; this.staff=staff; this.attendance=attendance;
    }

    @Transactional
    AttendanceCorrectionCapabilities capabilities(String actor,UUID school,UUID year,UUID cls,LocalDate date) {
        var access=allow(actor,school,year,cls,date,true);
        var labels=db.sql("""
            select c.label as class_label,c.section,y.label as year_label from academic_class c
            join academic_year y on y.school_id=c.school_id and y.id=c.year_id
            where c.school_id=:school and c.year_id=:year and c.id=:class
            """).param("school",school).param("year",year).param("class",cls).query(AttendanceCorrectionContext.class)
            .optional().orElseThrow(AttendanceCorrectionService::notFound);
        return new AttendanceCorrectionCapabilities(access.request(),access.decide(),AttendanceService.requiresCorrectionApproval(db,school),
            labels.classLabel(),labels.section(),labels.yearLabel());
    }

    @Transactional
    List<AttendanceCorrectionSource> sourceMarks(String actor,UUID school,UUID year,UUID cls,LocalDate date,int limit,UUID after) {
        if(!allow(actor,school,year,cls,date,true).request()) throw forbidden();
        var sql="""
            select m.student_id,s.display_name as student_name,m.status,m.revision from class_attendance m
            join student s on s.school_id=m.school_id and s.id=m.student_id
            where m.school_id=:school and m.year_id=:year and m.class_id=:class and m.session_date=:date
            """;
        var query=scope(sql+(after==null?"":" and m.student_id>:after")+" order by m.student_id limit :limit",school,year,cls,date)
            .param("limit",limit);
        if(after!=null) query.param("after",after);
        return query.query(AttendanceCorrectionSource.class).list();
    }

    @Transactional
    List<AttendanceCorrectionView> list(String actor,UUID school,UUID year,UUID cls,LocalDate date,int limit,UUID after) {
        var permission=allow(actor,school,year,cls,date,false);
        var query=scope("select "+FIELDS+"""
            from attendance_correction where school_id=:school and year_id=:year and class_id=:class and session_date=:date
                and (:canDecide or request_subject=:actor)
            """+(after==null?"":" and id>:after")+" order by id limit :limit",school,year,cls,date)
            .param("canDecide",permission.decide()).param("actor",actor).param("limit",limit);
        if(after!=null) query.param("after",after);
        return query.query(AttendanceCorrectionView.class).list();
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    AttendanceCorrectionView request(String actor,UUID school,UUID year,UUID cls,LocalDate date,RequestAttendanceCorrection input) {
        // Match the decision path's role -> module -> class/actor lock order.
        schools.scope(school);
        schools.require(actor,school,REQUEST);
        if(withdrawalAttendanceGuardEnabled) EnrollmentCutoverLock.prospectiveWriter(db,school);
        db.sql("select 1 from (select pg_advisory_xact_lock_shared(hashtextextended(:key,0))) as correction_role_lock")
            .param("key","roles:"+school).query(Integer.class).single();
        if(!allow(actor,school,year,cls,date,true).request()) throw forbidden();
        requireHistoricalGuardReady();
        String reason=plain(input.reason());
        var selected=scope("""
            select student_id,status,revision from class_attendance where school_id=:school and year_id=:year and class_id=:class
                and session_date=:date and student_id=:student for share
            """,school,year,cls,date).param("student",input.studentId()).query(AttendanceMark.class).optional();
        // The mark lookup may have waited. Confirm current authority even
        // before returning absence or a conflict. Lock the school's clock
        // row after the domain row, as in the existing decision path.
        if(db.sql("select id from school where id=:school and active for share")
            .param("school",school).query(UUID.class).optional().isEmpty())throw forbidden();
        if(!allow(actor,school,year,cls,date,true).request())throw forbidden();
        var mark=selected.orElseThrow(AttendanceCorrectionService::notFound);
        guardHistoricalCorrection(school,year,cls,date,input.studentId());
        if(input.expectedMarkRevision()!=mark.revision()||mark.status().name().equals(input.requestedStatus())) throw conflict();
        UUID id=UUID.randomUUID();
        int created=scope("""
            insert into attendance_correction(school_id,year_id,class_id,session_date,student_id,id,original_status,requested_status,
                original_revision,reason,request_subject) values(:school,:year,:class,:date,:student,:id,:prior,:wanted,:record,:reason,:actor)
            on conflict do nothing
            """,school,year,cls,date).param("student",input.studentId()).param("id",id).param("prior",mark.status().name())
            .param("wanted",input.requestedStatus()).param("record",mark.revision()).param("reason",reason).param("actor",actor).update();
        if(!allow(actor,school,year,cls,date,true).request())throw forbidden();
        guardHistoricalCorrection(school,year,cls,date,input.studentId());
        if(created!=1) throw conflict();
        audit(actor,school,id,input.studentId(),"academic.attendance.correction-requested");
        // The audit insertion and exact receipt read can also wait. A late
        // denial rolls back this request and its audit in the same transaction.
        if(!allow(actor,school,year,cls,date,true).request())throw forbidden();
        var receipt=view(actor,school,year,cls,date,id,false);
        if(!allow(actor,school,year,cls,date,true).request())throw forbidden();
        guardHistoricalCorrection(school,year,cls,date,input.studentId());
        if(!id.equals(receipt.id())||!input.studentId().equals(receipt.studentId())||
                !mark.status().name().equals(receipt.originalStatus())||mark.revision()!=receipt.originalRevision()||
                !input.requestedStatus().equals(receipt.requestedStatus())||!reason.equals(receipt.reason())||
                !"PENDING".equals(receipt.state())||receipt.revision()!=0||receipt.decisionReason()!=null||receipt.canDecide())
            throw conflict();
        return receipt;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    AttendanceCorrectionView decide(String actor,UUID school,UUID year,UUID cls,LocalDate date,UUID id,DecideAttendanceCorrection input) {
        // School role editors take the exclusive roles:<school> key. Keep
        // role -> attendance module -> exact class/actor order; module/assignment
        // editors use their existing conflicting keys, never a later role lock.
        schools.scope(school);
        schools.require(actor,school,DECIDE);
        boolean approved=input.decision().equals("APPROVE");
        if(approved&&withdrawalAttendanceGuardEnabled) EnrollmentCutoverLock.prospectiveWriter(db,school);
        db.sql("select 1 from (select pg_advisory_xact_lock_shared(hashtextextended(:key,0))) as correction_role_lock")
            .param("key","roles:"+school).query(Integer.class).single();
        if(!allow(actor,school,year,cls,date,true).decide()) throw forbidden();
        if(approved) requireHistoricalGuardReady();
        String reason=plain(input.reason());
        var existing=scope("""
            select student_id,original_status,requested_status,original_revision,state,revision,request_subject from attendance_correction
            where school_id=:school and year_id=:year and class_id=:class and session_date=:date and id=:id for update
            """,school,year,cls,date).param("id",id).query(AttendanceCorrectionRecord.class).optional()
            .orElseThrow(AttendanceCorrectionService::notFound);
        // A locked correction can have waited. Never rely solely on a pre-wait
        // authorization or date observation.
        if(!allow(actor,school,year,cls,date,true).decide()) throw forbidden();
        if(existing.requestSubject().equals(actor)) throw forbidden();
        if(!existing.state().equals("PENDING")||input.expectedRevision()!=existing.revision()) throw conflict();
        if(approved) {
            guardHistoricalCorrection(school,year,cls,date,existing.studentId());
            int changed=scope("""
                update class_attendance set status=:wanted,revision=revision+1
                where school_id=:school and year_id=:year and class_id=:class and session_date=:date
                    and student_id=:student and revision=:record and status=:prior
                """,school,year,cls,date).param("student",existing.studentId()).param("record",existing.originalRevision())
                .param("prior",existing.originalStatus()).param("wanted",existing.requestedStatus()).update();
            if(changed!=1) throw conflict();
        }
        // No audit or terminal decision yet. The mark update may have waited
        // for another attendance transaction. Lock the current school's clock
        // row AFTER domain row waits, and then reprove current authority and
        // school-local date. Branding changes take the conflicting school row;
        // role/module/class locks remain held. A denied reproof rolls back even
        // a mark update already executed in this same transaction.
        if(db.sql("select id from school where id=:school and active for share")
            .param("school",school).query(UUID.class).optional().isEmpty())throw forbidden();
        if(!allow(actor,school,year,cls,date,true).decide())throw forbidden();
        if(approved) {
            guardHistoricalCorrection(school,year,cls,date,existing.studentId());
            db.sql("""
                insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,
                    attendance_session_date,attendance_status,attendance_revision)
                values(:audit,:school,:actor,'academic.attendance.correction-applied',:student,:class,:date,:status,:revision)
                """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
                .param("student",existing.studentId()).param("class",cls).param("date",date)
                .param("status",existing.requestedStatus()).param("revision",existing.originalRevision()+1).update();
        }
        scope("""
            update attendance_correction set state=:state,revision=revision+1,decision_subject=:actor,decision_reason=:reason,decided_at=now()
            where school_id=:school and year_id=:year and class_id=:class and session_date=:date and id=:id
            """,school,year,cls,date).param("id",id).param("state",approved?"APPROVED":"REJECTED").param("actor",actor).param("reason",reason).update();
        audit(actor,school,id,existing.studentId(),approved?"academic.attendance.correction-approved":"academic.attendance.correction-rejected");
        var receipt=view(actor,school,year,cls,date,id,true);
        if(approved&&withdrawalAttendanceGuardEnabled){
            if(!allow(actor,school,year,cls,date,true).decide())throw forbidden();
            guardHistoricalCorrection(school,year,cls,date,existing.studentId());
        }
        return receipt;
    }

    private void requireHistoricalGuardReady(){
        if(!withdrawalAttendanceGuardEnabled)return;
        if(!withdrawalCrossDomainGatesApproved||!db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single())throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
    }

    // Request and approval use only an existing exact mark, not a direct
    // backfill. The historical mark date (not today's onset instant) is
    // compared with immutable approved evidence under the school cutover
    // lock. Rejection closes a pending request without changing a mark.
    private void guardHistoricalCorrection(UUID school,UUID year,UUID cls,LocalDate date,UUID student){
        if(!withdrawalAttendanceGuardEnabled)return;
        requireHistoricalGuardReady();
        var exact=new WithdrawalParticipationEvidence.Scope(school,student,year,cls);
        switch(WithdrawalParticipationEvidence.onSchoolDate(db,exact,date)){
            case NO_RECORDED_CUTOFF,BEFORE_RECORDED_CUTOFF -> {}
            case SCOPE_ABSENT -> throw notFound();
            case UNVERIFIED_RECORDED_EVIDENCE,EXCLUDED_BY_CUTOFF -> throw conflict();
        }
    }

    private AttendanceCorrectionView view(String actor,UUID school,UUID year,UUID cls,LocalDate date,UUID id,boolean decide) {
        return scope("select "+FIELDS+"""
            from attendance_correction where school_id=:school and year_id=:year and class_id=:class and session_date=:date and id=:id
            """,school,year,cls,date).param("canDecide",decide).param("actor",actor).param("id",id)
            .query(AttendanceCorrectionView.class).optional().orElseThrow(AttendanceCorrectionService::notFound);
    }

    private AttendanceCorrectionOptions allow(String actor,UUID school,UUID year,UUID cls,LocalDate date,boolean write) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"attendance",true);
        ClassStaffService.scopedLock(db,school,year,cls,actor,true);
        boolean wide=schools.hasPermission(actor,school,"attendance.manage");
        boolean request=schools.hasPermission(actor,school,REQUEST)&&(wide||staff.assigned(actor,school,year,cls,true));
        boolean decide=schools.hasPermission(actor,school,DECIDE)&&(wide||staff.assigned(actor,school,year,cls,false));
        if(!request&&!decide) throw forbidden();
        attendance.validateWindow(school,year,cls,date,write);
        return new AttendanceCorrectionOptions(request,decide);
    }

    private JdbcClient.StatementSpec scope(String sql,UUID school,UUID year,UUID cls,LocalDate date) {
        return db.sql(sql).param("school",school).param("year",year).param("class",cls).param("date",date);
    }
    private void audit(String actor,UUID school,UUID id,UUID student,String verb) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,:verb,:id,:student)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("id",id).param("student",student).param("verb",verb).update();
    }

    private static String plain(String text) {
        String input=text.strip();
        if(input.isBlank()||input.codePoints().anyMatch(ch->Character.isISOControl(ch)||Character.getType(ch)==Character.FORMAT||Character.getType(ch)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return input;
    }
    private static ResponseStatusException forbidden() { return new ResponseStatusException(HttpStatus.FORBIDDEN); }
    private static ResponseStatusException conflict() { return new ResponseStatusException(HttpStatus.CONFLICT); }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
}
