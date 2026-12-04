package com.eduverse;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.Size;
import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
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
@RequestMapping("/api/v1/schools/{school}/my-attendance")
class FamilyAttendance {
    private final FamilyAttendanceService attendance;
    FamilyAttendance(FamilyAttendanceService attendance) { this.attendance=attendance; }

    @GetMapping
    ResponseEntity<List<FamilyAttendanceEntry>> mine(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate from,
        @RequestParam @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate to,
        @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,
        @RequestParam(required=false) @Size(min=47,max=47) String after) {
        return response(attendance.read(SchoolDirectory.subject(jwt),school,null,from,to,limit,FamilyAttendanceCursor.parse(after)));
    }

    @GetMapping("/children/{child}")
    ResponseEntity<List<FamilyAttendanceEntry>> child(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID child,
        @RequestParam @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate from,
        @RequestParam @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate to,
        @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,
        @RequestParam(required=false) @Size(min=47,max=47) String after) {
        return response(attendance.read(SchoolDirectory.subject(jwt),school,child,from,to,limit,FamilyAttendanceCursor.parse(after)));
    }

    private static ResponseEntity<List<FamilyAttendanceEntry>> response(List<FamilyAttendanceEntry> values) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(values);
    }
}

record FamilyAttendanceEntry(String cursor,LocalDate date,String status,String classLabel,String section,String yearLabel) {}
record FamilyAttendanceCursor(LocalDate date,UUID year) {
    static FamilyAttendanceCursor parse(String token) {
        if(token==null) return null;
        try {
            if(token.length()!=47||token.charAt(10)!='~') throw new IllegalArgumentException();
            var day=LocalDate.parse(token.substring(0,10));
            var year=UUID.fromString(token.substring(11));
            if(!token.equals(day+"~"+year)) throw new IllegalArgumentException();
            return new FamilyAttendanceCursor(day,year);
        } catch(java.time.DateTimeException|IllegalArgumentException invalid) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        }
    }
}

@Service
class FamilyAttendanceService {
    private final JdbcClient db;
    private final SchoolService schools;
    FamilyAttendanceService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    List<FamilyAttendanceEntry> read(String actor,UUID school,UUID child,LocalDate from,LocalDate to,int limit,FamilyAttendanceCursor after) {
        schools.scope(school);
        if(from.getYear()<1900||to.getYear()>9999||from.isAfter(to)||ChronoUnit.DAYS.between(from,to)>366)
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        String relation=child==null?"student_account":"guardian_relationship";
        var link=db.sql("""
            select scope.student_id from
            """+relation+"""
             scope join school s on s.id=scope.school_id and s.active
             join school_membership member on member.school_id=scope.school_id and member.subject=:actor and member.active
             where scope.school_id=:school and scope.subject=:actor and scope.revoked_at is null
            """+(child==null?"":" and scope.student_id=:child")).param("school",school).param("actor",actor);
        if(child!=null) link.param("child",child);
        UUID student=link.query(UUID.class).optional().orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        SchoolModuleService.lock(db,school,"attendance",true);
        boolean available=db.sql("""
            select coalesce(setting.enabled,catalog.default_enabled) from school_module_catalog catalog
            left join school_module_setting setting on setting.school_id=:school and setting.module_key=catalog.module_key
            where catalog.module_key='attendance'
            """).param("school",school).query(Boolean.class).single();
        if(!available) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(after!=null&&(after.date().isBefore(from)||after.date().isAfter(to)))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Attendance cursor is outside the requested dates");
        // A single statement must distinguish a lost exact link from a
        // current learner with no marks. Only the latter may return [].
        var sql="""
            with current_link as (
                select final_link.student_id from
            """+relation+"""
                 final_link join school s on s.id=final_link.school_id and s.active
                 join school_membership member on member.school_id=final_link.school_id
                    and member.subject=:actor and member.active
                 where final_link.school_id=:school and final_link.student_id=:student
                    and final_link.subject=:actor and final_link.revoked_at is null
            )
            select recorded.cursor,recorded.date,recorded.status,recorded.class_label,recorded.section,recorded.year_label
            from current_link
            left join lateral (
                select concat(a.session_date,'~',a.year_id) as cursor,a.session_date as date,a.status,
                    c.label as class_label,c.section,y.label as year_label,a.year_id as page_year
                from class_attendance a join academic_year y on y.school_id=a.school_id and y.id=a.year_id
                join academic_class c on c.school_id=a.school_id and c.year_id=a.year_id and c.id=a.class_id
                where a.school_id=:school and a.student_id=current_link.student_id and a.session_date between :from and :to
            """;
        var query=db.sql(sql+(after==null?"":" and (a.session_date,a.year_id)<(:cursorDay,:cursorYear)")
            +" order by a.session_date desc,a.year_id desc limit :limit"
            +" ) recorded on true order by recorded.date desc,recorded.page_year desc")
            .param("school",school).param("actor",actor).param("student",student)
            .param("from",from).param("to",to).param("limit",limit);
        if(after!=null) query.param("cursorDay",after.date()).param("cursorYear",after.year());
        var entries=query.query(FamilyAttendanceEntry.class).list();
        if(entries.isEmpty()) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        return entries.getFirst().cursor()==null?List.of():entries;
    }
}
