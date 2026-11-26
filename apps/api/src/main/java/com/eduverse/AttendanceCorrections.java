package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.time.LocalDate;
import java.util.List;
import java.util.UUID;
import org.springframework.format.annotation.DateTimeFormat;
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
record AttendanceCorrectionView(UUID id,UUID studentId,String originalStatus,String requestedStatus,long originalRevision,
                                String state,long revision,String reason,String decisionReason,boolean canDecide) {}
record AttendanceCorrectionOptions(boolean request,boolean decide) {}
record AttendanceCorrectionRecord(UUID studentId,String originalStatus,String requestedStatus,long originalRevision,
                                  String state,long revision,String requestSubject) {}

@Service
class AttendanceCorrectionService {
    private static final String REQUEST="attendance.corrections.request";
    private static final String DECIDE="attendance.corrections.decide";
    private static final String FIELDS="""
        id,student_id,original_status,requested_status,original_revision,state,revision,reason,decision_reason,
            (:canDecide and request_subject<>:actor and state='PENDING') as can_decide
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    private final ClassStaffService staff;
    private final AttendanceService attendance;

    AttendanceCorrectionService(JdbcClient db,SchoolService schools,ClassStaffService staff,AttendanceService attendance) {
        this.db=db; this.schools=schools; this.staff=staff; this.attendance=attendance;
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

    @Transactional
    AttendanceCorrectionView request(String actor,UUID school,UUID year,UUID cls,LocalDate date,RequestAttendanceCorrection input) {
        var permission=allow(actor,school,year,cls,date,true);
        if(!permission.request()) throw forbidden();
        String reason=plain(input.reason());
        var mark=scope("""
            select student_id,status,revision from class_attendance where school_id=:school and year_id=:year and class_id=:class
                and session_date=:date and student_id=:student for share
            """,school,year,cls,date).param("student",input.studentId()).query(AttendanceMark.class).optional()
            .orElseThrow(AttendanceCorrectionService::notFound);
        if(input.expectedMarkRevision()!=mark.revision()||mark.status().name().equals(input.requestedStatus())) throw conflict();
        UUID id=UUID.randomUUID();
        int created=scope("""
            insert into attendance_correction(school_id,year_id,class_id,session_date,student_id,id,original_status,requested_status,
                original_revision,reason,request_subject) values(:school,:year,:class,:date,:student,:id,:prior,:wanted,:record,:reason,:actor)
            on conflict do nothing
            """,school,year,cls,date).param("student",input.studentId()).param("id",id).param("prior",mark.status().name())
            .param("wanted",input.requestedStatus()).param("record",mark.revision()).param("reason",reason).param("actor",actor).update();
        if(created==0) throw conflict();
        audit(actor,school,id,input.studentId(),"academic.attendance.correction-requested");
        return view(actor,school,year,cls,date,id,permission.decide());
    }

    @Transactional
    AttendanceCorrectionView decide(String actor,UUID school,UUID year,UUID cls,LocalDate date,UUID id,DecideAttendanceCorrection input) {
        if(!allow(actor,school,year,cls,date,true).decide()) throw forbidden();
        String reason=plain(input.reason());
        var existing=scope("""
            select student_id,original_status,requested_status,original_revision,state,revision,request_subject from attendance_correction
            where school_id=:school and year_id=:year and class_id=:class and session_date=:date and id=:id for update
            """,school,year,cls,date).param("id",id).query(AttendanceCorrectionRecord.class).optional()
            .orElseThrow(AttendanceCorrectionService::notFound);
        if(existing.requestSubject().equals(actor)) throw forbidden();
        if(!existing.state().equals("PENDING")||input.expectedRevision()!=existing.revision()) throw conflict();
        boolean approved=input.decision().equals("APPROVE");
        if(approved) {
            int changed=scope("""
                update class_attendance set status=:wanted,revision=revision+1
                where school_id=:school and year_id=:year and class_id=:class and session_date=:date
                    and student_id=:student and revision=:record and status=:prior
                """,school,year,cls,date).param("student",existing.studentId()).param("record",existing.originalRevision())
                .param("prior",existing.originalStatus()).param("wanted",existing.requestedStatus()).update();
            if(changed!=1) throw conflict();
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
        return view(actor,school,year,cls,date,id,true);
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
        if(input.isBlank()||input.codePoints().anyMatch(ch->Character.isISOControl(ch)||Character.getType(ch)==Character.FORMAT))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return input;
    }
    private static ResponseStatusException forbidden() { return new ResponseStatusException(HttpStatus.FORBIDDEN); }
    private static ResponseStatusException conflict() { return new ResponseStatusException(HttpStatus.CONFLICT); }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
}
