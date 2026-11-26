package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import java.time.LocalDate;
import java.util.Objects;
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
@RequestMapping("/api/v1/schools/{school}/operations")
class SchoolOperations {
    private final SchoolOperationsService operations;
    SchoolOperations(SchoolOperationsService operations) { this.operations=operations; }
    @GetMapping("/capabilities")
    ResponseEntity<SchoolOperationsCapability> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(operations.capabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping("/overview")
    ResponseEntity<SchoolOperationsOverview> overview(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(required=false) @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate day) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(operations.overview(SchoolDirectory.subject(jwt),school,day));
    }
}
record SchoolOperationsCapability(boolean enabled,LocalDate schoolToday,LocalDate earliestAttendanceDay,String timezone) {}
@JsonInclude(JsonInclude.Include.ALWAYS)
record SchoolOperationsOverview(LocalDate schoolToday,LocalDate earliestAttendanceDay,LocalDate attendanceDay,String timezone,
    OperationsLearners learners,OperationsAttendance attendance,OperationsAdmissions admissions,OperationsLibraryInventory libraryInventory,
    OperationsCirculation circulation,OperationsTransport transport,OperationsHostel hostel) {}
record OperationsLearners(long rostered,long placedToday) {}
record OperationsAttendance(long marked,long present,long late,long absent,long excused) {}
record OperationsAdmissions(long cases) {}
record OperationsLibraryInventory(long publishedTitles,long physicalCopies) {}
record OperationsCirculation(long openLoans,long overdueToday) {}
record OperationsTransport(long publishedRoutes) {}
record OperationsHostel(long activeBeds) {}
record OperationsDay(LocalDate schoolToday,String timezone) {}

@Service
class SchoolOperationsService {
    private final JdbcClient db;
    private final SchoolService schools;
    SchoolOperationsService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }
    @Transactional
    SchoolOperationsCapability capabilities(String actor,UUID school) {
        scope(actor,school);
        var day=day(school);
        return new SchoolOperationsCapability(true,day.schoolToday(),day.schoolToday().minusDays(30),day.timezone());
    }
    @Transactional
    SchoolOperationsOverview overview(String actor,UUID school,LocalDate requested) {
        scope(actor,school);
        var clock=day(school);
        LocalDate today=clock.schoolToday(), earliest=today.minusDays(30), date=Objects.requireNonNullElse(requested,today);
        if(date.isBefore(earliest)||date.isAfter(today)) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        OperationsLearners learners=null;
        // This card combines the directory with school-wide academic placements.
        // Do not infer placement counts from a directory-only or exact-class grant.
        if(schools.hasPermission(actor,school,"students.read")&&schools.hasPermission(actor,school,"academics.read"))
            learners=db.sql("""
            select (select count(*) from student where school_id=:school) as rostered,
            (select count(distinct p.student_id) from student_placement p join academic_year y on y.school_id=p.school_id and y.id=p.year_id
               where p.school_id=:school and :today between y.starts_on and y.ends_on) as placed_today
            """).param("school",school).param("today",today).query(OperationsLearners.class).single();
        OperationsAttendance attendance=null;
        if(permitted(actor,school,"attendance","attendance.read")&&any(actor,school,"academics.read","academics.manage"))
            attendance=db.sql("""
                select count(*) as marked, count(*) filter(where status='PRESENT') as present,
                    count(*) filter(where status='LATE') as late, count(*) filter(where status='ABSENT') as absent,
                    count(*) filter(where status='EXCUSED') as excused
                from class_attendance where school_id=:school and session_date=:day
                """).param("school",school).param("day",date).query(OperationsAttendance.class).single();
        OperationsAdmissions admissions=null;
        if(permitted(actor,school,"admissions","admissions.read")) admissions=new OperationsAdmissions(count(school,
            "select count(*) from admission_case where school_id=:school"));
        OperationsLibraryInventory inventory=null;
        if(permitted(actor,school,"library","library.read","library.manage")) inventory=db.sql("""
            select count(distinct b.id) as published_titles,count(c.id) as physical_copies from library_book b
            left join library_copy c on c.school_id=b.school_id and c.book_id=b.id and c.status='ACTIVE'
            where b.school_id=:school and b.state='PUBLISHED'
            """).param("school",school).query(OperationsLibraryInventory.class).single();
        OperationsCirculation circulation=null;
        if(permitted(actor,school,"library","library.loans.read","library.loans.manage")) circulation=db.sql("""
            select count(*) as open_loans,count(*) filter(where due_on<:today) as overdue_today
            from library_loan where school_id=:school and returned_at is null
            """).param("school",school).param("today",today).query(OperationsCirculation.class).single();
        OperationsTransport transport=null;
        if(permitted(actor,school,"transport","transport.routes.read","transport.routes.manage")) transport=new OperationsTransport(count(school,
            "select count(*) from transport_route where school_id=:school and state='PUBLISHED'"));
        OperationsHostel hostel=null;
        if(permitted(actor,school,"hostel","hostel.inventory.read")) hostel=new OperationsHostel(count(school,"""
            select count(*) from hostel_bed d join hostel_room r on r.school_id=d.school_id and r.building_id=d.building_id and r.id=d.room_id
            join hostel_building b on b.school_id=r.school_id and b.id=r.building_id
            where d.school_id=:school and d.active and r.active and b.active
            """));
        // A base-module lock may wait. Do not return assembled counts after
        // the caller's independent overview entitlement has been removed.
        schools.require(actor,school,"analytics.overview.read");
        return new SchoolOperationsOverview(today,earliest,date,clock.timezone(),learners,attendance,admissions,inventory,circulation,transport,hostel);
    }
    private OperationsDay day(UUID school) {
        return db.sql("""
            select (statement_timestamp() at time zone timezone)::date as school_today,timezone from school where id=:school and active
            """).param("school",school).query(OperationsDay.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.FORBIDDEN));
    }
    private void scope(String actor,UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"analytics",true);
        schools.require(actor,school,"analytics.overview.read");
    }
    private long count(UUID school,String sql) {
        return db.sql(sql).param("school",school).query(Long.class).single();
    }
    private boolean any(String actor,UUID school,String... keys) {
        for(String key:keys) if(schools.hasPermission(actor,school,key)) return true;
        return false;
    }
    private boolean permitted(String actor,UUID school,String module,String... keys) {
        if(!any(actor,school,keys)) return false;
        SchoolModuleService.lock(db,school,module,true);
        return any(actor,school,keys);
    }
}
