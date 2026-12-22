package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.Instant;
import java.time.ZoneId;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.HexFormat;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.beans.factory.annotation.Value;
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
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/classes/{classId}/attendance/{date}")
class Attendance {
    private final AttendanceService attendance;
    Attendance(AttendanceService attendance) { this.attendance=attendance; }

    @GetMapping
    List<AttendanceMark> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
            @PathVariable UUID classId,@PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,
            @RequestParam(required=false) UUID after) {
        return attendance.list(SchoolDirectory.subject(jwt),school,year,classId,date,limit,after);
    }

    @GetMapping("/roster")
    List<AttendanceRosterRow> roster(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID classId,
            @PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,
            @RequestParam(defaultValue="") @Size(max=40) String after) {
        return attendance.roster(SchoolDirectory.subject(jwt),school,year,classId,date,limit,after);
    }

    @GetMapping("/batch/capabilities")
    org.springframework.http.ResponseEntity<AttendanceBatchOptions> batchCapabilities(@AuthenticationPrincipal Jwt jwt,
            @PathVariable UUID school,@PathVariable UUID year,@PathVariable UUID classId,
            @PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date) {
        return org.springframework.http.ResponseEntity.ok().cacheControl(org.springframework.http.CacheControl.noStore())
            .body(attendance.batchCapabilities(SchoolDirectory.subject(jwt),school,year,classId,date));
    }

    @PutMapping("/batch")
    org.springframework.http.ResponseEntity<AttendanceBatchResult> batch(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID classId,
            @PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date,@Valid @RequestBody AttendanceBatchInput body) {
        return org.springframework.http.ResponseEntity.ok().cacheControl(org.springframework.http.CacheControl.noStore())
            .body(attendance.batch(SchoolDirectory.subject(jwt),school,year,classId,date,body));
    }

    @PutMapping("/batch/reviewed")
    ResponseEntity<ReviewedAttendanceReceipt> reviewedBatch(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID classId,
            @PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date,@Valid @RequestBody ReviewedAttendanceInput body) {
        var save=attendance.reviewedBatch(SchoolDirectory.subject(jwt),school,year,classId,date,body);
        return ResponseEntity.status(save.replayed()?HttpStatus.OK:HttpStatus.CREATED).cacheControl(CacheControl.noStore())
            .body(save.receipt());
    }

    @PostMapping("/batch/reviewed/verify")
    ResponseEntity<ReviewedAttendanceVerification> verifyReviewedBatch(@AuthenticationPrincipal Jwt jwt,
            @PathVariable UUID school,@PathVariable UUID year,@PathVariable UUID classId,
            @PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date,
            @Valid @RequestBody ReviewedAttendanceInput body) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(attendance.verifyReviewedBatch(SchoolDirectory.subject(jwt),school,year,classId,date,body));
    }

    @GetMapping("/batch/reviewed/capabilities")
    ResponseEntity<ReviewedAttendanceCapabilities> reviewedCapabilities(@AuthenticationPrincipal Jwt jwt,
            @PathVariable UUID school,@PathVariable UUID year,@PathVariable UUID classId,
            @PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(attendance.reviewedCapabilities(SchoolDirectory.subject(jwt),school,year,classId,date));
    }

    @PutMapping("/{student}")
    AttendanceMark mark(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
            @PathVariable UUID classId,@PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate date,
            @PathVariable UUID student,@Valid @RequestBody AttendanceInput body) {
        return attendance.mark(SchoolDirectory.subject(jwt),school,year,classId,date,student,body);
    }
}

enum AttendanceStatus { PRESENT, ABSENT, LATE, EXCUSED }
record AttendanceMark(UUID studentId,AttendanceStatus status,long revision) {}
record AttendanceRosterRow(UUID studentId,String studentNumber,String displayName,AttendanceStatus status,Long revision) {}
record AttendanceInput(@NotNull @Pattern(regexp="PRESENT|ABSENT|LATE|EXCUSED") String status,
                       @JsonDeserialize(using=AttendanceRevisionToken.class)
                       @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record AttendanceBatchItem(@NotNull UUID studentId,@NotNull @Pattern(regexp="PRESENT|ABSENT|LATE|EXCUSED") String status,
                           @JsonDeserialize(using=AttendanceRevisionToken.class)
                           @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
final class AttendanceRevisionToken extends JsonDeserializer<Long> {
    @Override public Long deserialize(JsonParser parser,DeserializationContext context) throws IOException {
        if(!parser.hasToken(JsonToken.VALUE_NUMBER_INT))
            return context.reportInputMismatch(Long.class,"Expected an exact attendance revision integer");
        return parser.getLongValue();
    }
}
record AttendanceBatchInput(@NotNull @Size(min=1,max=50) List<@NotNull @Valid AttendanceBatchItem> marks) {}
record AttendanceBatchResult(List<AttendanceMark> marks) {}
record ReviewedAttendanceInput(@NotNull UUID operationId,
        @NotNull @Size(min=1,max=50) List<@NotNull @Valid AttendanceBatchItem> marks) {}
record ReviewedAttendanceReceipt(UUID operationId,int appliedCount) {}
record ReviewedAttendanceVerification(@JsonInclude(JsonInclude.Include.ALWAYS) ReviewedAttendanceReceipt receipt) {}
record ReviewedAttendanceCapabilities(boolean enabled) {}
record ReviewedAttendanceSave(ReviewedAttendanceReceipt receipt,boolean replayed) {}
record StoredAttendanceReceipt(UUID yearId,UUID classId,LocalDate sessionDate,String reviewDigest,int appliedCount) {
    boolean matches(UUID year,UUID cls,LocalDate date,String digest) {
        return yearId.equals(year)&&classId.equals(cls)&&sessionDate.equals(date)&&reviewDigest.equals(digest);
    }
}
record AttendanceBatchOptions(boolean requiresApprovalForExisting,boolean closed) {}
record AttendanceWindow(LocalDate startsOn,LocalDate endsOn,String timezone) {}

@Service
class AttendanceService {
    private static final String REVIEWED_MODULE="attendance_reviewed_batches";
    private final JdbcClient db;
    private final SchoolService schools;

    private final ClassStaffService staff;
    @Value("${eduverse.withdrawal.attendance-guard-enabled:false}")
    private boolean withdrawalAttendanceGuardEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean withdrawalCrossDomainGatesApproved;
    AttendanceService(JdbcClient db,SchoolService schools,ClassStaffService staff) {
        this.db=db; this.schools=schools; this.staff=staff;
    }

    @Transactional
    List<AttendanceMark> list(String actor,UUID school,UUID year,UUID classId,LocalDate date,int limit,UUID after) {
        authorize(actor,school,year,classId,date,false,false);
        String sql="""
            select student_id,status,revision from class_attendance
            where school_id=:school and year_id=:year and class_id=:class and session_date=:date
            """;
        var query=scope(sql+(after==null?"":" and student_id>:after")+" order by student_id limit :limit",
            school,year,classId,date).param("limit",limit);
        if (after!=null) query.param("after",after);
        return query.query(AttendanceMark.class).list();
    }

    @Transactional
    List<AttendanceRosterRow> roster(String actor,UUID school,UUID year,UUID classId,LocalDate date,int limit,String after) {
        authorize(actor,school,year,classId,date,false,true);
        return scope("""
            select s.id as student_id,s.student_number,s.display_name,a.status,a.revision
            from student_placement p
            join student s on s.school_id=p.school_id and s.id=p.student_id
            left join class_attendance a on a.school_id=p.school_id and a.year_id=p.year_id
                and a.class_id=p.class_id and a.student_id=p.student_id and a.session_date=:date
            where p.school_id=:school and p.year_id=:year and p.class_id=:class and s.student_number>:after
            order by s.student_number limit :limit
            """,school,year,classId,date).param("limit",limit).param("after",after)
            .query(AttendanceRosterRow.class).list();
    }

    @Transactional
    AttendanceMark mark(String actor,UUID school,UUID year,UUID classId,LocalDate date,UUID student,AttendanceInput body) {
        authorizeProspective(actor,school,year,classId,date);
        boolean editsExisting=body.expectedRevision()!=0;
        verifyDirectEdit(school,year,classId,date,editsExisting);
        guardProspective(actor,school,year,classId,date,List.of(student),editsExisting,false);
        var saved=applyMark(actor,school,year,classId,date,student,body);
        guardProspective(actor,school,year,classId,date,List.of(student),editsExisting,false);
        return saved;
    }

    @Transactional
    AttendanceBatchOptions batchCapabilities(String actor,UUID school,UUID year,UUID classId,LocalDate date) {
        authorize(actor,school,year,classId,date,true,false);
        boolean closed=SchoolCalendarService.closed(db,school,year,classId,date);
        return new AttendanceBatchOptions(requiresCorrectionApproval(db,school),closed);
    }

    @Transactional
    AttendanceBatchResult batch(String actor,UUID school,UUID year,UUID classId,LocalDate date,AttendanceBatchInput body) {
        authorizeProspective(actor,school,year,classId,date);
        boolean editsExisting=body.marks().stream().anyMatch(item->item.expectedRevision()!=0);
        verifyDirectEdit(school,year,classId,date,editsExisting);
        var ordered=orderedMarks(body.marks());
        var students=ordered.stream().map(AttendanceBatchItem::studentId).toList();
        guardProspective(actor,school,year,classId,date,students,editsExisting,false);
        var result=writeBatch(actor,school,year,classId,date,body.marks(),ordered);
        guardProspective(actor,school,year,classId,date,students,editsExisting,false);
        return result;
    }

    @Transactional
    ReviewedAttendanceSave reviewedBatch(String actor,UUID school,UUID year,UUID classId,LocalDate date,
            ReviewedAttendanceInput body) {
        // Optional school cutover precedes existing attendance/class/calendar/correction
        // locks, then the reviewed module and this actor+operation key.
        authorizeProspective(actor,school,year,classId,date);
        boolean editsExisting=body.marks().stream().anyMatch(item->item.expectedRevision()!=0);
        verifyDirectEdit(school,year,classId,date,editsExisting);
        SchoolModuleService.lock(db,school,REVIEWED_MODULE,true);
        reproveReviewed(actor,school,year,classId,date);
        var ordered=orderedMarks(body.marks());
        var digest=digest(school,year,classId,date,ordered);

        lockReviewedOperation(actor,school,body.operationId(),false);
        reproveReviewed(actor,school,year,classId,date);
        verifyRoster(school,year,classId,ordered);
        var previous=findReviewedReceipt(actor,school,body.operationId());
        if(previous.isPresent()){
            var receipt=previous.get();
            if(!receipt.matches(year,classId,date,digest))
                throw new ResponseStatusException(HttpStatus.CONFLICT,"This operation is already bound to a different attendance review");
            reproveReviewed(actor,school,year,classId,date);
            verifyRoster(school,year,classId,ordered);
            return new ReviewedAttendanceSave(new ReviewedAttendanceReceipt(body.operationId(),receipt.appliedCount()),true);
        }

        // Exact historical replay above never consults participation evidence.
        // Only the new reviewed operation is a prospective writer.
        var students=ordered.stream().map(AttendanceBatchItem::studentId).toList();
        guardProspective(actor,school,year,classId,date,students,editsExisting,true);
        writeBatch(actor,school,year,classId,date,body.marks(),ordered);
        // A mark may have waited for a row or foreign-key lock. Reprove authority after the last
        // write; any denial also rolls back all the marks and audit rows just written here.
        reproveReviewed(actor,school,year,classId,date);
        verifyRoster(school,year,classId,ordered);
        db.sql("""
            insert into reviewed_attendance_receipt(school_id,actor_subject,operation_id,year_id,class_id,session_date,review_digest,applied_count)
            values(:school,:actor,:operation,:year,:class,:date,:digest,:count)
            """).param("school",school).param("actor",actor).param("operation",body.operationId())
            .param("year",year).param("class",classId).param("date",date).param("digest",digest).param("count",ordered.size()).update();
        // The receipt insertion has its own possible FK waits. Recheck the
        // whole batch, policy and current clock after the final write.
        guardProspective(actor,school,year,classId,date,students,editsExisting,true);
        return new ReviewedAttendanceSave(new ReviewedAttendanceReceipt(body.operationId(),ordered.size()),false);
    }

    @Transactional(readOnly=true)
    ReviewedAttendanceVerification verifyReviewedBatch(String actor,UUID school,UUID year,UUID classId,LocalDate date,
            ReviewedAttendanceInput body) {
        // Acquire the same policy locks in the same order as PUT. No attendance rows are read or written.
        authorize(actor,school,year,classId,date,true,false);
        verifyDirectEdit(school,year,classId,date,body.marks().stream().anyMatch(item->item.expectedRevision()!=0));
        SchoolModuleService.lock(db,school,REVIEWED_MODULE,true);
        reproveReviewed(actor,school,year,classId,date);
        var ordered=orderedMarks(body.marks());
        var digest=digest(school,year,classId,date,ordered);
        lockReviewedOperation(actor,school,body.operationId(),true);
        reproveReviewed(actor,school,year,classId,date);
        verifyRoster(school,year,classId,ordered);
        var receipt=findReviewedReceipt(actor,school,body.operationId())
            .filter(saved->saved.matches(year,classId,date,digest))
            .map(saved->new ReviewedAttendanceReceipt(body.operationId(),saved.appliedCount()));
        reproveReviewed(actor,school,year,classId,date);
        verifyRoster(school,year,classId,ordered);
        // A null observation is neither a proof that no request is in flight nor authorization to retry.
        return new ReviewedAttendanceVerification(receipt.orElse(null));
    }

    @Transactional(readOnly=true)
    ReviewedAttendanceCapabilities reviewedCapabilities(String actor,UUID school,UUID year,UUID classId,LocalDate date) {
        authorize(actor,school,year,classId,date,true,false);
        SchoolModuleService.lock(db,school,REVIEWED_MODULE,true);
        reproveReviewed(actor,school,year,classId,date);
        return new ReviewedAttendanceCapabilities(true);
    }

    private void lockReviewedOperation(String actor,UUID school,UUID operation,boolean shared) {
        String kind=shared?"pg_advisory_xact_lock_shared":"pg_advisory_xact_lock";
        db.sql("select 1 from (select "+kind+"(hashtextextended(:key,0))) as reviewed_batch_lock")
            .param("key","eduverse:attendance-reviewed:"+school+":"+operation+":"+actor).query(Integer.class).single();
    }

    private Optional<StoredAttendanceReceipt> findReviewedReceipt(String actor,UUID school,UUID operation) {
        db.sql("select set_config('eduverse.attendance_receipt_actor',:actor,true)").param("actor",actor).query(String.class).single();
        return db.sql("""
            select year_id,class_id,session_date,review_digest,applied_count from reviewed_attendance_receipt
            where school_id=:school and actor_subject=:actor and operation_id=:operation
            """).param("school",school).param("actor",actor).param("operation",operation)
            .query(StoredAttendanceReceipt.class).optional();
    }

    private void reproveReviewed(String actor,UUID school,UUID year,UUID classId,LocalDate date) {
        if(!canAccess(actor,school,year,classId,true,false)) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        validateWindow(school,year,classId,date,true);
        if(!db.sql("""
            select coalesce(setting.enabled,catalog.default_enabled)
            from school_module_catalog catalog left join school_module_setting setting
                on setting.school_id=:school and setting.module_key=catalog.module_key
            where catalog.module_key=:module
            """).param("school",school).param("module",REVIEWED_MODULE).query(Boolean.class).single())
            throw new ResponseStatusException(HttpStatus.NOT_FOUND);
    }

    private void verifyRoster(UUID school,UUID year,UUID classId,List<AttendanceBatchItem> ordered) {
        if(db.sql("""
            select count(*) from student_placement where school_id=:school and year_id=:year and class_id=:class and student_id in (:students)
            """).param("school",school).param("year",year).param("class",classId)
            .param("students",ordered.stream().map(AttendanceBatchItem::studentId).toList()).query(Integer.class).single()!=ordered.size())
            throw new ResponseStatusException(HttpStatus.NOT_FOUND);
    }

    private static String digest(UUID school,UUID year,UUID classId,LocalDate date,List<AttendanceBatchItem> ordered) {
        var canonical=new StringBuilder("eduverse-attendance-review-v1\n").append(school).append('\n')
            .append(year).append('\n').append(classId).append('\n').append(date).append('\n');
        for(var mark:ordered) canonical.append(mark.studentId()).append(':').append(mark.status())
            .append(':').append(mark.expectedRevision()).append('\n');
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256")
                .digest(canonical.toString().getBytes(StandardCharsets.UTF_8)));
        } catch(NoSuchAlgorithmException impossible) { throw new IllegalStateException("SHA-256 unavailable",impossible); }
    }

    private static List<AttendanceBatchItem> orderedMarks(List<AttendanceBatchItem> input) {
        var known=new HashSet<UUID>();
        if(!input.stream().map(AttendanceBatchItem::studentId).allMatch(known::add))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Each learner may be marked only once per batch");
        // A stable write order avoids opposite-order locks across concurrent batches.
        return input.stream().sorted(Comparator.comparing(AttendanceBatchItem::studentId)).toList();
    }

    private AttendanceBatchResult writeBatch(String actor,UUID school,UUID year,UUID classId,LocalDate date,
            List<AttendanceBatchItem> input,List<AttendanceBatchItem> ordered) {
        var result=new HashMap<UUID,AttendanceMark>();
        for(var item:ordered) result.put(item.studentId(),applyMark(actor,school,year,classId,date,item.studentId(),
            new AttendanceInput(item.status(),item.expectedRevision())));
        return new AttendanceBatchResult(input.stream().map(item->result.get(item.studentId())).toList());
    }

    private void verifyDirectEdit(UUID school,UUID year,UUID classId,LocalDate date,boolean editsExisting) {
        if(SchoolCalendarService.closed(db,school,year,classId,date))
            throw new ResponseStatusException(HttpStatus.LOCKED,"Published school calendar closure blocks direct attendance marking");
        if(editsExisting&&requiresCorrectionApproval(db,school))
            throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY,"This school requires an approved correction to change a recorded mark");
    }

    private AttendanceMark applyMark(String actor,UUID school,UUID year,UUID classId,LocalDate date,UUID student,AttendanceInput body) {
        boolean onRoster=db.sql("""
            select exists(select 1 from student_placement where school_id=:school and year_id=:year
                and class_id=:class and student_id=:student)
            """).param("school",school).param("year",year).param("class",classId).param("student",student)
            .query(Boolean.class).single();
        if (!onRoster) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        var sql=body.expectedRevision()==0 ? """
            insert into class_attendance(school_id,year_id,class_id,session_date,student_id,status,revision)
            values(:school,:year,:class,:date,:student,:status,1) on conflict do nothing
            returning student_id,status,revision
            """ : """
            update class_attendance set status=:status,revision=revision+1
            where school_id=:school and year_id=:year and class_id=:class and session_date=:date
                and student_id=:student and revision=:expected
            returning student_id,status,revision
            """;
        var write=scope(sql,school,year,classId,date).param("student",student).param("status",body.status());
        if (body.expectedRevision()!=0) write.param("expected",body.expectedRevision());
        var saved=write.query(AttendanceMark.class).optional().orElseThrow(()->new ResponseStatusException(
            HttpStatus.CONFLICT,"Attendance was changed; reload before saving"));
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,
                attendance_session_date,attendance_status,attendance_revision)
            values(:id,:school,:actor,'academic.attendance.marked',:student,:class,:date,:status,:revision)
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("student",student).param("class",classId).param("date",date)
            .param("status",saved.status().name()).param("revision",saved.revision()).update();
        return saved;
    }

    private JdbcClient.StatementSpec scope(String sql,UUID school,UUID year,UUID classId,LocalDate date) {
        return db.sql(sql).param("school",school).param("year",year).param("class",classId).param("date",date);
    }

    private void authorizeProspective(String actor,UUID school,UUID year,UUID classId,LocalDate date){
        if(withdrawalAttendanceGuardEnabled){
            schools.scope(school);
            if(!canAccess(actor,school,year,classId,true,false))throw new ResponseStatusException(HttpStatus.FORBIDDEN);
            // No other domain locks have been taken. Never upgrade this
            // shared school cutover guard in a prospective writer.
            EnrollmentCutoverLock.prospectiveWriter(db,school);
        }
        authorize(actor,school,year,classId,date,true,false);
    }

    private void guardProspective(String actor,UUID school,UUID year,UUID classId,LocalDate date,
            List<UUID> students,boolean editsExisting,boolean reviewed){
        if(!withdrawalAttendanceGuardEnabled)return;
        // Operator assertions are rollout prerequisites, not proof of
        // cross-domain completeness. Both flags default off. No migration
        // grants V127 to the app; incomplete configuration fails closed.
        if(!withdrawalCrossDomainGatesApproved||!db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single())throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
        if(reviewed)reproveReviewed(actor,school,year,classId,date);
        else{
            if(!canAccess(actor,school,year,classId,true,false))throw new ResponseStatusException(HttpStatus.FORBIDDEN);
            validateWindow(school,year,classId,date,true);
        }
        verifyDirectEdit(school,year,classId,date,editsExisting);
        // Fresh database wall clock, not transaction_timestamp/statement
        // time cached before a potentially blocking domain/receipt write.
        Instant observed=db.sql("select clock_timestamp()").query(OffsetDateTime.class).single().toInstant();
        for(UUID student:students){
            var exact=new WithdrawalParticipationEvidence.Scope(school,student,year,classId);
            requireParticipationObservation(WithdrawalParticipationEvidence.onSchoolDate(db,exact,date));
            // Even a pre-cutoff dated mark must not be directly backfilled
            // or edited when the immutable stored onset has already passed.
            requireParticipationObservation(WithdrawalParticipationEvidence.atInstant(db,exact,observed));
        }
    }

    private static void requireParticipationObservation(WithdrawalParticipationEvidence.Observation observation){
        switch(observation){
            case NO_RECORDED_CUTOFF,BEFORE_RECORDED_CUTOFF -> {}
            case SCOPE_ABSENT -> throw new ResponseStatusException(HttpStatus.NOT_FOUND);
            case UNVERIFIED_RECORDED_EVIDENCE,EXCLUDED_BY_CUTOFF -> throw new ResponseStatusException(HttpStatus.CONFLICT);
        }
    }

    private void authorize(String actor,UUID school,UUID year,UUID classId,LocalDate date,boolean write,boolean named) {
        schools.scope(school);
        if (!canAccess(actor,school,year,classId,write,named)) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        SchoolModuleService.lock(db,school,"attendance",true);
        ClassStaffService.scopedLock(db,school,year,classId,actor,true);
        if (!canAccess(actor,school,year,classId,write,named)) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        validateWindow(school,year,classId,date,write);
    }

    void validateWindow(UUID school,UUID year,UUID classId,LocalDate date,boolean write) {
        var window=db.sql("""
            select y.starts_on,y.ends_on,s.timezone from academic_class c
            join academic_year y on y.school_id=c.school_id and y.id=c.year_id
            join school s on s.id=c.school_id where c.school_id=:school and c.year_id=:year and c.id=:class
            """).param("school",school).param("year",year).param("class",classId)
            .query(AttendanceWindow.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        if (date.isBefore(window.startsOn()) || date.isAfter(window.endsOn()) ||
                (write && date.isAfter(LocalDate.now(ZoneId.of(window.timezone()))))) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Date is outside the attendance window");
        }
    }

    static boolean requiresCorrectionApproval(JdbcClient db,UUID school) {
        String key="attendance-corrections-required";
        SchoolModuleService.lock(db,school,key,true);
        return db.sql("""
            select coalesce(setting.enabled,catalog.default_enabled)
            from school_module_catalog catalog left join school_module_setting setting
                on setting.school_id=:school and setting.module_key=catalog.module_key
            where catalog.module_key=:module
            """).param("school",school).param("module",key).query(Boolean.class).single();
    }

    private boolean canAccess(String actor,UUID school,UUID year,UUID classId,boolean write,boolean named) {
        String permission=write?"attendance.manage":"attendance.read";
        if (schools.hasPermission(actor,school,permission) && (!named || schools.hasPermission(actor,school,"students.read"))) return true;
        return staff.assigned(actor,school,year,classId,write) && db.sql("""
            select not exists(select 1 from school_module_setting
                where school_id=:school and module_key='attendance' and not enabled)
            """).param("school",school).query(Boolean.class).single();
    }
}
