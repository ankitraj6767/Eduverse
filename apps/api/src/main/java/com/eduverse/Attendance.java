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
                       @NotNull @Min(0) Long expectedRevision) {}
record AttendanceWindow(LocalDate startsOn,LocalDate endsOn,String timezone) {}

@Service
class AttendanceService {
    private final JdbcClient db;
    private final SchoolService schools;

    AttendanceService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    List<AttendanceMark> list(String actor,UUID school,UUID year,UUID classId,LocalDate date,int limit,UUID after) {
        authorize(actor,school,year,classId,date,false);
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
        schools.require(actor,school,"students.read");
        authorize(actor,school,year,classId,date,false);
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
        authorize(actor,school,year,classId,date,true);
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

    private void authorize(String actor,UUID school,UUID year,UUID classId,LocalDate date,boolean write) {
        String permission=write?"attendance.manage":"attendance.read";
        schools.require(actor,school,permission);
        SchoolModuleService.lock(db,school,"attendance",true);
        schools.require(actor,school,permission);
        schools.scope(school);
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
}
