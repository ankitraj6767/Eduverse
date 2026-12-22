package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.servlet.http.HttpServletRequest;
import java.io.IOException;
import java.util.HashMap;
import java.util.Set;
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

/** Exact reviewed issuance/recovery, separate from existing legacy grant routes. */
@RestController
@RequestMapping("/api/v1/schools/{school}/transport/routes/{route}/supervisor-issues")
class ReviewedTransportSupervisorIssues {
    private final ReviewedTransportSupervisorIssueService service;
    ReviewedTransportSupervisorIssues(ReviewedTransportSupervisorIssueService service){this.service=service;}

    @PostMapping
    ResponseEntity<TransportSupervisorIssueReceipt> issue(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String route,@RequestBody ReviewedTransportSupervisorInput input,HttpServletRequest request){
        if(!request.getParameterMap().isEmpty())throw invalid();
        var result=service.issue(actor(jwt),id(school),id(route),input);
        return ResponseEntity.status(result.created()?HttpStatus.CREATED:HttpStatus.OK)
            .cacheControl(CacheControl.noStore()).body(result.receipt());
    }

    @GetMapping("/{operation}")
    ResponseEntity<TransportSupervisorIssueReceipt> receipt(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String route,@PathVariable String operation,HttpServletRequest request){
        if(!request.getParameterMap().isEmpty())throw invalid();
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(
            service.receipt(actor(jwt),id(school),id(route),id(operation)));
    }

    private static String actor(Jwt jwt){
        String actor=SchoolDirectory.subject(jwt);
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        return actor;
    }
    static UUID id(String input){
        if(input==null||input.length()!=36)throw invalid();
        try{
            UUID value=UUID.fromString(input);
            if(!value.toString().equals(input)||(value.getMostSignificantBits()==0&&value.getLeastSignificantBits()==0))
                throw invalid();
            return value;
        }catch(IllegalArgumentException malformed){throw invalid();}
    }
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
}

@JsonDeserialize(using=ReviewedTransportSupervisorInput.Input.class)
record ReviewedTransportSupervisorInput(UUID operationId,String subject,long expectedRouteRevision) {
    static final class Input extends JsonDeserializer<ReviewedTransportSupervisorInput> {
        private static final Set<String> FIELDS=Set.of("operationId","subject","expectedRouteRevision");
        @Override public ReviewedTransportSupervisorInput deserialize(JsonParser p,DeserializationContext c)throws IOException{
            if(p.currentToken()!=JsonToken.START_OBJECT)return bad(c);
            var strings=new HashMap<String,String>();
            var names=new java.util.HashSet<String>();
            Long revision=null;
            while(p.nextToken()!=JsonToken.END_OBJECT){
                if(p.currentToken()!=JsonToken.FIELD_NAME)return bad(c);
                String name=p.currentName();
                if(!FIELDS.contains(name)||!names.add(name))return bad(c);
                JsonToken token=p.nextToken();
                if(name.equals("expectedRouteRevision")){
                    if(token!=JsonToken.VALUE_NUMBER_INT)return bad(c);
                    revision=p.getLongValue();
                    if(revision<0||revision>9_007_199_254_740_991L)return bad(c);
                }else{
                    if(token!=JsonToken.VALUE_STRING)return bad(c);
                    String value=p.getText();
                    if(value.length()>(name.equals("subject")?255:36))return bad(c);
                    strings.put(name,value);
                }
            }
            if(names.size()!=FIELDS.size()||revision==null||p.nextToken()!=null)return bad(c);
            String subject=strings.get("subject");
            if(subject.isBlank()||!subject.equals(subject.strip())||
                subject.codePoints().anyMatch(cp->Character.isISOControl(cp)||Character.getType(cp)==Character.SURROGATE))
                return bad(c);
            return new ReviewedTransportSupervisorInput(ReviewedTransportSupervisorIssues.id(strings.get("operationId")),subject,revision);
        }
        private static <T>T bad(DeserializationContext c)throws IOException{
            return c.reportInputMismatch(ReviewedTransportSupervisorInput.class,"Expected exact reviewed supervisor operation");
        }
    }
}

/** Current recorded revocation flag is not effective route access. */
record TransportSupervisorIssueReceipt(UUID operationId,UUID grantId,String subject,long expectedRouteRevision,boolean revoked){}
record TransportSupervisorIssueResult(boolean created,TransportSupervisorIssueReceipt receipt){}
record TransportStoredIssue(UUID routeId,UUID grantId,String issuerSubject,String subject,long expectedRouteRevision,boolean revoked){
    TransportSupervisorIssueReceipt receipt(UUID operation){return new TransportSupervisorIssueReceipt(operation,grantId,subject,expectedRouteRevision,revoked);}
}
record TransportIssueRoute(String state,long revision){}

@Service
class ReviewedTransportSupervisorIssueService {
    private static final String MANAGE="transport.supervisors.manage";
    private final JdbcClient db;
    private final SchoolService schools;
    private final TransportSupervisorService grants;

    ReviewedTransportSupervisorIssueService(JdbcClient db,SchoolService schools,TransportSupervisorService grants){
        this.db=db;this.schools=schools;this.grants=grants;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    TransportSupervisorIssueResult issue(String actor,UUID school,UUID route,ReviewedTransportSupervisorInput input){
        start(actor,school,input.operationId(),false);
        var prior=stored(actor,school,input.operationId());
        if(prior.isPresent()){
            var observed=prior.get();
            if(!matches(observed,actor,route,input))throw conflict();
            // History recovery is allowed after archival or loss of the
            // target's entitlement. It creates no new grant or audit.
            route(school,route,false);
            requireManager(actor,school);
            var current=stored(actor,school,input.operationId()).orElseThrow(ReviewedTransportSupervisorIssueService::absent);
            if(!matches(current,actor,route,input))throw conflict();
            return new TransportSupervisorIssueResult(false,current.receipt(input.operationId()));
        }
        var reviewed=route(school,route,true);
        requireManager(actor,school);
        if(!reviewed.state().equals("PUBLISHED")||reviewed.revision()!=input.expectedRouteRevision())throw conflict();
        if(actor.equals(input.subject()))throw denied();
        // Existing native issuance performs jointly authorized INSERT and
        // post-target-FK authority reproof, in this same required transaction.
        var grant=grants.grant(actor,school,route,input.subject());
        if(!grant.active()||!grant.subject().equals(input.subject()))throw conflict();
        db.sql("""
            insert into transport_supervisor_issue_operation(school_id,operation_id,route_id,grant_id,issuer_subject,expected_route_revision)
            values(:school,:operation,:route,:grant,:actor,:revision)
            """).param("school",school).param("operation",input.operationId()).param("route",route)
            .param("grant",grant.id()).param("actor",actor).param("revision",input.expectedRouteRevision()).update();
        // The new receipt also has an issuer FK and can independently wait.
        // Reprove both effective authorities after BOTH inserts. Failure rolls
        // back the original native grant, its audit and this operation together.
        grants.requireGrantAuthority(actor,school,input.subject());
        var recorded=stored(actor,school,input.operationId()).orElseThrow(ReviewedTransportSupervisorIssueService::conflict);
        if(!matches(recorded,actor,route,input)||recorded.revoked()||!recorded.grantId().equals(grant.id()))throw conflict();
        return new TransportSupervisorIssueResult(true,recorded.receipt(input.operationId()));
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    TransportSupervisorIssueReceipt receipt(String actor,UUID school,UUID route,UUID operation){
        start(actor,school,operation,true);
        var prior=stored(actor,school,operation).filter(row->row.routeId().equals(route)&&row.issuerSubject().equals(actor))
            .orElseThrow(ReviewedTransportSupervisorIssueService::absent);
        route(school,route,false);
        requireManager(actor,school);
        var current=stored(actor,school,operation).filter(row->row.routeId().equals(route)&&row.issuerSubject().equals(actor)
            &&row.grantId().equals(prior.grantId())).orElseThrow(ReviewedTransportSupervisorIssueService::absent);
        return current.receipt(operation);
    }

    private void start(String actor,UUID school,UUID operation,boolean shared){
        schools.scope(school);
        requireManager(actor,school);
        SchoolModuleService.lock(db,school,"transport",true);
        // Module then operation then exact route. Existing legacy writers
        // take only module then route, never an operation key afterward.
        String function=shared?"pg_advisory_xact_lock_shared":"pg_advisory_xact_lock";
        db.sql("select 1 from (select "+function+"(hashtextextended(:key,0))) as transport_issue_operation_lock")
            .param("key","eduverse:transport-supervisor-issue:"+school+":"+operation).query(Integer.class).single();
        requireManager(actor,school);
    }

    private TransportIssueRoute route(UUID school,UUID route,boolean writing){
        return db.sql("select state,revision from transport_route where school_id=:school and id=:route"
            +(writing?" for update":" for share")).param("school",school).param("route",route)
            .query(TransportIssueRoute.class).optional().orElseThrow(ReviewedTransportSupervisorIssueService::absent);
    }
    private java.util.Optional<TransportStoredIssue> stored(String actor,UUID school,UUID operation){
        var row=db.sql("""
            with permitted as materialized (
                select s.id from school s join school_membership m
                    on m.school_id=s.id and m.subject=:actor and m.active
                where s.id=:school and s.active
                    and exists(select 1 from membership_role mr
                        join role_permission p on p.school_id=mr.school_id and p.role_id=mr.role_id
                        left join school_module_catalog mod on mod.module_key=split_part(p.permission,'.',1)
                        left join school_module_setting pref on pref.school_id=mr.school_id and pref.module_key=mod.module_key
                        where mr.school_id=m.school_id and mr.subject=m.subject and p.permission='transport.supervisors.manage'
                          and coalesce(pref.enabled,mod.default_enabled,true))
            )
            select o.route_id,o.grant_id,o.issuer_subject,g.subject,o.expected_route_revision,g.revoked_at is not null as revoked
            from permitted p left join transport_supervisor_issue_operation o on o.school_id=p.id and o.operation_id=:operation
            left join transport_supervisor_grant g on (g.school_id,g.route_id,g.id)=(o.school_id,o.route_id,o.grant_id)
            """).param("actor",actor).param("school",school).param("operation",operation)
            .query((rs,n)->new TransportStoredIssue(rs.getObject("route_id",UUID.class),rs.getObject("grant_id",UUID.class),
                rs.getString("issuer_subject"),rs.getString("subject"),rs.getLong("expected_route_revision"),rs.getBoolean("revoked")))
            .optional().orElseThrow(ReviewedTransportSupervisorIssueService::denied);
        if(row.routeId()==null)return java.util.Optional.empty();
        if(row.grantId()==null||row.issuerSubject()==null||row.subject()==null)throw conflict();
        return java.util.Optional.of(row);
    }
    private boolean matches(TransportStoredIssue row,String actor,UUID route,ReviewedTransportSupervisorInput input){
        return row.routeId().equals(route)&&row.issuerSubject().equals(actor)&&row.subject().equals(input.subject())&&
            row.expectedRouteRevision()==input.expectedRouteRevision();
    }
    private void requireManager(String actor,UUID school){schools.require(actor,school,MANAGE);}
    private static ResponseStatusException denied(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException absent(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
