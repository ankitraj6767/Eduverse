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
import org.springframework.transaction.annotation.Isolation;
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

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ClassActivityDay read(String actor,ClassActivityScope scope) {
        check(actor,scope,false);
        var categories=query("""
            select category from school_class_activity
            where school_id=:school and year_id=:year and class_id=:class and activity_on=:day
            order by category collate "C"
            """,scope).param("day",scope.day()).query(String.class).list();
        var current=reprove(actor,scope,false);
        return new ClassActivityDay(scope.day(),current.timezone(),categories);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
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
        // The INSERT (including an idempotent existing-row replay) or audit may
        // wait after the initial check. Roll back on loss of either current grant.
        reprove(actor,scope,true);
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

    private record CurrentBasis(boolean permitted,LocalDate startsOn,LocalDate endsOn,String timezone,LocalDate schoolToday){}
    private ClassActivityCalendar reprove(String actor,ClassActivityScope scope,boolean write) {
        // Keep the native module and assignment/school row-share locks from
        // check(). No new role/advisory locks after a potentially blocking DML.
        // Current membership and required effective grants coexist in a single
        // READ COMMITTED observation, together with the exact class calendar.
        var basis=query("""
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
                select 1 from current_member m where (
                    select count(distinct rp.permission) from membership_role mr
                    join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    where mr.school_id=m.id and mr.subject=:actor
                        and (rp.permission='class_activities.read' or (:write and rp.permission='class_activities.record'))
                        and not exists (
                            select 1 from school_module_catalog mod
                            left join school_module_setting pref on pref.school_id=m.id and pref.module_key=mod.module_key
                            where mod.module_key=split_part(rp.permission,'.',1) and not coalesce(pref.enabled,mod.default_enabled)
                        )
                )=case when :write then 2 else 1 end
            ) permitted,
            (select starts_on from exact_assignment) starts_on,(select ends_on from exact_assignment) ends_on,
            (select timezone from current_member) timezone,(select school_today from current_member) school_today
            """,scope).param("actor",actor).param("write",write).query(CurrentBasis.class).single();
        if(!basis.permitted())throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(basis.startsOn()==null||basis.endsOn()==null||basis.timezone()==null||basis.schoolToday()==null)
            throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        if(scope.day().getYear()<1900||scope.day().getYear()>9999||
            scope.day().isBefore(basis.startsOn())||scope.day().isAfter(basis.endsOn())||
            (write&&scope.day().isAfter(basis.schoolToday())))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Date outside available class activity days");
        return new ClassActivityCalendar(basis.startsOn(),basis.endsOn(),basis.timezone(),basis.schoolToday());
    }

    private JdbcClient.StatementSpec query(String sql,ClassActivityScope scope) {
        return db.sql(sql).param("school",scope.school()).param("year",scope.year()).param("class",scope.classId());
    }
}
