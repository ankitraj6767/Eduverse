package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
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
@RequestMapping("/api/v1/platform/schools")
class PlatformSchools {
    private final PlatformProvisioningService schools;
    PlatformSchools(PlatformProvisioningService schools) { this.schools=schools; }

    @PostMapping
    ResponseEntity<ProvisionedSchool> create(@AuthenticationPrincipal Jwt jwt,@Valid @RequestBody ProvisionSchool body) {
        try {
            return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore()).body(schools.provision(jwt,body));
        } catch(DuplicateKeyException ignored) {
            throw new ResponseStatusException(HttpStatus.CONFLICT,"School slug already in use");
        }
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
record ProvisionedSchool(UUID id,String slug,String displayName,boolean publicEnabled,IssuedInvite ownerInvitation) {}

@Service
class PlatformProvisioningService {
    private static final java.util.List<String> SCHOOL_OWNER_PERMISSIONS=java.util.List.of(
        "students.read","students.create","students.update","students.guardians.manage","schools.brand.configure",
        "schools.roles.manage","schools.modules.manage","academics.read","academics.manage","academics.class-staff.manage",
        "attendance.read","attendance.manage","admissions.read","admissions.configure","admissions.intake","admissions.transition",
        "admissions.decide","admissions.enroll");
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
        String actor=SchoolDirectory.subject(jwt);
        Object realm=jwt.getClaim("realm_access");
        boolean trustedRole=realm instanceof Map<?,?> map && map.get("roles") instanceof java.util.Collection<?> roles
            && roles.contains("eduverse-platform-admin");
        if (!operators.contains(actor) || !trustedRole) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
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
}
