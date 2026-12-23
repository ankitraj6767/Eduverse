package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Value;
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
@RequestMapping("/api/v1/schools/{school}")
class ExamMarks {
    private final ExamMarkService marks;
    ExamMarks(ExamMarkService marks) { this.marks=marks; }

    @GetMapping("/exam-mark-sessions")
    ResponseEntity<List<ExamMarkSchedule>> schedules(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(marks.schedules(SchoolDirectory.subject(jwt),school,limit,after));
    }

    @GetMapping("/exam-sessions/{exam}/mark-roster")
    ResponseEntity<List<ExamMarkRosterEntry>> roster(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID exam,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(marks.roster(SchoolDirectory.subject(jwt),school,exam,limit,after));
    }

    @PostMapping("/exam-sessions/{exam}/mark-policy")
    @ResponseStatus(HttpStatus.CREATED)
    ExamPolicy policy(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID exam,
            @Valid @RequestBody ExamPolicy input) {
        return marks.setup(SchoolDirectory.subject(jwt),school,exam,input);
    }

    @GetMapping("/exam-sessions/{exam}/students/{student}/mark")
    ResponseEntity<ExamMarkView> read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID exam,@PathVariable UUID student) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(marks.read(SchoolDirectory.subject(jwt),school,exam,student));
    }

    @PutMapping("/exam-sessions/{exam}/students/{student}/mark")
    ExamMarkView record(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID exam,@PathVariable UUID student,
            @Valid @RequestBody SaveExamMark input) {
        return marks.record(SchoolDirectory.subject(jwt),school,exam,student,input);
    }

    @PutMapping("/exam-sessions/{exam}/students/{student}/mark/state")
    ExamMarkView transition(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID exam,@PathVariable UUID student,
            @Valid @RequestBody ExamMarkTransition input) {
        return marks.transition(SchoolDirectory.subject(jwt),school,exam,student,input);
    }

    @GetMapping("/my-exams/{exam}/result")
    ResponseEntity<ReleasedExamMark> mine(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID exam) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(marks.released(SchoolDirectory.subject(jwt),school,exam,null));
    }

    @GetMapping("/my-exams/{exam}/children/{student}/result")
    ResponseEntity<ReleasedExamMark> child(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID exam,@PathVariable UUID student) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(marks.released(SchoolDirectory.subject(jwt),school,exam,student));
    }
}

record ExamPolicy(@NotNull @DecimalMin(value="0.01") @Digits(integer=6,fraction=2) BigDecimal maximumPoints,UUID gradingScaleId) {}
record SaveExamMark(@NotBlank @Pattern(regexp="SCORED|ABSENT|EXEMPT") String status,
                    @DecimalMin(value="0") @Digits(integer=6,fraction=2) BigDecimal points,
                    @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record ExamMarkTransition(@NotBlank @Pattern(regexp="APPROVE|RELEASE|WITHDRAW") String action,
                         @NotNull @Min(1) @Max(9007199254740990L) Long expectedRevision,
                         @NotNull @Min(1) @Max(9007199254740991L) Long version) {}
record ExamMarkView(long revision,long version,Long approvedVersion,Long releasedVersion,
                    String status,BigDecimal points,BigDecimal maximumPoints,String gradeLabel) {}
record ReleasedExamMark(long version,String status,BigDecimal points,BigDecimal maximumPoints,String gradeLabel) {}
record ExamMarkSession(UUID yearId,UUID classId,String state) {}
record ExamMarkSchedule(UUID id,String title,LocalDate examOn,String classLabel,String section,
                        String subjectLabel,String state,BigDecimal maximumPoints) {}
record ExamMarkRosterEntry(UUID studentId,String studentName) {}


@Service
class ExamMarkService {
    private static final String ENTER="exams.marks.enter";
    private static final String APPROVE="exams.marks.approve";
    private static final String PUBLISH="exams.marks.publish";
    private static final String MANAGE="exams.manage";
    private final JdbcClient db;
    private final SchoolService schools;
    private final ClassStaffService staff;
    @Value("${eduverse.withdrawal.exam-first-mark-guard-enabled:false}")
    private boolean withdrawalFirstMarkGuardEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean withdrawalCrossDomainGatesApproved;

    ExamMarkService(JdbcClient db,SchoolService schools,ClassStaffService staff) {
        this.db=db; this.schools=schools; this.staff=staff;
    }

    @Transactional
    List<ExamMarkSchedule> schedules(String actor,UUID school,int limit,UUID after) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"exams",true);
        boolean manager=schools.hasPermission(actor,school,MANAGE);
        if(!manager) checkPermission(actor,school,null);
        var sql="""
            select e.id,e.title,e.exam_on,c.label as class_label,c.section,subject.label as subject_label,
                e.state,policy.maximum_points
            from exam_session e
            join academic_class c on c.school_id=e.school_id and c.year_id=e.year_id and c.id=e.class_id
            join academic_subject subject on subject.school_id=e.school_id and subject.year_id=e.year_id and subject.id=e.subject_id
            left join exam_mark_policy policy on policy.school_id=e.school_id and policy.exam_id=e.id
            where e.school_id=:school
                and (:manager or exists (select 1 from class_staff a where a.school_id=e.school_id and a.year_id=e.year_id
                    and a.class_id=e.class_id and a.subject=:actor))
            """;
        var query=db.sql(sql+(after==null?"":" and e.id>:after")+" order by e.id limit :limit")
            .param("school",school).param("actor",actor).param("manager",manager).param("limit",limit);
        if(after!=null) query.param("after",after);
        return query.query(ExamMarkSchedule.class).list();
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<ExamMarkRosterEntry> roster(String actor,UUID school,UUID exam,int limit,UUID after) {
        var session=authorizeRead(actor,school,exam);
        var sql="""
            select s.id as student_id,s.display_name as student_name from student_placement p
            join student s on s.school_id=p.school_id and s.id=p.student_id
            where p.school_id=:school and p.year_id=:year and p.class_id=:class
            """;
        var query=db.sql(sql+(after==null?"":" and s.id>:after")+" order by s.id limit :limit")
            .param("school",school).param("year",session.yearId()).param("class",session.classId()).param("limit",limit);
        if(after!=null) query.param("after",after);
        var rows=query.query(ExamMarkRosterEntry.class).list();
        observeReadScope(actor,school,exam,session);
        return rows;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ExamPolicy setup(String actor,UUID school,UUID exam,ExamPolicy input) {
        var session=authorizeWriter(actor,school,exam,MANAGE);
        if(session.state().equals("CANCELLED")) throw conflict();
        UUID scale=input.gradingScaleId();
        if(scale!=null){
            boolean exists=db.sql("select exists(select 1 from exam_grading_scale where school_id=:school and id=:id)")
                .param("school",school).param("id",scale).query(Boolean.class).single();
            observeWriterScope(actor,school,exam,session,MANAGE,null);
            if(!exists)throw notFound();
        }
        int created=db.sql("""
            insert into exam_mark_policy(school_id,exam_id,maximum_points,grading_scale_id) values(:school,:exam,:maximum,:scale)
            on conflict do nothing
            """).param("school",school).param("exam",exam).param("maximum",input.maximumPoints())
            .param("scale",scale,java.sql.Types.OTHER).update();
        observeWriterScope(actor,school,exam,session,MANAGE,null);
        if(created==0) throw conflict();
        audit(actor,school,exam,null,"exams.marks.policy-created");
        observeWriterScope(actor,school,exam,session,MANAGE,null);
        return input;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ExamMarkView read(String actor,UUID school,UUID exam,UUID student) {
        var session=authorizeRead(actor,school,exam);
        final ExamMarkView result;
        try{result=view(school,exam,student,false);}
        catch(ResponseStatusException unavailable){
            observeReadScope(actor,school,exam,session);
            throw unavailable;
        }
        // No added placement condition: existing recorded marks remain
        // historical. Reprove the exact current staff scope before disclosure.
        observeReadScope(actor,school,exam,session);
        return result;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ExamMarkView record(String actor,UUID school,UUID exam,UUID student,SaveExamMark input) {
        boolean prospective=withdrawalFirstMarkGuardEnabled&&input.expectedRevision()==0;
        if(prospective){
            schools.scope(school);
            checkPermission(actor,school,ENTER);
            EnrollmentCutoverLock.prospectiveWriter(db,school);
        }
        // Preserve the separately gated first-mark path and its original
        // cutoff evidence/authority statuses. Ordinary writes do not read it.
        var session=prospective?authorize(actor,school,exam,ENTER):authorizeWriter(actor,school,exam,ENTER);
        if(session.state().equals("CANCELLED")) throw conflict();
        var policy=key("select maximum_points from exam_mark_policy where school_id=:school and exam_id=:exam",
            school,exam).query(BigDecimal.class).optional();
        if(!prospective)observeWriterScope(actor,school,exam,session,ENTER,null);
        var maximum=policy.orElseThrow(ExamMarkService::notFound);
        if((input.points()!=null)!=input.status().equals("SCORED")
                ||(input.points()!=null&&input.points().compareTo(maximum)>0))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        boolean placed=key("""
            select exists(select 1 from student_placement where school_id=:school and year_id=:year and class_id=:class and student_id=:student)
            """,school,exam).param("year",session.yearId()).param("class",session.classId()).param("student",student).query(Boolean.class).single();
        if(!prospective)observeWriterScope(actor,school,exam,session,ENTER,student);
        if(!placed) throw notFound();
        // A first record for a scheduled post-cutoff examination is not a
        // historical revision. Existing revision/approval/delivery operations
        // retain their original paths. A pre-cutoff date alone is NOT proof
        // of sitting; late grading retains the native policy until attestation
        // is separately reviewed.
        ExamWithdrawalObservation.Evidence before=null;
        if(prospective){
            // The manager path normally skips the assignment lock. Hold it
            // here too so a later loss of MANAGE cannot rely on an unlocked
            // alternative class-staff assignment.
            ClassStaffService.scopedLock(db,school,session.yearId(),session.classId(),actor,true);
            before=guardFirstMark(actor,school,exam,student,session);
        }
        long previous;
        if(input.expectedRevision()==0) {
            int created=mark("""
                insert into exam_mark(school_id,exam_id,year_id,class_id,student_id)
                values(:school,:exam,:year,:class,:student) on conflict do nothing
                """,school,exam,student).param("year",session.yearId()).param("class",session.classId()).update();
            if(!prospective)observeWriterScope(actor,school,exam,session,ENTER,student);
            if(created==0) throw conflict();
            previous=0;
        } else {
            var current=writerView(actor,school,exam,student,true,session,ENTER,student);
            if(current.revision()!=input.expectedRevision()) throw conflict();
            previous=current.version();
        }
        long next=previous+1;
        mark("""
            insert into exam_mark_version(school_id,exam_id,student_id,version,mark_status,points)
            values(:school,:exam,:student,:next,:status,:points)
            """,school,exam,student).param("next",next).param("status",input.status())
            .param("points",input.points(),java.sql.Types.NUMERIC).update();
        mark("""
            update exam_mark set current_version=:next,approved_version=null,revision=revision+1
            where school_id=:school and exam_id=:exam and student_id=:student
            """,school,exam,student).param("next",next).update();
        audit(actor,school,exam,student,"exams.marks.recorded");
        var receipt=prospective?view(school,exam,student,false):writerView(actor,school,exam,student,false,session,ENTER,student);
        if(prospective&&!before.equals(guardFirstMark(actor,school,exam,student,session)))throw conflict();
        return receipt;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ExamMarkView transition(String actor,UUID school,UUID exam,UUID student,ExamMarkTransition input) {
        var action=input.action();
        String permission=action.equals("APPROVE")?APPROVE:PUBLISH;
        var session=authorizeWriter(actor,school,exam,permission);
        // Existing approval/delivery/withdrawal concerns the recorded mark,
        // not a newly asserted placement or attendance decision.
        var current=writerView(actor,school,exam,student,true,session,permission,null);
        if(current.revision()!=input.expectedRevision()) throw conflict();
        String set;
        switch(action) {
            case "APPROVE" -> {
                if(session.state().equals("CANCELLED")||current.version()!=input.version()||current.approvedVersion()!=null) throw conflict();
                set="approved_version=current_version";
            }
            case "RELEASE" -> {
                if(!session.state().equals("PUBLISHED")||current.version()!=input.version()
                    ||!input.version().equals(current.approvedVersion())||input.version().equals(current.releasedVersion())) throw conflict();
                int created=mark("""
                    insert into exam_mark_delivery(school_id,exam_id,student_id,mark_version)
                    values(:school,:exam,:student,:version) on conflict do nothing
                    """,school,exam,student).param("version",input.version()).update();
                observeWriterScope(actor,school,exam,session,permission,null);
                if(created==0) throw new ResponseStatusException(HttpStatus.CONFLICT,"Record a new revision before releasing a withdrawn mark");
                set="released_version=approved_version";
            }
            case "WITHDRAW" -> {
                int revoked=mark("""
                    update exam_mark_delivery set withdrawn_at=now() where school_id=:school and exam_id=:exam
                        and student_id=:student and mark_version=:version and withdrawn_at is null
                    """,school,exam,student).param("version",input.version()).update();
                observeWriterScope(actor,school,exam,session,permission,null);
                if(revoked!=1) throw conflict();
                set=input.version().equals(current.releasedVersion())?"released_version=null":"released_version=released_version";
            }
            default -> throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        }
        mark("update exam_mark set "+set+",revision=revision+1 where school_id=:school and exam_id=:exam and student_id=:student",
            school,exam,student).update();
        audit(actor,school,exam,student,"exams.marks."+action.toLowerCase(java.util.Locale.ROOT));
        return writerView(actor,school,exam,student,false,session,permission,null);
    }

    @Transactional
    ReleasedExamMark released(String actor,UUID school,UUID exam,UUID child) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"exams",true);
        String link=child==null
            ? " and exists(select 1 from student_account a where a.school_id=m.school_id and a.student_id=m.student_id and a.subject=:actor and a.revoked_at is null)"
            : " and m.student_id=:student and exists(select 1 from guardian_relationship a where a.school_id=m.school_id and a.student_id=m.student_id and a.subject=:actor and a.revoked_at is null)";
        var query=key("""
            select v.version,v.mark_status as status,v.points,p.maximum_points,(
                select b.grade_label from exam_grading_band b where b.school_id=m.school_id and b.scale_id=p.grading_scale_id
                    and v.mark_status='SCORED' and v.points*100>=p.maximum_points*b.minimum_percent
                order by b.minimum_percent desc limit 1) as grade_label
            from exam_mark m join exam_session e on e.school_id=m.school_id and e.id=m.exam_id
            join exam_mark_policy p on p.school_id=m.school_id and p.exam_id=m.exam_id
            join exam_mark_version v on v.school_id=m.school_id and v.exam_id=m.exam_id and v.student_id=m.student_id and v.version=m.released_version
            join school s on s.id=m.school_id and s.active
            join school_membership member on member.school_id=m.school_id and member.subject=:actor and member.active
            join school_module_catalog module on module.module_key='exams'
            left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=module.module_key
            where m.school_id=:school and m.exam_id=:exam and e.state='PUBLISHED'
                and coalesce(setting.enabled,module.default_enabled)
            """+link,school,exam).param("actor",actor);
        if(child!=null) query.param("student",child);
        return query.query(ReleasedExamMark.class).optional().orElseThrow(ExamMarkService::notFound);
    }

    private ExamWithdrawalObservation.Evidence guardFirstMark(String actor,UUID school,UUID exam,UUID student,ExamMarkSession session){
        // Single current effective authority/scope snapshot. The exact exam
        // row and class assignment key are already held; refresh after any
        // mark, version, audit or receipt wait. No stale role union across
        // separate MANAGE/ENTER statements can authorize this new assertion.
        boolean authorized=key("""
            select exists(
                select 1 from school_membership m
                join school sc on sc.id=m.school_id and sc.active
                join school_module_catalog module on module.module_key='exams'
                left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=module.module_key
                join exam_session e on e.school_id=m.school_id and e.id=:exam
                join student_placement p on p.school_id=e.school_id and p.student_id=:student
                    and p.year_id=e.year_id and p.class_id=e.class_id
                where m.school_id=:school and m.subject=:actor and m.active
                 and coalesce(setting.enabled,module.default_enabled)
                 and e.year_id=:year and e.class_id=:clazz and e.state=:state
                 and exists(select 1 from membership_role mr join role_permission rp
                     on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                     where mr.school_id=m.school_id and mr.subject=m.subject and rp.permission=:enter)
                 and (exists(select 1 from membership_role mr join role_permission rp
                     on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                     where mr.school_id=m.school_id and mr.subject=m.subject and rp.permission=:manage)
                    or exists(select 1 from class_staff a where a.school_id=e.school_id and a.year_id=e.year_id
                        and a.class_id=e.class_id and a.subject=m.subject)))
            """,school,exam).param("student",student).param("actor",actor).param("year",session.yearId())
            .param("clazz",session.classId()).param("state",session.state()).param("enter",ENTER).param("manage",MANAGE)
            .query(Boolean.class).single();
        if(!authorized)throw notFound();
        if(!withdrawalCrossDomainGatesApproved||!db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single())throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
        var evidence=ExamWithdrawalObservation.inspect(db,new ExamWithdrawalObservation.Scope(
            school,session.yearId(),session.classId(),student,exam));
        switch(evidence.cutoff()){
            case NO_RECORDED_CUTOFF,BEFORE_RECORDED_CUTOFF -> {}
            case SCOPE_ABSENT -> throw notFound();
            case EXCLUDED_BY_CUTOFF,UNVERIFIED_RECORDED_EVIDENCE -> throw conflict();
        }
        return evidence;
    }

    private static final String WRITE_EFFECTIVE="""
        with effective as materialized (
            select rp.permission from school_membership m
            join school s on s.id=m.school_id and s.active
            join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
            join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
            where m.school_id=:school and m.subject=:actor and m.active
                and not exists(select 1 from school_module_catalog module
                    left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=module.module_key
                    where module.module_key=split_part(rp.permission,'.',1) and not coalesce(setting.enabled,module.default_enabled))
        )
        """;
    private record CurrentMarkWriterScope(boolean permitted,boolean exactScope){}
    private ExamMarkSession authorizeWriter(String actor,UUID school,UUID exam,String permission){
        final ExamMarkSession session;
        try{session=authorize(actor,school,exam,permission);}
        catch(ResponseStatusException unavailable){
            schools.require(actor,school,permission);
            throw unavailable;
        }
        observeWriterScope(actor,school,exam,session,permission,null);
        return session;
    }

    private ExamMarkView writerView(String actor,UUID school,UUID exam,UUID student,boolean lock,
            ExamMarkSession session,String permission,UUID placedStudent){
        final ExamMarkView result;
        try{result=view(school,exam,student,lock);}
        catch(ResponseStatusException unavailable){
            observeWriterScope(actor,school,exam,session,permission,placedStudent);
            throw unavailable;
        }
        // Includes final readback after version/row/delivery/audit waits.
        // Current denial rolls back the entire unchanged native command.
        observeWriterScope(actor,school,exam,session,permission,placedStudent);
        return result;
    }

    private void observeWriterScope(String actor,UUID school,UUID exam,ExamMarkSession session,String permission,UUID placedStudent){
        // Same current required action plus MANAGE/assigned-class proof in
        // one statement. No additional scoped key after existing row locks.
        var query=key(WRITE_EFFECTIVE+"""
            select exists(select 1 from effective where permission=:permission) permitted,
                   exists(select 1 from exam_session e
                     where e.school_id=:school and e.id=:exam and e.year_id=:year and e.class_id=:class and e.state=:state
                      and (exists(select 1 from effective where permission='exams.manage')
                        or exists(select 1 from class_staff a
                           where a.school_id=e.school_id and a.year_id=e.year_id and a.class_id=e.class_id and a.subject=:actor))
            """+(placedStudent==null?"":"""
                      and exists(select 1 from student_placement p where p.school_id=e.school_id and p.year_id=e.year_id
                            and p.class_id=e.class_id and p.student_id=:placed)
            """)+") exact_scope",school,exam).param("actor",actor).param("permission",permission).param("year",session.yearId())
            .param("class",session.classId()).param("state",session.state());
        if(placedStudent!=null)query.param("placed",placedStudent);
        var current=query.query(CurrentMarkWriterScope.class).single();
        if(!current.permitted())throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(!current.exactScope())throw notFound();
    }

    private static final String READ_EFFECTIVE="""
        with effective as materialized (
            select rp.permission from school_membership m
            join school s on s.id=m.school_id and s.active
            join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
            join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
            where m.school_id=:school and m.subject=:actor and m.active
                and not exists(select 1 from school_module_catalog module
                    left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=module.module_key
                    where module.module_key=split_part(rp.permission,'.',1) and not coalesce(setting.enabled,module.default_enabled))
        )
        """;
    private record CurrentMarkReadScope(boolean permitted,boolean exactScope){}
    private void requireCurrentMarkReadPermission(String actor,UUID school){
        boolean permitted=db.sql(READ_EFFECTIVE+"""
            select exists(select 1 from effective where permission in ('exams.marks.enter','exams.marks.approve','exams.marks.publish'))
            """).param("school",school).param("actor",actor).query(Boolean.class).single();
        if(!permitted)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }
    private ExamMarkSession authorizeRead(String actor,UUID school,UUID exam){
        final ExamMarkSession session;
        try{
            // Preserve existing exams module -> exact exam FOR SHARE ->
            // conditional class-staff lock order and initial entitlement.
            session=authorize(actor,school,exam,null);
        }catch(ResponseStatusException unavailable){
            requireCurrentMarkReadPermission(actor,school);
            throw unavailable;
        }
        observeReadScope(actor,school,exam,session);
        return session;
    }
    private void observeReadScope(String actor,UUID school,UUID exam,ExamMarkSession session){
        // Current role and exact assignment coexist in one statement, without
        // acquiring a new class key after the original sensitive reads.
        var current=key(READ_EFFECTIVE+"""
            select exists(select 1 from effective where permission in ('exams.marks.enter','exams.marks.approve','exams.marks.publish')) permitted,
                   exists(select 1 from exam_session e
                     where e.school_id=:school and e.id=:exam and e.year_id=:year and e.class_id=:class and e.state=:state
                      and (exists(select 1 from effective where permission='exams.manage')
                        or exists(select 1 from class_staff a
                            where a.school_id=e.school_id and a.year_id=e.year_id and a.class_id=e.class_id and a.subject=:actor))) exact_scope
            """,school,exam).param("actor",actor).param("year",session.yearId()).param("class",session.classId())
            .param("state",session.state()).query(CurrentMarkReadScope.class).single();
        if(!current.permitted())throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(!current.exactScope())throw notFound();
    }

    private ExamMarkSession authorize(String actor,UUID school,UUID exam,String permission) {
        schools.scope(school);
        checkPermission(actor,school,permission);
        SchoolModuleService.lock(db,school,"exams",true);
        checkPermission(actor,school,permission);
        var session=key("select year_id,class_id,state from exam_session where school_id=:school and id=:exam for share",
            school,exam).query(ExamMarkSession.class).optional().orElseThrow(ExamMarkService::notFound);
        if(!schools.hasPermission(actor,school,MANAGE)) {
            ClassStaffService.scopedLock(db,school,session.yearId(),session.classId(),actor,true);
            if(!staff.assigned(actor,school,session.yearId(),session.classId(),false)) throw notFound();
        }
        return session;
    }

    private void checkPermission(String actor,UUID school,String permission) {
        if(permission!=null) schools.require(actor,school,permission);
        else if(!schools.hasPermission(actor,school,ENTER)&&!schools.hasPermission(actor,school,APPROVE)
                &&!schools.hasPermission(actor,school,PUBLISH)) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    private ExamMarkView view(UUID school,UUID exam,UUID student,boolean lock) {
        return mark("""
            select m.revision,v.version,m.approved_version,m.released_version,v.mark_status as status,v.points,p.maximum_points,(
                select b.grade_label from exam_grading_band b where b.school_id=m.school_id and b.scale_id=p.grading_scale_id
                    and v.mark_status='SCORED' and v.points*100>=p.maximum_points*b.minimum_percent
                order by b.minimum_percent desc limit 1) as grade_label
            from exam_mark m join exam_mark_version v on v.school_id=m.school_id and v.exam_id=m.exam_id and v.student_id=m.student_id and v.version=m.current_version
            join exam_mark_policy p on p.school_id=m.school_id and p.exam_id=m.exam_id
            where m.school_id=:school and m.exam_id=:exam and m.student_id=:student
            """+(lock?" for update of m":""),school,exam,student).query(ExamMarkView.class).optional().orElseThrow(ExamMarkService::notFound);
    }

    private JdbcClient.StatementSpec key(String sql,UUID school,UUID exam) {
        return db.sql(sql).param("school",school).param("exam",exam);
    }

    private JdbcClient.StatementSpec mark(String sql,UUID school,UUID exam,UUID student) {
        return key(sql,school,exam).param("student",student);
    }

    private void audit(String actor,UUID school,UUID exam,UUID student,String verb) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,:verb,:exam,:student)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("verb",verb).param("exam",exam).param("student",student,java.sql.Types.OTHER).update();
    }

    private static ResponseStatusException conflict() { return new ResponseStatusException(HttpStatus.CONFLICT); }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
}
