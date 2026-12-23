package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import java.time.LocalDate;
import java.time.DateTimeException;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;

/** Recorded recurring own teaching periods for one explicitly selected date and term. */
@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/classes/{cls}/terms/{term}/my-regular-timetable/day")
class OwnTeacherDayTimetable {
    private final OwnTeacherDayTimetableService service;
    OwnTeacherDayTimetable(OwnTeacherDayTimetableService service){this.service=service;}

    @GetMapping(produces=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<OwnTeacherDayView> read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID cls,@PathVariable UUID term,HttpServletRequest request){
        var params=request.getParameterMap();
        var dates=params.get("on");
        if(params.size()!=1||dates==null||dates.length!=1||!dates[0].matches("[0-9]{4}-[0-9]{2}-[0-9]{2}"))return badDate();
        LocalDate day;
        try{day=LocalDate.parse(dates[0]);}catch(DateTimeException malformed){return badDate();}
        if(day.getYear()<1900)return badDate();
        return service.read(SchoolDirectory.subject(jwt),school,year,cls,term,day)
            .map(value->ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(value))
            .orElseGet(()->ResponseEntity.notFound().cacheControl(CacheControl.noStore()).build());
    }
    /** Explicit server-clock selection of the same known class and term. */
    @GetMapping(path="/today",produces=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<OwnTeacherDayView> today(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID cls,@PathVariable UUID term,HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())return badDate();
        return service.today(SchoolDirectory.subject(jwt),school,year,cls,term)
            .map(value->ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(value))
            .orElseGet(()->ResponseEntity.notFound().cacheControl(CacheControl.noStore()).build());
    }
    private static ResponseEntity<OwnTeacherDayView> badDate(){
        return ResponseEntity.badRequest().cacheControl(CacheControl.noStore()).build();
    }
}

record OwnTeacherDayView(UUID schoolId,UUID yearId,UUID classId,UUID termId,LocalDate on,
    LocalDate termStartsOn,LocalDate termEndsOn,List<OwnRegularPeriod> regularPeriods){}

@Service
class OwnTeacherDayTimetableService {
    private final JdbcClient db;
    private final SchoolService schools;
    OwnTeacherDayTimetableService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}
    private record Basis(LocalDate startsOn,LocalDate endsOn,LocalDate yearStartsOn,LocalDate yearEndsOn){}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    Optional<OwnTeacherDayView> read(String actor,UUID school,UUID year,UUID cls,UUID term,LocalDate day){
        schools.scope(school);
        var reviewed=basis(actor,school,year,cls,term,day);
        if(reviewed.isEmpty())return Optional.empty();
        ClassStaffService.scopedLock(db,school,year,cls,actor,true);
        if(!reviewed.equals(basis(actor,school,year,cls,term,day)))return Optional.empty();
        // Recurrence only: actual delivery, closures, substitutes and attendance
        // are separate records. The explicit term is not a publication assertion.
        var periods=periods(actor,school,year,cls,term,day);
        // The period query may wait. Re-read current membership, active school,
        // assignment, term and year in one fresh statement before disclosing even empty.
        if(periods.size()>500||!reviewed.equals(basis(actor,school,year,cls,term,day)))return Optional.empty();
        var window=reviewed.orElseThrow();
        return Optional.of(new OwnTeacherDayView(school,year,cls,term,day,window.startsOn(),window.endsOn(),List.copyOf(periods)));
    }

    private record TodayBasis(LocalDate schoolToday,String timezone,LocalDate startsOn,LocalDate endsOn,
        LocalDate yearStartsOn,LocalDate yearEndsOn){}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    Optional<OwnTeacherDayView> today(String actor,UUID school,UUID year,UUID cls,UUID term){
        schools.scope(school);
        var selected=todayBasis(actor,school,year,cls,term);
        if(selected.isEmpty())return Optional.empty();
        ClassStaffService.scopedLock(db,school,year,cls,actor,true);
        if(!selected.equals(todayBasis(actor,school,year,cls,term)))return Optional.empty();
        var window=selected.orElseThrow();
        var periods=periods(actor,school,year,cls,term,window.schoolToday());
        // A real period read may wait across midnight, a school zone change,
        // or a current assignment/term change. Never return yesterday as Today.
        if(periods.size()>500||!selected.equals(todayBasis(actor,school,year,cls,term)))return Optional.empty();
        return Optional.of(new OwnTeacherDayView(school,year,cls,term,window.schoolToday(),
            window.startsOn(),window.endsOn(),List.copyOf(periods)));
    }

    private List<OwnRegularPeriod> periods(String actor,UUID school,UUID year,UUID cls,UUID term,LocalDate day){
        return db.sql("""
            select p.id,s.code,s.label,p.weekday,p.starts_minute,p.ends_minute
            from class_timetable_period p
            join academic_subject s on s.school_id=p.school_id and s.year_id=p.year_id and s.id=p.subject_id
            where p.school_id=:school and p.year_id=:year and p.class_id=:class and p.term_id=:term
              and p.teacher_subject=:actor and p.weekday=:weekday
            order by p.starts_minute,p.ends_minute,p.id limit 501
            """).param("school",school).param("year",year).param("class",cls).param("term",term)
            .param("actor",actor).param("weekday",day.getDayOfWeek().getValue())
            .query((r,n)->new OwnRegularPeriod(r.getObject("id",UUID.class),r.getString("code"),r.getString("label"),
                r.getInt("weekday"),clock(r.getInt("starts_minute")),clock(r.getInt("ends_minute")))).list();
    }

    private Optional<TodayBasis> todayBasis(String actor,UUID school,UUID year,UUID cls,UUID term){
        return db.sql("""
            with wall as materialized (select clock_timestamp() observed_at),
            exact_scope as materialized (
                select (wall.observed_at at time zone s.timezone)::date school_today,s.timezone,
                    t.starts_on,t.ends_on,y.starts_on year_starts_on,y.ends_on year_ends_on
                from class_staff a join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
                join school s on s.id=a.school_id and s.active
                join academic_class c on c.school_id=a.school_id and c.year_id=a.year_id and c.id=a.class_id
                join academic_year y on y.school_id=a.school_id and y.id=a.year_id
                join academic_term t on t.school_id=a.school_id and t.year_id=a.year_id and t.id=:term
                cross join wall
                where a.school_id=:school and a.year_id=:year and a.class_id=:class and a.subject=:actor
                  and t.starts_on>=y.starts_on and t.ends_on<=y.ends_on
            )
            select school_today,timezone,starts_on,ends_on,year_starts_on,year_ends_on from exact_scope
            where school_today between year_starts_on and year_ends_on and school_today between starts_on and ends_on
            """).param("school",school).param("year",year).param("class",cls).param("term",term)
            .param("actor",actor).query(TodayBasis.class).optional();
    }

    private Optional<Basis> basis(String actor,UUID school,UUID year,UUID cls,UUID term,LocalDate day){
        return db.sql("""
            select t.starts_on,t.ends_on,y.starts_on as year_starts_on,y.ends_on as year_ends_on
            from class_staff a join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
            join school s on s.id=a.school_id and s.active
            join academic_class c on c.school_id=a.school_id and c.year_id=a.year_id and c.id=a.class_id
            join academic_year y on y.school_id=a.school_id and y.id=a.year_id
            join academic_term t on t.school_id=a.school_id and t.year_id=a.year_id and t.id=:term
            where a.school_id=:school and a.year_id=:year and a.class_id=:class and a.subject=:actor
              and :day between y.starts_on and y.ends_on and :day between t.starts_on and t.ends_on
              and t.starts_on>=y.starts_on and t.ends_on<=y.ends_on
            """).param("school",school).param("year",year).param("class",cls).param("term",term)
            .param("actor",actor).param("day",day).query(Basis.class).optional();
    }
    private static String clock(int minute){return String.format(Locale.ROOT,"%02d:%02d",minute/60,minute%60);}
}
