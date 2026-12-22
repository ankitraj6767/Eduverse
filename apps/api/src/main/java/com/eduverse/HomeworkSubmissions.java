package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}")
class HomeworkSubmissions {
    private final HomeworkSubmissionService submissions;
    HomeworkSubmissions(HomeworkSubmissionService submissions) { this.submissions=submissions; }

    @GetMapping("/my-student-homework")
    List<StudentHomework> own(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return submissions.own(SchoolDirectory.subject(jwt),school,limit,after);
    }

    @GetMapping("/my-student-homework/{id}/submission")
    HomeworkAnswer answer(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id) {
        return submissions.answer(SchoolDirectory.subject(jwt),school,id);
    }

    @PutMapping("/my-student-homework/{id}/submission")
    HomeworkAnswer submit(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id,
                          @Valid @RequestBody SubmissionInput body) {
        return submissions.submit(SchoolDirectory.subject(jwt),school,id,body);
    }

    @GetMapping("/academic-years/{year}/classes/{cls}/homework/{id}/submissions")
    List<ReviewedHomeworkAnswer> staff(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID year,@PathVariable UUID cls,@PathVariable UUID id,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return submissions.review(SchoolDirectory.subject(jwt),school,year,cls,id,limit,after);
    }
}

record StudentHomework(UUID id,String title,String instructions,String subjectLabel,String classLabel,String section,
                       LocalDate dueOn,Long submissionRevision) {}
record HomeworkAnswer(String answer,long revision,OffsetDateTime submittedAt) {}
record ReviewedHomeworkAnswer(UUID studentId,String studentName,String answer,long revision,OffsetDateTime submittedAt) {}
record HomeworkDeadline(LocalDate dueOn,String timezone) {}
record SubmissionInput(@NotBlank @Size(max=4000) String answer,@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}

@Service
class HomeworkSubmissionService {
    private final JdbcClient db;
    private final SchoolService schools;
    private final HomeworkService homework;
    @Value("${eduverse.withdrawal.homework-submission-guard-enabled:false}")
    private boolean withdrawalHomeworkGuardEnabled;
    @Value("${eduverse.withdrawal.own-homework-feed-guard-enabled:false}")
    private boolean withdrawalOwnHomeworkFeedGuardEnabled;
    private static final int MAX_HOMEWORK_FEED_SCOPES=128;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean withdrawalCrossDomainGatesApproved;
    HomeworkSubmissionService(JdbcClient db,SchoolService schools,HomeworkService homework) {
        this.db=db; this.schools=schools; this.homework=homework;
    }

    @Transactional
    List<StudentHomework> own(String actor,UUID school,int limit,UUID after) {
        UUID student=activeStudent(actor,school);
        if(withdrawalOwnHomeworkFeedGuardEnabled)return guardedOwn(actor,school,student,limit,after);
        String sql="""
            select h.id,h.title,h.instructions,s.label as subject_label,c.label as class_label,c.section,
                   h.due_on,w.revision as submission_revision
            from student_placement p
            join class_homework h on h.school_id=p.school_id and h.year_id=p.year_id and h.class_id=p.class_id and h.published
            join academic_class c on c.school_id=h.school_id and c.year_id=h.year_id and c.id=h.class_id
            join academic_subject s on s.school_id=h.school_id and s.year_id=h.year_id and s.id=h.subject_id
            left join homework_submission w on w.school_id=h.school_id and w.homework_id=h.id and w.student_id=p.student_id
            where p.school_id=:school and p.student_id=:student
            """;
        var query=db.sql(sql+(after==null?"":" and h.id>:after")+" order by h.id limit :limit")
            .param("school",school).param("student",student).param("limit",limit);
        if(after!=null) query.param("after",after);
        return query.query(StudentHomework.class).list();
    }

    // This mixed list contains saved responses, past-due assignment
    // history and current/future-due unsubmitted instructions. Only the
    // latter are new prospective data access after the frozen onset.
    // due_on is a deadline, NOT the student's date of participation;
    // before onset a later deadline alone does not remove access.
    private List<StudentHomework> guardedOwn(String actor,UUID school,UUID student,int limit,UUID after){
        if(limit<1||limit>100)throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        var initial=ownFeedClock(actor,school);
        if(!student.equals(initial.studentId()))throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        EnrollmentCutoverLock.prospectiveWriter(db,school);
        var proof=ownFeedProof(actor,school);
        if(!initial.sameBasis(proof.clock()))throw feedUnavailable();
        var page=ownFeedPage(actor,school,proof,limit,after);
        var fresh=ownFeedProof(actor,school);
        if(!proof.sameBasis(fresh)||!page.equals(ownFeedPage(actor,school,fresh,limit,after))
                ||!proof.sameBasis(ownFeedProof(actor,school)))throw feedUnavailable();
        return page;
    }

    private record OwnHomeworkClock(UUID studentId,OffsetDateTime linkedAt,LocalDate schoolToday,
            String timezone,OffsetDateTime observedAt){
        boolean sameBasis(OwnHomeworkClock other){
            return studentId.equals(other.studentId)&&linkedAt.equals(other.linkedAt)&&
                schoolToday.equals(other.schoolToday)&&timezone.equals(other.timezone);
        }
    }
    private record OwnHomeworkScope(UUID yearId,UUID classId,boolean validDates){}
    private record OwnHomeworkEvidence(OwnHomeworkScope scope,WithdrawalParticipationEvidence.Observation observation){}
    private record OwnHomeworkProof(OwnHomeworkClock clock,List<OwnHomeworkEvidence> evidence){
        boolean sameBasis(OwnHomeworkProof other){return clock.sameBasis(other.clock)&&evidence.equals(other.evidence);}
    }

    private OwnHomeworkClock ownFeedClock(String actor,UUID school){
        return db.sql("""
            with wall as materialized(select clock_timestamp() observed_at)
            select a.student_id,a.linked_at,(wall.observed_at at time zone s.timezone)::date school_today,
                s.timezone,wall.observed_at
            from student_account a join school s on s.id=a.school_id and s.active
            join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
            cross join wall
            where a.school_id=:school and a.subject=:actor and a.revoked_at is null
            """).param("school",school).param("actor",actor).query(OwnHomeworkClock.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.FORBIDDEN));
    }

    private OwnHomeworkProof ownFeedProof(String actor,UUID school){
        var clock=ownFeedClock(actor,school);
        // Bound every exact placement capable of contributing an
        // unsubmitted current/future-due assignment. Saved or past-due
        // rows are independent of the new prospective observation.
        var scopes=db.sql("""
            select p.year_id,p.class_id,bool_and(h.due_on between y.starts_on and y.ends_on
                and h.due_on between t.starts_on and t.ends_on) as valid_dates
            from student_placement p
            join academic_year y on y.school_id=p.school_id and y.id=p.year_id
            join class_homework h on h.school_id=p.school_id and h.year_id=p.year_id and h.class_id=p.class_id and h.published
            join academic_term t on t.school_id=h.school_id and t.year_id=h.year_id and t.id=h.term_id
            where p.school_id=:school and p.student_id=:student and h.due_on>=:today
                and not exists(select 1 from homework_submission w where w.school_id=p.school_id
                    and w.homework_id=h.id and w.student_id=p.student_id)
            group by p.year_id,p.class_id order by p.year_id,p.class_id limit :bound
            """).param("school",school).param("student",clock.studentId()).param("today",clock.schoolToday())
            .param("bound",MAX_HOMEWORK_FEED_SCOPES+1).query(OwnHomeworkScope.class).list();
        if(scopes.size()>MAX_HOMEWORK_FEED_SCOPES||scopes.stream().anyMatch(scope->!scope.validDates()))
            throw feedUnavailable();
        if(scopes.isEmpty())return new OwnHomeworkProof(clock,List.of());
        if(!withdrawalCrossDomainGatesApproved||!db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single())throw feedUnavailable();
        var evidence=new ArrayList<OwnHomeworkEvidence>();
        for(var scope:scopes){
            var exact=new WithdrawalParticipationEvidence.Scope(school,clock.studentId(),scope.yearId(),scope.classId());
            var observation=WithdrawalParticipationEvidence.atInstant(db,exact,clock.observedAt().toInstant());
            switch(observation){
                case NO_RECORDED_CUTOFF,BEFORE_RECORDED_CUTOFF,EXCLUDED_BY_CUTOFF ->
                    evidence.add(new OwnHomeworkEvidence(scope,observation));
                case SCOPE_ABSENT,UNVERIFIED_RECORDED_EVIDENCE -> throw feedUnavailable();
            }
        }
        return new OwnHomeworkProof(clock,List.copyOf(evidence));
    }

    private List<StudentHomework> ownFeedPage(String actor,UUID school,OwnHomeworkProof proof,int limit,UUID after){
        var allowed=proof.evidence().stream()
            .filter(row->row.observation()!=WithdrawalParticipationEvidence.Observation.EXCLUDED_BY_CUTOFF).toList();
        var sql=new StringBuilder("with allowed(year_id,class_id) as (");
        if(allowed.isEmpty())sql.append("select null::uuid,null::uuid where false");
        else{
            sql.append("values ");
            for(int i=0;i<allowed.size();i++){
                if(i!=0)sql.append(",");
                sql.append("(cast(:y").append(i).append(" as uuid),cast(:c").append(i).append(" as uuid))");
            }
        }
        // Sentinel distinguishes authorized empty filtered page from loss of
        // exact own link/day/zone. The allowed exact scopes are applied before
        // PostgreSQL UUID cursor/limit; no hidden totals or sibling data.
        sql.append("""
            ), own_access as materialized(
                select a.school_id,a.student_id from student_account a
                join school s on s.id=a.school_id and s.active
                join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
                where a.school_id=:school and a.student_id=:student and a.subject=:actor and a.revoked_at is null
                    and a.linked_at=:stamp and s.timezone=:zone
                    and (statement_timestamp() at time zone s.timezone)::date=:today
            )
            select item.id,item.title,item.instructions,item.subject_label,item.class_label,item.section,
                item.due_on,item.submission_revision
            from own_access a left join lateral(
                select h.id,h.title,h.instructions,s.label as subject_label,c.label as class_label,c.section,
                    h.due_on,w.revision as submission_revision
                from student_placement p
                join class_homework h on h.school_id=p.school_id and h.year_id=p.year_id and h.class_id=p.class_id and h.published
                join academic_class c on c.school_id=h.school_id and c.year_id=h.year_id and c.id=h.class_id
                join academic_subject s on s.school_id=h.school_id and s.year_id=h.year_id and s.id=h.subject_id
                left join homework_submission w on w.school_id=h.school_id and w.homework_id=h.id and w.student_id=p.student_id
                where p.school_id=a.school_id and p.student_id=a.student_id
                    and (h.due_on<:today or w.student_id is not null or exists(
                        select 1 from allowed q where q.year_id=p.year_id and q.class_id=p.class_id))
            """);
        if(after!=null)sql.append(" and h.id>:after");
        sql.append(" order by h.id limit :limit) item on true order by item.id");
        var clock=proof.clock();
        var query=db.sql(sql.toString()).param("school",school).param("student",clock.studentId())
            .param("actor",actor).param("stamp",clock.linkedAt()).param("zone",clock.timezone())
            .param("today",clock.schoolToday()).param("limit",limit);
        if(after!=null)query.param("after",after);
        for(int i=0;i<allowed.size();i++){
            var scope=allowed.get(i).scope();
            query.param("y"+i,scope.yearId()).param("c"+i,scope.classId());
        }
        var rows=query.query(StudentHomework.class).list();
        if(rows.isEmpty())throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        return rows.getFirst().id()==null?List.of():rows;
    }
    private static ResponseStatusException feedUnavailable(){return new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);}

    @Transactional
    HomeworkAnswer answer(String actor,UUID school,UUID id) {
        UUID student=activeStudent(actor,school);
        deadline(school,student,id,false);
        var selected=scoped("""
            select answer,revision,submitted_at from homework_submission
            where school_id=:school and homework_id=:id and student_id=:student
            """,school,student,id).query(HomeworkAnswer.class).optional();
        // The saved-answer query can wait after the earlier authorization.
        // Reprove the same own account and published placement in one snapshot.
        requireOwnAnswerScope(actor,school,student,id);
        return selected.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    private void requireOwnAnswerScope(String actor,UUID school,UUID student,UUID id) {
        boolean publishedInPlacement=scoped("""
            select exists(
                select 1 from class_homework h
                join student_placement p on p.school_id=h.school_id and p.year_id=h.year_id and p.class_id=h.class_id
                    and p.student_id=a.student_id
                where h.school_id=a.school_id and h.id=:id and h.published
            )
            from student_account a
            join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
            join school s on s.id=a.school_id and s.active
            where a.school_id=:school and a.student_id=:student and a.subject=:actor and a.revoked_at is null
            """,school,student,id).param("actor",actor).query(Boolean.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.FORBIDDEN));
        if(!publishedInPlacement) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
    }

    @Transactional
    HomeworkAnswer submit(String actor,UUID school,UUID id,SubmissionInput body) {
        UUID student=activeStudent(actor,school);
        if(withdrawalHomeworkGuardEnabled)EnrollmentCutoverLock.prospectiveWriter(db,school);
        StudentAccountService.lock(db,school,student);
        if(!activeStudent(actor,school).equals(student)) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        var cutoff=deadline(school,student,id,true);
        if(cutoff.dueOn().isBefore(LocalDate.now(ZoneId.of(cutoff.timezone()))))
            throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY);
        var basis=withdrawalHomeworkGuardEnabled?guardSubmission(actor,school,student,id):null;
        var sql=body.expectedRevision()==0 ? """
            insert into homework_submission(school_id,homework_id,student_id,answer)
            values(:school,:id,:student,:answer) on conflict do nothing
            returning answer,revision,submitted_at
            """ : """
            update homework_submission set answer=:answer,revision=revision+1,submitted_at=now()
            where school_id=:school and homework_id=:id and student_id=:student and revision=:expected
            returning answer,revision,submitted_at
            """;
        var query=scoped(sql,school,student,id).param("answer",body.answer().strip());
        if(body.expectedRevision()!=0) query.param("expected",body.expectedRevision());
        var saved=query.query(HomeworkAnswer.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.CONFLICT));
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,'academic.homework.submitted',:homework,:student)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("homework",id).param("student",student).update();
        // Submission/audit FK and row waits may outlive account, deadline
        // or fixed enrollment onset. The entire native write rolls back.
        if(withdrawalHomeworkGuardEnabled){
            var fresh=guardSubmission(actor,school,student,id);
            if(!basis.yearId().equals(fresh.yearId())||!basis.classId().equals(fresh.classId()))
                throw new ResponseStatusException(HttpStatus.CONFLICT);
        }
        return saved;
    }

    @Transactional
    List<ReviewedHomeworkAnswer> review(String actor,UUID school,UUID year,UUID cls,UUID id,int limit,UUID after) {
        schools.require(actor,school,"academics.submissions.read");
        homework.access(actor,school,year,cls,false);
        boolean exists=db.sql("""
            select exists(select 1 from class_homework where school_id=:school and year_id=:year and class_id=:class and id=:id)
            """).param("school",school).param("year",year).param("class",cls).param("id",id)
            .query(Boolean.class).single();
        if(!exists) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        String sql="""
            select w.student_id,s.display_name as student_name,w.answer,w.revision,w.submitted_at
            from homework_submission w join student s on s.school_id=w.school_id and s.id=w.student_id
            join class_homework h on h.school_id=w.school_id and h.id=w.homework_id
            join student_placement p on p.school_id=h.school_id and p.year_id=h.year_id and p.class_id=h.class_id
                and p.student_id=w.student_id
            where w.school_id=:school and w.homework_id=:id and h.year_id=:year and h.class_id=:class
            """;
        var query=db.sql(sql+(after==null?"":" and w.student_id>:after")+" order by w.student_id limit :limit")
            .param("school",school).param("id",id).param("year",year).param("class",cls).param("limit",limit);
        if(after!=null) query.param("after",after);
        return query.query(ReviewedHomeworkAnswer.class).list();
    }

    private record SubmissionScope(UUID yearId,UUID classId,LocalDate dueOn,LocalDate schoolToday,OffsetDateTime observedAt){}
    private SubmissionScope guardSubmission(String actor,UUID school,UUID student,UUID id){
        // The active original account, exact published placement, deadline
        // and fresh wall clock must be observed together after waits.
        var observed=scoped("""
            with instant as materialized (select clock_timestamp() as observed_at)
            select h.year_id,h.class_id,h.due_on,
                (instant.observed_at at time zone s.timezone)::date as school_today,instant.observed_at
            from student_account a
            join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
            join school s on s.id=a.school_id and s.active
            cross join instant
            left join lateral (
                select h.year_id,h.class_id,h.due_on from class_homework h
                join student_placement p on p.school_id=h.school_id and p.year_id=h.year_id and p.class_id=h.class_id
                    and p.student_id=a.student_id
                where h.school_id=a.school_id and h.id=:id and h.published
            ) h on true
            where a.school_id=:school and a.student_id=:student and a.subject=:actor and a.revoked_at is null
            """,school,student,id).param("actor",actor)
            .query(SubmissionScope.class).optional().orElseThrow(()->new ResponseStatusException(HttpStatus.FORBIDDEN));
        if(observed.yearId()==null||observed.classId()==null)throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        if(observed.dueOn().isBefore(observed.schoolToday()))throw new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY);
        LearnerWithdrawalWriterGuard.require(db,withdrawalCrossDomainGatesApproved,school,student,
            observed.yearId(),observed.classId(),observed.observedAt());
        return observed;
    }

    private UUID activeStudent(String actor,UUID school) {
        schools.scope(school);
        return db.sql("""
            select a.student_id from student_account a
            join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
            join school s on s.id=a.school_id and s.active
            where a.school_id=:school and a.subject=:actor and a.revoked_at is null
            """).param("school",school).param("actor",actor).query(UUID.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.FORBIDDEN));
    }

    private HomeworkDeadline deadline(UUID school,UUID student,UUID id,boolean lock) {
        return scoped("""
            select h.due_on,s.timezone from class_homework h join school s on s.id=h.school_id and s.active
            join student_placement p on p.school_id=h.school_id and p.year_id=h.year_id and p.class_id=h.class_id
            where h.school_id=:school and h.id=:id and h.published and p.student_id=:student
            """+(lock?" for share of h":""),school,student,id).query(HomeworkDeadline.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    private JdbcClient.StatementSpec scoped(String sql,UUID school,UUID student,UUID id) {
        return db.sql(sql).param("school",school).param("student",student).param("id",id);
    }
}
