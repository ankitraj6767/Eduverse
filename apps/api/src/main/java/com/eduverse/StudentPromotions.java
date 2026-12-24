package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotNull;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ProblemDetail;
import org.springframework.http.CacheControl;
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
@RequestMapping("/api/v1/schools/{school}")
class StudentPromotions {
    private final StudentPromotionService promotions;
    StudentPromotions(StudentPromotionService promotions) { this.promotions=promotions; }

    @GetMapping("/students/{student}/placements")
    ResponseEntity<List<StudentYearPlacement>> placements(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student) {
        try {
            return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(promotions.placements(SchoolDirectory.subject(jwt),school,student));
        } catch(ResponseStatusException denied) {
            return ResponseEntity.status(denied.getStatusCode()).cacheControl(CacheControl.noStore()).build();
        }
    }

    @PutMapping("/academic-years/{source}/students/{student}/promotion")
    ResponseEntity<?> promote(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID source,
            @PathVariable UUID student,@Valid @RequestBody PromotionInput body) {
        try {
            return ResponseEntity.ok().cacheControl(CacheControl.noStore()).contentType(MediaType.APPLICATION_JSON)
                .body(promotions.promote(SchoolDirectory.subject(jwt),school,source,student,body));
        } catch(ResponseStatusException denied) {
            // Keep the existing generic problem response and status; no private receipt on denial.
            return ResponseEntity.status(denied.getStatusCode()).cacheControl(CacheControl.noStore())
                .contentType(MediaType.APPLICATION_PROBLEM_JSON).body(ProblemDetail.forStatus(denied.getStatusCode()));
        }
    }
}

record StudentYearPlacement(UUID yearId,String yearLabel,LocalDate startsOn,LocalDate endsOn,
                            UUID classId,String classLabel,String section) {}
record StudentPromotion(UUID studentId,UUID sourceYearId,UUID targetYearId,UUID targetClassId,OffsetDateTime promotedAt) {}
record PromotionInput(@NotNull UUID targetYearId,@NotNull UUID targetClassId) {}

@Service
class StudentPromotionService {
    private final JdbcClient db;
    private final SchoolService schools;
    private final AcademicService academics;
    StudentPromotionService(JdbcClient db,SchoolService schools,AcademicService academics) {
        this.db=db; this.schools=schools; this.academics=academics;
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    List<StudentYearPlacement> placements(String actor,UUID school,UUID student) {
        schools.scope(school);
        PlacementReadAuthority.require(db,actor,school,false);
        boolean exists=db.sql("select exists(select 1 from student where school_id=:school and id=:student)")
            .param("school",school).param("student",student).query(Boolean.class).single();
        PlacementReadAuthority.require(db,actor,school,false);
        if(!exists)throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        var result=db.sql("""
            select y.id as year_id,y.label as year_label,y.starts_on,y.ends_on,c.id as class_id,c.label as class_label,c.section
            from student_placement p join academic_year y on y.school_id=p.school_id and y.id=p.year_id
            join academic_class c on c.school_id=p.school_id and c.year_id=p.year_id and c.id=p.class_id
            where p.school_id=:school and p.student_id=:student order by y.starts_on desc,y.id limit 100
            """).param("school",school).param("student",student).query(StudentYearPlacement.class).list();
        PlacementReadAuthority.require(db,actor,school,false);
        boolean stillExists=db.sql("select exists(select 1 from student where school_id=:school and id=:student)")
            .param("school",school).param("student",student).query(Boolean.class).single();
        PlacementReadAuthority.require(db,actor,school,false);
        if(!stillExists)throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        return result;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    StudentPromotion promote(String actor,UUID school,UUID source,UUID student,PromotionInput body) {
        academics.placementAuthority(actor,school);
        academics.prospectivePlacementGate(school);
        PlacementWriterLock.acquire(db,school,student);
        academics.placementAuthority(actor,school);
        // Keep the exact source key shared by V81 graduation. Always take it after the common writer key.
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as promotion_lock")
            .param("key","eduverse:promotion:"+school+":"+source+":"+student).query(Integer.class).single();
        academics.placementAuthority(actor,school);
        var existing=recorded(school,source,student);
        // Reprove even for an absent row or a conflicting historical target.
        academics.placementAuthority(actor,school);
        if(existing.isPresent()) {
            if(!existing.get().targetYearId().equals(body.targetYearId()) || !existing.get().targetClassId().equals(body.targetClassId()))
                throw new ResponseStatusException(HttpStatus.CONFLICT);
            return existing.get();
        }
        var sourceEnd=db.sql("""
            select y.ends_on from student_placement p join academic_year y on y.school_id=p.school_id and y.id=p.year_id
            where p.school_id=:school and p.year_id=:source and p.student_id=:student
            """).param("school",school).param("source",source).param("student",student).query(LocalDate.class).optional();
        academics.placementAuthority(actor,school);
        LocalDate previousEnd=sourceEnd.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        boolean nextYear=AcademicNextYearPolicy.permits(db,school,previousEnd,body.targetYearId());
        academics.placementAuthority(actor,school);
        if(!nextYear)throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY);
        // A new promotion is prospective even if its target placement was
        // already recorded. Only the exact prior promotion above is replay.
        var sourceClass=academics.guardProspectivePromotionSource(actor,school,source,student,null);
        academics.guardProspectiveTarget(actor,school,body.targetYearId(),student,body.targetClassId());
        academics.place(actor,school,body.targetYearId(),student,body.targetClassId());
        var result=db.sql("""
            insert into student_promotion(school_id,student_id,source_year_id,target_year_id,target_class_id)
            values(:school,:student,:source,:target,:class) returning student_id,source_year_id,target_year_id,target_class_id,promoted_at
            """).param("school",school).param("student",student).param("source",source).param("target",body.targetYearId())
            .param("class",body.targetClassId()).query(StudentPromotion.class).single();
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,'academic.student.promoted',:student,:class)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("student",student).param("class",body.targetClassId()).update();
        // Reprove after both placement and promotion/audit writes. Any late
        // denial rolls back the complete enclosing V24 transaction.
        academics.guardProspectivePromotionSource(actor,school,source,student,sourceClass);
        academics.guardProspectiveTarget(actor,school,body.targetYearId(),student,body.targetClassId());
        boolean stillNextYear=AcademicNextYearPolicy.permits(db,school,previousEnd,body.targetYearId());
        academics.placementAuthority(actor,school);
        if(!stillNextYear)throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY);
        var saved=recorded(school,source,student);
        // Exact immutable receipt after audit/readback; denial or divergence rolls back.
        academics.placementAuthority(actor,school);
        if(saved.isEmpty()||!saved.get().equals(result))throw new ResponseStatusException(HttpStatus.CONFLICT);
        return saved.get();
    }

    private java.util.Optional<StudentPromotion> recorded(UUID school,UUID source,UUID student) {
        return db.sql("""
            select student_id,source_year_id,target_year_id,target_class_id,promoted_at from student_promotion
            where school_id=:school and source_year_id=:source and student_id=:student
            """).param("school",school).param("source",source).param("student",student).query(StudentPromotion.class).optional();
    }
}
