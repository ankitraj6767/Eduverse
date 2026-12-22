package com.eduverse;

import jakarta.validation.Valid;
import jakarta.servlet.http.HttpServletRequest;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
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

    @GetMapping("/schools/{school}/owner-invites/{prior}/rotation-review")
    ResponseEntity<BootstrapRotationReview> reviewRotation(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String prior,HttpServletRequest request) {
        OwnerRotationInput.noQuery(request);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(schools.reviewRotation(jwt,OwnerRotationInput.id(school),OwnerRotationInput.id(prior)));
    }

    @PostMapping("/schools/{school}/owner-invites/{prior}/reviewed-rotation")
    ResponseEntity<IssuedInvite> reviewedRotation(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String prior,@Valid @RequestBody OwnerRotationInput body,HttpServletRequest request) {
        OwnerRotationInput.noQuery(request);
        try {
            return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore())
                .body(schools.reviewedRotate(jwt,OwnerRotationInput.id(school),OwnerRotationInput.id(prior),body));
        }catch(DuplicateKeyException collision){throw new ResponseStatusException(HttpStatus.CONFLICT);}
    }

    @GetMapping("/schools/{school}/owner-invites/{prior}/rotation-receipt/{operation}")
    ResponseEntity<BootstrapRotationReceipt> rotationReceipt(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String prior,@PathVariable String operation,HttpServletRequest request) {
        OwnerRotationInput.noQuery(request);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(schools.rotationReceipt(jwt,OwnerRotationInput.id(school),OwnerRotationInput.id(prior),OwnerRotationInput.id(operation)));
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
        String displayName=SchoolService.schoolDisplayName(body.displayName());
        UUID school=UUID.randomUUID(), role=UUID.randomUUID();
        schools.scope(school);
        db.sql("select set_config('eduverse.platform_school_id',:school,true)").param("school",school.toString())
            .query(String.class).single();
        db.sql("select set_config('eduverse.platform_owner_role',:role,true)").param("role",role.toString())
            .query(String.class).single();
        db.sql("""
            insert into school(id,slug,display_name,brand_color,timezone,locale)
            values(:id,:slug,:name,:color,:zone,:locale)
            """).param("id",school).param("slug",body.slug()).param("name",displayName)
            .param("color",body.brandColor().toUpperCase(Locale.ROOT)).param("zone",body.timezone())
            .param("locale",locale).update();
        db.sql("insert into school_role(school_id,id,label) values(:school,:role,'School owner')")
            .param("school",school).param("role",role).update();
        db.sql("""
            insert into role_permission(school_id,role_id,permission)
            select :school,:role,permission from permission_catalog
            """).param("school",school).param("role",role).update();
        IssuedInvite invite=invitations.issueInitialOwner(actor,school,role,body.ownerEmail());
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,'platform.school.provisioned',:school,:role)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor).param("role",role).update();
        return new ProvisionedSchool(school,body.slug(),displayName,false,invite);
    }

    String requireOperator(Jwt jwt) {
        String actor=SchoolDirectory.subject(jwt);
        Object realm=jwt.getClaim("realm_access");
        boolean trustedRole=realm instanceof Map<?,?> map && map.get("roles") instanceof java.util.Collection<?> roles
            && roles.contains("eduverse-platform-admin");
        if (!operators.contains(actor) || !trustedRole) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        return actor;
    }

    private static final String REVIEWED_ROTATION="platform.owner-invite.reviewed-rotation";

    @Transactional
    BootstrapRotationReview reviewRotation(Jwt jwt,UUID school,UUID prior) {
        String actor=reviewedActor(jwt);
        schools.scope(school);
        bootstrapLock(school);
        lockActiveSchool(school);
        exactBootstrap(school,prior,true);
        var row=exactBootstrap(school,prior,false);
        requireOperator(jwt);
        assertUnclaimed(school,row);
        return new BootstrapRotationReview(row.id(),row.expiresAt(),row.expired()?"EXPIRED":"PENDING");
    }

    @Transactional
    IssuedInvite reviewedRotate(Jwt jwt,UUID school,UUID prior,OwnerRotationInput input) {
        String actor=reviewedActor(jwt);
        schools.scope(school);
        bootstrapLock(school);
        lockActiveSchool(school);
        exactBootstrap(school,prior,true);
        var row=exactBootstrap(school,prior,false);
        assertUnclaimed(school,row);
        // Unlike legacy replacement, exact prior and observed expiry state
        // must still match the operator's reviewed selection.
        if(!row.expiresAt().toInstant().equals(input.expectedExpiresAt().toInstant())||
            !input.expectedState().equals(row.expired()?"EXPIRED":"PENDING"))throw rotationConflict();
        UUID dest=rotationId("destination",actor,school,prior,input.operationId());
        UUID marker=rotationId("audit",actor,school,prior,input.operationId());
        if(exactAudit(school,marker).isPresent()||inviteExists(school,dest))throw rotationConflict();
        requireOperator(jwt);
        int changed=db.sql("""
            with tick as materialized(select clock_timestamp() as now_at)
            update school_member_invite i set revoked_at=tick.now_at from tick
            where i.school_id=:school and i.id=:prior and i.bootstrap_owner_role_id=:role
                and i.revoked_at is null and i.redeemed_at is null and i.expires_at=:expiry
                and (i.expires_at<=tick.now_at)=:expired
            """).param("school",school).param("prior",prior).param("role",row.bootstrapOwnerRoleId())
            .param("expiry",input.expectedExpiresAt()).param("expired",input.expectedState().equals("EXPIRED")).update();
        if(changed!=1)throw rotationConflict();
        var next=invitations.issueReviewedInitialOwner(actor,school,row.bootstrapOwnerRoleId(),input.email(),dest);
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:id,:school,:actor,:action,:prior,:next)
            """).param("id",marker).param("school",school).param("actor",actor).param("action",REVIEWED_ROTATION)
            .param("prior",prior).param("next",dest).update();
        // The existing platform authority is claim+static allowlist, not a
        // tenant role. Re-prove it and exact school/owner assignment after
        // all writes/possible FK waits. No old or new plaintext is persisted.
        requireOperator(jwt);
        lockActiveSchool(school);
        if(roleAssigned(school,row.bootstrapOwnerRoleId()))throw rotationConflict();
        return next;
    }

    @Transactional
    BootstrapRotationReceipt rotationReceipt(Jwt jwt,UUID school,UUID prior,UUID operation) {
        String actor=reviewedActor(jwt);
        schools.scope(school);
        bootstrapLock(school);
        lockActiveSchool(school);
        var old=exactBootstrap(school,prior,true);
        UUID dest=rotationId("destination",actor,school,prior,operation);
        UUID marker=rotationId("audit",actor,school,prior,operation);
        var event=exactAudit(school,marker);
        if(event.isEmpty()||!event.get().equals(REVIEWED_ROTATION)||old.revokedAt()==null||old.redeemedAt()!=null)
            throw rotationNotFound();
        exactBootstrap(school,dest,true);
        var next=exactBootstrap(school,dest,false);
        if(!next.bootstrapOwnerRoleId().equals(old.bootstrapOwnerRoleId()))throw rotationNotFound();
        requireOperator(jwt);
        String state=next.redeemedAt()!=null?"CLAIMED":next.revokedAt()!=null?"RETIRED":next.expired()?"EXPIRED":"PENDING";
        return new BootstrapRotationReceipt(prior,operation,dest,next.expiresAt(),state);
    }

    private String reviewedActor(Jwt jwt) {
        String actor=requireOperator(jwt);
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        return actor;
    }
    private void bootstrapLock(UUID school) {
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as bootstrap_lock")
            .param("key","eduverse:platform-owner:"+school).query(Integer.class).single();
    }
    private void lockActiveSchool(UUID school) {
        db.sql("select id from school where id=:school and active for share")
            .param("school",school).query(UUID.class).optional().orElseThrow(PlatformProvisioningService::rotationNotFound);
    }
    private BootstrapRotationRow exactBootstrap(UUID school,UUID id,boolean lock) {
        return db.sql("""
            select i.id,i.bootstrap_owner_role_id,i.redeemed_at,i.revoked_at,i.expires_at,
                i.expires_at<=clock_timestamp() as expired
            from school_member_invite i where i.school_id=:school and i.id=:id
                and i.bootstrap_owner_role_id is not null
            """+(lock?" for update of i":"")).param("school",school).param("id",id)
            .query(BootstrapRotationRow.class).optional().orElseThrow(PlatformProvisioningService::rotationNotFound);
    }
    private boolean roleAssigned(UUID school,UUID role){
        return db.sql("select exists(select 1 from membership_role where school_id=:school and role_id=:role)")
            .param("school",school).param("role",role).query(Boolean.class).single();
    }
    private void assertUnclaimed(UUID school,BootstrapRotationRow row){
        if(row.redeemedAt()!=null||row.revokedAt()!=null||roleAssigned(school,row.bootstrapOwnerRoleId()))
            throw rotationConflict();
    }
    private boolean inviteExists(UUID school,UUID id){
        return db.sql("select exists(select 1 from school_member_invite where school_id=:school and id=:id)")
            .param("school",school).param("id",id).query(Boolean.class).single();
    }
    private java.util.Optional<String> exactAudit(UUID school,UUID marker){
        return db.sql("select action from audit_event where school_id=:school and id=:id")
            .param("school",school).param("id",marker).query(String.class).optional();
    }
    static UUID rotationId(String kind,String actor,UUID school,UUID prior,UUID operation){
        try{
            // Length-prefix the actor, and use exact canonical UUIDs.
            byte[] raw=actor.getBytes(StandardCharsets.UTF_8);
            var digest=MessageDigest.getInstance("SHA-256");
            digest.update(("eduverse-owner-rotation-v1:"+kind+":"+school+":"+prior+":"+operation+":").getBytes(StandardCharsets.US_ASCII));
            digest.update(ByteBuffer.allocate(4).putInt(raw.length).array());digest.update(raw);
            byte[] bytes=digest.digest();bytes[6]=(byte)((bytes[6]&15)|128);bytes[8]=(byte)((bytes[8]&63)|128);
            var buffer=ByteBuffer.wrap(bytes);
            return new UUID(buffer.getLong(),buffer.getLong());
        }catch(java.security.NoSuchAlgorithmException impossible){throw new IllegalStateException(impossible);}
    }
    private static ResponseStatusException rotationConflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
    private static ResponseStatusException rotationNotFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}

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
