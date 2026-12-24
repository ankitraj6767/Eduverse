package com.eduverse;

import com.fasterxml.jackson.annotation.JsonAnySetter;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.io.IOException;
import java.util.HashSet;
import java.util.List;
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
@RequestMapping("/api/v1/schools/{school}/workspace-quick-links")
class WorkspaceQuickLinks {
    private final WorkspaceQuickLinkService service;
    WorkspaceQuickLinks(WorkspaceQuickLinkService service){this.service=service;}

    @GetMapping
    ResponseEntity<VisibleWorkspaceQuickLinks> visible(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school){
        return ok(service.visible(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping("/configuration")
    ResponseEntity<WorkspaceQuickLinkConfiguration> configuration(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school){
        return ok(service.configuration(SchoolDirectory.subject(jwt),school));
    }
    @PutMapping("/configuration")
    ResponseEntity<WorkspaceQuickLinkConfiguration> configure(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @Valid @RequestBody WorkspaceQuickLinkInput input){
        return ok(service.configure(SchoolDirectory.subject(jwt),school,input));
    }
    private static <T> ResponseEntity<T> ok(T body){return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(body);}
}

enum WorkspaceQuickLink { ACADEMIC_SETUP,CURRICULUM,EXAM_CALENDAR,SCHOOL_CALENDAR }
record VisibleWorkspaceQuickLinks(List<WorkspaceQuickLink> links){}
record WorkspaceQuickLinkConfiguration(long revision,List<WorkspaceQuickLink> links){}
record StoredWorkspaceQuickLinks(long revision,String links){}
record WorkspaceQuickLinkInput(
    @JsonDeserialize(using=QuickLinkRevisionToken.class) @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision,
    @NotNull @Size(max=4) List<@NotNull @Pattern(regexp="ACADEMIC_SETUP|CURRICULUM|EXAM_CALENDAR|SCHOOL_CALENDAR") String> links){
    @JsonAnySetter void reject(String ignored,JsonNode value){throw new IllegalArgumentException("Unexpected workspace quick link field");}
}
final class QuickLinkRevisionToken extends JsonDeserializer<Long>{
    @Override public Long deserialize(JsonParser parser,DeserializationContext context)throws IOException{
        if(!parser.hasToken(JsonToken.VALUE_NUMBER_INT))return context.reportInputMismatch(Long.class,"Expected exact quick links revision");
        return parser.getLongValue();
    }
}

@Service
class WorkspaceQuickLinkService {
    private static final String MODULE="workspace_quick_links", READ=MODULE+".read", CONFIGURE=MODULE+".configure";
    private final JdbcClient db;
    private final SchoolService schools;
    private final ExamCalendarService exams;
    private final SchoolCalendarService calendar;
    private final ObjectMapper json;
    WorkspaceQuickLinkService(JdbcClient db,SchoolService schools,ExamCalendarService exams,SchoolCalendarService calendar,ObjectMapper json){
        this.db=db;this.schools=schools;this.exams=exams;this.calendar=calendar;this.json=json;
    }

    @Transactional(readOnly=true)
    VisibleWorkspaceQuickLinks visible(String actor,UUID school){
        scope(actor,school,READ);
        layoutLock(school,true);
        schools.require(actor,school,READ);
        var configured=stored(school,false).links();
        // Acquire any needed source locks before checking current flags. The existing exam workflows
        // take exams before calendar. Do not invoke source list/page operations or read their rows.
        if(configured.contains(WorkspaceQuickLink.EXAM_CALENDAR))SchoolModuleService.lock(db,school,"exams",true);
        if(configured.contains(WorkspaceQuickLink.SCHOOL_CALENDAR))SchoolModuleService.lock(db,school,"calendar",true);
        schools.require(actor,school,READ);
        var visible=configured.stream().filter(link->allowed(actor,school,link)).toList();
        schools.require(actor,school,READ);
        return new VisibleWorkspaceQuickLinks(visible);
    }

    @Transactional(readOnly=true)
    WorkspaceQuickLinkConfiguration configuration(String actor,UUID school){
        scope(actor,school,CONFIGURE);
        var current=stored(school,false);
        schools.require(actor,school,CONFIGURE);
        return current;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    WorkspaceQuickLinkConfiguration configure(String actor,UUID school,WorkspaceQuickLinkInput input){
        scope(actor,school,CONFIGURE);
        if(new HashSet<>(input.links()).size()!=input.links().size())
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Duplicate workspace tool");
        var proposed=input.links().stream().map(WorkspaceQuickLink::valueOf).toList();
        layoutLock(school,false);
        var current=stored(school,true);
        schools.require(actor,school,CONFIGURE);
        if(current.revision()!=input.expectedRevision())throw conflict();
        if(current.links().equals(proposed))return current;
        var contents=encode(proposed);
        int updated=current.revision()==0?db.sql("""
            insert into school_workspace_quick_links(school_id,links,revision) values(:school,cast(:links as jsonb),1)
            """).param("school",school).param("links",contents).update()
            :db.sql("""
                update school_workspace_quick_links set links=cast(:links as jsonb),revision=revision+1
                where school_id=:school and revision=:expected
                """).param("school",school).param("links",contents).param("expected",input.expectedRevision()).update();
        // Reprove current configure authority after a possibly blocked CAS,
        // including before disclosing a failed revision comparison.
        schools.require(actor,school,CONFIGURE);
        if(updated!=1)throw conflict();
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,occurred_at)
            values(:id,:school,:actor,'school.workspace-quick-links.changed',:school,clock_timestamp())
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor).update();
        // A late audit wait does not stabilize the actor's current grant.
        schools.require(actor,school,CONFIGURE);
        var confirmed=stored(school,false);
        schools.require(actor,school,CONFIGURE);
        if(!confirmed.equals(new WorkspaceQuickLinkConfiguration(current.revision()+1,proposed)))throw conflict();
        return confirmed;
    }

    private void layoutLock(UUID school,boolean shared){
        String mode=shared?"pg_advisory_xact_lock_shared":"pg_advisory_xact_lock";
        db.sql("select 1 from (select "+mode+"(hashtextextended(:key,0))) as workspace_quick_link_lock")
            .param("key","eduverse:workspace-quick-links:"+school).query(Integer.class).single();
    }

    private boolean allowed(String actor,UUID school,WorkspaceQuickLink link){
        // These are exactly the original staff ROOT-page gates, not options for deeper student flows.
        return switch(link){
            case ACADEMIC_SETUP -> schools.hasPermission(actor,school,"academics.read")||schools.hasPermission(actor,school,"academics.manage");
            case CURRICULUM -> schools.hasPermission(actor,school,"academics.read");
            case EXAM_CALENDAR -> exams.canReadStaff(actor,school);
            case SCHOOL_CALENDAR -> calendar.canReadStaff(actor,school);
        };
    }
    private WorkspaceQuickLinkConfiguration stored(UUID school,boolean lock){
        var row=db.sql("select revision,links::text as links from school_workspace_quick_links where school_id=:school"+(lock?" for update":""))
            .param("school",school).query(StoredWorkspaceQuickLinks.class).optional();
        return row.map(found->new WorkspaceQuickLinkConfiguration(found.revision(),decode(found.links())))
            .orElseGet(()->new WorkspaceQuickLinkConfiguration(0,List.of()));
    }
    private List<WorkspaceQuickLink> decode(String value){
        try{return List.copyOf(json.readValue(value,new TypeReference<List<WorkspaceQuickLink>>(){}));}
        catch(JsonProcessingException malformed){throw new IllegalStateException("Invalid workspace quick link data",malformed);}
    }
    private String encode(List<WorkspaceQuickLink> value){
        try{return json.writeValueAsString(value);}
        catch(JsonProcessingException malformed){throw new IllegalStateException("Invalid workspace quick link encoding",malformed);}
    }
    private void scope(String actor,UUID school,String grant){
        schools.scope(school);SchoolModuleService.lock(db,school,MODULE,true);schools.require(actor,school,grant);
    }
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
