package com.eduverse;

import java.time.LocalDate;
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
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/classes/{classId}/students/{student}/placement-transition-context")
class PlacementTransitionContext {
    private final PlacementTransitionContextService service;
    PlacementTransitionContext(PlacementTransitionContextService service){this.service=service;}

    @GetMapping
    ResponseEntity<ExactPlacementTransitionContext> read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID classId,@PathVariable UUID student){
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(service.read(SchoolDirectory.subject(jwt),school,year,classId,student));
    }
}

record ExactPlacementTransitionContext(LocalDate schoolToday,String timezone,boolean sourceYearContainsSchoolToday,
    boolean hasExactOutgoingPromotion,boolean otherPlacementYearIncludesSchoolToday,boolean hasLaterDatedPlacementYear) {}

@Service
class PlacementTransitionContextService {
    private static final String MODULE="placement_lifecycle", PREVIEW=MODULE+".preview";
    private final JdbcClient db;
    private final SchoolService schools;
    PlacementTransitionContextService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional(readOnly=true)
    ExactPlacementTransitionContext read(String actor,UUID school,UUID year,UUID classId,UUID student){
        schools.scope(school);
        // One real statement snapshot of effective authority, configured years and exact stored facts.
        // Per-permission module resolution matches SchoolService.permission(), including a base
        // permission with no catalog module. The explicit feature gate also fails closed if missing.
        var scoped=db.sql("""
            with permitted as materialized (
                select s.id,s.timezone
                from school s join school_membership m on m.school_id=s.id and m.active and m.subject=:actor
                where s.id=:school and s.active
                  and exists (
                    select 1 from school_module_catalog feature
                    left join school_module_setting setting on setting.school_id=s.id and setting.module_key=feature.module_key
                    where feature.module_key=:module and coalesce(setting.enabled,feature.default_enabled)
                  )
                  and (
                    select count(distinct rp.permission)
                    from membership_role mr
                    join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    left join school_module_catalog module on module.module_key=split_part(rp.permission,'.',1)
                    left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=module.module_key
                    where mr.school_id=m.school_id and mr.subject=m.subject
                      and rp.permission in (:preview,'academics.manage','students.read')
                      and coalesce(setting.enabled,module.default_enabled,true)
                  )=3
            ), observation as materialized (
                select id,timezone,(clock_timestamp() at time zone timezone)::date as school_today
                from permitted
            )
            select o.school_today,o.timezone,facts.*
            from observation o
            left join lateral (
                select o.school_today between y.starts_on and y.ends_on as source_year_contains_school_today,
                    exists (
                        select 1 from student_promotion outgoing
                        where outgoing.school_id=p.school_id and outgoing.source_year_id=p.year_id and outgoing.student_id=p.student_id
                    ) as has_exact_outgoing_promotion,
                    exists (
                        select 1 from student_placement other
                        join academic_year oy on oy.school_id=other.school_id and oy.id=other.year_id
                        where other.school_id=p.school_id and other.student_id=p.student_id and other.year_id<>p.year_id
                          and o.school_today between oy.starts_on and oy.ends_on
                    ) as other_placement_year_includes_school_today,
                    exists (
                        select 1 from student_placement later
                        join academic_year ly on ly.school_id=later.school_id and ly.id=later.year_id
                        where later.school_id=p.school_id and later.student_id=p.student_id and later.year_id<>p.year_id
                          and ly.starts_on>y.starts_on
                    ) as has_later_dated_placement_year
                from student_placement p
                join academic_year y on y.school_id=p.school_id and y.id=p.year_id
                join academic_class c on c.school_id=p.school_id and c.year_id=p.year_id and c.id=p.class_id
                where p.school_id=o.id and p.year_id=:year and p.class_id=:class and p.student_id=:student
            ) facts on true
            """).param("actor",actor).param("school",school).param("module",MODULE).param("preview",PREVIEW)
            .param("year",year).param("class",classId).param("student",student)
            .query((rs,row)->new ScopedObservation(rs.getObject("school_today",LocalDate.class),rs.getString("timezone"),
                rs.getObject("source_year_contains_school_today",Boolean.class),rs.getBoolean("has_exact_outgoing_promotion"),
                rs.getBoolean("other_placement_year_includes_school_today"),rs.getBoolean("has_later_dated_placement_year"))).optional();
        // A denied actor gets no observation row; only an authorized actor can receive exact absence.
        var view=scoped.orElseThrow(()->new ResponseStatusException(HttpStatus.FORBIDDEN));
        if(view.sourceYearContainsSchoolToday()==null)throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        return new ExactPlacementTransitionContext(view.schoolToday(),view.timezone(),view.sourceYearContainsSchoolToday(),
            view.hasExactOutgoingPromotion(),view.otherPlacementYearIncludesSchoolToday(),view.hasLaterDatedPlacementYear());
    }

    private record ScopedObservation(LocalDate schoolToday,String timezone,Boolean sourceYearContainsSchoolToday,
        boolean hasExactOutgoingPromotion,boolean otherPlacementYearIncludesSchoolToday,boolean hasLaterDatedPlacementYear) {}
}
