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

    @GetMapping("/my-children/{student}")
    ResponseEntity<?> myChild(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student,
            @RequestParam org.springframework.util.MultiValueMap<String,String> query) {
        try {
            if(!query.isEmpty()) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
            return ResponseEntity.ok().cacheControl(CacheControl.noStore()).contentType(MediaType.APPLICATION_JSON)
                .body(guardians.child(SchoolDirectory.subject(jwt),school,student));
        } catch(ResponseStatusException unavailable) {
            return ResponseEntity.status(unavailable.getStatusCode()).cacheControl(CacheControl.noStore())
                .contentType(MediaType.APPLICATION_PROBLEM_JSON).body(ProblemDetail.forStatus(unavailable.getStatusCode()));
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
    ResponseEntity<List<GuardianLink>> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID student,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,
            @RequestParam(defaultValue="") @Size(max=255) String after) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).contentType(MediaType.APPLICATION_JSON)
            .body(guardians.forStudent(SchoolDirectory.subject(jwt),school,student,limit,after));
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

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    LinkedChild child(String actor,UUID school,UUID student) {
        requireActiveMembership(actor,school);
        schools.scope(school);
        childPoint(actor,school,student);
        // Discard any earlier observation before returning the fresh,
        // coherent active-membership and exact-relationship projection.
        var current=childPoint(actor,school,student);
        if(!current.active()) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(current.studentId()==null) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        return new LinkedChild(current.studentId(),current.displayName());
    }

    private record ChildPointObservation(boolean active,UUID studentId,String displayName){}
    private ChildPointObservation childPoint(String actor,UUID school,UUID student) {
        return db.sql("""
            with authority as materialized (
                select exists(select 1 from school_membership m join school sh on sh.id=m.school_id and sh.active
                    where m.school_id=:school and m.subject=:subject and m.active) as active
            ), child_point as materialized (
                select g.student_id,s.display_name
                from guardian_relationship g
                join student s on s.school_id=g.school_id and s.id=g.student_id
                cross join authority a
                where g.school_id=:school and g.subject=:subject and g.student_id=:student
                    and g.revoked_at is null and a.active
            )
            select a.active,p.student_id,p.display_name from authority a left join child_point p on true
            """).param("school",school).param("subject",actor).param("student",student)
            .query(ChildPointObservation.class).single();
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

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    List<GuardianLink> forStudent(String actor,UUID school,UUID student,int limit,String after) {
        beginRelationshipAccess(actor,school,student);
        // The first bounded observation may wait on the relationship
        // relation. Discard it and return only a fresh coherent statement:
        // grants, exact learner existence and projected page share one snapshot.
        relationshipPage(actor,school,student,limit,after);
        var current=relationshipPage(actor,school,student,limit,after);
        var basis=current.getFirst(); // sentinel even with no permitted target/page
        if(!basis.permitted()) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(!basis.targetExists()) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        return current.stream().filter(row->row.subject()!=null)
            .map(row->new GuardianLink(row.subject(),row.verifiedAt())).toList();
    }

    private record RelationshipPageObservation(boolean permitted,boolean targetExists,String subject,OffsetDateTime verifiedAt){}
    private List<RelationshipPageObservation> relationshipPage(String actor,UUID school,UUID student,int limit,String after) {
        return db.sql("with authority as materialized ("+CURRENT_AUTHORITY+"),"+"""
            page as materialized (
                select g.subject,g.verified_at from guardian_relationship g
                join school_membership m on m.school_id=g.school_id and m.subject=g.subject and m.active
                cross join authority a
                where g.school_id=:school and g.student_id=:student and g.revoked_at is null and g.subject>:after
                    and a.permitted and a.target_exists
                order by g.subject limit :limit
            )
            select a.permitted,a.target_exists,p.subject,p.verified_at
            from authority a left join page p on true order by p.subject
            """).param("actor",actor).param("school",school).param("student",student).param("after",after).param("limit",limit)
            .query(RelationshipPageObservation.class).list();
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    void revoke(String actor,UUID school,UUID student,String subject) {
        beginRelationshipAccess(actor,school,student);
        lock(db,school,student,subject);
        authorize(actor,school,student);
        int changed=db.sql("""
            update guardian_relationship set revoked_at=now()
            where school_id=:school and student_id=:student and subject=:subject and revoked_at is null
            """).param("school",school).param("student",student).param("subject",subject).update();
        // The exact update may wait. A no-op is also a private observation.
        authorize(actor,school,student);
        if (changed!=0) db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_subject)
            values(:id,:school,:actor,'school.guardian.revoked',:student,:subject)
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor).param("student",student)
            .param("subject",subject).update();
        // A later audit wait can lose either grant. Denial rolls back both
        // the relationship transition and its audit in the same transaction.
        authorize(actor,school,student);
    }

    private void beginRelationshipAccess(String actor,UUID school,UUID student) {
        // Preserve early grant denial before touching the tenant-local target.
        schools.require(actor,school,"students.guardians.manage");
        schools.require(actor,school,"students.read");
        schools.scope(school);
        // The first target statement may have waited with an older snapshot.
        currentAuthority(actor,school,student);
        authorize(actor,school,student);
    }

    private record RelationshipAuthority(boolean permitted,boolean targetExists){}
    // Same effective literal permissions and union across assigned roles
    // as SchoolService, in one current observation with the exact target.
    private static final String CURRENT_AUTHORITY="""
            select exists(
                select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active and (
                    select count(distinct rp.permission) from membership_role mr
                    join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    where mr.school_id=m.school_id and mr.subject=m.subject
                        and rp.permission in ('students.read','students.guardians.manage')
                        and not exists (
                            select 1 from school_module_catalog mod
                            left join school_module_setting pref on pref.school_id=m.school_id and pref.module_key=mod.module_key
                            where mod.module_key=split_part(rp.permission,'.',1) and not coalesce(pref.enabled,mod.default_enabled)
                        )
                )=2
            ) permitted,exists(select 1 from student where school_id=:school and id=:student) target_exists
            """;
    private RelationshipAuthority currentAuthority(String actor,UUID school,UUID student) {
        return db.sql(CURRENT_AUTHORITY).param("school",school).param("actor",actor).param("student",student)
            .query(RelationshipAuthority.class).single();
    }

    private void authorize(String actor,UUID school,UUID student) {
        var current=currentAuthority(actor,school,student);
        if (!current.permitted()) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if (!current.targetExists()) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
    }

    static void lock(JdbcClient db,UUID school,UUID student,String subject) {
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as relationship_lock")
            .param("key","eduverse:guardian:"+school+":"+student+":"+subject).query(Integer.class).single();
    }
}
