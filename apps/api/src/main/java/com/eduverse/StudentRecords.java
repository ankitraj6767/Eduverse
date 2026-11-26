package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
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
@RequestMapping("/api/v1/schools/{school}/students/{student}")
class StudentRecords {
    private final StudentRecordService students;
    StudentRecords(StudentRecordService students) { this.students=students; }

    @GetMapping
    StudentRecord record(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student) {
        return students.record(SchoolDirectory.subject(jwt),school,student);
    }

    @PutMapping
    StudentRecord revise(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student,
            @Valid @RequestBody StudentRevision body) {
        return students.revise(SchoolDirectory.subject(jwt),school,student,body);
    }
}

record StudentRecord(UUID id,String studentNumber,String displayName,long revision) {}
record StudentRevision(@NotBlank @Size(max=160) String displayName,
                       @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}

@Service
class StudentRecordService {
    private final JdbcClient db;
    private final SchoolService schools;

    StudentRecordService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    StudentRecord record(String actor,UUID school,UUID student) {
        schools.require(actor,school,"students.read");
        schools.scope(school);
        return find(school,student);
    }

    @Transactional
    StudentRecord revise(String actor,UUID school,UUID student,StudentRevision body) {
        schools.require(actor,school,"students.read");
        schools.require(actor,school,"students.update");
        schools.scope(school);
        var result=db.sql("""
            update student set display_name=:name,revision=revision+1
            where school_id=:school and id=:student and revision=:expected
            returning id,student_number,display_name,revision
            """).param("school",school).param("student",student).param("name",body.displayName().strip())
            .param("expected",body.expectedRevision()).query(StudentRecord.class).optional();
        if (result.isEmpty()) {
            find(school,student);
            throw new ResponseStatusException(HttpStatus.CONFLICT,"Student record changed; reload before saving");
        }
        var updated=result.get();
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,student_record_revision)
            values(:id,:school,:actor,'student.record.revised',:student,:revision)
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("student",student).param("revision",updated.revision()).update();
        return updated;
    }

    private StudentRecord find(UUID school,UUID student) {
        return db.sql("""
            select id,student_number,display_name,revision from student where school_id=:school and id=:student
            """).param("school",school).param("student",student).query(StudentRecord.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }
}
