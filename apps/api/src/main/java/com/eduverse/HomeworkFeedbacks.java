package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import java.io.IOException;
import java.time.OffsetDateTime;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}")
class HomeworkFeedbacks {
    private static final String STAFF="/academic-years/{year}/classes/{cls}/homework/{id}/submissions/{student}/feedback";
    private final HomeworkFeedbackService feedback;
    HomeworkFeedbacks(HomeworkFeedbackService feedback) { this.feedback=feedback; }

    @GetMapping("/my-student-homework/{id}/feedback")
    HomeworkFeedback mine(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id) {
        return feedback.mine(SchoolDirectory.subject(jwt),school,id);
    }
    @GetMapping(STAFF)
    HomeworkFeedback read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
            @PathVariable UUID cls,@PathVariable UUID id,@PathVariable UUID student) {
        return feedback.read(SchoolDirectory.subject(jwt),school,year,cls,id,student);
    }
    @PutMapping(STAFF)
    HomeworkFeedback grade(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
            @PathVariable UUID cls,@PathVariable UUID id,@PathVariable UUID student,@Valid @RequestBody GradeHomework body) {
        return feedback.grade(SchoolDirectory.subject(jwt),school,year,cls,id,student,body);
    }
    @PutMapping(STAFF+"/publication")
    HomeworkFeedback publish(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
            @PathVariable UUID cls,@PathVariable UUID id,@PathVariable UUID student,@Valid @RequestBody ReleaseFeedback body) {
        return feedback.publish(SchoolDirectory.subject(jwt),school,year,cls,id,student,body);
    }
}

record HomeworkFeedback(long submissionRevision,int score,int maxScore,String comment,boolean published,long revision,OffsetDateTime gradedAt) {}
record GradeHomework(@NotNull @Min(1) @Max(9007199254740991L) Long submissionRevision,
                     @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision,
                     @JsonDeserialize(using=HomeworkWholePointsToken.class) @NotNull @Min(0) @Max(1000) Integer score,
                     @JsonDeserialize(using=HomeworkWholePointsToken.class) @NotNull @Min(1) @Max(1000) Integer maxScore,@NotNull @Size(max=2000) String comment) {}
record ReleaseFeedback(@NotNull Boolean published,@NotNull @Min(1) @Max(9007199254740990L) Long expectedRevision) {}

final class HomeworkWholePointsToken extends JsonDeserializer<Integer> {
    @Override public Integer deserialize(JsonParser parser,DeserializationContext context)throws IOException {
        if(!parser.hasToken(JsonToken.VALUE_NUMBER_INT))
            return context.reportInputMismatch(Integer.class,"Expected whole homework points");
        return parser.getIntValue();
    }
}

@Service
class HomeworkFeedbackService {
    private static final String COLUMNS="submission_revision,score,max_score,comment,published,revision,graded_at";
    private final JdbcClient db;
    private final SchoolService schools;
    private final HomeworkService homework;
    HomeworkFeedbackService(JdbcClient db,SchoolService schools,HomeworkService homework) {
        this.db=db; this.schools=schools; this.homework=homework;
    }

    @Transactional
    HomeworkFeedback mine(String actor,UUID school,UUID id) {
        schools.scope(school);
        return db.sql("""
            select f.submission_revision,f.score,f.max_score,f.comment,f.published,f.revision,f.graded_at
            from homework_feedback f join homework_submission w
                on w.school_id=f.school_id and w.homework_id=f.homework_id and w.student_id=f.student_id
                    and w.revision=f.submission_revision
            join class_homework h on h.school_id=f.school_id and h.id=f.homework_id and h.published
            join student_account a on a.school_id=f.school_id and a.student_id=f.student_id and a.revoked_at is null
            join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
            join school s on s.id=f.school_id and s.active
            join student_placement p on p.school_id=h.school_id and p.student_id=f.student_id
                and p.year_id=h.year_id and p.class_id=h.class_id
            where f.school_id=:school and f.homework_id=:id and f.published and a.subject=:subject
            """).param("school",school).param("id",id).param("subject",actor).query(HomeworkFeedback.class)
            .optional().orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    @Transactional
    HomeworkFeedback read(String actor,UUID school,UUID year,UUID cls,UUID id,UUID student) {
        allow(actor,school,year,cls,false);
        submission(school,year,cls,id,student,false);
        return view(school,id,student);
    }

    @Transactional
    HomeworkFeedback grade(String actor,UUID school,UUID year,UUID cls,UUID id,UUID student,GradeHomework body) {
        allow(actor,school,year,cls,true);
        long current=submission(school,year,cls,id,student,true);
        if(current!=body.submissionRevision()) throw new ResponseStatusException(HttpStatus.CONFLICT);
        if(body.score()>body.maxScore()) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        // Stamp the grade statement, which starts after reading the locked submission revision.
        // Transaction time can precede that submission's timestamp even when the grade is current.
        var statement=body.expectedRevision()==0 ? """
            insert into homework_feedback(school_id,homework_id,student_id,submission_revision,score,max_score,comment,graded_at)
            values(:school,:id,:student,:submission,:score,:max,:comment,statement_timestamp()) on conflict do nothing
            """ : """
            update homework_feedback set submission_revision=:submission,score=:score,max_score=:max,comment=:comment,
                published=false,revision=revision+1,graded_at=statement_timestamp()
            where school_id=:school and homework_id=:id and student_id=:student and revision=:expected
            """;
        var query=key(statement,school,id,student).param("submission",current).param("score",body.score())
            .param("max",body.maxScore()).param("comment",body.comment().strip());
        if(body.expectedRevision()!=0) query.param("expected",body.expectedRevision());
        if(query.update()==0) throw new ResponseStatusException(HttpStatus.CONFLICT);
        audit(actor,school,id,student,"academic.homework.feedback-saved");
        return view(school,id,student);
    }

    @Transactional
    HomeworkFeedback publish(String actor,UUID school,UUID year,UUID cls,UUID id,UUID student,ReleaseFeedback body) {
        allow(actor,school,year,cls,true);
        long current=submission(school,year,cls,id,student,true);
        int changed=key("""
            update homework_feedback set published=:published,revision=revision+1
            where school_id=:school and homework_id=:id and student_id=:student and revision=:expected
                and (:withdrawing or submission_revision=:submission)
            """,school,id,student).param("published",body.published()).param("expected",body.expectedRevision())
            .param("withdrawing",!body.published()).param("submission",current).update();
        if(changed==0) {
            view(school,id,student);
            throw new ResponseStatusException(HttpStatus.CONFLICT);
        }
        audit(actor,school,id,student,body.published()?"academic.homework.feedback-published":"academic.homework.feedback-withdrawn");
        return view(school,id,student);
    }

    private void allow(String actor,UUID school,UUID year,UUID cls,boolean write) {
        schools.require(actor,school,"academics.submissions.read");
        if(write) schools.require(actor,school,"academics.submissions.grade");
        homework.access(actor,school,year,cls,false);
    }

    private long submission(UUID school,UUID year,UUID cls,UUID id,UUID student,boolean lock) {
        return key("""
            select w.revision from homework_submission w join class_homework h on h.school_id=w.school_id and h.id=w.homework_id
            join student_placement p on p.school_id=h.school_id and p.year_id=h.year_id and p.class_id=h.class_id
                and p.student_id=w.student_id
            where w.school_id=:school and w.homework_id=:id and w.student_id=:student and h.year_id=:year and h.class_id=:class
            """+(lock?" for share of w":""),school,id,student).param("year",year).param("class",cls).query(Long.class)
            .optional().orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    private HomeworkFeedback view(UUID school,UUID id,UUID student) {
        return key("select "+COLUMNS+" from homework_feedback where school_id=:school and homework_id=:id and student_id=:student",
            school,id,student).query(HomeworkFeedback.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    private JdbcClient.StatementSpec key(String query,UUID school,UUID id,UUID student) {
        return db.sql(query).param("school",school).param("id",id).param("student",student);
    }

    private void audit(String actor,UUID school,UUID id,UUID student,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,:action,:id,:student)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action",action).param("id",id).param("student",student).update();
    }
}
