package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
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

/** Exact known schedule metadata, not a capability to read or record marks. */
@RestController
@RequestMapping("/api/v1/schools/{school}/exam-mark-sessions/{exam}")
class StaffExamMarkSessionMetadata {
    private final StaffExamMarkSessionMetadataService service;
    StaffExamMarkSessionMetadata(StaffExamMarkSessionMetadataService service){this.service=service;}

    @GetMapping
    ResponseEntity<ExamMarkSchedule> read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID exam,HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty()||
            request.getContentLengthLong()>0||request.getHeader("Transfer-Encoding")!=null)
            return ResponseEntity.badRequest().cacheControl(CacheControl.noStore()).build();
        try{
            return service.read(SchoolDirectory.subject(jwt),school,exam)
                .map(row->ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(row))
                .orElseGet(()->ResponseEntity.notFound().cacheControl(CacheControl.noStore()).build());
        }catch(ResponseStatusException denied){
            if(denied.getStatusCode().equals(HttpStatus.FORBIDDEN))
                return ResponseEntity.status(HttpStatus.FORBIDDEN).cacheControl(CacheControl.noStore()).build();
            throw denied;
        }
    }
}

@Service
class StaffExamMarkSessionMetadataService {
    private final JdbcClient db;
    private final SchoolService schools;
    StaffExamMarkSessionMetadataService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    // Existing schedule metadata authorization differs from reading marks:
    // a manager alone can see the schedule, and other mark operators only
    // see explicitly assigned classes. All effective grants share one snapshot.
    private static final String EFFECTIVE="""
        with effective as materialized (
            select rp.permission from school_membership m
            join school s on s.id=m.school_id and s.active
            join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
            join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
            where m.school_id=:school and m.subject=:actor and m.active
              and not exists (
                select 1 from school_module_catalog module
                left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=module.module_key
                where module.module_key=split_part(rp.permission,'.',1) and not coalesce(setting.enabled,module.default_enabled))
        ), effective_grants as materialized (
            select exists(select 1 from effective where permission='exams.manage') manager,
                   exists(select 1 from effective where permission in ('exams.marks.enter','exams.marks.approve','exams.marks.publish')) mark_operator
        )
        """;
    private static final String EXACT="""
        e.school_id=:school and e.id=:exam
        and (g.manager or (g.mark_operator and exists (
            select 1 from class_staff a where a.school_id=e.school_id and a.year_id=e.year_id
              and a.class_id=e.class_id and a.subject=:actor)))
        """;
    private record MetadataScope(boolean permitted,UUID yearId,UUID classId){}
    private record MetadataRow(UUID yearId,UUID classId,ExamMarkSchedule metadata){}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    Optional<ExamMarkSchedule> read(String actor,UUID school,UUID exam){
        schools.scope(school);
        SchoolModuleService.lock(db,school,"exams",true);
        requireGrant(actor,school);
        // Establish exact initial class/year scope without joining policy or
        // label relations, so a pending read cannot acquire new visibility.
        var initial=scope(actor,school,exam);
        if(!initial.permitted())throw forbidden();
        requireGrant(actor,school);
        if(initial.yearId()==null||initial.classId()==null)return Optional.empty();
        var row=bind(EFFECTIVE+"""
            select e.year_id,e.class_id,e.id,e.title,e.exam_on,c.label as class_label,c.section,subject.label as subject_label,
                e.state,policy.maximum_points
            from effective_grants g cross join exam_session e
            join academic_class c on c.school_id=e.school_id and c.year_id=e.year_id and c.id=e.class_id
            join academic_subject subject on subject.school_id=e.school_id and subject.year_id=e.year_id and subject.id=e.subject_id
            left join exam_mark_policy policy on policy.school_id=e.school_id and policy.exam_id=e.id
            where
            """+EXACT,actor,school,exam).query((r,n)->new MetadataRow(r.getObject("year_id",UUID.class),r.getObject("class_id",UUID.class),
                new ExamMarkSchedule(r.getObject("id",UUID.class),r.getString("title"),r.getObject("exam_on",LocalDate.class),
                    r.getString("class_label"),r.getString("section"),r.getString("subject_label"),r.getString("state"),
                    r.getBigDecimal("maximum_points")))).optional();
        // Reprove the exact current scope after a potentially blocked metadata
        // statement (including no result). Never infer a permission from the prior row.
        var current=scope(actor,school,exam);
        if(!current.permitted())throw forbidden();
        if(row.isEmpty()||current.yearId()==null||current.classId()==null)return Optional.empty();
        var selected=row.get();
        if(!selected.yearId().equals(initial.yearId())||!selected.classId().equals(initial.classId())||
            !selected.yearId().equals(current.yearId())||!selected.classId().equals(current.classId()))return Optional.empty();
        return Optional.of(selected.metadata());
    }
    private MetadataScope scope(String actor,UUID school,UUID exam){
        return bind(EFFECTIVE+"""
            select (g.manager or g.mark_operator) permitted,e.year_id,e.class_id
            from effective_grants g left join exam_session e on
            """+EXACT,actor,school,exam).query(MetadataScope.class).single();
    }
    private void requireGrant(String actor,UUID school){
        boolean permitted=db.sql(EFFECTIVE+"select manager or mark_operator from effective_grants")
            .param("actor",actor).param("school",school).query(Boolean.class).single();
        if(!permitted)throw forbidden();
    }
    private JdbcClient.StatementSpec bind(String sql,String actor,UUID school,UUID exam){
        return db.sql(sql).param("actor",actor).param("school",school).param("exam",exam);
    }
    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
}
