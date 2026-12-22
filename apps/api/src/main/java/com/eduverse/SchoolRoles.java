package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import org.springframework.dao.DuplicateKeyException;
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
@RequestMapping("/api/v1/schools/{school}/roles")
class SchoolRoles {
    private final SchoolRoleService roles;
    SchoolRoles(SchoolRoleService roles) { this.roles=roles; }

    @GetMapping
    List<RoleRecord> list(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID school) {
        return roles.list(SchoolDirectory.subject(jwt),school);
    }

    @GetMapping("/{role}")
    ResponseEntity<RoleRecord> detail(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID role,
                                     HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(roles.detail(SchoolDirectory.subject(jwt),school,role));
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    RoleRecord create(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID school, @Valid @RequestBody NewRole body) {
        try {
            return roles.save(SchoolDirectory.subject(jwt),school,null,body.label(),body.permissions(),null);
        } catch (DuplicateKeyException ignored) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Role label already exists");
        }
    }

    @PutMapping("/{role}")
    RoleRecord revise(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID school, @PathVariable UUID role,
                      @Valid @RequestBody ReviseRole body) {
        try {
            return roles.save(SchoolDirectory.subject(jwt),school,role,body.label(),body.permissions(),body.expectedRevision());
        } catch (DuplicateKeyException ignored) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Role label already exists");
        }
    }
    @PutMapping("/{role}/members")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    void assign(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID role,
                @Valid @RequestBody RoleMember body) {
        roles.changeAssignment(SchoolDirectory.subject(jwt),school,role,body.subject(),true);
    }

    @DeleteMapping("/{role}/members")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    void unassign(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID role,
                  @Valid @RequestBody RoleMember body) {
        roles.changeAssignment(SchoolDirectory.subject(jwt),school,role,body.subject(),false);
    }

}

@RestController
@RequestMapping("/api/v1/schools/{school}/role-capabilities")
class SchoolRoleCapabilities {
    private final SchoolRoleService roles;
    SchoolRoleCapabilities(SchoolRoleService roles) { this.roles=roles; }

    @GetMapping
    List<RoleCapability> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return roles.capabilities(SchoolDirectory.subject(jwt),school);
    }
}

record RoleCapability(String key,String groupName,String label) {}

record RoleMember(@NotBlank @Size(max=255) String subject) {}
record RoleRecord(UUID id,String label,List<String> permissions,long revision) {}
record NewRole(@NotBlank @Size(max=100) String label,
               @NotNull @Size(max=32) List<@NotBlank @Size(max=80) String> permissions) {}
record ReviseRole(@NotBlank @Size(max=100) String label,
                  @NotNull @Size(max=32) List<@NotBlank @Size(max=80) String> permissions,
                  @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}

@Service
class SchoolRoleService {
    private static final String MANAGE="schools.roles.manage";
    private static final String ROLE_SELECT="""
        select r.id,r.label,r.revision,
            coalesce(array_agg(distinct p.permission order by p.permission)
                filter (where p.permission is not null), array[]::varchar[]) as permissions
        from school_role r left join role_permission p
            on p.school_id=r.school_id and p.role_id=r.id
        where r.school_id=:school
        """;
    private final JdbcClient db;
    private final SchoolService schoolService;
    SchoolRoleService(JdbcClient db,SchoolService schoolService) { this.db=db; this.schoolService=schoolService; }

    @Transactional(readOnly=true)
    List<RoleCapability> capabilities(String actor,UUID school) {
        schoolService.require(actor,school,MANAGE);
        return db.sql("""
            select permission as key,group_name,label from permission_catalog
            where delegable order by group_name,label,permission
            """).query(RoleCapability.class).list().stream()
            .filter(item->schoolService.hasPermission(actor,school,item.key())).toList();
    }

    private Set<String> delegable() {
        return Set.copyOf(db.sql("select permission from permission_catalog where delegable").query(String.class).list());
    }

    @Transactional(readOnly=true)
    List<RoleRecord> list(String subject,UUID school) {
        schoolService.require(subject,school,MANAGE);
        return db.sql(ROLE_SELECT+" group by r.id,r.school_id order by r.label,r.id limit 200")
            .param("school",school).query(SchoolRoleService::map).list();
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    RoleRecord detail(String actor,UUID school,UUID role){
        schoolService.scope(school);
        schoolService.require(actor,school,MANAGE);
        // Use the same tenant role key as definition/assignment writers,
        // without acquiring exclusive write authority or changing grants.
        db.sql("select 1 from (select pg_advisory_xact_lock_shared(hashtextextended(:key,0))) as tenant_lock")
            .param("key","roles:"+school).query(Integer.class).single();
        schoolService.require(actor,school,MANAGE);
        var exact=db.sql(ROLE_SELECT+" and r.id=:id group by r.id,r.school_id")
            .param("school",school).param("id",role).query(SchoolRoleService::map).optional();
        schoolService.require(actor,school,MANAGE);
        return exact.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    @Transactional
    RoleRecord save(String subject,UUID school,UUID role,String label,List<String> values,Long expected) {
        manageLocked(subject,school);
        Set<String> requested=new HashSet<>(values);
        if (requested.size()!=values.size() || !delegable().containsAll(requested)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Unknown, duplicate or non-delegable permission");
        }
        for (String permission:requested) schoolService.require(subject,school,permission);
        schoolService.scope(school);
        boolean create=role==null;
        UUID id=create ? UUID.randomUUID() : role;
        long revision=0;
        if (create) {
            db.sql("insert into school_role(school_id,id,label) values(:school,:id,:label)")
                .param("school",school).param("id",id).param("label",label.strip()).update();
        } else {
            RoleRecord existing=db.sql(ROLE_SELECT+" and r.id=:id group by r.id,r.school_id")
                .param("school",school).param("id",id).query(SchoolRoleService::map).optional()
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND));
            if (!delegable().containsAll(existing.permissions())) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
            for (String permission:existing.permissions()) {
                if(!schoolService.hasConfiguredPermission(subject,school,permission))
                    throw new ResponseStatusException(HttpStatus.FORBIDDEN);
            }
            int updated=db.sql("""
                update school_role set label=:label,revision=revision+1
                where school_id=:school and id=:id and revision=:revision
                """).param("school",school).param("id",id).param("label",label.strip()).param("revision",expected).update();
            if (updated!=1) throw new ResponseStatusException(HttpStatus.CONFLICT,"Role revision changed");
            db.sql("delete from role_permission where school_id=:school and role_id=:id")
                .param("school",school).param("id",id).update();
            revision=expected+1;
        }
        for (String permission:requested) {
            db.sql("insert into role_permission(school_id,role_id,permission) values(:school,:id,:permission)")
                .param("school",school).param("id",id).param("permission",permission).update();
        }
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id)
            values(:audit,:school,:subject,:action,:id)
            """).param("audit",UUID.randomUUID()).param("school",school).param("subject",subject)
            .param("action",create?"school.role.created":"school.role.updated").param("id",id).update();
        return new RoleRecord(id,label.strip(),requested.stream().sorted().toList(),revision);
    }

    @Transactional
    void changeAssignment(String actor,UUID school,UUID role,String target,boolean grant) {
        manageLocked(actor,school);
        RoleRecord definition=db.sql(ROLE_SELECT+" and r.id=:id group by r.id,r.school_id")
            .param("school",school).param("id",role).query(SchoolRoleService::map).optional()
            .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND));
        if (!delegable().containsAll(definition.permissions())) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        for (String permission:definition.permissions()) {
            if(grant) schoolService.require(actor,school,permission);
            else if(!schoolService.hasConfiguredPermission(actor,school,permission))
                throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        }
        boolean targetExists=db.sql("""
            select exists(select 1 from school_membership where school_id=:school and subject=:target
                and (not :grant or active))
            """).param("school",school).param("target",target).param("grant",grant).query(Boolean.class).single();
        if (!targetExists) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        schoolService.scope(school);
        String statement=grant ? """
            insert into membership_role(school_id,subject,role_id) values(:school,:target,:role)
            on conflict do nothing
            """ : "delete from membership_role where school_id=:school and subject=:target and role_id=:role";
        int changed=db.sql(statement).param("school",school).param("target",target).param("role",role).update();
        if (changed!=0) {
            db.sql("""
                insert into audit_event(id,school_id,actor_subject,action,resource_id,target_subject)
                values(:audit,:school,:actor,:action,:role,:target)
                """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
                .param("action",grant?"school.role.assigned":"school.role.revoked")
                .param("role",role).param("target",target).update();
        }
    }

    private void manageLocked(String actor,UUID school) {
        schoolService.require(actor,school,MANAGE);
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as tenant_lock")
            .param("key","roles:"+school).query(Integer.class).single();
        schoolService.require(actor,school,MANAGE);
    }

    private static RoleRecord map(ResultSet rs,int i) throws SQLException {
        return new RoleRecord(rs.getObject("id",UUID.class),rs.getString("label"),
            List.of((String[])rs.getArray("permissions").getArray()),rs.getLong("revision"));
    }
}
