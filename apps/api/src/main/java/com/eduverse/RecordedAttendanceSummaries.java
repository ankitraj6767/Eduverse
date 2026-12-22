package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
import java.util.List;
import java.util.Set;
import java.util.UUID;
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

/** Recorded historical marks only; never an eligibility roster or percentage. */
@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/classes/{classId}/attendance-summary")
class RecordedAttendanceSummaries {
    private final RecordedAttendanceSummaryService summaries;
    RecordedAttendanceSummaries(RecordedAttendanceSummaryService summaries){this.summaries=summaries;}

    @GetMapping
    ResponseEntity<RecordedAttendanceSummary> summary(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID classId,@RequestParam String from,@RequestParam String to,HttpServletRequest request){
        var params=request.getParameterMap();
        if(!params.keySet().equals(Set.of("from","to"))||params.values().stream().anyMatch(v->v.length!=1))throw invalid();
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(summaries.summary(
            SchoolDirectory.subject(jwt),school,year,classId,date(from),date(to)));
    }
    private static LocalDate date(String raw){
        if(raw==null||!raw.matches("(?!0000)[0-9]{4}-[0-9]{2}-[0-9]{2}"))throw invalid();
        try{return LocalDate.parse(raw);}catch(java.time.DateTimeException malformed){throw invalid();}
    }
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
}

record RecordedAttendanceDay(LocalDate day,long recordedCount,long presentCount,long absentCount,long lateCount,long excusedCount){}
record RecordedAttendanceSummary(UUID schoolId,UUID yearId,UUID classId,LocalDate from,LocalDate to,List<RecordedAttendanceDay> days){}

@Service
class RecordedAttendanceSummaryService {
    private static final long MAX_SAFE=9_007_199_254_740_991L;
    private final JdbcClient db;
    private final SchoolService schools;
    RecordedAttendanceSummaryService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}
    private record Basis(boolean permitted,LocalDate startsOn,LocalDate endsOn,String timezone,LocalDate schoolDay){}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    RecordedAttendanceSummary summary(String actor,UUID school,UUID year,UUID cls,LocalDate from,LocalDate to){
        if(from.isAfter(to)||ChronoUnit.DAYS.between(from,to)>30)throw invalid();
        schools.scope(school);
        if(!basis(actor,school,year,cls).permitted())throw forbidden();
        // Same module then class-staff lock ordering as ordinary historical
        // attendance reads. No new enrollment/cutover, roster or writer lock.
        SchoolModuleService.lock(db,school,"attendance",true);
        ClassStaffService.scopedLock(db,school,year,cls,actor,true);
        var reviewed=basis(actor,school,year,cls);
        requireHistoricalWindow(reviewed,from,to);
        var rows=db.sql("""
            select session_date as "day",count(*) as recorded_count,
                count(*) filter(where status='PRESENT') as present_count,
                count(*) filter(where status='ABSENT') as absent_count,
                count(*) filter(where status='LATE') as late_count,
                count(*) filter(where status='EXCUSED') as excused_count
            from class_attendance
            where school_id=:school and year_id=:year and class_id=:class
                and session_date between :from and :to
            group by session_date order by session_date
            """).param("school",school).param("year",year).param("class",cls)
            .param("from",from).param("to",to).query(RecordedAttendanceDay.class).list();
        // Aggregate is a single stored-mark snapshot, not an immutable
        // report. School/member/module/class authority and exact date basis
        // must still be valid after the read, with no additional lock.
        var current=basis(actor,school,year,cls);
        requireHistoricalWindow(current,from,to);
        if(!reviewed.equals(current))throw new ResponseStatusException(HttpStatus.CONFLICT);
        if(rows.size()>31||rows.stream().anyMatch(r->!valid(r,from,to)))
            throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY);
        return new RecordedAttendanceSummary(school,year,cls,from,to,List.copyOf(rows));
    }
    private static boolean valid(RecordedAttendanceDay row,LocalDate from,LocalDate to){
        return !row.day().isBefore(from)&&!row.day().isAfter(to)&&row.recordedCount()>0&&row.recordedCount()<=MAX_SAFE&&
            row.presentCount()>=0&&row.absentCount()>=0&&row.lateCount()>=0&&row.excusedCount()>=0&&
            row.presentCount()<=row.recordedCount()&&row.absentCount()<=row.recordedCount()&&
            row.lateCount()<=row.recordedCount()&&row.excusedCount()<=row.recordedCount()&&
            row.recordedCount()==row.presentCount()+row.absentCount()+row.lateCount()+row.excusedCount();
    }
    private static void requireHistoricalWindow(Basis b,LocalDate from,LocalDate to){
        if(!b.permitted())throw forbidden();
        if(b.startsOn()==null||b.endsOn()==null)throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        if(b.schoolDay()==null||b.timezone()==null||from.isBefore(b.startsOn())||to.isAfter(b.endsOn())||!to.isBefore(b.schoolDay()))
            throw invalid();
    }
    private Basis basis(String actor,UUID school,UUID year,UUID cls){
        // V31 attendance defaults enabled, matching ordinary Attendance
        // read: current attendance.read OR a current exact class assignment.
        // An effective disabled module denies both. No students.read,
        // attendance.manage or broader academic privilege is inferred.
        return db.sql("""
            with current_member as materialized (
                select s.id,s.timezone,(clock_timestamp() at time zone s.timezone)::date as school_day
                from school s join school_membership m on m.school_id=s.id and m.subject=:actor and m.active
                where s.id=:school and s.active
            ), class_bounds as (
                select y.starts_on,y.ends_on from academic_class c
                join academic_year y on y.school_id=c.school_id and y.id=c.year_id
                where c.school_id=:school and c.year_id=:year and c.id=:class
            )
            select exists(
                select 1 from current_member cm
                join school_module_catalog cat on cat.module_key='attendance'
                left join school_module_setting pref on pref.school_id=cm.id and pref.module_key=cat.module_key
                where coalesce(pref.enabled,cat.default_enabled,false)
                  and (
                    exists(select 1 from membership_role mr join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                       where mr.school_id=cm.id and mr.subject=:actor and rp.permission='attendance.read')
                    or exists(select 1 from class_staff a where a.school_id=cm.id and a.year_id=:year and a.class_id=:class and a.subject=:actor)
                  )
            ) as permitted,
            (select starts_on from class_bounds) as starts_on,(select ends_on from class_bounds) as ends_on,
            (select timezone from current_member) as timezone,(select school_day from current_member) as school_day
            """).param("school",school).param("year",year).param("class",cls).param("actor",actor)
            .query(Basis.class).single();
    }
    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST,"Only up to 31 historical school-local dates within the exact academic year are available");}
}
