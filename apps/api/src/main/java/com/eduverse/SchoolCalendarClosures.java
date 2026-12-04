package com.eduverse;

import java.time.LocalDate;
import java.util.Optional;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/v1/schools/{school}/my-calendar")
class SchoolCalendarClosures {
    private final SchoolCalendarClosureService closures;
    SchoolCalendarClosures(SchoolCalendarClosureService closures) { this.closures=closures; }

    @GetMapping({"/closures/{closure}","/children/{child}/closures/{closure}"})
    ResponseEntity<VerifiedSchoolClosure> verify(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable(required=false) UUID child,@PathVariable UUID closure) {
        var recorded=closures.verify(SchoolDirectory.subject(jwt),school,child,closure);
        if(recorded.isEmpty())return ResponseEntity.notFound().cacheControl(CacheControl.noStore()).build();
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(recorded.orElseThrow());
    }
}

record VerifiedSchoolClosure(UUID id,LocalDate startsOn,LocalDate endsOn,String scope) {}

@Service
class SchoolCalendarClosureService {
    private final JdbcClient db;
    private final SchoolService schools;
    SchoolCalendarClosureService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    Optional<VerifiedSchoolClosure> verify(String actor,UUID school,UUID child,UUID closure) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"calendar",true);
        // A single post-lock snapshot proves publication, school date, and exact current audience.
        // The selected child's relationship is not interchangeable with the actor's other calendar roles.
        String relation=child==null?"student_account":"guardian_relationship";
        var query=db.sql("""
            select e.id,e.starts_on,e.ends_on,
                case when e.class_id is null then 'SCHOOL_WIDE' else 'RECORDED_CLASS' end as scope
            from school_calendar_event e
            join school s on s.id=e.school_id and s.active
            join school_membership m on m.school_id=e.school_id and m.subject=:actor and m.active
            join academic_year y on y.school_id=e.school_id and y.id=e.year_id
            join school_module_catalog catalog on catalog.module_key='calendar'
            left join school_module_setting setting on setting.school_id=e.school_id and setting.module_key=catalog.module_key
            cross join lateral (select (statement_timestamp() at time zone s.timezone)::date as school_today) clock
            where e.school_id=:school and e.id=:closure and e.event_kind='CLOSURE' and e.state='PUBLISHED'
                and coalesce(setting.enabled,catalog.default_enabled)
                and clock.school_today between y.starts_on and y.ends_on
                and e.starts_on>=y.starts_on and e.ends_on<=y.ends_on and e.ends_on>=clock.school_today
                and exists (
                    select 1 from
            """+relation+"""
                 l where l.school_id=e.school_id and l.subject=m.subject and l.revoked_at is null
            """+(child==null?"":" and l.student_id=:child ")+"""
                    and (e.class_id is null or exists (
                        select 1 from student_placement p
                        where p.school_id=e.school_id and p.year_id=e.year_id
                          and p.class_id=e.class_id and p.student_id=l.student_id
                    ))
                )
            """).param("school",school).param("actor",actor).param("closure",closure);
        if(child!=null)query.param("child",child);
        return query.query(VerifiedSchoolClosure.class).optional();
    }
}
