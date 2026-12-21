package com.eduverse;

import jakarta.validation.Valid;
import java.time.OffsetDateTime;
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
class StudentAccounts {
    private final StudentAccountService accounts;
    private final SchoolInvitationService invites;
    StudentAccounts(StudentAccountService accounts,SchoolInvitationService invites) { this.accounts=accounts; this.invites=invites; }

    @GetMapping("/my-student")
    ResponseEntity<MyStudent> me(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(accounts.me(SchoolDirectory.subject(jwt),school));
    }

    @PostMapping("/students/{student}/account-invites")
    ResponseEntity<IssuedInvite> invite(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student,
            @Valid @RequestBody InviteRecipient body) {
        return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore())
            .body(invites.issueStudentAccount(SchoolDirectory.subject(jwt),school,student,body.email()));
    }

    @DeleteMapping("/students/{student}/account-invites/{invite}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    void revokeInvite(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student,@PathVariable UUID invite) {
        invites.revokeStudentInvite(SchoolDirectory.subject(jwt),school,student,invite);
    }

    @GetMapping("/students/{student}/account")
    ResponseEntity<StudentAccountLink> account(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(accounts.get(SchoolDirectory.subject(jwt),school,student));
    }

    @DeleteMapping("/students/{student}/account")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    void revoke(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student) {
        accounts.revoke(SchoolDirectory.subject(jwt),school,student);
    }
}

record MyStudent(String displayName) {}
record StudentAccountLink(String subject,OffsetDateTime linkedAt,boolean active) {}

@Service
class StudentAccountService {
    private final JdbcClient db;
    private final SchoolService schools;
    StudentAccountService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    MyStudent me(String actor,UUID school) {
        schools.scope(school);
        return db.sql("""
            select s.display_name from student_account a
            join student s on s.school_id=a.school_id and s.id=a.student_id
            join school_membership m on m.school_id=a.school_id and m.subject=a.subject and m.active
            join school sh on sh.id=m.school_id and sh.active
            where a.school_id=:school and a.subject=:subject and a.revoked_at is null
            """).param("school",school).param("subject",actor).query(MyStudent.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    @Transactional
    StudentAccountLink get(String actor,UUID school,UUID student) {
        authority(actor,school,student);
        return db.sql("""
            select subject,linked_at,revoked_at is null as active from student_account
            where school_id=:school and student_id=:student
            """).param("school",school).param("student",student).query(StudentAccountLink.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    @Transactional
    void revoke(String actor,UUID school,UUID student) {
        authority(actor,school,student);
        lock(db,school,student);
        // A competing account transition can hold this lock across an authority change.
        authority(actor,school,student);
        int changed=db.sql("""
            update student_account set revoked_at=now()
            where school_id=:school and student_id=:student and revoked_at is null
            """).param("school",school).param("student",student).update();
        if(changed!=0) db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id)
            values(:id,:school,:actor,'school.student-account.revoked',:student)
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor).param("student",student).update();
    }

    static void lock(JdbcClient db,UUID school,UUID student) {
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as student_account_lock")
            .param("key","eduverse:student-account:"+school+":"+student).query(Integer.class).single();
    }

    private void authority(String actor,UUID school,UUID student) {
        schools.require(actor,school,"students.read");
        schools.require(actor,school,"students.accounts.manage");
        schools.scope(school);
        boolean exists=db.sql("select exists(select 1 from student where school_id=:school and id=:student)")
            .param("school",school).param("student",student).query(Boolean.class).single();
        if(!exists) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
    }
}
