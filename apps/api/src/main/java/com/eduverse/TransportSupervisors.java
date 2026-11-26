package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import java.time.OffsetDateTime;
import java.util.List;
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
@RequestMapping("/api/v1/schools/{school}/transport/routes/{route}/supervisors")
class TransportSupervisors {
    private final TransportSupervisorService grants;
    TransportSupervisors(TransportSupervisorService grants) { this.grants=grants; }
    @GetMapping
    ResponseEntity<List<TransportSupervisorGrant>> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID route,@RequestParam(defaultValue="40") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return result(HttpStatus.OK,grants.list(SchoolDirectory.subject(jwt),school,route,limit,after));
    }
    @PostMapping
    ResponseEntity<TransportSupervisorGrant> create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID route,@Valid @RequestBody GrantTransportSupervisor input) {
        return result(HttpStatus.CREATED,grants.grant(SchoolDirectory.subject(jwt),school,route,input.subject()));
    }
    @PutMapping("/{grant}/revoke")
    ResponseEntity<TransportSupervisorGrant> revoke(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID route,@PathVariable UUID grant) {
        return result(HttpStatus.OK,grants.revoke(SchoolDirectory.subject(jwt),school,route,grant));
    }
    private static <T> ResponseEntity<T> result(HttpStatus status,T body) {
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(body);
    }
}
record GrantTransportSupervisor(@NotBlank @Size(max=255) String subject) {}
record TransportSupervisorGrant(UUID id,String subject,boolean active) {}

@Service
class TransportSupervisorService {
    static final String SCOPED="transport.routes.assigned";
    private static final String MANAGE="transport.supervisors.manage";
    private static final String SELECT="""
        select id,subject,revoked_at is null as active from transport_supervisor_grant
        where school_id=:school and route_id=:route
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    TransportSupervisorService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }
    @Transactional
    List<TransportSupervisorGrant> list(String actor,UUID school,UUID route,int limit,UUID after) {
        access(actor,school,route,false);
        var q=db.sql(SELECT+" and revoked_at is null"+(after==null?"":" and id>:after")+" order by id limit :limit")
            .param("school",school).param("route",route).param("limit",limit);
        if(after!=null) q.param("after",after);
        return q.query(TransportSupervisorGrant.class).list();
    }
    @Transactional
    TransportSupervisorGrant grant(String actor,UUID school,UUID route,String subject) {
        if(subject.isBlank()||!subject.equals(subject.strip())||subject.codePoints().anyMatch(Character::isISOControl))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        if(!access(actor,school,route,true).equals("PUBLISHED")) throw new ResponseStatusException(HttpStatus.CONFLICT);
        if(subject.equals(actor)) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        if(!schools.hasPermission(subject,school,SCOPED)) throw notFound();
        UUID id=UUID.randomUUID();
        var when=db.sql("""
            insert into transport_supervisor_grant(school_id,route_id,subject,id,created_at)
            values(:school,:route,:subject,:id,clock_timestamp())
            on conflict do nothing returning created_at
            """).param("school",school).param("route",route).param("subject",subject).param("id",id)
            .query(OffsetDateTime.class).optional().orElseThrow(()->new ResponseStatusException(HttpStatus.CONFLICT));
        audit(actor,school,route,id,"transport.supervisor.granted",when);
        return find(school,route,id);
    }
    @Transactional
    TransportSupervisorGrant revoke(String actor,UUID school,UUID route,UUID id) {
        access(actor,school,route,true);
        var changed=db.sql("""
            update transport_supervisor_grant set revoked_at=clock_timestamp()
            where school_id=:school and route_id=:route and id=:id and revoked_at is null returning revoked_at
            """).param("school",school).param("route",route).param("id",id).query(OffsetDateTime.class).optional();
        changed.ifPresent(when->audit(actor,school,route,id,"transport.supervisor.revoked",when));
        return find(school,route,id);
    }
    private String access(String actor,UUID school,UUID route,boolean writing) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"transport",true);
        schools.require(actor,school,MANAGE);
        // Exact route writes serialize grant creation and revocation with
        // each other, and with trip requests holding a shared route lock.
        var state=db.sql("select state from transport_route where school_id=:school and id=:route"
            +(writing?" for update":" for share"))
            .param("school",school).param("route",route).query(String.class).optional()
            .orElseThrow(TransportSupervisorService::notFound);
        schools.require(actor,school,MANAGE);
        return state;
    }
    private TransportSupervisorGrant find(UUID school,UUID route,UUID id) {
        return db.sql(SELECT+" and id=:id").param("school",school).param("route",route).param("id",id)
            .query(TransportSupervisorGrant.class).optional().orElseThrow(TransportSupervisorService::notFound);
    }
    private void audit(String actor,UUID school,UUID route,UUID id,String action,OffsetDateTime when) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,occurred_at)
            values(:audit,:school,:actor,:action,:resource,:target,:when)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor).param("action",action)
            .param("resource",id).param("target",route).param("when",when).update();
    }
    private static ResponseStatusException notFound() { return new ResponseStatusException(HttpStatus.NOT_FOUND); }
}
