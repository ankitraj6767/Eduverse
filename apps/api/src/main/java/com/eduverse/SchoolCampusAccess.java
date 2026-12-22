package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.HashMap;
import java.util.Optional;
import java.util.Set;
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
class SchoolCampusAccess {
    private static final String GRANTS="/campuses/{campus}/access-grants";
    private final SchoolCampusAccessService service;
    SchoolCampusAccess(SchoolCampusAccessService service){this.service=service;}

    @GetMapping("/my-campus-access/{campus}")
    ResponseEntity<ExactAssignedCampus> read(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,@PathVariable String campus){
        return result(HttpStatus.OK,service.read(SchoolDirectory.subject(jwt),id(school),id(campus)));
    }

    @PostMapping("/campuses/{campus}/access-grant-review")
    ResponseEntity<CampusAccessReview> review(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String campus,@RequestBody CampusAccessIntent input){
        return result(HttpStatus.OK,service.review(SchoolDirectory.subject(jwt),id(school),id(campus),input));
    }

    @PostMapping(GRANTS)
    ResponseEntity<CampusAccessReceipt> issue(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String campus,@RequestBody CampusAccessIssue input){
        var reviewed=service.issue(SchoolDirectory.subject(jwt),id(school),id(campus),input);
        return result(reviewed.created()?HttpStatus.CREATED:HttpStatus.OK,reviewed.receipt());
    }

    @PostMapping("/campuses/{campus}/access-grant-receipt")
    ResponseEntity<CampusAccessReceipt> issueReceipt(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String campus,@RequestBody CampusAccessIssue input){
        return result(HttpStatus.OK,service.issueReceipt(SchoolDirectory.subject(jwt),id(school),id(campus),input));
    }

    @GetMapping(GRANTS+"/{grant}")
    ResponseEntity<CampusAccessReceipt> receipt(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String campus,@PathVariable String grant){
        return result(HttpStatus.OK,service.receipt(SchoolDirectory.subject(jwt),id(school),id(campus),id(grant)));
    }

    @PutMapping(GRANTS+"/{grant}/revocation")
    ResponseEntity<CampusAccessReceipt> revoke(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
        @PathVariable String campus,@PathVariable String grant,@RequestBody(required=false) byte[] payload){
        if(payload!=null&&payload.length!=0)throw invalid();
        return result(HttpStatus.OK,service.revoke(SchoolDirectory.subject(jwt),id(school),id(campus),id(grant)));
    }

    static UUID id(String raw){
        if(raw==null||raw.length()!=36)throw invalid();
        try {
            UUID canonical=UUID.fromString(raw);
            if(!canonical.toString().equals(raw)||(canonical.getMostSignificantBits()==0L&&canonical.getLeastSignificantBits()==0L))
                throw invalid();
            return canonical;
        }catch(IllegalArgumentException malformed){throw invalid();}
    }
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static <T> ResponseEntity<T> result(HttpStatus status,T body){
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(body);
    }
}

record ExactAssignedCampus(UUID id,String code,String label){}
record CampusAccessReceipt(UUID id,boolean revoked){}
record CampusAccessDecision(CampusAccessReceipt receipt,boolean created){}
record StoredCampusAccessGrant(String subject,UUID membershipGeneration,boolean revoked){}
record CampusAccessReview(String reviewFingerprint){}
record CampusGrantJointAuthority(boolean manager,UUID membershipGeneration){}
record CampusGrantReceiptObservation(boolean manager,UUID grantId,boolean revoked){}
record CampusIssueReceiptObservation(boolean manager,UUID membershipGeneration,UUID grantId,boolean exactIntent,boolean revoked){}

@JsonDeserialize(using=CampusAccessIntent.Input.class)
record CampusAccessIntent(String subject,UUID operationId){
    static final class Input extends JsonDeserializer<CampusAccessIntent>{
        @Override public CampusAccessIntent deserialize(JsonParser p,DeserializationContext c)throws IOException{
            var data=CampusGrantInput.read(p,c,Set.of("subject","operationId"));
            return new CampusAccessIntent(data.get("subject"),SchoolCampusAccess.id(data.get("operationId")));
        }
    }
}

@JsonDeserialize(using=CampusAccessIssue.Input.class)
record CampusAccessIssue(String subject,UUID operationId,String reviewFingerprint){
    static final class Input extends JsonDeserializer<CampusAccessIssue>{
        @Override public CampusAccessIssue deserialize(JsonParser p,DeserializationContext c)throws IOException{
            var data=CampusGrantInput.read(p,c,Set.of("subject","operationId","reviewFingerprint"));
            return new CampusAccessIssue(data.get("subject"),SchoolCampusAccess.id(data.get("operationId")),data.get("reviewFingerprint"));
        }
    }
}

final class CampusGrantInput {
    private CampusGrantInput(){}
    static HashMap<String,String> read(JsonParser p,DeserializationContext c,Set<String> names)throws IOException{
        var data=new HashMap<String,String>();
        if(p.currentToken()!=JsonToken.START_OBJECT)return bad(c);
        while(p.nextToken()!=JsonToken.END_OBJECT){
            if(p.currentToken()!=JsonToken.FIELD_NAME)return bad(c);
            var key=p.currentName();
            if(!names.contains(key)||data.containsKey(key)||p.nextToken()!=JsonToken.VALUE_STRING)return bad(c);
            var value=p.getText();
            int max=switch(key){case "subject"->255;case "operationId"->36;default->64;};
            if(value.length()>max)return bad(c);
            data.put(key,value);
        }
        if(data.size()!=names.size()||p.nextToken()!=null)return bad(c);
        String subject=data.get("subject");
        if(subject.isBlank()||!subject.equals(subject.strip())||subject.codePoints().anyMatch(cp->Character.isISOControl(cp)||(cp>=0xd800&&cp<=0xdfff)))return bad(c);
        if(names.contains("reviewFingerprint")&&!data.get("reviewFingerprint").matches("[0-9a-f]{64}"))return bad(c);
        return data;
    }
    private static <T> T bad(DeserializationContext c)throws IOException{
        return c.reportInputMismatch(CampusGrantInput.class,"Expected exact campus grant operation input");
    }

    static byte[] fingerprint(UUID school,UUID campus,String subject,UUID operation,UUID generation){
        try{
            var sha=MessageDigest.getInstance("SHA-256");
            for(var field:new String[]{"eduverse:campus-grant-freshness:v1",school.toString(),campus.toString(),subject,
                    operation.toString(),generation.toString()}){
                var bytes=field.getBytes(StandardCharsets.UTF_8);
                sha.update(ByteBuffer.allocate(Integer.BYTES).putInt(bytes.length).array());
                sha.update(bytes);
            }
            return sha.digest();
        }catch(NoSuchAlgorithmException unavailable){throw new IllegalStateException("SHA-256 unavailable",unavailable);}
    }
}

@Service
class SchoolCampusAccessService {
    static final String ASSIGNED="campus_access.assigned.read", MANAGE="campus_access.grants.manage";
    private static final String DIRECTORY="campuses", MODULE="campus_access";
    private static final String BOTH_ENABLED="""
        (select count(*)=2 from school_module_catalog mod
          left join school_module_setting pref on pref.school_id=:school and pref.module_key=mod.module_key
          where mod.module_key in ('campuses','campus_access') and coalesce(pref.enabled,mod.default_enabled))
        """;
    // Same membership, active school, role permission and module requirements as
    // SchoolService for these two grants, bound to the very same DB snapshot
    // as the final exact campus label and its membership generation.
    private static final String CURRENT_MEMBER="""
        select m.school_id,m.subject,coalesce(m.campus_access_generation,'00000000-0000-0000-0000-000000000000'::uuid)
            as campus_access_generation from school_membership m
        join school s on s.id=m.school_id and s.active
        where m.school_id=:school and m.subject=:member and m.active
          and exists(select 1 from membership_role mr join role_permission p
               on p.school_id=mr.school_id and p.role_id=mr.role_id
               where mr.school_id=m.school_id and mr.subject=m.subject and p.permission=:permission)
          and
        """+BOTH_ENABLED;
    private static final String CURRENT_MANAGER=CURRENT_MEMBER.replace(":member",":actor").replace(":permission",":manage");
    private static final String EXACT_GRANT="""
        from school_campus_access_grant where school_id=:school and campus_id=:campus and id=:grant
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    SchoolCampusAccessService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional
    ExactAssignedCampus read(String actor,UUID school,UUID campus){
        start(actor,school,ASSIGNED);
        var state=lockCampus(school,campus,false);
        currentAuthorization(actor,school,ASSIGNED);
        if(!state.orElse("").equals("ACTIVE"))throw absent();
        var held=db.sql("""
            select g.id from school_campus_access_grant g
            join school_membership m on m.school_id=g.school_id and m.subject=g.subject and m.active
            where g.school_id=:school and g.campus_id=:campus and g.subject=:member and g.revoked_at is null
              and g.membership_generation=coalesce(m.campus_access_generation,'00000000-0000-0000-0000-000000000000'::uuid)
            for share of g
            """).param("school",school).param("campus",campus).param("member",actor).query(UUID.class).optional();
        currentAuthorization(actor,school,ASSIGNED);
        var grant=held.orElseThrow(SchoolCampusAccessService::absent);
        return proof(school,actor,ASSIGNED,"with eligible_member as ("+CURRENT_MEMBER+") "+"""
            select c.id,c.code,c.label from eligible_member m
            join school_campus_access_grant g on g.school_id=m.school_id and g.subject=m.subject
              and g.membership_generation=m.campus_access_generation and g.revoked_at is null
            join school_campus c on c.school_id=g.school_id and c.id=g.campus_id and c.state='ACTIVE'
            where c.id=:campus and g.id=:grant
            """).param("campus",campus).param("grant",grant).query(ExactAssignedCampus.class).optional()
            .orElseThrow(SchoolCampusAccessService::absent);
    }

    @Transactional
    CampusAccessReview review(String actor,UUID school,UUID campus,CampusAccessIntent input){
        start(actor,school,MANAGE);
        if(actor.equals(input.subject()))throw denied();
        var state=lockCampus(school,campus,false);
        UUID generation=jointGeneration(actor,school,input.subject());
        activeCampus(state);
        return new CampusAccessReview(HexFormat.of().formatHex(
            CampusGrantInput.fingerprint(school,campus,input.subject(),input.operationId(),generation)));
    }

    @Transactional
    CampusAccessDecision issue(String actor,UUID school,UUID campus,CampusAccessIssue input){
        start(actor,school,MANAGE);
        if(actor.equals(input.subject()))throw denied();
        var state=lockCampus(school,campus,true);
        UUID generation=jointGeneration(actor,school,input.subject());
        activeCampus(state);
        requireReviewed(input,school,campus,generation);

        var previous=stored(school,campus,input.operationId());
        if(previous.isPresent()){
            UUID current=jointGeneration(actor,school,input.subject());
            requireReviewed(input,school,campus,current);
            var record=previous.get();
            if(!record.subject().equals(input.subject())||!record.membershipGeneration().equals(current))throw conflict();
            return new CampusAccessDecision(new CampusAccessReceipt(input.operationId(),record.revoked()),false);
        }

        int inserted=jointProof(school,actor,input.subject(),"with candidate as ("+CURRENT_MEMBER+"), reviewer as ("+CURRENT_MANAGER+") "+"""
            insert into school_campus_access_grant(school_id,campus_id,id,subject,membership_generation)
            select school_id,:campus,:grant,subject,campus_access_generation from candidate
            where campus_access_generation=:generation and exists(select 1 from reviewer)
            on conflict do nothing
            """).param("campus",campus).param("grant",input.operationId()).param("generation",generation).update();
        UUID current=jointGeneration(actor,school,input.subject());
        requireReviewed(input,school,campus,current);
        if(inserted!=1||!generation.equals(current))throw conflict();
        audit(actor,school,campus,input.operationId(),"campus.access.granted");
        return new CampusAccessDecision(new CampusAccessReceipt(input.operationId(),false),true);
    }

    private static void activeCampus(Optional<String> state){
        if(!state.orElseThrow(SchoolCampusAccessService::absent).equals("ACTIVE"))throw conflict();
    }

    private static void requireReviewed(CampusAccessIssue input,UUID school,UUID campus,UUID generation){
        byte[] expected=CampusGrantInput.fingerprint(school,campus,input.subject(),input.operationId(),generation);
        if(!MessageDigest.isEqual(expected,HexFormat.of().parseHex(input.reviewFingerprint())))throw conflict();
    }

    @Transactional
    CampusAccessReceipt issueReceipt(String actor,UUID school,UUID campus,CampusAccessIssue input){
        start(actor,school,MANAGE);
        if(actor.equals(input.subject()))throw denied();
        // The exact campus shared lock serializes this observation against
        // issue, revocation and retirement. The same post-wait statement joins
        // the eligible manager, current target generation and stored intent.
        var state=lockCampus(school,campus,false);
        var observed=jointProof(school,actor,input.subject(),"with candidate as ("+CURRENT_MEMBER+"), reviewer as ("+CURRENT_MANAGER+") "+"""
            select exists(select 1 from reviewer) as manager,
                (select campus_access_generation from candidate) as membership_generation,
                g.id as grant_id,
                coalesce(g.subject=:member and g.membership_generation=(select campus_access_generation from candidate),false) as exact_intent,
                g.revoked_at is not null as revoked
            from (select 1) basis
            left join school_campus_access_grant g on g.school_id=:school and g.campus_id=:campus and g.id=:grant
            """).param("campus",campus).param("grant",input.operationId()).query(CampusIssueReceiptObservation.class).single();
        if(!observed.manager())throw denied();
        if(observed.membershipGeneration()==null)throw absent();
        activeCampus(state);
        requireReviewed(input,school,campus,observed.membershipGeneration());
        if(observed.grantId()==null)throw absent();
        if(!observed.exactIntent())throw conflict();
        return new CampusAccessReceipt(observed.grantId(),observed.revoked());
    }

    @Transactional
    CampusAccessReceipt receipt(String actor,UUID school,UUID campus,UUID grant){
        start(actor,school,MANAGE);
        // Issue and revocation hold the exclusive campus lock. This exact read
        // joins current authority and the recorded flag after the shared wait.
        var state=lockCampus(school,campus,false);
        var observed=db.sql("with reviewer as ("+CURRENT_MANAGER+") "+"""
            select exists(select 1 from reviewer) as manager,g.id as grant_id,g.revoked_at is not null as revoked
            from (select 1) basis
            left join school_campus_access_grant g on g.school_id=:school and g.campus_id=:campus and g.id=:grant
            """).param("school",school).param("actor",actor).param("manage",MANAGE)
            .param("campus",campus).param("grant",grant).query(CampusGrantReceiptObservation.class).single();
        if(!observed.manager())throw denied();
        state.orElseThrow(SchoolCampusAccessService::absent);
        if(observed.grantId()==null)throw absent();
        return new CampusAccessReceipt(observed.grantId(),observed.revoked());
    }

    @Transactional
    CampusAccessReceipt revoke(String actor,UUID school,UUID campus,UUID grant){
        start(actor,school,MANAGE);
        var state=lockCampus(school,campus,true);
        currentAuthorization(actor,school,MANAGE);
        state.orElseThrow(SchoolCampusAccessService::absent);
        var previous=stored(school,campus,grant);
        currentAuthorization(actor,school,MANAGE);
        if(!previous.orElseThrow(SchoolCampusAccessService::absent).revoked()){
            int changed=db.sql("""
                update school_campus_access_grant set revoked_at=clock_timestamp()
                where school_id=:school and campus_id=:campus and id=:grant and revoked_at is null
                """).param("school",school).param("campus",campus).param("grant",grant).update();
            currentAuthorization(actor,school,MANAGE);
            if(changed!=1)throw conflict();
            audit(actor,school,campus,grant,"campus.access.revoked");
        }
        return new CampusAccessReceipt(grant,true);
    }

    private void start(String actor,UUID school,String permission){
        schools.scope(school);
        currentAuthorization(actor,school,permission);
        // Same outer lock (campuses) as V112, then the new narrower module.
        // Never acquire a membership update privilege or lock as this service.
        SchoolModuleService.lock(db,school,DIRECTORY,true);
        SchoolModuleService.lock(db,school,MODULE,true);
        currentAuthorization(actor,school,permission);
    }

    private void currentAuthorization(String actor,UUID school,String permission){
        schools.require(actor,school,permission);
        if(!db.sql("select "+BOTH_ENABLED).param("school",school).query(Boolean.class).single())throw denied();
    }

    private Optional<String> lockCampus(UUID school,UUID campus,boolean exclusive){
        return db.sql("select state from school_campus where school_id=:school and id=:campus"
            +(exclusive?" for update":" for share"))
            .param("school",school).param("campus",campus).query(String.class).optional();
    }

    private Optional<StoredCampusAccessGrant> stored(UUID school,UUID campus,UUID grant){
        return db.sql("select subject,membership_generation,revoked_at is not null as revoked "+EXACT_GRANT+" for update")
            .param("school",school).param("campus",campus).param("grant",grant).query(StoredCampusAccessGrant.class).optional();
    }

    private UUID jointGeneration(String actor,UUID school,String subject){
        var current=jointProof(school,actor,subject,"with candidate as ("+CURRENT_MEMBER+"), reviewer as ("+CURRENT_MANAGER+") "+"""
            select exists(select 1 from reviewer) as manager,
                (select campus_access_generation from candidate) as membership_generation
            """).query(CampusGrantJointAuthority.class).single();
        if(!current.manager())throw denied();
        if(current.membershipGeneration()==null)throw absent();
        return current.membershipGeneration();
    }

    private JdbcClient.StatementSpec jointProof(UUID school,String actor,String member,String sql){
        return proof(school,member,ASSIGNED,sql).param("actor",actor).param("manage",MANAGE);
    }

    private JdbcClient.StatementSpec proof(UUID school,String member,String permission,String sql){
        return db.sql(sql).param("school",school).param("member",member).param("permission",permission);
    }

    private void audit(String actor,UUID school,UUID campus,UUID grant,String action){
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:id,:school,:actor,:action,:grant,:campus)
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action",action).param("grant",grant).param("campus",campus).update();
    }

    private static ResponseStatusException absent(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException denied(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
