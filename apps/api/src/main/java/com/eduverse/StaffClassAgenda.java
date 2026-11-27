package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
import java.util.List;
import java.util.Optional;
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
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/classes/{classId}/agenda")
class StaffClassAgenda {
    private final StaffClassAgendaService service;
    StaffClassAgenda(StaffClassAgendaService service){this.service=service;}

    @GetMapping
    ResponseEntity<ExactClassAgenda> agenda(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
          @PathVariable UUID year,@PathVariable UUID classId,
          @RequestParam @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate from,
          @RequestParam @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate to){
        var view=service.read(SchoolDirectory.subject(jwt),new ClassAgendaScope(school,year,classId,from,to));
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(view);
    }
}

record ClassAgendaScope(UUID school,UUID year,UUID classId,LocalDate from,LocalDate to){}
record ClassAgendaWindow(LocalDate startsOn,LocalDate endsOn,String timezone){}
record AgendaCalendarItem(UUID id,String title,String kind,LocalDate startsOn,LocalDate endsOn){}
record AgendaExamItem(UUID id,String title,LocalDate examOn,String startsAt,String endsAt){}
record SourceAgenda<T>(List<T> items,boolean truncated){}
record ExactClassAgenda(LocalDate from,LocalDate to,String timezone,
    @JsonInclude(JsonInclude.Include.ALWAYS) SourceAgenda<AgendaCalendarItem> calendar,
    @JsonInclude(JsonInclude.Include.ALWAYS) SourceAgenda<AgendaExamItem> exams){}

@Service
class StaffClassAgendaService {
    private static final int MAX_PER_SOURCE=50;
    private final JdbcClient db;
    private final SchoolService schools;
    private final ExamCalendarService exams;
    private final SchoolCalendarService calendar;
    StaffClassAgendaService(JdbcClient db,SchoolService schools,ExamCalendarService exams,SchoolCalendarService calendar){
        this.db=db;this.schools=schools;this.exams=exams;this.calendar=calendar;
    }

    @Transactional(readOnly=true)
    ExactClassAgenda read(String actor,ClassAgendaScope scope){
        schools.scope(scope.school());
        schools.require(actor,scope.school(),"academics.read");
        if(scope.from().getYear()<1900||scope.to().getYear()>9999||scope.from().isAfter(scope.to())
            ||ChronoUnit.DAYS.between(scope.from(),scope.to())>=31)throw invalid();
        var window=db.sql("""
            select y.starts_on,y.ends_on,s.timezone from academic_class c
            join academic_year y on y.school_id=c.school_id and y.id=c.year_id
            join school s on s.id=c.school_id and s.active
            where c.school_id=:school and c.year_id=:year and c.id=:class
            """).param("school",scope.school()).param("year",scope.year()).param("class",scope.classId())
            .query(ClassAgendaWindow.class).optional().orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        if(scope.from().isBefore(window.startsOn())||scope.to().isAfter(window.endsOn()))throw invalid();

        // Exam create and publish acquire the exams module before checking calendar. Preserve that
        // order here; a module already denied uses no source row query. Do not combine grants.
        var examRows=exams.classAgenda(actor,scope,MAX_PER_SOURCE+1);
        var calendarRows=calendar.classAgenda(actor,scope,MAX_PER_SOURCE+1);
        schools.require(actor,scope.school(),"academics.read");
        // If a source's grant changed while the other module waited, discard even already loaded rows.
        if(examRows.isPresent()&&!exams.canReadStaff(actor,scope.school()))examRows=Optional.empty();
        if(calendarRows.isPresent()&&!calendar.canReadStaff(actor,scope.school()))calendarRows=Optional.empty();
        return new ExactClassAgenda(scope.from(),scope.to(),window.timezone(),capped(calendarRows),capped(examRows));
    }

    private static <T> SourceAgenda<T> capped(Optional<List<T>> source){
        if(source.isEmpty())return null;
        var items=source.get();
        return new SourceAgenda<>(List.copyOf(items.subList(0,Math.min(items.size(),MAX_PER_SOURCE))),items.size()>MAX_PER_SOURCE);
    }
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
}
