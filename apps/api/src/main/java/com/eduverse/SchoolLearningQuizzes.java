package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.io.IOException;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.text.Normalizer;
import java.time.OffsetDateTime;
import org.springframework.beans.factory.annotation.Value;
import java.util.List;
import java.util.Locale;
import java.util.TreeMap;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}")
class SchoolLearningQuizzes {
    private static final String STAFF="/academic-years/{year}/classes/{cls}/learning-courses/{course}/quizzes";
    private static final String LEARNER="/my-learning/courses/{course}/quizzes";
    private static final String FAMILY="/my-learning/children/{child}/courses/{course}/quizzes/{quiz}/score";
    private final LearningQuizService quizzes;
    SchoolLearningQuizzes(LearningQuizService quizzes) { this.quizzes=quizzes; }

    @GetMapping(STAFF+"/capabilities")
    ResponseEntity<StaffQuizCapability> staffCapability(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID cls,@PathVariable UUID course) {
        return ok(quizzes.staffCapability(SchoolDirectory.subject(jwt),school,year,cls,course));
    }

    @GetMapping(STAFF)
    ResponseEntity<List<LearningQuiz>> staffList(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable UUID cls,@PathVariable UUID course,@RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,
        @RequestParam(required=false) UUID after) {
        return ok(quizzes.staffList(SchoolDirectory.subject(jwt),school,year,cls,course,limit,after));
    }

    @PostMapping(STAFF)
    ResponseEntity<LearningQuiz> create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable UUID cls,@PathVariable UUID course,@Valid @RequestBody NewLearningQuiz input) {
        return reply(HttpStatus.CREATED,quizzes.create(SchoolDirectory.subject(jwt),school,year,cls,course,input));
    }

    @GetMapping(STAFF+"/{quiz}")
    ResponseEntity<StaffQuizPaper> staffPaper(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable UUID cls,@PathVariable UUID course,@PathVariable UUID quiz) {
        return ok(quizzes.staffPaper(SchoolDirectory.subject(jwt),school,year,cls,course,quiz));
    }

    @PostMapping(STAFF+"/{quiz}/questions")
    ResponseEntity<StaffQuizPaper> append(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable UUID cls,@PathVariable UUID course,@PathVariable UUID quiz,@Valid @RequestBody NewQuizQuestion input) {
        return reply(HttpStatus.CREATED,quizzes.append(SchoolDirectory.subject(jwt),school,year,cls,course,quiz,input));
    }

    @PutMapping(STAFF+"/{quiz}/publication")
    ResponseEntity<LearningQuiz> publish(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable UUID cls,@PathVariable UUID course,@PathVariable UUID quiz,@Valid @RequestBody PublishLearningQuiz input) {
        return ok(quizzes.publish(SchoolDirectory.subject(jwt),school,year,cls,course,quiz,input));
    }

    @GetMapping(LEARNER)
    ResponseEntity<List<LearningQuiz>> memberList(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID course,@RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,
        @RequestParam(required=false) UUID after) {
        return ok(quizzes.learnerList(SchoolDirectory.subject(jwt),school,course,limit,after));
    }

    @GetMapping(LEARNER+"/{quiz}")
    ResponseEntity<LearnerQuizPaper> learnerPaper(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID course,@PathVariable UUID quiz) {
        return ok(quizzes.learnerPaper(SchoolDirectory.subject(jwt),school,course,quiz));
    }

    @PostMapping(LEARNER+"/{quiz}/attempt")
    ResponseEntity<LearningQuizScore> submit(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID course,
        @PathVariable UUID quiz,@Valid @RequestBody SubmitLearningQuiz input) {
        var result=quizzes.submit(SchoolDirectory.subject(jwt),school,course,quiz,input);
        return reply(result.created()?HttpStatus.CREATED:HttpStatus.OK,result.summary());
    }

    @GetMapping(LEARNER+"/{quiz}/attempt")
    ResponseEntity<LearningQuizScore> learnerScore(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID course,@PathVariable UUID quiz) {
        return ok(quizzes.score(SchoolDirectory.subject(jwt),school,null,course,quiz));
    }

    @GetMapping("/my-learning/children/{child}/courses/{course}/quiz-scores")
    ResponseEntity<List<GuardianQuizScore>> guardianScores(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID child,@PathVariable UUID course,@RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,
        @RequestParam(required=false) UUID after) {
        return ok(quizzes.guardianScores(SchoolDirectory.subject(jwt),school,child,course,limit,after));
    }

    @GetMapping(FAMILY)
    ResponseEntity<LearningQuizScore> guardianScore(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID child,@PathVariable UUID course,@PathVariable UUID quiz) {
        return ok(quizzes.score(SchoolDirectory.subject(jwt),school,child,course,quiz));
    }

    private static <T> ResponseEntity<T> ok(T body) { return reply(HttpStatus.OK,body); }
    private static <T> ResponseEntity<T> reply(HttpStatus status,T body) {
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(body);
    }
}

record StaffQuizCapability(String courseTitle,String courseState,String classLabel,String section,String yearLabel) {}
record LearningQuiz(UUID id,String title,String state,long revision) {}
record StaffQuizQuestion(UUID id,int position,String prompt,List<String> choices,int correctIndex) {}
record LearnerQuizQuestion(UUID id,int position,String prompt,List<String> choices) {}
record StaffQuizPaper(LearningQuiz quiz,List<StaffQuizQuestion> questions) {}
record LearnerQuizPaper(LearningQuiz quiz,List<LearnerQuizQuestion> questions) {}
record GuardianQuizScore(UUID id,String title,int score,int total) {}
record LearningQuizScore(int score,int total) {}
record QuizSubmissionReceipt(LearningQuizScore summary,boolean created) {}
record QuizGradingKey(UUID id,int choiceCount,int correctIndex) {}

record NewLearningQuiz(@JsonDeserialize(using=QuizTextToken.class) @NotBlank @Size(max=140) String title) {}
record NewQuizQuestion(
    @JsonDeserialize(using=QuizTextToken.class) @NotBlank @Size(max=1000) String prompt,
    @JsonDeserialize(contentUsing=QuizTextToken.class) @NotNull @Size(min=2,max=6) List<@NotBlank @Size(max=280) String> choices,
    @JsonDeserialize(using=QuizIndexToken.class) @NotNull @Min(0) @Max(5) Integer correctIndex,
    @JsonDeserialize(using=QuizRevisionToken.class) @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record PublishLearningQuiz(
    @JsonDeserialize(using=QuizRevisionToken.class) @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record QuizAnswer(@NotNull UUID questionId,
    @JsonDeserialize(using=QuizIndexToken.class) @NotNull @Min(0) @Max(5) Integer choiceIndex) {}
record SubmitLearningQuiz(@NotNull UUID operationId,@NotNull @Size(min=1,max=50) List<@NotNull @Valid QuizAnswer> answers) {}

// These request-only tokens prevent Jackson's default scalar coercion without
// changing behavior in other modules; Bean Validation still controls bounds.
final class QuizTextToken extends JsonDeserializer<String> {
    @Override public String deserialize(JsonParser parser,DeserializationContext context) throws IOException {
        if(!parser.hasToken(JsonToken.VALUE_STRING)) return context.reportInputMismatch(String.class,"Expected quiz text");
        return parser.getText();
    }
}
final class QuizIndexToken extends JsonDeserializer<Integer> {
    @Override public Integer deserialize(JsonParser parser,DeserializationContext context) throws IOException {
        if(!parser.hasToken(JsonToken.VALUE_NUMBER_INT)) return context.reportInputMismatch(Integer.class,"Expected quiz choice index");
        return parser.getIntValue();
    }
}
final class QuizRevisionToken extends JsonDeserializer<Long> {
    @Override public Long deserialize(JsonParser parser,DeserializationContext context) throws IOException {
        if(!parser.hasToken(JsonToken.VALUE_NUMBER_INT)) return context.reportInputMismatch(Long.class,"Expected quiz revision");
        return parser.getLongValue();
    }
}

@Service
class LearningQuizService {
    private static final String MANAGE="learning.quizzes.manage";
    private static final String QUIZ="select id,title,state,revision from learning_quiz where school_id=:school and course_id=:course";
    private static final String QUESTIONS=" from learning_quiz_question where school_id=:school and course_id=:course and quiz_id=:quiz";
    private static final String ATTEMPT=" from learning_quiz_attempt where school_id=:school and course_id=:course and quiz_id=:quiz and student_id=:student";
    private final JdbcClient db;
    private final SchoolService schools;
    private final SchoolLearningService learning;
    private final ClassStaffService staff;
    private final ObjectMapper json;
    @Value("${eduverse.withdrawal.learning-quiz-guard-enabled:false}")
    private boolean withdrawalLearningQuizGuardEnabled;
    @Value("${eduverse.withdrawal.learning-quiz-paper-guard-enabled:false}")
    private boolean withdrawalLearningQuizPaperGuardEnabled;
    @Value("${eduverse.withdrawal.cross-domain-gates-approved:false}")
    private boolean withdrawalCrossDomainGatesApproved;

    LearningQuizService(JdbcClient db,SchoolService schools,SchoolLearningService learning,ClassStaffService staff,ObjectMapper json) {
        this.db=db; this.schools=schools; this.learning=learning; this.staff=staff; this.json=json;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<LearningQuiz> staffList(String actor,UUID school,UUID year,UUID cls,UUID course,int limit,UUID after) {
        // The existing staff quiz reads require the same author-only grant.
        beginQuizWriter(actor,school,year,cls,course);
        var selected=page(school,course,limit,after,false);
        requireQuizWriter(actor,school,year,cls);
        return selected;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    LearningQuiz create(String actor,UUID school,UUID year,UUID cls,UUID course,NewLearningQuiz input) {
        beginQuizWriter(actor,school,year,cls,course);
        UUID id=UUID.randomUUID();
        var created=course(db.sql("""
            insert into learning_quiz(school_id,course_id,id,title) values(:school,:course,:id,:title)
            returning id,title,state,revision
            """),school,course).param("id",id).param("title",plain(input.title())).query(LearningQuiz.class).single();
        requireQuizWriter(actor,school,year,cls);
        audit(actor,school,id,course,"learning.quiz.created");
        requireQuizWriter(actor,school,year,cls);
        var recorded=writerQuiz(actor,school,year,cls,course,id,false);
        if(!recorded.equals(created))throw conflict();
        return recorded;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    StaffQuizPaper staffPaper(String actor,UUID school,UUID year,UUID cls,UUID course,UUID quiz) {
        beginQuizWriter(actor,school,year,cls,course);
        var item=writerQuiz(actor,school,year,cls,course,quiz,false);
        var selected=staffPaper(school,course,item);
        // Do not disclose the private prompt, choices or correct index after
        // a question-table wait removed the actor's exact current authority.
        requireQuizWriter(actor,school,year,cls);
        return selected;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    StaffQuizPaper append(String actor,UUID school,UUID year,UUID cls,UUID course,UUID quiz,NewQuizQuestion input) {
        beginQuizWriter(actor,school,year,cls,course);
        var present=writerQuiz(actor,school,year,cls,course,quiz,true);
        requireDraft(present,input.expectedRevision());
        var choices=input.choices().stream().map(LearningQuizService::plain).toList();
        // Canonically equal spellings cannot represent two different answer choices.
        if(input.correctIndex()<0||input.correctIndex()>=choices.size()||
            choices.stream().map(it->Normalizer.normalize(it,Normalizer.Form.NFC).toLowerCase(Locale.ROOT))
                .distinct().count()!=choices.size()) throw badRequest();
        int position=exact(db.sql("select coalesce(max(position),0)+1"+QUESTIONS),school,course,quiz).query(Integer.class).single();
        requireQuizWriter(actor,school,year,cls);
        if(position>50) throw conflict();
        UUID id=UUID.randomUUID();
        exact(db.sql("""
            insert into learning_quiz_question(school_id,course_id,quiz_id,id,position,prompt,choices,correct_index)
            values(:school,:course,:quiz,:id,:position,:prompt,cast(:choices as jsonb),:correct)
            """),school,course,quiz).param("id",id).param("position",position).param("prompt",plain(input.prompt()))
            .param("choices",serialize(choices)).param("correct",input.correctIndex()).update();
        requireQuizWriter(actor,school,year,cls);
        audit(actor,school,id,quiz,"learning.quiz.question.created");
        requireQuizWriter(actor,school,year,cls);
        var changed=change(school,course,quiz,false);
        requireQuizWriter(actor,school,year,cls);
        var recorded=staffPaper(school,course,changed);
        requireQuizWriter(actor,school,year,cls);
        return recorded;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    LearningQuiz publish(String actor,UUID school,UUID year,UUID cls,UUID course,UUID quiz,PublishLearningQuiz input) {
        beginQuizWriter(actor,school,year,cls,course);
        var present=writerQuiz(actor,school,year,cls,course,quiz,true);
        requireDraft(present,input.expectedRevision());
        long count=exact(db.sql("select count(*)"+QUESTIONS),school,course,quiz).query(Long.class).single();
        requireQuizWriter(actor,school,year,cls);
        if(count==0) throw conflict();
        var published=change(school,course,quiz,true);
        requireQuizWriter(actor,school,year,cls);
        audit(actor,school,quiz,course,"learning.quiz.published");
        requireQuizWriter(actor,school,year,cls);
        var recorded=writerQuiz(actor,school,year,cls,course,quiz,false);
        if(!recorded.equals(published))throw conflict();
        return recorded;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<LearningQuiz> learnerList(String actor,UUID school,UUID course,int limit,UUID after) {
        UUID student=memberCourse(actor,school,null,course);
        return checkedMemberRead(actor,school,course,student,()->page(school,course,limit,after,true));
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    LearnerQuizPaper learnerPaper(String actor,UUID school,UUID course,UUID quiz) {
        QuizAttemptScope initial=null;
        if(withdrawalLearningQuizPaperGuardEnabled){
            schools.scope(school);
            // This method already has a writable READ_COMMITTED transaction.
            // Observe only the existing exact own scope before the shared
            // cutover key, not the learning module/link/course/quiz locks.
            if(!db.sql("""
                select coalesce(s.enabled,c.default_enabled) from school_module_catalog c
                left join school_module_setting s on s.school_id=:school and s.module_key=c.module_key
                where c.module_key='learning'
                """).param("school",school).query(Boolean.class).single())throw forbidden();
            initial=ownQuizScope(actor,school,course,quiz);
            EnrollmentCutoverLock.prospectiveWriter(db,school);
        }
        UUID student=memberCourse(actor,school,null,course);
        var item=checkedMemberRead(actor,school,course,student,()->quiz(school,course,quiz,true,false));
        boolean historical=false;
        QuizAttemptScope before=null;
        if(withdrawalLearningQuizPaperGuardEnabled){
            before=ownQuizScope(actor,school,course,quiz);
            requireSameAttemptScope(initial,before);
            if(!before.studentId().equals(student))throw notFound();
            // A prior exact, immutable attempt already has its paper/score
            // context. Keep that historical read distinct from an unattempted
            // paper. Never infer validity, a new attempt or enrollment from it.
            historical=recordedAttemptExists(school,course,quiz,student);
            if(!historical)guardNewQuiz(school,before);
        }
        var questions=checkedMemberRead(actor,school,course,student,()->exact(db.sql(
            "select id,position,prompt,choices::text as choices"+QUESTIONS+" order by position"),
            school,course,quiz).query((rs,index)->new LearnerQuizQuestion(rs.getObject("id",UUID.class),rs.getInt("position"),
                rs.getString("prompt"),choiceList(rs))).list());
        if(withdrawalLearningQuizPaperGuardEnabled){
            var fresh=ownQuizScope(actor,school,course,quiz);
            requireSameAttemptScope(before,fresh);
            if(historical){
                if(!recordedAttemptExists(school,course,quiz,student))throw notFound();
                requireSameAttemptScope(fresh,ownQuizScope(actor,school,course,quiz));
            }else{
                // A newly visible attempt cannot change the original branch
                // mid-read. The prospective scope must still be current.
                guardNewQuiz(school,fresh);
                // Evidence reads can wait independently of membership.
                requireSameAttemptScope(fresh,ownQuizScope(actor,school,course,quiz));
            }
        }
        return new LearnerQuizPaper(item,questions);
    }

    private boolean recordedAttemptExists(UUID school,UUID course,UUID quiz,UUID student){
        return exact(db.sql("select exists(select 1"+ATTEMPT+")"),school,course,quiz)
            .param("student",student).query(Boolean.class).single();
    }

    @Transactional
    QuizSubmissionReceipt submit(String actor,UUID school,UUID course,UUID quiz,SubmitLearningQuiz input) {
        QuizAttemptScope initial=null;
        if(withdrawalLearningQuizGuardEnabled){
            schools.scope(school);
            // learning.scope acquires the learning module key. The first
            // module/current own-link observation deliberately does not.
            if(!db.sql("""
                select coalesce(s.enabled,c.default_enabled) from school_module_catalog c
                left join school_module_setting s on s.school_id=:school and s.module_key=c.module_key
                where c.module_key='learning'
                """).param("school",school).query(Boolean.class).single())throw forbidden();
            initial=ownQuizScope(actor,school,course,quiz);
            EnrollmentCutoverLock.prospectiveWriter(db,school);
        }
        UUID student=memberCourse(actor,school,null,course);
        quiz(school,course,quiz,true,false);
        verifyPlacement(actor,school,course,student);
        var keys=exact(db.sql("select id,jsonb_array_length(choices) as choice_count,correct_index"+QUESTIONS),
            school,course,quiz).query(QuizGradingKey.class).list();
        var answerValues=new TreeMap<String,Integer>();
        for(var answer:input.answers()) {
            if(answerValues.put(answer.questionId().toString(),answer.choiceIndex())!=null) throw badRequest();
        }
        if(answerValues.size()!=keys.size()||keys.isEmpty()) throw badRequest();
        int score=0;
        for(var key:keys) {
            Integer answer=answerValues.get(key.id().toString());
            if(answer==null||answer<0||answer>=key.choiceCount()) throw badRequest();
            if(answer==key.correctIndex()) score++;
        }
        String serialized=serialize(answerValues);
        QuizAttemptScope prospective=null;
        if(withdrawalLearningQuizGuardEnabled){
            prospective=ownQuizScope(actor,school,course,quiz);
            requireSameAttemptScope(initial,prospective);
            if(!prospective.studentId().equals(student))throw notFound();
            // A previously committed exact operation is historical evidence.
            // Verify its exact normalized answers and own scope without
            // trying an INSERT or requiring prospective V127 ACL.
            var prior=exact(db.sql("select score,total,(operation_id=:operation and answers=cast(:answers as jsonb)) matches"+ATTEMPT),
                school,course,quiz).param("student",student).param("operation",input.operationId()).param("answers",serialized)
                .query(StoredQuizOperation.class).optional();
            if(prior.isPresent()){
                if(!prior.get().matches())throw conflict();
                requireSameAttemptScope(prospective,ownQuizScope(actor,school,course,quiz));
                return new QuizSubmissionReceipt(new LearningQuizScore(prior.get().score(),prior.get().total()),false);
            }
            guardNewQuiz(school,prospective);
        }
        UUID id=UUID.randomUUID();
        int created=exact(db.sql("""
            insert into learning_quiz_attempt(school_id,course_id,quiz_id,student_id,id,operation_id,answers,score,total)
            values(:school,:course,:quiz,:student,:id,:operation,cast(:answers as jsonb),:score,:total)
            on conflict (school_id,course_id,quiz_id,student_id) do nothing
            """),school,course,quiz).param("student",student).param("id",id)
            .param("operation",input.operationId()).param("answers",serialized).param("score",score).param("total",keys.size()).update();
        // The unique constraint can wait on another submission. Recheck after
        // that wait as well; course/link locks still protect archive/revocation.
        verifyPlacement(actor,school,course,student);
        if(created==1) {
            audit(actor,school,id,quiz,"learning.quiz.attempt.submitted");
            if(withdrawalLearningQuizGuardEnabled){
                // Recheck after actual attempt and audit waits. A late
                // denial rolls back the complete native scored attempt.
                var fresh=ownQuizScope(actor,school,course,quiz);
                requireSameAttemptScope(prospective,fresh);
                guardNewQuiz(school,fresh);
            }
            return new QuizSubmissionReceipt(new LearningQuizScore(score,keys.size()),true);
        }
        var previous=exact(db.sql("select score,total"+ATTEMPT+" and operation_id=:operation and answers=cast(:answers as jsonb)"),
            school,course,quiz).param("student",student).param("operation",input.operationId()).param("answers",serialized)
            .query(LearningQuizScore.class).optional().orElseThrow(LearningQuizService::conflict);
        if(withdrawalLearningQuizGuardEnabled)
            requireSameAttemptScope(prospective,ownQuizScope(actor,school,course,quiz));
        return new QuizSubmissionReceipt(previous,false);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    LearningQuizScore score(String actor,UUID school,UUID child,UUID course,UUID quiz) {
        UUID student=memberCourse(actor,school,child,course);
        checkedMemberRead(actor,school,course,student,()->quiz(school,course,quiz,true,false));
        return checkedMemberRead(actor,school,course,student,()->exact(db.sql("select score,total"+ATTEMPT),school,course,quiz)
            .param("student",student).query(LearningQuizScore.class).optional().orElseThrow(LearningQuizService::notFound));
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<GuardianQuizScore> guardianScores(String actor,UUID school,UUID child,UUID course,int limit,UUID after) {
        UUID student=memberCourse(actor,school,child,course);
        var q=course(db.sql("""
            select q.id,q.title,a.score,a.total from learning_quiz_attempt a
              join learning_quiz q on q.school_id=a.school_id and q.course_id=a.course_id and q.id=a.quiz_id
            where a.school_id=:school and a.course_id=:course and a.student_id=:student and q.state='PUBLISHED'
            """+(after==null?"":" and q.id>:after")+" order by q.id limit :limit"),school,course)
            .param("student",student).param("limit",limit);
        if(after!=null) q.param("after",after);
        return checkedMemberRead(actor,school,course,student,()->q.query(GuardianQuizScore.class).list());
    }

    // Existing memberCourse owns the exact verified link and published course
    // locks; quiz paper/point also hold the published quiz row. Fresh current
    // placement/membership/school-day proof is still needed after data waits,
    // including empty pages and missing immutable attempts.
    private <T> T checkedMemberRead(String actor,UUID school,UUID course,UUID student,java.util.function.Supplier<T> query) {
        T result;
        try { result=query.get(); }
        catch(ResponseStatusException absent) {
            if(absent.getStatusCode()==HttpStatus.NOT_FOUND)verifyPlacement(actor,school,course,student);
            throw absent;
        }
        verifyPlacement(actor,school,course,student);
        return result;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    StaffQuizCapability staffCapability(String actor,UUID school,UUID year,UUID cls,UUID id) {
        beginQuizWriter(actor,school,year,cls,id);
        var selected=course(db.sql("""
            select c.title as course_title,c.state as course_state,a.label as class_label,a.section,y.label as year_label
            from learning_course c join academic_class a on a.school_id=c.school_id and a.year_id=c.year_id and a.id=c.class_id
            join academic_year y on y.school_id=c.school_id and y.id=c.year_id
            where c.school_id=:school and c.id=:course and c.year_id=:year and c.class_id=:cls
            """),school,id).param("year",year).param("cls",cls).query(StaffQuizCapability.class).optional();
        requireQuizWriter(actor,school,year,cls);
        return selected.orElseThrow(LearningQuizService::notFound);
    }

    // The existing author policy is literal quiz manage plus effective academic
    // manage or this exact class assignment. Keep the same module -> class ->
    // course -> quiz ordering. Never acquire another scoped key after a row.
    private void beginQuizWriter(String actor,UUID school,UUID year,UUID cls,UUID course) {
        schools.scope(school);
        requireQuizWriter(actor,school,year,cls);
        learning.scope(school);
        requireQuizWriter(actor,school,year,cls);
        ClassStaffService.scopedLock(db,school,year,cls,actor,true);
        requireQuizWriter(actor,school,year,cls);
        var state=course(db.sql("""
            select state from learning_course where school_id=:school and id=:course
                and year_id=:year and class_id=:class for share
            """),school,course).param("year",year).param("class",cls)
            .query(String.class).optional();
        requireQuizWriter(actor,school,year,cls);
        if(state.isEmpty()||state.get().equals("ARCHIVED"))throw notFound();
    }

    private void requireQuizWriter(String actor,UUID school,UUID year,UUID cls) {
        boolean permitted=db.sql("""
            with effective as (
                select rp.permission from school_membership m
                join school s on s.id=m.school_id and s.active
                join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                where m.school_id=:school and m.subject=:actor and m.active
                  and not exists (
                    select 1 from school_module_catalog module
                    left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=module.module_key
                    where module.module_key=split_part(rp.permission,'.',1) and not coalesce(setting.enabled,module.default_enabled))
            )
            select exists(select 1 from effective where permission='learning.quizzes.manage')
              and exists (
                select 1 from school_module_catalog c
                left join school_module_setting setting on setting.school_id=:school and setting.module_key=c.module_key
                where c.module_key='learning' and coalesce(setting.enabled,c.default_enabled))
              and (exists(select 1 from effective where permission='academics.manage')
                or exists(select 1 from class_staff a
                    join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
                    join school s on s.id=a.school_id and s.active
                    where a.school_id=:school and a.year_id=:year and a.class_id=:class and a.subject=:actor))
            """).param("school",school).param("actor",actor).param("year",year).param("class",cls)
            .query(Boolean.class).single();
        if(!permitted) throw forbidden();
    }

    private LearningQuiz writerQuiz(String actor,UUID school,UUID year,UUID cls,UUID course,UUID id,boolean write) {
        LearningQuiz row;
        try{row=quiz(school,course,id,false,write);}
        catch(ResponseStatusException absent){requireQuizWriter(actor,school,year,cls);throw absent;}
        requireQuizWriter(actor,school,year,cls);
        return row;
    }

    private record StoredQuizOperation(int score,int total,boolean matches){}
    private record QuizAttemptScope(UUID studentId,UUID yearId,UUID classId,OffsetDateTime linkedAt,OffsetDateTime observedAt){}
    private QuizAttemptScope ownQuizScope(String actor,UUID school,UUID course,UUID quiz){
        // Exact own active account only. No guardian or account inferred from
        // a posted student ID. No locks here: memberCourse/quiz owns them.
        return db.sql("""
            with wall_clock as materialized (select clock_timestamp() observed_at)
            select p.student_id,c.year_id,c.class_id,l.linked_at,wall_clock.observed_at
            from learning_course c join school sc on sc.id=c.school_id and sc.active
            join school_membership m on m.school_id=c.school_id and m.subject=:actor and m.active
            join academic_year y on y.school_id=c.school_id and y.id=c.year_id
            join student_placement p on p.school_id=c.school_id and p.year_id=c.year_id and p.class_id=c.class_id
            join student_account l on l.school_id=p.school_id and l.student_id=p.student_id and l.subject=m.subject and l.revoked_at is null
            join learning_quiz q on q.school_id=c.school_id and q.course_id=c.id and q.id=:quiz and q.state='PUBLISHED'
            join school_module_catalog module on module.module_key='learning'
            left join school_module_setting setting on setting.school_id=sc.id and setting.module_key=module.module_key
            cross join wall_clock
            where c.school_id=:school and c.id=:course and c.state='PUBLISHED'
              and coalesce(setting.enabled,module.default_enabled)
              and (wall_clock.observed_at at time zone sc.timezone)::date between y.starts_on and y.ends_on
            """).param("actor",actor).param("school",school).param("course",course).param("quiz",quiz)
            .query(QuizAttemptScope.class).optional().orElseThrow(LearningQuizService::notFound);
    }
    private static void requireSameAttemptScope(QuizAttemptScope before,QuizAttemptScope after){
        if(!before.studentId().equals(after.studentId())||!before.yearId().equals(after.yearId())||
            !before.classId().equals(after.classId())||!before.linkedAt().equals(after.linkedAt()))throw notFound();
    }
    private void guardNewQuiz(UUID school,QuizAttemptScope scope){
        if(!withdrawalCrossDomainGatesApproved||!db.sql("""
            select has_table_privilege(current_user,'school_withdrawal_intent','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_intent_revision','SELECT')
               and has_table_privilege(current_user,'school_withdrawal_approval_evidence','SELECT')
            """).query(Boolean.class).single())throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
        // This is an undated first online submission, not an attested prior
        // exam sitting or staff late-grade correction. Use fixed onset.
        var exact=new WithdrawalParticipationEvidence.Scope(school,scope.studentId(),scope.yearId(),scope.classId());
        switch(WithdrawalParticipationEvidence.atInstant(db,exact,scope.observedAt().toInstant())){
            case NO_RECORDED_CUTOFF,BEFORE_RECORDED_CUTOFF -> {}
            case SCOPE_ABSENT -> throw notFound();
            case UNVERIFIED_RECORDED_EVIDENCE,EXCLUDED_BY_CUTOFF -> throw conflict();
        }
    }

    private UUID memberCourse(String actor,UUID school,UUID child,UUID course) {
        learning.scope(school);
        // Determine the student from the verified credential/link, never from
        // a submitted body or course action. Hold that exact link through use.
        String relation=child==null?"student_account":"guardian_relationship";
        var link=db.sql("""
            select l.student_id from
            """+relation+" "+"""
            l join school_membership m on m.school_id=l.school_id and m.subject=l.subject and m.active
            join school s on s.id=l.school_id and s.active
            where l.school_id=:school and l.subject=:actor and l.revoked_at is null
            """+(child==null?"":" and l.student_id=:child")+" for share of l")
            .param("school",school).param("actor",actor);
        if(child!=null) link.param("child",child);
        UUID student=link.query(UUID.class).optional().orElseThrow(LearningQuizService::notFound);
        verifyPlacement(actor,school,course,student);
        course(db.sql("""
            select id from learning_course where school_id=:school and id=:course and state='PUBLISHED' for share
            """),school,course).query(UUID.class).optional().orElseThrow(LearningQuizService::notFound);
        verifyPlacement(actor,school,course,student);
        return student;
    }

    private void verifyPlacement(String actor,UUID school,UUID course,UUID student) {
        if(!course(db.sql("""
            select exists(select 1 from learning_course c
              join school sc on sc.id=c.school_id and sc.active
              join school_membership m on m.school_id=c.school_id and m.subject=:actor and m.active
              join academic_year y on y.school_id=c.school_id and y.id=c.year_id
              join student_placement p on p.school_id=c.school_id and p.year_id=c.year_id and p.class_id=c.class_id
              where c.school_id=:school and c.id=:course and c.state='PUBLISHED' and p.student_id=:student
                and (statement_timestamp() at time zone sc.timezone)::date between y.starts_on and y.ends_on)
            """),school,course).param("actor",actor).param("student",student).query(Boolean.class).single()) throw notFound();
    }

    private List<LearningQuiz> page(UUID school,UUID course,int limit,UUID after,boolean published) {
        var list=course(db.sql(QUIZ+(published?" and state='PUBLISHED'":"")+(after==null?"":" and id>:after")+
            " order by id limit :limit"),school,course).param("limit",limit);
        if(after!=null) list.param("after",after);
        return list.query(LearningQuiz.class).list();
    }
    private LearningQuiz quiz(UUID school,UUID course,UUID quiz,boolean published,boolean write) {
        return exact(db.sql(QUIZ+" and id=:quiz"+(published?" and state='PUBLISHED'":"")+
            (write?" for update":" for share")),school,course,quiz)
            .query(LearningQuiz.class).optional().orElseThrow(LearningQuizService::notFound);
    }
    private StaffQuizPaper staffPaper(UUID school,UUID course,LearningQuiz quiz) {
        return new StaffQuizPaper(quiz,exact(db.sql("select id,position,prompt,choices::text as choices,correct_index"+
            QUESTIONS+" order by position"),school,course,quiz.id()).query((rs,index)->new StaffQuizQuestion(
                rs.getObject("id",UUID.class),rs.getInt("position"),rs.getString("prompt"),choiceList(rs),rs.getInt("correct_index"))).list());
    }
    private LearningQuiz change(UUID school,UUID course,UUID quiz,boolean publish) {
        return exact(db.sql("update learning_quiz set revision=revision+1"+(publish?",state='PUBLISHED'":"")+
            " where school_id=:school and course_id=:course and id=:quiz returning id,title,state,revision"),
            school,course,quiz).query(LearningQuiz.class).single();
    }
    private static void requireDraft(LearningQuiz quiz,long expected) {
        if(!quiz.state().equals("DRAFT")||quiz.revision()!=expected) throw conflict();
    }
    private static JdbcClient.StatementSpec course(JdbcClient.StatementSpec q,UUID school,UUID course) {
        return q.param("school",school).param("course",course);
    }
    private static JdbcClient.StatementSpec exact(JdbcClient.StatementSpec q,UUID school,UUID course,UUID quiz) {
        return course(q,school,course).param("quiz",quiz);
    }
    private List<String> choiceList(ResultSet row) throws SQLException {
        try { return json.readValue(row.getString("choices"),new TypeReference<List<String>>() {}); }
        catch(JsonProcessingException failed) { throw new SQLException("Stored quiz choice format invalid",failed); }
    }
    private String serialize(Object value) {
        try { return json.writeValueAsString(value); }
        catch(JsonProcessingException failed) { throw new IllegalStateException("Quiz data serialization failed",failed); }
    }
    private static String plain(String raw) {
        if(raw.codePoints().anyMatch(Character::isISOControl)||raw.strip().isEmpty()) throw badRequest();
        return raw.strip();
    }
    private void audit(String actor,UUID school,UUID id,UUID target,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,occurred_at)
            values(:audit,:school,:actor,:action,:id,:target,clock_timestamp())
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action",action).param("id",id).param("target",target).update();
    }
    private static ResponseStatusException forbidden() { return new ResponseStatusException(HttpStatus.FORBIDDEN); }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
    private static ResponseStatusException badRequest() { return new ResponseStatusException(HttpStatus.BAD_REQUEST); }
    private static ResponseStatusException conflict() { return new ResponseStatusException(HttpStatus.CONFLICT); }
}
