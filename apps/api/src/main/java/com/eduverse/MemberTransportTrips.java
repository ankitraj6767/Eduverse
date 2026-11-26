package com.eduverse;

import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.UUID;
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
@RequestMapping("/api/v1/schools/{school}/my-transport")
class MemberTransportTrips {
    private final MemberTransportTripService history;
    MemberTransportTrips(MemberTransportTripService history) { this.history=history; }
    @GetMapping("/trip-window")
    ResponseEntity<PrivateTransportTripWindow> window(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(history.window(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping({"/trips","/children/{child}/trips"})
    ResponseEntity<List<PrivateTransportTrip>> trips(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
         @PathVariable(required=false) UUID child,@RequestParam LocalDate day) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(history.trips(SchoolDirectory.subject(jwt),school,child,day));
    }
}
record PrivateTransportTrip(LocalDate serviceOn,String routeLabel,String stopLabel,String direction,String state,
                            String attendance,String scheduledTime,String timezone) {}
record PrivateTransportTripWindow(LocalDate schoolToday,LocalDate earliestDay,String timezone) {}
record MemberTransportTripAccess(UUID studentId,OffsetDateTime linkedAt) {}

@Service
class MemberTransportTripService {
    private final JdbcClient db;
    private final SchoolService schools;
    MemberTransportTripService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }
    @Transactional
    PrivateTransportTripWindow window(String actor,UUID school) {
        module(school);
        var day=db.sql("""
            select (statement_timestamp() at time zone s.timezone)::date as school_today,s.timezone
            from school s join school_membership m on m.school_id=s.id and m.subject=:actor and m.active
            where s.id=:school and s.active
            """).param("school",school).param("actor",actor).query(TransportDay.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.FORBIDDEN));
        return new PrivateTransportTripWindow(day.schoolToday(),day.schoolToday().minusDays(31),day.timezone());
    }
    @Transactional
    List<PrivateTransportTrip> trips(String actor,UUID school,UUID child,LocalDate day) {
        module(school);
        String relation=child==null?"student_account":"guardian_relationship";
        String linkedAt=child==null?"link.linked_at":"link.verified_at";
        var proof=db.sql("select link.student_id,"+linkedAt+" as linked_at from "+relation+" "+"""
            link join school_membership m on m.school_id=link.school_id and m.subject=link.subject and m.active
            join school s on s.id=link.school_id and s.active
            where link.school_id=:school and link.subject=:actor and link.revoked_at is null
            """+(child==null?"":" and link.student_id=:child")+" for share of link")
            .param("school",school).param("actor",actor);
        if(child!=null) proof.param("child",child);
        var access=proof.query(MemberTransportTripAccess.class).optional().orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        // Fetch the actual school-local date only after the exact link lock.
        // The data query independently rechecks active school and membership.
        var today=db.sql("select (clock_timestamp() at time zone timezone)::date from school where id=:school and active")
            .param("school",school).query(LocalDate.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        if(day.isAfter(today)||day.isBefore(today.minusDays(31))) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return db.sql("""
            select t.service_on,r.label as route_label,st.label as stop_label,t.direction,t.state,a.mark as attendance,
              to_char(date '2000-01-01'+(case when t.direction='PICKUP' then st.pickup else st.drop_off end),'HH24:MI') scheduled_time,
              s.timezone
            from transport_trip_rider a
            join transport_trip t on t.school_id=a.school_id and t.route_id=a.route_id and t.id=a.trip_id and t.started_at is not null
            join transport_route r on r.school_id=a.school_id and r.id=a.route_id
            join transport_stop st on st.school_id=a.school_id and st.route_id=a.route_id and st.id=a.stop_id
            join school s on s.id=a.school_id and s.active
            join school_membership m on m.school_id=a.school_id and m.subject=:actor and m.active
            where a.school_id=:school and a.student_id=:student and t.service_on=:day and t.started_at>=:linkedAt
            order by t.started_at,t.direction,t.id limit 100
            """).param("school",school).param("actor",actor).param("student",access.studentId()).param("day",day).param("linkedAt",access.linkedAt())
            .query(PrivateTransportTrip.class).list();
    }
    private void module(UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"transport",true);
        if(!db.sql("""
            select coalesce(s.enabled,c.default_enabled) from school_module_catalog c
            left join school_module_setting s on s.school_id=:school and s.module_key=c.module_key
            where c.module_key='transport'
            """).param("school",school).query(Boolean.class).single())
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

}
