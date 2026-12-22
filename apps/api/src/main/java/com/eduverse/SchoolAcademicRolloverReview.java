package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.LocalDate;
import java.util.Optional;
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

/** Read-only exact observation. Neither an approval nor a mutation endpoint. */
@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{source}/classes/{sourceClass}/rollover-review")
class SchoolAcademicRolloverReview {
    private final SchoolAcademicRolloverReviewService service;
    SchoolAcademicRolloverReview(SchoolAcademicRolloverReviewService service){this.service=service;}

    @GetMapping("/students/{student}")
    ResponseEntity<AcademicRolloverReadOnlyReview> review(@AuthenticationPrincipal Jwt jwt,
        @PathVariable UUID school,@PathVariable UUID source,@PathVariable UUID sourceClass,@PathVariable UUID student,
        @RequestParam UUID targetYearId,@RequestParam UUID targetClassId,HttpServletRequest request){
        // Duplicate target parameters or an alternate client-supplied actor/scope
        // can never silently select the proof inputs.
        if(request.getParameterMap().size()!=2||request.getParameterValues("targetYearId").length!=1||
            request.getParameterValues("targetClassId").length!=1)
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.review(SchoolDirectory.subject(jwt),
            new AcademicRolloverPath(school,source,sourceClass,targetYearId,targetClassId),student));
    }
}

record AcademicRolloverReadOnlyReview(String fingerprint,LocalDate schoolDay,String schoolTimezone,
    AcademicRolloverReason reason,boolean applyAvailable) {}

@Service
class SchoolAcademicRolloverReviewService {
    private final JdbcClient db;
    private final SchoolService schools;
    SchoolAcademicRolloverReviewService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    AcademicRolloverReadOnlyReview review(String actor,AcademicRolloverPath path,UUID student){
        // Do not allow an ill-formed JWT subject to alias a literal replacement
        // character in a JDBC lookup. Subject length/nonblank is also checked by
        // SchoolDirectory.subject at the controller before reaching this service.
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        schools.scope(path.school());
        require(actor,path.school());
        // Same relative order as role replacement, module changes and catalogue
        // writes. Do not take a snapshot of permissions before a blocking wait.
        db.sql("select 1 from (select pg_advisory_xact_lock_shared(hashtextextended(:key,0))) as role_lock")
            .param("key","roles:"+path.school()).query(Integer.class).single();
        SchoolModuleService.lock(db,path.school(),"academic_rollover",true);
        AcademicCatalogueLock.sharedReadCommitted(db,path.school());
        require(actor,path.school());
        var current=observe(actor,path,student);
        require(actor,path.school());
        var exact=current.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        if(!exact.ready())throw new ResponseStatusException(HttpStatus.CONFLICT);
        return new AcademicRolloverReadOnlyReview(AcademicRolloverApplyFingerprint.fingerprint(exact),
            exact.schoolDay(),exact.schoolTimezone(),exact.actualTargetClass()==null?
            AcademicRolloverReason.READY_NEW_PLACEMENT:AcademicRolloverReason.READY_EXISTING_TARGET_PLACEMENT,
            schools.hasPermission(actor,path.school(),"academic_rollover.apply"));
    }

    /** Only authorized internal callers under their transaction guards; no independent privilege or reservation. */
    Optional<AcademicRolloverApplyFingerprint.Review> observe(String actor,AcademicRolloverPath path,UUID student){
        // This single statement observes the exact learner and both offerings,
        // rather than using a cohort hash or scanning other students.
        return db.sql("""
            select sy.id sy,sy.label sy_label,sy.starts_on sy_start,sy.ends_on sy_end,
              sc.id sc,sc.label sc_label,sc.section sc_section,
              ty.id ty,ty.label ty_label,ty.starts_on ty_start,ty.ends_on ty_end,
              tc.id tc,tc.label tc_label,tc.section tc_section,
              placed.class_id source_placement,target_placed.class_id target_placement,
              exists(select 1 from student_promotion p where p.school_id=:school
                and p.source_year_id=:source and p.student_id=:student) has_prior,
              ty.starts_on=(select min(y.starts_on) from academic_year y
                where y.school_id=:school and y.starts_on>sy.ends_on) is_next,
              (clock_timestamp() at time zone s.timezone)::date school_day,s.timezone,s.brand_revision
            from school s
            join academic_year sy on sy.school_id=s.id and sy.id=:source
            join academic_class sc on sc.school_id=s.id and sc.year_id=sy.id and sc.id=:sourceClass
            join student_placement placed on placed.school_id=s.id and placed.year_id=sy.id
                and placed.class_id=sc.id and placed.student_id=:student
            join academic_year ty on ty.school_id=s.id and ty.id=:targetYear
            join academic_class tc on tc.school_id=s.id and tc.year_id=ty.id and tc.id=:targetClass
            left join student_placement target_placed on target_placed.school_id=s.id and
                target_placed.year_id=ty.id and target_placed.student_id=:student
            where s.id=:school and s.active
            """).param("school",path.school()).param("source",path.source()).param("sourceClass",path.sourceClass())
            .param("targetYear",path.targetYear()).param("targetClass",path.targetClass()).param("student",student)
            .query((r,n)->new AcademicRolloverApplyFingerprint.Review(actor,path,student,offering(r,"sy","sc"),offering(r,"ty","tc"),
                r.getObject("source_placement",UUID.class),r.getObject("target_placement",UUID.class),
                r.getBoolean("is_next"),r.getBoolean("has_prior"),r.getObject("school_day",LocalDate.class),
                r.getString("timezone"),r.getLong("brand_revision"))).optional();
    }

    private void require(String actor,UUID school){
        schools.require(actor,school,"academic_rollover.preview");
        schools.require(actor,school,"academics.manage");
        schools.require(actor,school,"students.read");
    }

    private static AcademicRolloverClass offering(ResultSet r,String year,String clazz)throws SQLException{
        return new AcademicRolloverClass(r.getObject(year,UUID.class),r.getString(year+"_label"),
            r.getObject(year+"_start",LocalDate.class),r.getObject(year+"_end",LocalDate.class),
            r.getObject(clazz,UUID.class),r.getString(clazz+"_label"),r.getString(clazz+"_section"));
    }
}
