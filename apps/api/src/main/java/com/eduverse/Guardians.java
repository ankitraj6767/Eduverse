package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.Size;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ProblemDetail;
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
class Guardians {
    private final GuardianService guardians;
    private final SchoolInvitationService invitations;
    Guardians(GuardianService guardians,SchoolInvitationService invitations) {
        this.guardians=guardians; this.invitations=invitations;
    }

    @GetMapping("/my-children")
    ResponseEntity<?> myChildren(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        try {
            return ResponseEntity.ok().cacheControl(CacheControl.noStore()).contentType(MediaType.APPLICATION_JSON)
                .body(guardians.children(SchoolDirectory.subject(jwt),school,limit,after));
        } catch(ResponseStatusException denied) {
            return ResponseEntity.status(denied.getStatusCode()).cacheControl(CacheControl.noStore())
                .contentType(MediaType.APPLICATION_PROBLEM_JSON).body(ProblemDetail.forStatus(denied.getStatusCode()));
        }
    }

    @PostMapping("/students/{student}/guardian-invites")
    ResponseEntity<IssuedInvite> invite(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID student,@Valid @RequestBody InviteRecipient body) {
        return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore())
            .body(invitations.issueGuardian(SchoolDirectory.subject(jwt),school,student,body.email()));
    }

    @DeleteMapping("/students/{student}/guardian-invites/{invite}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    void revokeInvite(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student,
            @PathVariable UUID invite) {
        invitations.revokeGuardian(SchoolDirectory.subject(jwt),school,student,invite);
    }

    @GetMapping("/students/{student}/guardians")
    List<GuardianLink> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,
            @RequestParam(defaultValue="") @Size(max=255) String after) {
        return guardians.forStudent(SchoolDirectory.subject(jwt),school,student,limit,after);
    }

    @DeleteMapping("/students/{student}/guardians")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    void revoke(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student,
            @Valid @RequestBody RoleMember body) {
        guardians.revoke(SchoolDirectory.subject(jwt),school,student,body.subject());
    }
}

record LinkedChild(UUID studentId,String displayName) {}
record GuardianLink(String subject,OffsetDateTime verifiedAt) {}

@Service
class GuardianService {
    private final JdbcClient db;
    private final SchoolService schools;
    GuardianService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    List<LinkedChild> children(String actor,UUID school,int limit,UUID after) {
        requireActiveMembership(actor,school);
        schools.scope(school);
        childPage(actor,school,limit,after);
        requireActiveMembership(actor,school);
        // The first page may have waited on the relationship or learner
        // relation with an older statement snapshot. Return only the same
        // bounded projection from a fresh statement, never its earlier rows.
        var current=childPage(actor,school,limit,after);
        requireActiveMembership(actor,school);
        return current;
    }

    private void requireActiveMembership(String actor,UUID school) {
        boolean active=db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:subject and m.active)
            """).param("school",school).param("subject",actor).query(Boolean.class).single();
        if (!active) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    private List<LinkedChild> childPage(String actor,UUID school,int limit,UUID after) {
        String sql="""
            select g.student_id,s.display_name
            from guardian_relationship g
            join student s on s.school_id=g.school_id and s.id=g.student_id
            join school_membership m on m.school_id=g.school_id and m.subject=g.subject and m.active
            join school sh on sh.id=g.school_id and sh.active
            where g.school_id=:school and g.subject=:subject and g.revoked_at is null
            """;
        var query=db.sql(sql+(after==null?"":" and g.student_id>:after")+" order by g.student_id limit :limit")
            .param("school",school).param("subject",actor).param("limit",limit);
        if (after!=null) query.param("after",after);
        return query.query(LinkedChild.class).list();
    }

    @Transactional
    List<GuardianLink> forStudent(String actor,UUID school,UUID student,int limit,String after) {
        authorize(actor,school,student);
        return db.sql("""
            select g.subject,g.verified_at from guardian_relationship g
            join school_membership m on m.school_id=g.school_id and m.subject=g.subject and m.active
            where g.school_id=:school and g.student_id=:student and g.revoked_at is null and g.subject>:after
            order by g.subject limit :limit
            """).param("school",school).param("student",student).param("after",after).param("limit",limit)
            .query(GuardianLink.class).list();
    }

    @Transactional
    void revoke(String actor,UUID school,UUID student,String subject) {
        authorize(actor,school,student);
        lock(db,school,student,subject);
        int changed=db.sql("""
            update guardian_relationship set revoked_at=now()
            where school_id=:school and student_id=:student and subject=:subject and revoked_at is null
            """).param("school",school).param("student",student).param("subject",subject).update();
        if (changed!=0) db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_subject)
            values(:id,:school,:actor,'school.guardian.revoked',:student,:subject)
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor).param("student",student)
            .param("subject",subject).update();
    }

    private void authorize(String actor,UUID school,UUID student) {
        schools.require(actor,school,"students.guardians.manage");
        schools.require(actor,school,"students.read");
        schools.scope(school);
        boolean exists=db.sql("select exists(select 1 from student where school_id=:school and id=:student)")
            .param("school",school).param("student",student).query(Boolean.class).single();
        if (!exists) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
    }

    static void lock(JdbcClient db,UUID school,UUID student,String subject) {
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as relationship_lock")
            .param("key","eduverse:guardian:"+school+":"+student+":"+subject).query(Integer.class).single();
    }
}
