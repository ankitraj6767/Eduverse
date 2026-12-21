package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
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
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/classes/{classId}/activity-log/{day}")
class ClassActivities {
    private final ClassActivityService service;

    ClassActivities(ClassActivityService service) { this.service=service; }

    @GetMapping
    ResponseEntity<ClassActivityDay> day(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable UUID classId,@PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate day) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(service.read(SchoolDirectory.subject(jwt),new ClassActivityScope(school,year,classId,day)));
    }

    @PutMapping(value="/{category}",consumes="application/json")
    ResponseEntity<Void> record(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable UUID classId,@PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate day,
        @PathVariable ClassActivityCategory category,@RequestBody JsonNode body) {
        // The only accepted request document is an empty object: there is no notes or learner payload.
        if (!body.isObject() || !body.isEmpty()) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        service.record(SchoolDirectory.subject(jwt),new ClassActivityScope(school,year,classId,day),category);
        return ResponseEntity.noContent().cacheControl(CacheControl.noStore()).build();
    }
}

enum ClassActivityCategory { ART, GROUP_PLAY, MOVEMENT, MUSIC, OUTDOOR_PLAY, STORY_TIME }
record ClassActivityScope(UUID school,UUID year,UUID classId,LocalDate day) {}
record ClassActivityDay(LocalDate day,String timezone,List<String> categories) {}
record ClassActivityCalendar(LocalDate startsOn,LocalDate endsOn,String timezone,LocalDate schoolToday) {}

@Service
class ClassActivityService {
    private static final String MODULE="class_activities";
    private final JdbcClient db;
    private final SchoolService schools;

    ClassActivityService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    ClassActivityDay read(String actor,ClassActivityScope scope) {
        var calendar=check(actor,scope,false);
        var categories=query("""
            select category from school_class_activity
            where school_id=:school and year_id=:year and class_id=:class and activity_on=:day
            order by category collate "C"
            """,scope).param("day",scope.day()).query(String.class).list();
        return new ClassActivityDay(scope.day(),calendar.timezone(),categories);
    }

    @Transactional
    void record(String actor,ClassActivityScope scope,ClassActivityCategory category) {
        check(actor,scope,true);
        UUID id=UUID.randomUUID();
        int inserted=query("""
            insert into school_class_activity(school_id,year_id,class_id,activity_on,category,id)
            values(:school,:year,:class,:day,:category,:id)
            on conflict(school_id,year_id,class_id,activity_on,category) do nothing
            """,scope).param("day",scope.day()).param("category",category.name()).param("id",id).update();
        if (inserted==1) db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id)
            values(:audit,:school,:actor,'class.activity.recorded',:id)
            """).param("audit",UUID.randomUUID()).param("school",scope.school())
            .param("actor",actor).param("id",id).update();
    }

    private ClassActivityCalendar check(String actor,ClassActivityScope scope,boolean write) {
        schools.scope(scope.school());
        SchoolModuleService.lock(db,scope.school(),MODULE,true);
        schools.require(actor,scope.school(),MODULE+".read");
        if (write) schools.require(actor,scope.school(),MODULE+".record");
        var calendar=query("""
            select y.starts_on,y.ends_on,s.timezone,(statement_timestamp() at time zone s.timezone)::date school_today
            from class_staff a
            join academic_year y on y.school_id=a.school_id and y.id=a.year_id
            join school s on s.id=a.school_id and s.active
            where a.school_id=:school and a.year_id=:year and a.class_id=:class and a.subject=:actor
            for share of a,s
            """,scope).param("actor",actor).query(ClassActivityCalendar.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        if (scope.day().getYear()<1900 || scope.day().getYear()>9999 ||
            scope.day().isBefore(calendar.startsOn()) || scope.day().isAfter(calendar.endsOn()) ||
            (write && scope.day().isAfter(calendar.schoolToday())))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Date outside available class activity days");
        schools.require(actor,scope.school(),MODULE+".read");
        if (write) schools.require(actor,scope.school(),MODULE+".record");
        return calendar;
    }

    private JdbcClient.StatementSpec query(String sql,ClassActivityScope scope) {
        return db.sql(sql).param("school",scope.school()).param("year",scope.year()).param("class",scope.classId());
    }
}
