package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.util.Arrays;
import java.util.IllformedLocaleException;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Collectors;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.dao.DuplicateKeyException;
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
@RequestMapping("/api/v1/platform")
class PlatformSchools {
    private final PlatformProvisioningService schools;
    PlatformSchools(PlatformProvisioningService schools) { this.schools=schools; }

    @GetMapping("/access")
    Map<String,Boolean> access(@AuthenticationPrincipal Jwt jwt) {
        schools.requireOperator(jwt);
        return Map.of("canProvision",true);
    }

    @PostMapping("/schools")
    ResponseEntity<ProvisionedSchool> create(@AuthenticationPrincipal Jwt jwt,@Valid @RequestBody ProvisionSchool body) {
        try {
            return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore()).body(schools.provision(jwt,body));
        } catch(DuplicateKeyException ignored) {
            throw new ResponseStatusException(HttpStatus.CONFLICT,"School slug already in use");
        }
    }

    @PostMapping("/schools/{school}/owner-invites/rotate")
    ResponseEntity<IssuedInvite> rotate(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @Valid @RequestBody InviteRecipient body) {
        return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore())
            .body(schools.rotate(jwt,school,body.email()));
    }
}

record ProvisionSchool(@NotBlank @Pattern(regexp="^[a-z0-9]+(-[a-z0-9]+)*$") @Size(max=63) String slug,
                       @NotBlank @Size(max=160) String displayName,
                       @NotBlank @Pattern(regexp="^#[0-9a-fA-F]{6}$") String brandColor,
                       @NotBlank @Size(max=64) String timezone,
                       @NotBlank @Size(max=35) String locale,
                       @NotBlank @Email @Size(max=254) String ownerEmail) {
    @Override public String toString() { return "ProvisionSchool[slug="+slug+", ownerEmail=REDACTED]"; }
}
record ExistingBootstrap(UUID id,UUID bootstrapOwnerRoleId,OffsetDateTime redeemedAt) {}
record ProvisionedSchool(UUID id,String slug,String displayName,boolean publicEnabled,IssuedInvite ownerInvitation) {}

@Service
class PlatformProvisioningService {
    private static final java.util.List<String> SCHOOL_OWNER_PERMISSIONS=java.util.List.of(
        "students.read","students.create","students.update","students.guardians.manage","schools.brand.configure",
        "schools.roles.manage","schools.modules.manage","academics.read","academics.manage","academics.class-staff.manage",
        "attendance.read","attendance.manage","admissions.read","admissions.configure","admissions.intake","admissions.transition",
        "admissions.decide","admissions.enroll","admissions.documents.manage","fees.read","fees.manage","fees.issue");
    private final JdbcClient db;
    private final SchoolService schools;
    private final SchoolInvitationService invitations;
    private final Set<String> operators;

    PlatformProvisioningService(JdbcClient db,SchoolService schools,SchoolInvitationService invitations,
            @Value("${EDU_PLATFORM_PROVISIONER_SUBJECTS:}") String operatorList) {
        this.db=db; this.schools=schools; this.invitations=invitations;
        this.operators=Arrays.stream(operatorList.split(",")).map(String::strip).filter(s->!s.isEmpty())
            .collect(Collectors.toUnmodifiableSet());
    }

    @Transactional
    ProvisionedSchool provision(Jwt jwt,ProvisionSchool body) {
        String actor=requireOperator(jwt);
        if (!ZoneId.getAvailableZoneIds().contains(body.timezone())) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        String locale;
        try {
            var configured=new Locale.Builder().setLanguageTag(body.locale()).build();
            if (configured.getLanguage().isEmpty()) throw new IllformedLocaleException();
            locale=configured.toLanguageTag();
        } catch(IllformedLocaleException error) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        }
        UUID school=UUID.randomUUID(), role=UUID.randomUUID();
        schools.scope(school);
        db.sql("select set_config('eduverse.platform_school_id',:school,true)").param("school",school.toString())
            .query(String.class).single();
        db.sql("select set_config('eduverse.platform_owner_role',:role,true)").param("role",role.toString())
            .query(String.class).single();
        db.sql("""
            insert into school(id,slug,display_name,brand_color,timezone,locale)
            values(:id,:slug,:name,:color,:zone,:locale)
            """).param("id",school).param("slug",body.slug()).param("name",body.displayName().strip())
            .param("color",body.brandColor().toUpperCase(Locale.ROOT)).param("zone",body.timezone())
            .param("locale",locale).update();
        db.sql("insert into school_role(school_id,id,label) values(:school,:role,'School owner')")
            .param("school",school).param("role",role).update();
        for(String permission:SCHOOL_OWNER_PERMISSIONS) {
            db.sql("insert into role_permission(school_id,role_id,permission) values(:school,:role,:permission)")
                .param("school",school).param("role",role).param("permission",permission).update();
        }
        IssuedInvite invite=invitations.issueInitialOwner(actor,school,role,body.ownerEmail());
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,'platform.school.provisioned',:school,:role)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor).param("role",role).update();
        return new ProvisionedSchool(school,body.slug(),body.displayName().strip(),false,invite);
    }

    String requireOperator(Jwt jwt) {
        String actor=SchoolDirectory.subject(jwt);
        Object realm=jwt.getClaim("realm_access");
        boolean trustedRole=realm instanceof Map<?,?> map && map.get("roles") instanceof java.util.Collection<?> roles
            && roles.contains("eduverse-platform-admin");
        if (!operators.contains(actor) || !trustedRole) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        return actor;
    }

    @Transactional
    IssuedInvite rotate(Jwt jwt,UUID school,String email) {
        String actor=requireOperator(jwt);
        schools.scope(school);
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as bootstrap_lock")
            .param("key","eduverse:platform-owner:"+school).query(Integer.class).single();
        var bootstrap=db.sql("""
            select i.id,i.bootstrap_owner_role_id,i.redeemed_at from school_member_invite i
            join school s on s.id=i.school_id and s.active
            where i.school_id=:school and i.bootstrap_owner_role_id is not null and i.revoked_at is null
            for update of i
            """).param("school",school).query(ExistingBootstrap.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        if (bootstrap.redeemedAt()!=null) throw new ResponseStatusException(HttpStatus.CONFLICT,"Initial owner has already joined");
        boolean assigned=db.sql("""
            select exists(select 1 from membership_role where school_id=:school and role_id=:role)
            """).param("school",school).param("role",bootstrap.bootstrapOwnerRoleId()).query(Boolean.class).single();
        if (assigned) throw new ResponseStatusException(HttpStatus.CONFLICT);
        db.sql("""
            update school_member_invite set revoked_at=now() where school_id=:school and id=:invite
            """).param("school",school).param("invite",bootstrap.id()).update();
        var next=invitations.issueInitialOwner(actor,school,bootstrap.bootstrapOwnerRoleId(),email);
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:id,:school,:actor,'platform.owner-invite.rotated',:prior,:next)
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("prior",bootstrap.id()).param("next",next.id()).update();
        return next;
    }
}
