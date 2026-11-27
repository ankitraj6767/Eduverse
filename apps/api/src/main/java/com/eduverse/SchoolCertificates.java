package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Locale;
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
@RequestMapping("/api/v1/schools/{school}")
class SchoolCertificates {
    private static final String STAFF="/students/{student}/certificates";
    private static final String STAFF_ITEM=STAFF+"/{certificate}";
    private static final String MINE="/my-certificates";
    private static final String CHILD=MINE+"/children/{child}";
    private final SchoolCertificateService service;
    SchoolCertificates(SchoolCertificateService service) { this.service=service; }

    @GetMapping(STAFF+"/capabilities")
    ResponseEntity<StaffCertificateCapability> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID student) {
        return ok(service.staffCapability(SchoolDirectory.subject(jwt),school,student));
    }

    @GetMapping(STAFF_ITEM+"/actions")
    ResponseEntity<StaffCertificateActions> actions(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID student,@PathVariable UUID certificate) {
        return ok(service.actions(SchoolDirectory.subject(jwt),school,student,certificate));
    }

    @GetMapping(STAFF)
    ResponseEntity<List<StaffCertificate>> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID student,@RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,
        @RequestParam(required=false) UUID after) {
        return ok(service.list(SchoolDirectory.subject(jwt),school,student,limit,after));
    }

    @PostMapping(STAFF)
    ResponseEntity<StaffCertificate> draft(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID student,@Valid @RequestBody CreateCertificate input) {
        return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore())
            .body(service.draft(SchoolDirectory.subject(jwt),school,student,input));
    }

    @GetMapping(STAFF_ITEM)
    ResponseEntity<StaffCertificate> detail(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID student,@PathVariable UUID certificate) {
        return ok(service.detail(SchoolDirectory.subject(jwt),school,student,certificate));
    }

    @PutMapping(STAFF_ITEM+"/approval")
    ResponseEntity<StaffCertificate> approve(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID student,@PathVariable UUID certificate,@Valid @RequestBody CertificateRevision input) {
        return ok(service.transition(SchoolDirectory.subject(jwt),school,student,certificate,input.expectedRevision(),CertificateAction.APPROVE));
    }

    @PutMapping(STAFF_ITEM+"/release")
    ResponseEntity<StaffCertificate> release(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID student,@PathVariable UUID certificate,@Valid @RequestBody CertificateRevision input) {
        return ok(service.transition(SchoolDirectory.subject(jwt),school,student,certificate,input.expectedRevision(),CertificateAction.RELEASE));
    }

    @PutMapping(STAFF_ITEM+"/withdrawal")
    ResponseEntity<StaffCertificate> withdraw(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID student,@PathVariable UUID certificate,@Valid @RequestBody CertificateRevision input) {
        return ok(service.transition(SchoolDirectory.subject(jwt),school,student,certificate,input.expectedRevision(),CertificateAction.WITHDRAW));
    }

    @GetMapping({MINE,CHILD})
    ResponseEntity<List<PrivateCertificate>> memberList(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable(required=false) UUID child,@RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,
        @RequestParam(required=false) UUID after) {
        return ok(service.memberList(SchoolDirectory.subject(jwt),school,child,limit,after));
    }

    @GetMapping({MINE+"/{certificate}",CHILD+"/{certificate}"})
    ResponseEntity<PrivateCertificate> memberDetail(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable(required=false) UUID child,@PathVariable UUID certificate) {
        return ok(service.memberDetail(SchoolDirectory.subject(jwt),school,child,certificate));
    }

    private static <T> ResponseEntity<T> ok(T data) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(data);
    }
}

record CertificateIdentityLabels(String schoolLabel,String studentLabel) {}
record EligibleCertificateYear(UUID academicYearId,String academicYearLabel,String classLabel,String section) {}
record StaffCertificateCapability(boolean canDraft,boolean canReview,boolean canPublish,LocalDate schoolToday,
    String schoolLabel,String studentLabel,List<EligibleCertificateYear> eligibleYears) {}
record StaffCertificateActions(boolean canApprove,boolean canRelease,boolean canWithdraw) {}
record CreateCertificate(@NotNull UUID academicYearId,@NotBlank @Size(max=40) String reference) {}
record CertificateRevision(@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record StaffCertificate(UUID id,String reference,String kind,String schoolLabel,String studentLabel,String academicYearLabel,
    String classLabel,String section,LocalDate capturedOn,LocalDate issuedOn,String state,long revision) {}
record PrivateCertificate(UUID id,String reference,String kind,String schoolLabel,String studentLabel,String academicYearLabel,
    String classLabel,String section,LocalDate capturedOn,LocalDate issuedOn) {}
record CertificateMaterial(String schoolLabel,String studentLabel,String academicYearLabel,String classLabel,String section,LocalDate capturedOn,UUID classId) {}
record CertificateReviewState(String state,long revision,String creatorSubject,String approvedBy,
    UUID academicYearId,UUID classId) {}
record CertificateClock(OffsetDateTime happenedAt,LocalDate schoolDay) {}
record CertificateLink(UUID studentId,OffsetDateTime verifiedAt) {}
enum CertificateAction { APPROVE, RELEASE, WITHDRAW }

@Service
class SchoolCertificateService {
    private static final String DRAFT="certificates.draft", REVIEW="certificates.review", PUBLISH="certificates.publish";
    private static final String PROJECTION="id,reference,kind,school_label,student_label,academic_year_label,class_label,section,captured_on,issued_on";
    private static final String FROM=" from school_certificate where school_id=:school and student_id=:student";
    private static final String MEMBER="select "+PROJECTION+FROM+" and state='RELEASED' and released_at>:verifiedAt";
    private static final String STAFF="select "+PROJECTION+",state,revision"+FROM;
    private final JdbcClient db;
    private final SchoolService schools;

    SchoolCertificateService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    StaffCertificateCapability staffCapability(String actor,UUID school,UUID student) {
        staff(actor,school);
        var today=clock(school).schoolDay();
        var names=student(db.sql("""
            select sc.display_name as school_label,st.display_name as student_label
            from student st join school sc on sc.id=st.school_id and sc.active
            where st.school_id=:school and st.id=:student
            """),school,student).query(CertificateIdentityLabels.class).optional().orElseThrow(SchoolCertificateService::notFound);
        boolean draft=schools.hasPermission(actor,school,DRAFT), review=schools.hasPermission(actor,school,REVIEW),
            publish=schools.hasPermission(actor,school,PUBLISH);
        var years=draft?student(db.sql("""
            select y.id as academic_year_id,y.label as academic_year_label,c.label as class_label,c.section
            from student_placement p join academic_year y on y.school_id=p.school_id and y.id=p.year_id
            join academic_class c on c.school_id=p.school_id and c.year_id=p.year_id and c.id=p.class_id
            where p.school_id=:school and p.student_id=:student and :day between y.starts_on and y.ends_on
            order by y.starts_on,y.id limit 30
            """),school,student).param("day",today).query(EligibleCertificateYear.class).list():List.<EligibleCertificateYear>of();
        return new StaffCertificateCapability(draft,review,publish,today,names.schoolLabel(),names.studentLabel(),years);
    }

    @Transactional
    StaffCertificateActions actions(String actor,UUID school,UUID student,UUID id) {
        staff(actor,school);
        var state=exact(db.sql("select state,revision,creator_subject,approved_by,academic_year_id,class_id"+FROM
            +" and id=:id for share"),school,student,id).query(CertificateReviewState.class).optional()
            .orElseThrow(SchoolCertificateService::notFound);
        boolean reviewer=schools.hasPermission(actor,school,REVIEW), publisher=schools.hasPermission(actor,school,PUBLISH);
        boolean own=actor.equals(state.creatorSubject());
        return new StaffCertificateActions(reviewer&&!own&&state.state().equals("DRAFT"),
            publisher&&!own&&!actor.equals(state.approvedBy())&&state.state().equals("APPROVED")
                &&stillEnrolled(school,student,state,clock(school).schoolDay()),publisher&&state.state().equals("RELEASED"));
    }

    @Transactional
    boolean memberEnabled(String actor,UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"certificates",true);
        active(actor,school);
        return enabled(school);
    }

    @Transactional
    List<StaffCertificate> list(String actor,UUID school,UUID student,int limit,UUID after) {
        staff(actor,school);
        if(!student(db.sql("select exists(select 1 from student where school_id=:school and id=:student)"),
            school,student).query(Boolean.class).single()) throw notFound();
        return page(STAFF,school,student,limit,after).query(StaffCertificate.class).list();
    }

    @Transactional
    StaffCertificate detail(String actor,UUID school,UUID student,UUID id) {
        staff(actor,school);
        return staffItem(school,student,id);
    }

    @Transactional
    StaffCertificate draft(String actor,UUID school,UUID student,CreateCertificate input) {
        module(school);
        schools.require(actor,school,DRAFT);
        var when=clock(school);
        var snapshot=student(db.sql("""
            select sc.display_name as school_label,st.display_name as student_label,y.label as academic_year_label,
              c.label as class_label,c.section,cast(:day as date) as captured_on,c.id as class_id
            from student st join school sc on sc.id=st.school_id and sc.active
            join student_placement p on p.school_id=st.school_id and p.student_id=st.id
            join academic_year y on y.school_id=p.school_id and y.id=p.year_id
            join academic_class c on c.school_id=p.school_id and c.year_id=p.year_id and c.id=p.class_id
            where st.school_id=:school and st.id=:student and p.year_id=:year and :day between y.starts_on and y.ends_on
            """),school,student).param("year",input.academicYearId()).param("day",when.schoolDay())
            .query(CertificateMaterial.class).optional().orElseThrow(SchoolCertificateService::notFound);
        UUID id=UUID.randomUUID();
        var result=student(db.sql("""
            insert into school_certificate(school_id,student_id,id,reference,kind,school_label,student_label,
              academic_year_label,class_label,section,captured_on,creator_subject,academic_year_id,class_id)
            values(:school,:student,:id,:reference,'BONAFIDE',:schoolLabel,:studentLabel,:yearLabel,:classLabel,:section,:day,:actor,:yearId,:classId)
            on conflict do nothing returning
            """+PROJECTION+",state,revision"),school,student).param("id",id).param("reference",canonical(input.reference()))
            .param("schoolLabel",snapshot.schoolLabel()).param("studentLabel",snapshot.studentLabel())
            .param("yearLabel",snapshot.academicYearLabel()).param("classLabel",snapshot.classLabel())
            .param("section",snapshot.section()).param("day",snapshot.capturedOn()).param("actor",actor)
            .param("yearId",input.academicYearId()).param("classId",snapshot.classId())
            .query(StaffCertificate.class).optional().orElseThrow(SchoolCertificateService::conflict);
        schools.require(actor,school,DRAFT);
        audit(actor,school,student,id,"certificates.drafted",clock(school).happenedAt());
        return result;
    }

    @Transactional
    StaffCertificate transition(String actor,UUID school,UUID student,UUID id,long expected,CertificateAction action) {
        module(school);
        String permission=action==CertificateAction.APPROVE?REVIEW:PUBLISH;
        schools.require(actor,school,permission);
        var current=exact(db.sql("""
            select state,revision,creator_subject,approved_by,academic_year_id,class_id
            """+FROM+" and id=:id for update"),school,student,id)
            .query(CertificateReviewState.class).optional().orElseThrow(SchoolCertificateService::notFound);
        schools.require(actor,school,permission);
        if(current.revision()!=expected) throw conflict();
        var when=clock(school);
        switch(action) {
            case APPROVE -> {
                if(!current.state().equals("DRAFT")) throw conflict();
                if(actor.equals(current.creatorSubject())) throw forbidden();
                exact(db.sql("update school_certificate set state='APPROVED',approved_by=:actor,revision=revision+1"
                    +" where school_id=:school and student_id=:student and id=:id"),school,student,id)
                    .param("actor",actor).update();
            }
            case RELEASE -> {
                if(!current.state().equals("APPROVED")) throw conflict();
                if(actor.equals(current.creatorSubject())||actor.equals(current.approvedBy())) throw forbidden();
                if(!stillEnrolled(school,student,current,when.schoolDay())) throw conflict();
                exact(db.sql("""
                    update school_certificate set state='RELEASED',released_by=:actor,issued_on=:day,released_at=:when,revision=revision+1
                    where school_id=:school and student_id=:student and id=:id
                    """),school,student,id).param("actor",actor).param("day",when.schoolDay())
                    .param("when",when.happenedAt()).update();
            }
            case WITHDRAW -> {
                if(!current.state().equals("RELEASED")) throw conflict();
                exact(db.sql("""
                    update school_certificate set state='WITHDRAWN',withdrawn_at=greatest(:when,released_at),revision=revision+1
                    where school_id=:school and student_id=:student and id=:id
                    """),school,student,id).param("when",when.happenedAt()).update();
            }
        }
        String auditAction=switch(action) {
            case APPROVE -> "certificates.approved";
            case RELEASE -> "certificates.released";
            case WITHDRAW -> "certificates.withdrawn";
        };
        audit(actor,school,student,id,auditAction,when.happenedAt());
        return staffItem(school,student,id);
    }

    @Transactional
    List<PrivateCertificate> memberList(String actor,UUID school,UUID child,int limit,UUID after) {
        var link=link(actor,school,child);
        var result=page(MEMBER,school,link.studentId(),limit,after).param("verifiedAt",link.verifiedAt())
            .query(PrivateCertificate.class).list();
        // Recheck membership after waiting on certificate rows. The exact
        // relationship row is shared-locked against concurrent link revocation.
        active(actor,school);
        return result;
    }

    @Transactional
    PrivateCertificate memberDetail(String actor,UUID school,UUID child,UUID id) {
        var link=link(actor,school,child);
        var result=exact(db.sql(MEMBER+" and id=:id for share"),school,link.studentId(),id)
            .param("verifiedAt",link.verifiedAt()).query(PrivateCertificate.class).optional().orElseThrow(SchoolCertificateService::notFound);
        active(actor,school);
        return result;
    }

    private CertificateLink link(String actor,UUID school,UUID child) {
        module(school);
        String relation=child==null?"student_account":"guardian_relationship";
        String verified=child==null?"l.linked_at":"l.verified_at";
        var stmt=db.sql("select l.student_id,"+verified+" as verified_at from "+relation+" "+"""
            l join school_membership m on m.school_id=l.school_id and m.subject=l.subject and m.active
            join school s on s.id=l.school_id and s.active
            where l.school_id=:school and l.subject=:actor and l.revoked_at is null
            """+(child==null?"":" and l.student_id=:child")+" for share of l").param("school",school).param("actor",actor);
        if(child!=null)stmt.param("child",child);
        return stmt.query(CertificateLink.class).optional().orElseThrow(SchoolCertificateService::notFound);
    }

    private void active(String actor,UUID school) {
        if(!db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active)
            """).param("school",school).param("actor",actor).query(Boolean.class).single()) throw notFound();
    }

    private boolean stillEnrolled(UUID school,UUID student,CertificateReviewState current,LocalDate day) {
        // Check the captured placement identity, not its editable display labels.
        return student(db.sql("""
            select exists(select 1 from student_placement p
              join academic_year y on y.school_id=p.school_id and y.id=p.year_id
              join academic_class c on c.school_id=p.school_id and c.year_id=p.year_id and c.id=p.class_id
              where p.school_id=:school and p.student_id=:student and p.year_id=:year
                and p.class_id=:class and :day between y.starts_on and y.ends_on)
            """),school,student).param("year",current.academicYearId()).param("class",current.classId())
            .param("day",day).query(Boolean.class).single();
    }
    private StaffCertificate staffItem(UUID school,UUID student,UUID id) {
        return exact(db.sql(STAFF+" and id=:id"),school,student,id).query(StaffCertificate.class).optional()
            .orElseThrow(SchoolCertificateService::notFound);
    }
    private void staff(String actor,UUID school) {
        module(school);
        if(!schools.hasPermission(actor,school,DRAFT)&&!schools.hasPermission(actor,school,REVIEW)&&
            !schools.hasPermission(actor,school,PUBLISH)) throw forbidden();
    }
    private void module(UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"certificates",true);
        if(!enabled(school)) throw forbidden();
    }
    private boolean enabled(UUID school) {
        return db.sql("""
            select coalesce(s.enabled,c.default_enabled) from school_module_catalog c left join school_module_setting s
              on s.school_id=:school and s.module_key=c.module_key where c.module_key='certificates'
            """).param("school",school).query(Boolean.class).single();
    }
    private CertificateClock clock(UUID school) {
        return db.sql("""
            select op.happened_at,(op.happened_at at time zone s.timezone)::date as school_day
            from school s cross join (select clock_timestamp() as happened_at) op where s.id=:school and s.active
            """).param("school",school).query(CertificateClock.class).optional().orElseThrow(SchoolCertificateService::notFound);
    }
    private JdbcClient.StatementSpec page(String sql,UUID school,UUID student,int limit,UUID after) {
        var q=student(db.sql(sql+(after==null?"":" and id>:after")+" order by id limit :limit for share"),
            school,student).param("limit",limit);
        if(after!=null)q.param("after",after);
        return q;
    }
    private static JdbcClient.StatementSpec student(JdbcClient.StatementSpec q,UUID school,UUID student) {
        return q.param("school",school).param("student",student);
    }
    private static JdbcClient.StatementSpec exact(JdbcClient.StatementSpec q,UUID school,UUID student,UUID id) {
        return student(q,school,student).param("id",id);
    }
    private static String canonical(String value) {
        var stripped=value.strip();
        if(!stripped.matches("[A-Za-z0-9][A-Za-z0-9./_-]{0,39}"))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return stripped.toUpperCase(Locale.ROOT);
    }
    private void audit(String actor,UUID school,UUID student,UUID id,String action,OffsetDateTime when) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,occurred_at)
            values(:audit,:school,:actor,:action,:id,:student,:when)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor).param("action",action)
            .param("id",id).param("student",student).param("when",when).update();
    }
    private static ResponseStatusException conflict() { return new ResponseStatusException(HttpStatus.CONFLICT); }
    private static ResponseStatusException forbidden() { return new ResponseStatusException(HttpStatus.FORBIDDEN); }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
}
