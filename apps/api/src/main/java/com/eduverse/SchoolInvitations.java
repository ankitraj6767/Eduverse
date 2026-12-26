package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.SecureRandom;
import java.time.OffsetDateTime;
import java.util.Base64;
import java.util.HexFormat;
import java.util.Locale;
import java.util.UUID;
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
@RequestMapping("/api/v1/schools/{school}/member-invites")
class SchoolInvitations {
    private final SchoolInvitationService invites;
    SchoolInvitations(SchoolInvitationService invites) { this.invites=invites; }

    @PostMapping
    ResponseEntity<IssuedInvite> issue(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @Valid @RequestBody InviteRecipient body) {
        var issued=invites.issue(SchoolDirectory.subject(jwt),school,body.email());
        return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore()).body(issued);
    }

    @DeleteMapping("/{invite}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    void revoke(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID invite) {
        invites.revoke(SchoolDirectory.subject(jwt),school,invite);
    }

    @PostMapping("/redeem")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    void redeem(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@Valid @RequestBody RedeemInvite body) {
        String actor=SchoolDirectory.subject(jwt);
        Object claim=jwt.getClaim("email");
        String email=claim instanceof String value ? value : null;
        if (!Boolean.TRUE.equals(jwt.getClaim("email_verified")) || email==null || email.length()>254) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN,"A verified account email is required");
        }
        invites.redeem(actor,school,email,body.token());
    }
}

record InviteRecipient(@NotBlank @Email @Size(max=254) String email) {
    @Override public String toString() { return "InviteRecipient[email=REDACTED]"; }
}
record RedeemInvite(@NotBlank @Pattern(regexp="[A-Za-z0-9_-]{43}") String token) {
    @Override public String toString() { return "RedeemInvite[token=REDACTED]"; }
}
record EnrollmentInvite(UUID id,UUID guardianStudentId,UUID bootstrapOwnerRoleId,UUID studentAccountStudentId) {}
record IssuedInvite(UUID id,OffsetDateTime expiresAt,String token) {
    @Override public String toString() { return "IssuedInvite[id="+id+", expiresAt="+expiresAt+", token=REDACTED]"; }
}

@Service
class SchoolInvitationService {
    private static final SecureRandom RANDOM=new SecureRandom();
    private final JdbcClient db;
    private final SchoolService schools;

    SchoolInvitationService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    IssuedInvite issue(String actor,UUID school,String email) {
        schools.require(actor,school,"schools.roles.manage");
        var issued=create(actor,school,email,null,null,null);
        // A write or audit may wait after the initial permission check.
        // Reprove ordinary member-invite authority before returning the code.
        schools.require(actor,school,"schools.roles.manage");
        return issued;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    IssuedInvite issueGuardian(String actor,UUID school,UUID student,String email) {
        requireScopedManager(actor,school,student,"students.guardians.manage");
        var issued=create(actor,school,email,student,null,null);
        requireScopedManager(actor,school,student,"students.guardians.manage");
        return issued;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    IssuedInvite issueStudentAccount(String actor,UUID school,UUID student,String email) {
        requireScopedManager(actor,school,student,"students.accounts.manage");
        var issued=create(actor,school,email,null,null,student);
        requireScopedManager(actor,school,student,"students.accounts.manage");
        return issued;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    void revokeStudentInvite(String actor,UUID school,UUID student,UUID id) {
        requireScopedManager(actor,school,student,"students.accounts.manage");
        int changed=db.sql("""
            update school_member_invite set revoked_at=now()
            where school_id=:school and id=:id and student_account_student_id=:student
              and revoked_at is null and redeemed_at is null and expires_at>now()
            """).param("school",school).param("id",id).param("student",student).update();
        if(changed==0) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        audit(actor,school,id,"school.student-account.invite-revoked",null);
        requireScopedManager(actor,school,student,"students.accounts.manage");
    }

    private record ScopedInviteAuthority(boolean permitted,boolean targetExists){}
    private void requireScopedManager(String actor,UUID school,UUID student,String exactPermission) {
        schools.scope(school);
        // Fresh single observation of the existing two effective grants and
        // exact school-local target. Reuse the tenant scope and the existing
        // typed invite DML; do not acquire any new role locks after a wait.
        var current=db.sql("""
            select exists(
                select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active and (
                    select count(distinct rp.permission) from membership_role mr
                    join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    where mr.school_id=m.school_id and mr.subject=m.subject
                        and rp.permission in ('students.read',:permission)
                        and not exists (
                            select 1 from school_module_catalog mod
                            left join school_module_setting pref on pref.school_id=m.school_id and pref.module_key=mod.module_key
                            where mod.module_key=split_part(rp.permission,'.',1) and not coalesce(pref.enabled,mod.default_enabled)
                        )
                )=2
            ) permitted,exists(select 1 from student where school_id=:school and id=:student) target_exists
            """).param("school",school).param("actor",actor).param("student",student).param("permission",exactPermission)
            .query(ScopedInviteAuthority.class).single();
        if(!current.permitted())throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(!current.targetExists())throw new ResponseStatusException(HttpStatus.NOT_FOUND);
    }

    IssuedInvite issueInitialOwner(String actor,UUID school,UUID role,String email) {
        return create(actor,school,email,null,role,null);
    }

    IssuedInvite issueReviewedInitialOwner(String actor,UUID school,UUID role,String email,UUID id) {
        return createWithId(actor,school,email,null,role,null,id);
    }

    private IssuedInvite create(String actor,UUID school,String email,UUID guardianStudent,UUID ownerRole,UUID studentAccount) {
        return createWithId(actor,school,email,guardianStudent,ownerRole,studentAccount,UUID.randomUUID());
    }

    private IssuedInvite createWithId(String actor,UUID school,String email,UUID guardianStudent,UUID ownerRole,UUID studentAccount,UUID invite) {
        schools.scope(school);
        String recipient=normalizedEmail(email);
        byte[] bytes=new byte[32];
        RANDOM.nextBytes(bytes);
        String token=Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
        OffsetDateTime expiry=db.sql("""
            insert into school_member_invite(school_id,id,email,token_hash,guardian_student_id,bootstrap_owner_role_id,student_account_student_id)
            values(:school,:id,:email,:hash,:guardian,:owner,:student_account) returning expires_at
            """).param("school",school).param("id",invite).param("email",recipient).param("hash",digest(token))
            .param("guardian",guardianStudent).param("owner",ownerRole).param("student_account",studentAccount).query(OffsetDateTime.class).single();
        audit(actor,school,invite,ownerRole!=null?"platform.owner-invite.issued":
            studentAccount!=null?"school.student-account.invite-issued":
            guardianStudent==null?"school.invite.issued":"school.guardian-invite.issued",null);
        return new IssuedInvite(invite,expiry,token);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    void revoke(String actor,UUID school,UUID invite) {
        schools.require(actor,school,"schools.roles.manage");
        revoke(actor,school,invite,null);
        // A waiting update/audit must not survive a lost current grant.
        schools.require(actor,school,"schools.roles.manage");
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    void revokeGuardian(String actor,UUID school,UUID student,UUID invite) {
        requireScopedManager(actor,school,student,"students.guardians.manage");
        revoke(actor,school,invite,student);
        requireScopedManager(actor,school,student,"students.guardians.manage");
    }

    private void revoke(String actor,UUID school,UUID invite,UUID student) {
        schools.scope(school);
        var sql="""
            update school_member_invite set revoked_at=now()
            where school_id=:school and id=:id and bootstrap_owner_role_id is null and student_account_student_id is null
                and revoked_at is null and redeemed_at is null and expires_at>now()
            """;
        var query=db.sql(sql+(student==null?" and guardian_student_id is null":" and guardian_student_id=:student"))
            .param("school",school).param("id",invite);
        if (student!=null) query.param("student",student);
        if (query.update()==0) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        audit(actor,school,invite,student==null?"school.invite.revoked":"school.guardian-invite.revoked",null);
    }

    @Transactional
    void redeem(String subject,UUID school,String email,String token) {
        schools.scope(school);
        EnrollmentInvite invitation=db.sql("""
            update school_member_invite i set redeemed_at=now(), redeemed_subject=:subject
            where i.school_id=:school and i.token_hash=:hash and i.email=:email
                  and i.expires_at>now() and i.redeemed_at is null and i.revoked_at is null
                  and exists (select 1 from school where id=:school and active)
            returning i.id,i.guardian_student_id,i.bootstrap_owner_role_id,i.student_account_student_id
            """).param("school",school).param("hash",digest(token)).param("email",normalizedEmail(email)).param("subject",subject)
            .query(EnrollmentInvite.class).optional().orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        db.sql("select set_config('eduverse.enrollment_subject',:subject,true)")
            .param("subject",subject).query(String.class).single();
        int inserted=db.sql("""
            insert into school_membership(school_id,subject,active)
            values(:school,:subject,true) on conflict do nothing
            """).param("school",school).param("subject",subject).update();
        if (inserted==0) {
            boolean active=db.sql("select active from school_membership where school_id=:school and subject=:subject")
                .param("school",school).param("subject",subject).query(Boolean.class).single();
            if (!active) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        }
        if (invitation.bootstrapOwnerRoleId()!=null) grantInitialOwner(subject,school,invitation);
        if (invitation.guardianStudentId()!=null) linkGuardian(subject,school,invitation.guardianStudentId());
        if (invitation.studentAccountStudentId()!=null) linkStudent(subject,school,invitation.studentAccountStudentId());
        audit(subject,school,invitation.id(),"school.invite.redeemed",subject);
        // The guardian relationship lock, FK checks and either audit may wait
        // after the initial active-school/membership checks. Reprove only this
        // typed redemption's current authority before its transaction commits.
        // The owner branch below has a distinct exact bootstrap proof.
        if(invitation.guardianStudentId()!=null) requireCurrentGuardianRedemption(subject,school,invitation);
        // The initial owner claim may also wait after consuming its code.
        // Reprove its exact existing bootstrap authority after both audits,
        // without changing token eligibility, the role set or any other kind.
        if(invitation.bootstrapOwnerRoleId()!=null) requireCurrentOwnerRedemption(subject,school,invitation);
    }

    private record OwnerRedemptionAuthority(boolean available,boolean activeMembership,boolean assigned){}
    private void requireCurrentOwnerRedemption(String subject,UUID school,EnrollmentInvite invitation) {
        var current=db.sql("""
            select exists(
                select 1 from school_member_invite i join school s on s.id=i.school_id and s.active
                where i.school_id=:school and i.id=:invite and i.bootstrap_owner_role_id=:role
                    and i.redeemed_subject=:subject and i.redeemed_at is not null and i.revoked_at is null
            ) available,exists(
                select 1 from school_membership where school_id=:school and subject=:subject and active
            ) active_membership,exists(
                select 1 from membership_role where school_id=:school and subject=:subject and role_id=:role
            ) assigned
            """).param("school",school).param("invite",invitation.id())
            .param("role",invitation.bootstrapOwnerRoleId()).param("subject",subject)
            .query(OwnerRedemptionAuthority.class).single();
        if(!current.available())throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        if(!current.activeMembership())throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(!current.assigned())throw new ResponseStatusException(HttpStatus.NOT_FOUND);
    }

    private void requireCurrentGuardianRedemption(String subject,UUID school,EnrollmentInvite invitation) {
        boolean current=db.sql("""
            select exists(
                select 1 from school_membership m
                join school s on s.id=m.school_id and s.active
                join guardian_relationship g on g.school_id=m.school_id and g.subject=m.subject
                    and g.revoked_at is null
                join school_member_invite i on i.school_id=g.school_id and i.guardian_student_id=g.student_id
                    and i.redeemed_subject=g.subject and i.redeemed_at is not null and i.revoked_at is null
                where m.school_id=:school and m.subject=:subject and m.active
                    and g.student_id=:student and i.id=:invite
            )
            """).param("school",school).param("subject",subject)
            .param("student",invitation.guardianStudentId()).param("invite",invitation.id())
            .query(Boolean.class).single();
        if(!current)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    private void grantInitialOwner(String subject,UUID school,EnrollmentInvite invite) {
        db.sql("select set_config('eduverse.enrollment_invite_id',:id,true)").param("id",invite.id().toString())
            .query(String.class).single();
        db.sql("""
            insert into membership_role(school_id,subject,role_id) values(:school,:subject,:role)
            """).param("school",school).param("subject",subject).param("role",invite.bootstrapOwnerRoleId()).update();
        audit(subject,school,invite.bootstrapOwnerRoleId(),"platform.owner.bootstrap-redeemed",subject);
    }

    private void linkStudent(String subject,UUID school,UUID student) {
        StudentAccountService.lock(db,school,student);
        int added=db.sql("""
            insert into student_account(school_id,student_id,subject)
            values(:school,:student,:subject) on conflict do nothing
            """).param("school",school).param("student",student).param("subject",subject).update();
        if(added==0) {
            boolean same=db.sql("""
                select exists(select 1 from student_account where school_id=:school and student_id=:student
                    and subject=:subject and revoked_at is null)
                """).param("school",school).param("student",student).param("subject",subject).query(Boolean.class).single();
            if(!same) throw new ResponseStatusException(HttpStatus.CONFLICT);
        } else audit(subject,school,student,"school.student-account.linked",subject);
    }

    private void linkGuardian(String subject,UUID school,UUID student) {
        GuardianService.lock(db,school,student,subject);
        int added=db.sql("""
            insert into guardian_relationship(school_id,student_id,subject)
            values(:school,:student,:subject) on conflict do nothing
            """).param("school",school).param("student",student).param("subject",subject).update();
        if (added==0) {
            boolean stillAllowed=db.sql("""
                select revoked_at is null from guardian_relationship
                where school_id=:school and student_id=:student and subject=:subject
                """).param("school",school).param("student",student).param("subject",subject)
                .query(Boolean.class).single();
            if (!stillAllowed) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        } else {
            audit(subject,school,student,"school.guardian.linked",subject);
        }
    }

    private void audit(String actor,UUID school,UUID invite,String action,String target) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_subject)
            values(:id,:school,:actor,:action,:invite,:target)
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action",action).param("invite",invite).param("target",target).update();
    }

    private static String normalizedEmail(String email) {
        int index=email.lastIndexOf('@');
        if (index<=0 || index==email.length()-1) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return email.substring(0,index+1)+email.substring(index+1).toLowerCase(Locale.ROOT);
    }

    private static String digest(String token) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(token.getBytes(StandardCharsets.US_ASCII)));
        } catch (NoSuchAlgorithmException impossible) {
            throw new IllegalStateException("SHA-256 is required",impossible);
        }
    }
}
