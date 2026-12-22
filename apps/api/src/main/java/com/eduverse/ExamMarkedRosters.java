package com.eduverse;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import java.time.LocalDate;
import java.util.ArrayList;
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

/**
 * Separate purpose-specific projections for an already known examination.
 * Neither route establishes actual examination attendance or permission to
 * record a mark. The original mixed roster is unchanged.
 */
@RestController
@RequestMapping("/api/v1/schools/{school}/exam-sessions/{exam}")
class ExamMarkedRosters {
    private final ExamMarkedRosterService rosters;
    ExamMarkedRosters(ExamMarkedRosterService rosters){this.rosters=rosters;}

    @GetMapping("/mark-roster-mode")
    ResponseEntity<ExamMarkRosterMode> mode(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID exam){
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(rosters.mode(SchoolDirectory.subject(jwt),school,exam));
    }

    @GetMapping("/first-mark-candidates")
    ResponseEntity<List<ExamMarkRosterEntry>> first(@AuthenticationPrincipal Jwt jwt,
        @PathVariable UUID school,@PathVariable UUID exam,@RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,
        @RequestParam(required=false) UUID after){
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(rosters.first(SchoolDirectory.subject(jwt),school,exam,limit,after));
    }

    @GetMapping("/recorded-mark-roster")
    ResponseEntity<List<ExamMarkRosterEntry>> recorded(@AuthenticationPrincipal Jwt jwt,
        @PathVariable UUID school,@PathVariable UUID exam,@RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,
        @RequestParam(required=false) UUID after){
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(rosters.recorded(SchoolDirectory.subject(jwt),school,exam,limit,after));
    }
}

enum ExamRosterMode { LEGACY,SPLIT }
record ExamMarkRosterMode(UUID schoolId,UUID examId,ExamRosterMode mode,boolean firstAvailable,boolean recordedAvailable){}

@Service
class ExamMarkedRosterService {
    private static final int MAX_FIRST_SCOPE=128;
    private static final String ENTER="exams.marks.enter";
    private static final String APPROVE="exams.marks.approve";
    private static final String PUBLISH="exams.marks.publish";
    private final JdbcClient db;
    private final SchoolService schools;
    @Value("${eduverse.withdrawal.exam-split-rosters-enabled:false}")
    private boolean enabled;
    @Value("${eduverse.withdrawal.exam-first-mark-guard-enabled:false}")
    private boolean firstMarkGuardEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean crossDomainApproved;
    ExamMarkedRosterService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    // Exact navigation capability, never a candidate observation or grant probe.
    // No withdrawal evidence rows are read: LEGACY is an affirmative current
    // scope proof with the split flag off, not an interpretation of a 404.
    @Transactional(isolation=Isolation.READ_COMMITTED)
    ExamMarkRosterMode mode(String actor,UUID school,UUID exam){
        var initial=initialScope(actor,school,exam,false);
        scopeLocks(actor,school,exam,initial);
        var basis=scope(actor,school,exam,false);
        requireSame(initial,basis);
        boolean first=firstAvailable(actor,school,exam,basis);
        requireSame(basis,scope(actor,school,exam,false));
        if(first!=firstAvailable(actor,school,exam,basis))throw conflict();
        requireSame(basis,scope(actor,school,exam,false));
        return new ExamMarkRosterMode(school,exam,enabled?ExamRosterMode.SPLIT:ExamRosterMode.LEGACY,first,enabled);
    }

    private boolean firstAvailable(String actor,UUID school,UUID exam,Scope basis){
        if(!enabled||!firstMarkGuardEnabled||!crossDomainApproved||!hasEvidenceAcl())return false;
        try{
            requireSame(basis,scope(actor,school,exam,true));
            return true;
        }catch(ResponseStatusException unavailable){
            if(unavailable.getStatusCode().value()==404)return false;
            throw unavailable;
        }
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<ExamMarkRosterEntry> first(String actor,UUID school,UUID exam,int limit,UUID after){
        requireEnabled(limit);
        var initial=initialScope(actor,school,exam,true);
        if(!firstMarkGuardEnabled)throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
        EnrollmentCutoverLock.prospectiveWriter(db,school);
        scopeLocks(actor,school,exam,initial);
        var basis=scope(actor,school,exam,true);
        requireSame(initial,basis);
        requireEvidenceAcl();
        var observed=firstBasis(school,exam,basis);
        var page=firstPage(school,exam,basis,observed,limit,after);
        // A shared cutover excludes a concurrent committed withdrawal;
        // ordinary new marks can still race one another. Compare both the
        // complete bounded candidate set and exact current page after reads.
        requireSame(basis,scope(actor,school,exam,true));
        requireEvidenceAcl();
        if(!observed.equals(firstBasis(school,exam,basis))
                ||!page.equals(firstPage(school,exam,basis,observed,limit,after)))throw conflict();
        requireSame(basis,scope(actor,school,exam,true));
        return page;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<ExamMarkRosterEntry> recorded(String actor,UUID school,UUID exam,int limit,UUID after){
        requireEnabled(limit);
        var initial=initialScope(actor,school,exam,false);
        // Existing records are historical, including post-cutoff ones. No
        // withdrawal ACL or cutover-derived eligibility is required.
        scopeLocks(actor,school,exam,initial);
        var basis=scope(actor,school,exam,false);
        requireSame(initial,basis);
        var page=recordedPage(school,exam,basis,limit,after);
        requireSame(basis,scope(actor,school,exam,false));
        if(!page.equals(recordedPage(school,exam,basis,limit,after)))throw conflict();
        requireSame(basis,scope(actor,school,exam,false));
        return page;
    }

    private record Scope(UUID yearId,UUID classId,UUID termId,LocalDate examOn,String state,long revision){}
    private record Candidate(UUID studentId,WithdrawalParticipationEvidence.Observation cutoff){}

    private void requireEnabled(int limit){
        if(!enabled)throw unavailable();
        if(limit<1||limit>100)throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
    }

    private Scope initialScope(String actor,UUID school,UUID exam,boolean first){
        schools.scope(school);
        if(!schools.hasPermission(actor,school,ENTER)
                &&(first||(!schools.hasPermission(actor,school,APPROVE)&&!schools.hasPermission(actor,school,PUBLISH))))
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        return scope(actor,school,exam,first);
    }

    private void scopeLocks(String actor,UUID school,UUID exam,Scope initial){
        SchoolModuleService.lock(db,school,"exams",true);
        var locked=key("""
            select year_id,class_id,term_id,exam_on,state,revision from exam_session
            where school_id=:school and id=:exam for share
            """,school,exam).query(Scope.class).optional().orElseThrow(ExamMarkedRosterService::unavailable);
        requireSame(initial,locked);
        ClassStaffService.scopedLock(db,school,initial.yearId(),initial.classId(),actor,true);
    }

    private Scope scope(String actor,UUID school,UUID exam,boolean first){
        // One current authorization/scope statement: any effective permitted
        // action and either MANAGE or the exact assigned class must coexist.
        return key("""
            select e.year_id,e.class_id,e.term_id,e.exam_on,e.state,e.revision
            from exam_session e
            join school sc on sc.id=e.school_id and sc.active
            join school_membership m on m.school_id=e.school_id and m.subject=:actor and m.active
            join academic_year y on y.school_id=e.school_id and y.id=e.year_id
            join academic_class c on c.school_id=e.school_id and c.year_id=e.year_id and c.id=e.class_id
            join academic_term t on t.school_id=e.school_id and t.year_id=e.year_id and t.id=e.term_id
            join school_module_catalog module on module.module_key='exams'
            left join school_module_setting setting on setting.school_id=e.school_id and setting.module_key=module.module_key
            where e.school_id=:school and e.id=:exam and coalesce(setting.enabled,module.default_enabled)
                and exists(select 1 from membership_role mr join role_permission rp
                    on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    where mr.school_id=m.school_id and mr.subject=m.subject
                        and (rp.permission='exams.marks.enter' or
                            (not :first and rp.permission in ('exams.marks.approve','exams.marks.publish'))))
                and (exists(select 1 from membership_role mr join role_permission rp
                    on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    where mr.school_id=m.school_id and mr.subject=m.subject and rp.permission='exams.manage')
                    or exists(select 1 from class_staff a where a.school_id=e.school_id and a.year_id=e.year_id
                        and a.class_id=e.class_id and a.subject=m.subject))
                and (not :first or (e.state<>'CANCELLED'
                    and e.exam_on between y.starts_on and y.ends_on
                    and e.exam_on between t.starts_on and t.ends_on
                    and exists(select 1 from exam_mark_policy p where p.school_id=e.school_id and p.exam_id=e.id)))
            """,school,exam).param("actor",actor).param("first",first)
            .query(Scope.class).optional().orElseThrow(ExamMarkedRosterService::unavailable);
    }

    private void requireEvidenceAcl(){
        if(!crossDomainApproved||!hasEvidenceAcl())throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
    }

    private boolean hasEvidenceAcl(){
        return db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single();
    }

    private List<Candidate> firstBasis(UUID school,UUID exam,Scope scope){
        // Bound the complete exact class's still-unmarked population before
        // cursor processing. Never return a partial population on overflow.
        var learners=key("""
            select p.student_id from student_placement p
            where p.school_id=:school and p.year_id=:year and p.class_id=:class
                and not exists(select 1 from exam_mark m where m.school_id=p.school_id and m.exam_id=:exam
                    and m.year_id=p.year_id and m.class_id=p.class_id and m.student_id=p.student_id)
            order by p.student_id limit :bound
            """,school,exam).param("year",scope.yearId()).param("class",scope.classId())
            .param("bound",MAX_FIRST_SCOPE+1).query(UUID.class).list();
        if(learners.size()>MAX_FIRST_SCOPE)throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
        var observed=new ArrayList<Candidate>();
        for(var learner:learners){
            var evidence=ExamWithdrawalObservation.inspect(db,new ExamWithdrawalObservation.Scope(
                school,scope.yearId(),scope.classId(),learner,exam));
            if(evidence.session()==null||!scope.examOn().equals(evidence.session().scheduledOn())
                    ||!scope.state().equals(evidence.session().state().name()))
                throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
            switch(evidence.cutoff()){
                case NO_RECORDED_CUTOFF,BEFORE_RECORDED_CUTOFF,EXCLUDED_BY_CUTOFF ->
                    observed.add(new Candidate(learner,evidence.cutoff()));
                case SCOPE_ABSENT,UNVERIFIED_RECORDED_EVIDENCE ->
                    throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
            }
        }
        return List.copyOf(observed);
    }

    private List<ExamMarkRosterEntry> firstPage(UUID school,UUID exam,Scope scope,List<Candidate> observed,int limit,UUID after){
        var eligible=observed.stream().filter(x->x.cutoff()!=WithdrawalParticipationEvidence.Observation.EXCLUDED_BY_CUTOFF)
            .map(Candidate::studentId).toList();
        if(eligible.isEmpty())return List.of();
        // SQL UUID order is used for cursor and ordering, not Java's signed
        // UUID comparison. Filter before LIMIT; no hidden total/count/cursor.
        var query=key("""
            select p.student_id,s.display_name as student_name from student_placement p
            join student s on s.school_id=p.school_id and s.id=p.student_id
            where p.school_id=:school and p.year_id=:year and p.class_id=:class and p.student_id in (:eligible)
                and not exists(select 1 from exam_mark m where m.school_id=p.school_id and m.exam_id=:exam
                    and m.year_id=p.year_id and m.class_id=p.class_id and m.student_id=p.student_id)
            """+(after==null?"":" and p.student_id>:after")+" order by p.student_id limit :limit",school,exam)
            .param("year",scope.yearId()).param("class",scope.classId()).param("eligible",eligible).param("limit",limit);
        if(after!=null)query.param("after",after);
        return query.query(ExamMarkRosterEntry.class).list();
    }

    private List<ExamMarkRosterEntry> recordedPage(UUID school,UUID exam,Scope scope,int limit,UUID after){
        var query=key("""
            select m.student_id,s.display_name as student_name from exam_mark m
            join exam_mark_version v on v.school_id=m.school_id and v.exam_id=m.exam_id
                and v.student_id=m.student_id and v.version=m.current_version
            join student_placement p on p.school_id=m.school_id and p.year_id=m.year_id
                and p.class_id=m.class_id and p.student_id=m.student_id
            join student s on s.school_id=m.school_id and s.id=m.student_id
            where m.school_id=:school and m.exam_id=:exam and m.year_id=:year and m.class_id=:class
            """+(after==null?"":" and m.student_id>:after")+" order by m.student_id limit :limit",school,exam)
            .param("year",scope.yearId()).param("class",scope.classId()).param("limit",limit);
        if(after!=null)query.param("after",after);
        return query.query(ExamMarkRosterEntry.class).list();
    }

    private JdbcClient.StatementSpec key(String sql,UUID school,UUID exam){
        return db.sql(sql).param("school",school).param("exam",exam);
    }
    private static void requireSame(Scope expected,Scope actual){
        if(!expected.equals(actual))throw conflict();
    }
    private static ResponseStatusException unavailable(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
