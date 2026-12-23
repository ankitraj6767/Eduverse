package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import java.time.LocalDate;
import java.time.Instant;
import java.time.OffsetDateTime;
import org.springframework.beans.factory.annotation.Value;
import java.util.List;
import java.util.UUID;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.HttpStatus;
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
@RequestMapping("/api/v1/schools/{school}/academic-years")
class Academics {
    private final AcademicService academics;
    Academics(AcademicService academics) { this.academics=academics; }

    @GetMapping
    List<AcademicYear> years(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return academics.years(SchoolDirectory.subject(jwt),school);
    }

    @PostMapping
    ResponseEntity<AcademicYear> addYear(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@Valid @RequestBody NewYear body) {
        try { return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore())
            .body(academics.addYear(SchoolDirectory.subject(jwt),school,body)); }
        catch (DuplicateKeyException ignored) { throw new ResponseStatusException(HttpStatus.CONFLICT,"Year label already exists"); }
    }

    @GetMapping("/{year}/classes")
    List<AcademicClass> classes(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year) {
        return academics.classes(SchoolDirectory.subject(jwt),school,year);
    }

    @PostMapping("/{year}/classes")
    @ResponseStatus(HttpStatus.CREATED)
    AcademicClass addClass(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
                           @Valid @RequestBody NewClass body) {
        try { return academics.addClass(SchoolDirectory.subject(jwt),school,year,body); }
        catch (DuplicateKeyException ignored) { throw new ResponseStatusException(HttpStatus.CONFLICT,"Class and section already exist"); }
    }
    @PutMapping("/{year}/students/{student}/placement")
    StudentPlacement place(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
                           @PathVariable UUID student,@Valid @RequestBody PlacementInput body) {
        return academics.place(SchoolDirectory.subject(jwt),school,year,student,body.classId());
    }

    @GetMapping("/{year}/classes/{classId}/students")
    List<StudentSummary> roster(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
            @PathVariable UUID classId,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,
            @RequestParam(defaultValue="") @Size(max=40) String after) {
        return academics.roster(SchoolDirectory.subject(jwt),school,year,classId,limit,after);
    }

}

record AcademicYear(UUID id,String label,LocalDate startsOn,LocalDate endsOn) {}
record AcademicClass(UUID id,UUID yearId,String label,String section) {}
record NewYear(@NotBlank @Size(max=100) String label,@NotNull LocalDate startsOn,@NotNull LocalDate endsOn) {}
record StudentPlacement(UUID studentId,UUID yearId,UUID classId) {}
record PlacementInput(@NotNull UUID classId) {}
record NewClass(@NotBlank @Size(max=100) String label,@NotBlank @Size(max=80) String section) {}

@Service
class AcademicService {
    private final JdbcClient db;
    private final SchoolService schools;
    private final ClassStaffService staff;
    @Value("${eduverse.withdrawal.placement-guard-enabled:false}")
    private boolean withdrawalPlacementGuardEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean withdrawalCrossDomainGatesApproved;
    AcademicService(JdbcClient db,SchoolService schools,ClassStaffService staff) {
        this.db=db; this.schools=schools; this.staff=staff;
    }

    @Transactional
    List<AcademicYear> years(String actor,UUID school) {
        schools.require(actor,school,"academics.read");
        schools.scope(school);
        return db.sql("""
            select id,label,starts_on,ends_on from academic_year where school_id=:school
            order by starts_on desc,id limit 200
            """).param("school",school).query(AcademicYear.class).list();
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    AcademicYear addYear(String actor,UUID school,NewYear body) {
        schools.require(actor,school,"academics.manage");
        schools.scope(school);
        validateYearDates(body.startsOn(),body.endsOn());
        AcademicCatalogueLock.writer(db,school);
        schools.require(actor,school,"academics.manage");
        var year=new AcademicYear(UUID.randomUUID(),body.label().strip(),body.startsOn(),body.endsOn());
        int inserted=db.sql("""
            insert into academic_year(school_id,id,label,starts_on,ends_on)
            values(:school,:id,:label,:starts,:ends) on conflict do nothing
            """).param("school",school).param("id",year.id()).param("label",year.label())
            .param("starts",year.startsOn()).param("ends",year.endsOn()).update();
        schools.require(actor,school,"academics.manage");
        if(inserted!=1)throw new ResponseStatusException(HttpStatus.CONFLICT,"Year label already exists");
        audit(actor,school,year.id(),"academic.year.created");
        schools.require(actor,school,"academics.manage");
        var recorded=db.sql("""
            select id,label,starts_on,ends_on from academic_year where school_id=:school and id=:id
            """).param("school",school).param("id",year.id()).query(AcademicYear.class).optional();
        schools.require(actor,school,"academics.manage");
        if(recorded.isEmpty()||!year.equals(recorded.get()))throw new ResponseStatusException(HttpStatus.CONFLICT);
        return recorded.get();
    }

    static void validateYearDates(LocalDate startsOn,LocalDate endsOn) {
        if (endsOn.isBefore(startsOn)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Academic year must end on or after its start");
        }
        if (startsOn.getYear()<1900 || endsOn.getYear()>9999) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Academic year dates are outside the supported range");
        }
    }

    @Transactional
    List<AcademicClass> classes(String actor,UUID school,UUID year) {
        schools.require(actor,school,"academics.read");
        schools.scope(school);
        requireYear(school,year);
        return db.sql("""
            select id,year_id,label,section from academic_class
            where school_id=:school and year_id=:year order by label,section,id limit 400
            """).param("school",school).param("year",year).query(AcademicClass.class).list();
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    AcademicClass addClass(String actor,UUID school,UUID year,NewClass body) {
        schools.require(actor,school,"academics.manage");
        schools.scope(school);
        AcademicCatalogueLock.writer(db,school);
        schools.require(actor,school,"academics.manage");
        try{requireYear(school,year);}
        catch(ResponseStatusException absent){
            schools.require(actor,school,"academics.manage");
            throw absent;
        }
        schools.require(actor,school,"academics.manage");
        var result=new AcademicClass(UUID.randomUUID(),year,body.label().strip(),body.section().strip());
        db.sql("""
            insert into academic_class(school_id,year_id,id,label,section)
            values(:school,:year,:id,:label,:section)
            """).param("school",school).param("year",year).param("id",result.id())
            .param("label",result.label()).param("section",result.section()).update();
        schools.require(actor,school,"academics.manage");
        audit(actor,school,result.id(),"academic.class.created");
        schools.require(actor,school,"academics.manage");
        var saved=db.sql("""
            select id,year_id,label,section from academic_class where school_id=:school and year_id=:year and id=:id
            """).param("school",school).param("year",year).param("id",result.id()).query(AcademicClass.class).optional();
        schools.require(actor,school,"academics.manage");
        if(saved.isEmpty()||!result.equals(saved.get()))throw new ResponseStatusException(HttpStatus.CONFLICT);
        return saved.get();
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    StudentPlacement place(String actor,UUID school,UUID year,UUID student,UUID classId) {
        placementAuthority(actor,school);
        prospectivePlacementGate(school);
        requireClass(school,year,classId);
        PlacementWriterLock.acquire(db,school,student);
        placementAuthority(actor,school);
        if(withdrawalPlacementGuardEnabled){
            var existing=db.sql("""
                select class_id from student_placement where school_id=:school and year_id=:year and student_id=:student
                """).param("school",school).param("year",year).param("student",student).query(UUID.class).optional();
            if(existing.isPresent()){
                if(!existing.get().equals(classId))throw incompatiblePlacement();
                // Existing exact historical replay never needs cutoff evidence or ACL.
                return new StudentPlacement(student,year,classId);
            }
            guardProspectiveTarget(actor,school,year,student,classId);
        }
        int inserted=db.sql("""
            insert into student_placement(school_id,year_id,student_id,class_id)
            values(:school,:year,:student,:class) on conflict do nothing
            """).param("school",school).param("year",year).param("student",student).param("class",classId).update();
        if (inserted==0) {
            UUID existing=db.sql("""
                select class_id from student_placement where school_id=:school and year_id=:year and student_id=:student
                """).param("school",school).param("year",year).param("student",student).query(UUID.class).single();
            if (!existing.equals(classId)) throw new ResponseStatusException(HttpStatus.CONFLICT,
                "Student is already placed in a different class for this academic year");
        } else {
            db.sql("""
                insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
                values(:audit,:school,:actor,'academic.student.placed',:student,:class)
                """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
                .param("student",student).param("class",classId).update();
        }
        if(withdrawalPlacementGuardEnabled)guardProspectiveTarget(actor,school,year,student,classId);
        // Always reprove existing joint authority after INSERT/FK/audit waits,
        // independent of the staged withdrawal policy.
        placementAuthority(actor,school);
        return new StudentPlacement(student,year,classId);
    }

    void prospectivePlacementGate(UUID school){
        // The catalogue guard is independent of withdrawal activation.
        // Preserve cutover -> catalogue -> learner -> V24 ordering when enabled;
        // both direct and nested placement retake the same shared key.
        if(withdrawalPlacementGuardEnabled)EnrollmentCutoverLock.prospectiveWriter(db,school);
        AcademicCatalogueLock.sharedReadCommitted(db,school);
    }

    void guardProspectiveTarget(String actor,UUID school,UUID year,UUID student,UUID classId){
        if(!withdrawalPlacementGuardEnabled)return;
        Instant observed=prospectiveAuthority(actor,school);
        var target=new WithdrawalParticipationEvidence.Scope(school,student,year,classId);
        switch(WithdrawalPlacementTargetEvidence.atInstant(db,target,observed)){
            case NO_RECORDED_CUTOFF,BEFORE_RECORDED_CUTOFF -> {}
            case SCOPE_ABSENT -> throw new ResponseStatusException(HttpStatus.NOT_FOUND);
            case INCOMPATIBLE_EXISTING_PLACEMENT -> throw incompatiblePlacement();
            case UNVERIFIED_RECORDED_EVIDENCE,EXCLUDED_BY_CUTOFF -> throw new ResponseStatusException(HttpStatus.CONFLICT);
        }
    }

    UUID guardProspectivePromotionSource(String actor,UUID school,UUID source,UUID student,UUID priorClass){
        if(!withdrawalPlacementGuardEnabled)return null;
        Instant observed=prospectiveAuthority(actor,school);
        UUID classId=db.sql("""
            select class_id from student_placement where school_id=:school and year_id=:year and student_id=:student
            """).param("school",school).param("year",source).param("student",student).query(UUID.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        if(priorClass!=null&&!priorClass.equals(classId))throw new ResponseStatusException(HttpStatus.CONFLICT);
        var exact=new WithdrawalParticipationEvidence.Scope(school,student,source,classId);
        switch(WithdrawalParticipationEvidence.atInstant(db,exact,observed)){
            case NO_RECORDED_CUTOFF,BEFORE_RECORDED_CUTOFF -> {}
            case SCOPE_ABSENT -> throw new ResponseStatusException(HttpStatus.NOT_FOUND);
            case UNVERIFIED_RECORDED_EVIDENCE,EXCLUDED_BY_CUTOFF -> throw new ResponseStatusException(HttpStatus.CONFLICT);
        }
        return classId;
    }

    private Instant prospectiveAuthority(String actor,UUID school){
        // No ACL or enablement is supplied by this staged integration.
        if(!withdrawalCrossDomainGatesApproved||!db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single())throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
        // Cutover/catalogue/learner locks stabilize the following exact scoped
        // evidence reads; the clock is fresh before and after actual writes.
        return placementAuthorityAt(actor,school);
    }

    // Both existing effective grants must coexist in one fresh snapshot.
    // This query does not read withdrawal evidence or need its ACL.
    private Instant placementAuthorityAt(String actor,UUID school){
        schools.scope(school);
        return db.sql("""
            select clock_timestamp() from school sc
            join school_membership m on m.school_id=sc.id and m.subject=:actor and m.active
            where sc.id=:school and sc.active and (
                select count(distinct rp.permission) from membership_role mr
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                left join school_module_catalog mod on mod.module_key=split_part(rp.permission,'.',1)
                left join school_module_setting pref on pref.school_id=mr.school_id and pref.module_key=mod.module_key
                where mr.school_id=m.school_id and mr.subject=m.subject
                  and rp.permission in ('academics.manage','students.read')
                  and coalesce(pref.enabled,mod.default_enabled,true)
            )=2
            """).param("school",school).param("actor",actor).query(OffsetDateTime.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.FORBIDDEN)).toInstant();
    }

    private static ResponseStatusException incompatiblePlacement(){
        return new ResponseStatusException(HttpStatus.CONFLICT,"Student is already placed in a different class for this academic year");
    }

    void placementAuthority(String actor,UUID school) {
        placementAuthorityAt(actor,school);
    }

    @Transactional
    List<StudentSummary> roster(String actor,UUID school,UUID year,UUID classId,int limit,String after) {
        schools.scope(school);
        if (!(schools.hasPermission(actor,school,"academics.read") && schools.hasPermission(actor,school,"students.read"))) {
            if (!staff.assigned(actor,school,year,classId,false)) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
            ClassStaffService.scopedLock(db,school,year,classId,actor,true);
            if (!staff.assigned(actor,school,year,classId,false)) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        }
        requireClass(school,year,classId);
        return db.sql("""
            select s.id,s.student_number,s.display_name from student_placement p
            join student s on s.school_id=p.school_id and s.id=p.student_id
            where p.school_id=:school and p.year_id=:year and p.class_id=:class and s.student_number>:after
            order by s.student_number limit :limit
            """).param("school",school).param("year",year).param("class",classId).param("after",after)
            .param("limit",limit).query(StudentSummary.class).list();
    }

    private void requireClass(UUID school,UUID year,UUID classId) {
        boolean exists=db.sql("""
            select exists(select 1 from academic_class where school_id=:school and year_id=:year and id=:class)
            """).param("school",school).param("year",year).param("class",classId).query(Boolean.class).single();
        if (!exists) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
    }

    private void requireYear(UUID school,UUID year) {
        boolean exists=db.sql("""
            select exists(select 1 from academic_year where school_id=:school and id=:year)
            """).param("school",school).param("year",year).query(Boolean.class).single();
        if (!exists) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
    }

    private void audit(String actor,UUID school,UUID id,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id)
            values(:audit,:school,:actor,:action,:resource)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action",action).param("resource",id).update();
    }
}
