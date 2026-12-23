package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.LinkedHashMap;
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

/** Historical group category records only; not individual participation or assessment. */
@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/classes/{classId}/activity-history")
class ClassActivityHistory {
    private final ClassActivityHistoryService service;
    ClassActivityHistory(ClassActivityHistoryService service){this.service=service;}

    @GetMapping
    ResponseEntity<ClassActivityHistoryView> history(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID classId,@RequestParam String from,@RequestParam String to,HttpServletRequest request){
        var params=request.getParameterMap();
        if(!params.keySet().equals(Set.of("from","to"))||params.values().stream().anyMatch(v->v.length!=1))throw invalid();
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.history(
            SchoolDirectory.subject(jwt),school,year,classId,date(from),date(to)));
    }
    private static LocalDate date(String raw){
        if(raw==null||!raw.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}"))throw invalid();
        try{var day=LocalDate.parse(raw);if(day.getYear()<1900)throw invalid();return day;}
        catch(java.time.DateTimeException malformed){throw invalid();}
    }
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
}

record ClassActivityHistoricalDay(LocalDate day,List<String> categories){}
record ClassActivityHistoryView(UUID schoolId,UUID yearId,UUID classId,LocalDate from,LocalDate to,String timezone,
    List<ClassActivityHistoricalDay> days){}

@Service
class ClassActivityHistoryService {
    private static final String MODULE="class_activities",READ=MODULE+".read";
    private final JdbcClient db;
    private final SchoolService schools;
    ClassActivityHistoryService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}
    private record Basis(boolean permitted,LocalDate startsOn,LocalDate endsOn,String timezone,LocalDate schoolToday){}
    private record Stored(LocalDate day,String category){}

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ClassActivityHistoryView history(String actor,UUID school,UUID year,UUID cls,LocalDate from,LocalDate to){
        if(from.getYear()<1900||to.getYear()>9999||from.isAfter(to)||ChronoUnit.DAYS.between(from,to)>30)throw invalid();
        schools.scope(school);
        SchoolModuleService.lock(db,school,MODULE,true);
        schools.require(actor,school,READ);
        // Same module then assignment/school row-share order as an exact native
        // daily log read. No fallback to managers or broad academic permission.
        var assignment=db.sql("""
            select a.subject from class_staff a join academic_year y on y.school_id=a.school_id and y.id=a.year_id
            join school s on s.id=a.school_id and s.active
            where a.school_id=:school and a.year_id=:year and a.class_id=:class and a.subject=:actor
            for share of a,s
            """).param("school",school).param("year",year).param("class",cls).param("actor",actor)
            .query(String.class).optional();
        schools.require(actor,school,READ);
        if(assignment.isEmpty())throw notFound();
        var reviewed=basis(actor,school,year,cls);
        requireHistorical(reviewed,from,to);
        var rows=db.sql("""
            select activity_on as "day",category from school_class_activity
            where school_id=:school and year_id=:year and class_id=:class and activity_on between :from and :to
            order by activity_on,category collate "C" limit 187
            """).param("school",school).param("year",year).param("class",cls).param("from",from).param("to",to)
            .query(Stored.class).list();
        // Fresh single-statement observation after all waits; role, school,
        // module, assignment and date cannot be combined across snapshots.
        var current=basis(actor,school,year,cls);
        requireHistorical(current,from,to);
        if(!reviewed.equals(current))throw new ResponseStatusException(HttpStatus.CONFLICT);
        if(rows.size()>186)throw unsupported();
        var groups=new LinkedHashMap<LocalDate,List<String>>();
        for(var row:rows){
            if(row.day().isBefore(from)||row.day().isAfter(to))throw unsupported();
            try{ClassActivityCategory.valueOf(row.category());}catch(IllegalArgumentException|NullPointerException malformed){throw unsupported();}
            var categories=groups.computeIfAbsent(row.day(),unused->new ArrayList<>());
            if(categories.size()>=6||(!categories.isEmpty()&&categories.getLast().compareTo(row.category())>=0))throw unsupported();
            categories.add(row.category());
        }
        var days=groups.entrySet().stream().map(e->new ClassActivityHistoricalDay(e.getKey(),List.copyOf(e.getValue()))).toList();
        return new ClassActivityHistoryView(school,year,cls,from,to,reviewed.timezone(),days);
    }
    private Basis basis(String actor,UUID school,UUID year,UUID cls){
        return db.sql("""
            with current_member as materialized (
                select s.id,s.timezone,(clock_timestamp() at time zone s.timezone)::date school_today
                from school s join school_membership m on m.school_id=s.id and m.subject=:actor and m.active
                where s.id=:school and s.active
            ), exact_assignment as (
                select y.starts_on,y.ends_on from class_staff a
                join academic_year y on y.school_id=a.school_id and y.id=a.year_id
                where a.school_id=:school and a.year_id=:year and a.class_id=:class and a.subject=:actor
            )
            select exists(
                select 1 from current_member cm join school_module_catalog cat on cat.module_key='class_activities'
                left join school_module_setting pref on pref.school_id=cm.id and pref.module_key=cat.module_key
                where coalesce(pref.enabled,cat.default_enabled,false)
                and exists(select 1 from membership_role mr join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    where mr.school_id=cm.id and mr.subject=:actor and rp.permission='class_activities.read')
            ) as permitted,
            (select starts_on from exact_assignment) starts_on,(select ends_on from exact_assignment) ends_on,
            (select timezone from current_member) timezone,(select school_today from current_member) school_today
            """).param("school",school).param("year",year).param("class",cls).param("actor",actor).query(Basis.class).single();
    }
    private static void requireHistorical(Basis b,LocalDate from,LocalDate to){
        if(!b.permitted())throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(b.startsOn()==null||b.endsOn()==null)throw notFound();
        if(b.timezone()==null||b.schoolToday()==null||from.isBefore(b.startsOn())||to.isAfter(b.endsOn())||!to.isBefore(b.schoolToday()))throw invalid();
    }
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST,"Only up to 31 historical school-local dates within the exact academic year are available");}
    private static ResponseStatusException unsupported(){return new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY);}
}
