package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import java.io.IOException;
import java.time.DateTimeException;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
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
@RequestMapping("/api/v1/schools/{school}/staff-followups")
class SchoolStaffFollowups {
    private final StaffFollowupService service;
    SchoolStaffFollowups(StaffFollowupService service){this.service=service;}

    @GetMapping("/capabilities")
    ResponseEntity<StaffFollowupCapability> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school){
        return ok(service.capabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping("/mine")
    ResponseEntity<List<StaffFollowup>> mine(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(required=false) StaffFollowupState state,@RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,
        @RequestParam(required=false) @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate afterDueOn,
        @RequestParam(required=false) UUID afterId){
        if((afterDueOn==null)!=(afterId==null)||afterDueOn!=null&&!FollowupJson.supportedDay(afterDueOn))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return ok(service.mine(SchoolDirectory.subject(jwt),school,state,limit,afterDueOn,afterId));
    }
    @PostMapping("/mine")
    ResponseEntity<StaffFollowup> create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestBody NewStaffFollowup input){
        var result=service.create(SchoolDirectory.subject(jwt),school,input);
        return ResponseEntity.status(result.created()?HttpStatus.CREATED:HttpStatus.OK)
            .cacheControl(CacheControl.noStore()).body(result.followup());
    }
    @PostMapping(value="/mine/creation-observation",consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<StaffFollowup> observeCreation(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestBody NewStaffFollowup input){
        return ok(service.observeCreation(SchoolDirectory.subject(jwt),school,input));
    }
    @GetMapping("/mine/{id}")
    ResponseEntity<StaffFollowup> exact(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id){
        return ok(service.exact(SchoolDirectory.subject(jwt),school,id));
    }
    @PutMapping("/mine/{id}/state")
    ResponseEntity<StaffFollowupReceipt> finish(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id,
        @RequestBody FinishStaffFollowup input){
        return ok(service.finish(SchoolDirectory.subject(jwt),school,id,input));
    }
    private static <T> ResponseEntity<T> ok(T body){return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(body);}
}

enum StaffFollowupKind { CHECK_SHARED_EQUIPMENT,PREPARE_SHARED_MATERIALS,REVIEW_ROOM_SETUP,REVIEW_SUPPLY_LEVEL,CHECK_RESOURCE_RETURN }
enum StaffFollowupPriority { NORMAL,HIGH }
enum StaffFollowupState { OPEN,COMPLETED,DISMISSED }
record StaffFollowupCapability(LocalDate schoolToday,String timezone,LocalDate latestDueOn){}
record StaffFollowup(UUID id,String kind,String priority,LocalDate dueOn,String timezone,String state,long revision){}
record StaffFollowupReceipt(UUID id,String state,long revision){}
record StaffFollowupSave(StaffFollowup followup,boolean created){}
record StaffFollowupReplay(UUID id,boolean matches){}

@JsonDeserialize(using=NewStaffFollowup.Decode.class)
record NewStaffFollowup(UUID operationId,StaffFollowupKind kind,StaffFollowupPriority priority,LocalDate dueOn,
    LocalDate expectedSchoolDay,String expectedTimezone){
    static final class Decode extends JsonDeserializer<NewStaffFollowup>{
        @Override public NewStaffFollowup deserialize(JsonParser p,DeserializationContext c)throws IOException{
            var fields=FollowupJson.read(p,c,Set.of("operationId","kind","priority","dueOn","expectedSchoolDay","expectedTimezone"),false);
            try{
                var raw=fields.get("operationId");
                var operation=UUID.fromString(raw);
                if(!operation.toString().equalsIgnoreCase(raw))throw new IllegalArgumentException();
                var zone=fields.get("expectedTimezone");
                if(zone.length()>64||!ZoneId.of(zone).getId().equals(zone))throw new IllegalArgumentException();
                return new NewStaffFollowup(operation,StaffFollowupKind.valueOf(fields.get("kind")),
                    StaffFollowupPriority.valueOf(fields.get("priority")),FollowupJson.day(fields.get("dueOn")),
                    FollowupJson.day(fields.get("expectedSchoolDay")),zone);
            }catch(IllegalArgumentException|DateTimeException invalid){
                return c.reportInputMismatch(NewStaffFollowup.class,"Invalid follow-up selection");
            }
        }
    }
}

@JsonDeserialize(using=FinishStaffFollowup.Decode.class)
record FinishStaffFollowup(long expectedRevision,StaffFollowupState state){
    static final class Decode extends JsonDeserializer<FinishStaffFollowup>{
        @Override public FinishStaffFollowup deserialize(JsonParser p,DeserializationContext c)throws IOException{
            var fields=FollowupJson.read(p,c,Set.of("expectedRevision","state"),true);
            try{
                var state=StaffFollowupState.valueOf(fields.get("state"));
                var revision=Long.parseLong(fields.get("expectedRevision"));
                if(state==StaffFollowupState.OPEN||revision<1||revision>2)throw new IllegalArgumentException();
                return new FinishStaffFollowup(revision,state);
            }catch(IllegalArgumentException invalid){
                return c.reportInputMismatch(FinishStaffFollowup.class,"Invalid follow-up transition selection");
            }
        }
    }
}

final class FollowupJson {
    private FollowupJson(){}
    static Map<String,String> read(JsonParser p,DeserializationContext c,Set<String> names,boolean integerRevision)throws IOException{
        if(p.currentToken()!=JsonToken.START_OBJECT)return bad(c);
        Map<String,String> fields=new HashMap<>();
        while(p.nextToken()!=JsonToken.END_OBJECT){
            if(p.currentToken()!=JsonToken.FIELD_NAME)return bad(c);
            var key=p.currentName();
            if(!names.contains(key)||fields.containsKey(key))return bad(c);
            var expected=integerRevision&&key.equals("expectedRevision")?JsonToken.VALUE_NUMBER_INT:JsonToken.VALUE_STRING;
            if(p.nextToken()!=expected)return bad(c);
            var value=p.getText();
            if(value.length()>64)return bad(c);
            fields.put(key,value);
        }
        if(fields.size()!=names.size()||p.nextToken()!=null)return bad(c);
        return fields;
    }
    private static <T> T bad(DeserializationContext c)throws IOException{
        return c.reportInputMismatch(FollowupJson.class,"Expected only the exact follow-up fields once");
    }
    static LocalDate day(String value){
        if(!value.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}"))throw new IllegalArgumentException();
        var day=LocalDate.parse(value);
        if(!supportedDay(day))throw new IllegalArgumentException();
        return day;
    }
    static boolean supportedDay(LocalDate day){return day.getYear()>=1&&day.getYear()<=9999;}
}

@Service
class StaffFollowupService {
    private static final String MODULE="staff_followups", OWN=MODULE+".own";
    private static final String ROW="id,kind,priority,due_on,timezone,state,revision";
    private static final String TABLE=" from school_staff_followup where school_id=:school and staff_subject=:actor";
    private final JdbcClient db;
    private final SchoolService schools;
    StaffFollowupService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional(readOnly=true)
    StaffFollowupCapability capabilities(String actor,UUID school){
        access(actor,school);
        var zone=timezone(school,false);
        var day=today(zone);
        schools.require(actor,school,OWN);
        return new StaffFollowupCapability(day,zone,day.plusDays(90));
    }
    @Transactional(readOnly=true)
    List<StaffFollowup> mine(String actor,UUID school,StaffFollowupState state,int limit,LocalDate afterDue,UUID afterId){
        access(actor,school);
        var query=query("select "+ROW+TABLE+(state==null?"":" and state=:state")
            +(afterDue==null?"":" and (due_on,id)>(:afterDay,:afterId)")+" order by due_on,id limit :limit",actor,school)
            .param("limit",limit);
        if(state!=null) query.param("state",state.name());
        if(afterDue!=null) query.param("afterDay",afterDue).param("afterId",afterId);
        var rows=query.query(StaffFollowup.class).list();
        schools.require(actor,school,OWN);
        return rows;
    }
    @Transactional(readOnly=true)
    StaffFollowup exact(String actor,UUID school,UUID id){
        access(actor,school);
        var row=load(actor,school,id,false);
        schools.require(actor,school,OWN);
        return row;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    StaffFollowup observeCreation(String actor,UUID school,NewStaffFollowup input){
        access(actor,school);
        // Use the creator's module -> school -> actor-operation lock order.
        // The original reviewed clock belongs to the stored receipt, not today's action window.
        timezone(school,true);
        schools.require(actor,school,OWN);
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as followup_operation_lock")
            .param("key","eduverse:staff-followup:"+school+":"+actor+":"+input.operationId()).query(Integer.class).single();
        schools.require(actor,school,OWN);
        var row=query("select "+ROW+TABLE+" and operation_id=:operation and kind=:kind and priority=:priority"
            +" and due_on=:due and created_school_day=:day and timezone=:zone",actor,school)
            .param("operation",input.operationId()).param("kind",input.kind().name()).param("priority",input.priority().name())
            .param("due",input.dueOn()).param("day",input.expectedSchoolDay()).param("zone",input.expectedTimezone())
            .query(StaffFollowup.class).optional();
        // Fresh authorization precedes both successful and unavailable classification.
        schools.require(actor,school,OWN);
        return row.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    @Transactional
    StaffFollowupSave create(String actor,UUID school,NewStaffFollowup input){
        access(actor,school);
        // Module -> school timezone -> operation. Setting writers never take the operation lock.
        var zone=timezone(school,true);
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as followup_operation_lock")
            .param("key","eduverse:staff-followup:"+school+":"+actor+":"+input.operationId()).query(Integer.class).single();
        schools.require(actor,school,OWN);
        var previous=query("select id,(kind=:kind and priority=:priority and due_on=:due and created_school_day=:day"
            +" and timezone=:reviewZone) as matches"+TABLE+" and operation_id=:operation for share",actor,school)
            .param("kind",input.kind().name()).param("priority",input.priority().name()).param("due",input.dueOn())
            .param("day",input.expectedSchoolDay()).param("reviewZone",input.expectedTimezone()).param("operation",input.operationId())
            .query(StaffFollowupReplay.class).optional();
        schools.require(actor,school,OWN);
        if(previous.isPresent()){
            var saved=previous.get();
            if(!saved.matches())throw conflict();
            var current=load(actor,school,saved.id(),false);
            schools.require(actor,school,OWN);
            // This is a receipt lookup, not renewed authority to create on the old date.
            return new StaffFollowupSave(current,false);
        }
        var day=today(zone);
        requireReviewedClock(input,day,zone);
        if(input.dueOn().isBefore(day)||input.dueOn().isAfter(day.plusDays(90)))throw conflict();
        var row=query("""
            insert into school_staff_followup(school_id,id,staff_subject,operation_id,kind,priority,due_on,created_school_day,timezone)
            values(:school,:id,:actor,:operation,:kind,:priority,:due,:day,:zone) returning
            """+ROW,actor,school)
            .param("id",UUID.randomUUID()).param("operation",input.operationId()).param("kind",input.kind().name())
            .param("priority",input.priority().name()).param("due",input.dueOn()).param("day",day).param("zone",zone)
            .query(StaffFollowup.class).single();
        schools.require(actor,school,OWN);
        requireReviewedClock(input,today(zone),zone);
        audit(actor,school,row.id(),"staff.followup.created");
        return new StaffFollowupSave(row,true);
    }
    @Transactional
    StaffFollowupReceipt finish(String actor,UUID school,UUID id,FinishStaffFollowup input){
        access(actor,school);
        var row=load(actor,school,id,true);
        schools.require(actor,school,OWN);
        if(!row.state().equals("OPEN")||row.revision()!=input.expectedRevision())throw conflict();
        var receipt=query("""
            update school_staff_followup set state=:state,revision=revision+1
            where school_id=:school and staff_subject=:actor and id=:id and state='OPEN' and revision=:revision
            returning id,state,revision
            """,actor,school).param("id",id).param("state",input.state().name()).param("revision",input.expectedRevision())
            .query(StaffFollowupReceipt.class).optional().orElseThrow(StaffFollowupService::conflict);
        schools.require(actor,school,OWN);
        audit(actor,school,id,input.state()==StaffFollowupState.COMPLETED?"staff.followup.completed":"staff.followup.dismissed");
        return receipt;
    }
    private StaffFollowup load(String actor,UUID school,UUID id,boolean lock){
        return query("select "+ROW+TABLE+" and id=:id"+(lock?" for update":""),actor,school)
            .param("id",id).query(StaffFollowup.class).optional().orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }
    private void access(String actor,UUID school){
        schools.scope(school);
        SchoolModuleService.lock(db,school,MODULE,true);
        schools.require(actor,school,OWN);
        db.sql("select set_config('eduverse.staff_followup_actor',:actor,true)").param("actor",actor).query(String.class).single();
    }
    private String timezone(UUID school,boolean lock){
        return db.sql("select timezone from school where id=:school and active"+(lock?" for share":""))
            .param("school",school).query(String.class).optional().orElseThrow(()->new ResponseStatusException(HttpStatus.FORBIDDEN));
    }
    private LocalDate today(String timezone){
        return db.sql("select (clock_timestamp() at time zone :zone)::date").param("zone",timezone).query(LocalDate.class).single();
    }
    private static void requireReviewedClock(NewStaffFollowup input,LocalDate day,String zone){
        if(!input.expectedSchoolDay().equals(day)||!input.expectedTimezone().equals(zone))throw conflict();
    }
    private void audit(String actor,UUID school,UUID id,String action){
        query("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,occurred_at)
            values(:audit,:school,:actor,:action,:id,clock_timestamp())
            """,actor,school).param("audit",UUID.randomUUID()).param("id",id).param("action",action).update();
    }
    private JdbcClient.StatementSpec query(String sql,String actor,UUID school){return db.sql(sql).param("school",school).param("actor",actor);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
