package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import java.time.LocalDate;
import java.time.OffsetDateTime;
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
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/classes/{classId}/students/{student}/placement-provenance")
class PlacementProvenance {
    private final PlacementProvenanceService service;
    PlacementProvenance(PlacementProvenanceService service){this.service=service;}

    @GetMapping
    ResponseEntity<ExactPlacementProvenance> read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID classId,@PathVariable UUID student){
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(service.read(SchoolDirectory.subject(jwt),school,year,classId,student));
    }
}

record ExactPlacementProvenance(LocalDate schoolToday,String timezone,LocalDate academicYearStartsOn,LocalDate academicYearEndsOn,
    OffsetDateTime placementRecordedAt,@JsonInclude(JsonInclude.Include.ALWAYS) OffsetDateTime outgoingPromotionRecordedAt){}

@Service
class PlacementProvenanceService {
    private static final String MODULE="placement_provenance", READ=MODULE+".read";
    private final JdbcClient db;
    private final SchoolService schools;
    PlacementProvenanceService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional(readOnly=true)
    ExactPlacementProvenance read(String actor,UUID school,UUID year,UUID classId,UUID student){
        schools.scope(school);
        require(actor,school);
        SchoolModuleService.lock(db,school,MODULE,true);
        require(actor,school);
        // Stored records and the school's observation date only. A placement timestamp is not an
        // active-from instant, and a separately assigned later year is never inferred as a promotion.
        var exact=db.sql("""
            with tick as materialized (select clock_timestamp() as observed_at)
            select (tick.observed_at at time zone s.timezone)::date as school_today,s.timezone,
                   y.starts_on as academic_year_starts_on,y.ends_on as academic_year_ends_on,
                   p.placed_at as placement_recorded_at,pr.promoted_at as outgoing_promotion_recorded_at
            from student_placement p
            join academic_year y on y.school_id=p.school_id and y.id=p.year_id
            join academic_class c on c.school_id=p.school_id and c.year_id=p.year_id and c.id=p.class_id
            join school s on s.id=p.school_id and s.active
            cross join tick
            left join student_promotion pr on pr.school_id=p.school_id and pr.source_year_id=p.year_id and pr.student_id=p.student_id
            where p.school_id=:school and p.year_id=:year and p.class_id=:class and p.student_id=:student
            """).param("school",school).param("year",year).param("class",classId).param("student",student)
            .query(ExactPlacementProvenance.class).optional();
        require(actor,school);
        return exact.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    private void require(String actor,UUID school){
        schools.require(actor,school,READ);
        schools.require(actor,school,"academics.manage");
        schools.require(actor,school,"students.read");
    }
}
