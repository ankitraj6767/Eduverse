package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import jakarta.servlet.http.HttpServletRequest;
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
import org.springframework.transaction.annotation.Isolation;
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
    @GetMapping("/promotion-link/{targetYear}/{targetClass}")
    ResponseEntity<ExactPlacementPromotionLink> link(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID classId,@PathVariable UUID student,
            @PathVariable UUID targetYear,@PathVariable UUID targetClass,HttpServletRequest request){
        if(request.getQueryString()!=null||year.equals(targetYear))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        try{
            return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(
                service.link(SchoolDirectory.subject(jwt),school,year,classId,student,targetYear,targetClass));
        }catch(ResponseStatusException unavailable){
            return ResponseEntity.status(unavailable.getStatusCode()).cacheControl(CacheControl.noStore()).build();
        }
    }
}

record ExactPlacementPromotionLink(@JsonInclude(JsonInclude.Include.ALWAYS) OffsetDateTime promotionRecordedAt){}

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

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    ExactPlacementPromotionLink link(String actor,UUID school,UUID sourceYear,UUID sourceClass,UUID student,
            UUID targetYear,UUID targetClass){
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        schools.scope(school);
        requireLink(actor,school);
        SchoolModuleService.lock(db,school,MODULE,true);
        requireLink(actor,school);
        // Both exact caller-selected placements must exist in one observation.
        // Never return a destination or discover another incoming/outgoing edge.
        var selected=db.sql("""
            select pr.promoted_at as promotion_recorded_at
            from student_placement source
            join student_placement target on target.school_id=source.school_id
                and target.student_id=source.student_id and target.year_id=:targetYear and target.class_id=:targetClass
            join school s on s.id=source.school_id and s.active
            left join student_promotion pr on pr.school_id=source.school_id and pr.student_id=source.student_id
                and pr.source_year_id=source.year_id and pr.target_year_id=target.year_id and pr.target_class_id=target.class_id
            where source.school_id=:school and source.student_id=:student
                and source.year_id=:sourceYear and source.class_id=:sourceClass
            """).param("school",school).param("student",student).param("sourceYear",sourceYear).param("sourceClass",sourceClass)
            .param("targetYear",targetYear).param("targetClass",targetClass).query(ExactPlacementPromotionLink.class).optional();
        requireLink(actor,school);
        return selected.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    // The same three existing grants must coexist in one current active
    // membership/school snapshot with effective module availability.
    private void requireLink(String actor,UUID school){
        boolean allowed=db.sql("""
            select count(distinct rp.permission)=3
            from school_membership m join school s on s.id=m.school_id and s.active
            join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
            join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
            left join school_module_catalog mod on mod.module_key=split_part(rp.permission,'.',1)
            left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=mod.module_key
            where m.school_id=:school and m.subject=:actor and m.active
                and rp.permission in ('placement_provenance.read','academics.manage','students.read')
                and coalesce(setting.enabled,mod.default_enabled,true)
            """).param("school",school).param("actor",actor).query(Boolean.class).single();
        if(!allowed)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    private void require(String actor,UUID school){
        schools.require(actor,school,READ);
        schools.require(actor,school,"academics.manage");
        schools.require(actor,school,"students.read");
    }
}
