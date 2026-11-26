package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.List;
import java.util.UUID;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.HttpStatus;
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
                       @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record AttendanceBatchItem(@NotNull UUID studentId,@NotNull @Pattern(regexp="PRESENT|ABSENT|LATE|EXCUSED") String status,
                           @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record AttendanceBatchInput(@NotNull @Size(min=1,max=50) List<@NotNull @Valid AttendanceBatchItem> marks) {}
record AttendanceBatchResult(List<AttendanceMark> marks) {}
record AttendanceBatchOptions(boolean requiresApprovalForExisting,boolean closed) {}
record AttendanceWindow(LocalDate startsOn,LocalDate endsOn,String timezone) {}

@Service
class AttendanceService {
    private final JdbcClient db;
    private final SchoolService schools;

    private final ClassStaffService staff;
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
        authorize(actor,school,year,classId,date,true,false);
        verifyDirectEdit(school,year,classId,date,body.expectedRevision()!=0);
        return applyMark(actor,school,year,classId,date,student,body);
    }

    @Transactional
    AttendanceBatchOptions batchCapabilities(String actor,UUID school,UUID year,UUID classId,LocalDate date) {
        authorize(actor,school,year,classId,date,true,false);
        boolean closed=SchoolCalendarService.closed(db,school,year,classId,date);
        return new AttendanceBatchOptions(requiresCorrectionApproval(db,school),closed);
    }

    @Transactional
    AttendanceBatchResult batch(String actor,UUID school,UUID year,UUID classId,LocalDate date,AttendanceBatchInput body) {
        authorize(actor,school,year,classId,date,true,false);
        verifyDirectEdit(school,year,classId,date,body.marks().stream().anyMatch(item->item.expectedRevision()!=0));
        var known=new java.util.HashSet<UUID>();
        if(!body.marks().stream().map(AttendanceBatchItem::studentId).allMatch(known::add))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Each learner may be marked only once per batch");
        var result=new java.util.HashMap<UUID,AttendanceMark>();
        // A stable write order avoids opposite-order locks across concurrent batches.
        var ordered=body.marks().stream().sorted(java.util.Comparator.comparing(AttendanceBatchItem::studentId)).toList();
        for(var item:ordered) result.put(item.studentId(),applyMark(actor,school,year,classId,date,item.studentId(),
            new AttendanceInput(item.status(),item.expectedRevision())));
        return new AttendanceBatchResult(body.marks().stream().map(item->result.get(item.studentId())).toList());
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
