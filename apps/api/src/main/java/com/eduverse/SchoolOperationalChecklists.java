package com.eduverse;

import com.fasterxml.jackson.annotation.JsonAnySetter;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.io.IOException;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.format.DateTimeParseException;
import java.util.HashSet;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.util.MultiValueMap;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/operational-checklists")
class SchoolOperationalChecklists {
    private static final String TEMPLATES="/templates", TEMPLATE=TEMPLATES+"/{kind}", DAY=TEMPLATE+"/days/{day}";
    private final OperationalChecklistService service;
    SchoolOperationalChecklists(OperationalChecklistService service){this.service=service;}

    @GetMapping("/capabilities")
    ResponseEntity<OperationalChecklistCapabilities> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school){
        return ok(service.capabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping(TEMPLATES)
    ResponseEntity<List<OperationalChecklistTemplate>> templates(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school){
        return ok(service.templates(SchoolDirectory.subject(jwt),school));
    }
    @PutMapping(TEMPLATE)
    ResponseEntity<OperationalChecklistReceipt> configure(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable OperationalChecklistKind kind,@Valid @RequestBody OperationalChecklistConfiguration input){
        return ok(service.configure(SchoolDirectory.subject(jwt),school,kind,input));
    }
    @PostMapping(TEMPLATE+"/retire")
    ResponseEntity<OperationalChecklistReceipt> retire(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable OperationalChecklistKind kind,@Valid @RequestBody OperationalChecklistRevision input){
        return ok(service.retire(SchoolDirectory.subject(jwt),school,kind,input.expectedRevision()));
    }
    @GetMapping(DAY)
    ResponseEntity<OperationalChecklistDay> day(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable OperationalChecklistKind kind,@PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate day){
        return ok(service.day(SchoolDirectory.subject(jwt),school,kind,day));
    }
    @GetMapping(DAY+"/history")
    ResponseEntity<OperationalChecklistHistory> history(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable OperationalChecklistKind kind,@PathVariable String day,@RequestParam MultiValueMap<String,String> query){
        return ok(service.history(SchoolDirectory.subject(jwt),school,kind,
            OperationalChecklistHistorySelection.canonicalDay(day),OperationalChecklistHistorySelection.parse(query)));
    }
    @PutMapping(DAY+"/start")
    ResponseEntity<OperationalChecklistReceipt> start(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable OperationalChecklistKind kind,@PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate day,
            @Valid @RequestBody OperationalChecklistRevision input){
        return ok(service.start(SchoolDirectory.subject(jwt),school,kind,day,input.expectedRevision()));
    }
    @PutMapping(DAY+"/items/{code}")
    ResponseEntity<OperationalChecklistReceipt> check(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable OperationalChecklistKind kind,@PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate day,
            @PathVariable OperationalChecklistCode code,@Valid @RequestBody OperationalChecklistMark input){
        return ok(service.check(SchoolDirectory.subject(jwt),school,kind,day,code,input));
    }
    @PostMapping(DAY+"/close")
    ResponseEntity<OperationalChecklistReceipt> close(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable OperationalChecklistKind kind,@PathVariable @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate day,
            @Valid @RequestBody OperationalChecklistRevision input){
        return ok(service.close(SchoolDirectory.subject(jwt),school,kind,day,input.expectedRevision()));
    }
    private static <T> ResponseEntity<T> ok(T body){return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(body);}
}

enum OperationalChecklistKind { OPENING,CLOSING,FACILITY_READINESS,SUPPLIES_REVIEW }
enum OperationalChecklistCode { SHARED_AREAS_READY,CLASSROOM_LAYOUT_READY,LEARNING_SUPPLIES_READY,
    EQUIPMENT_STORED,SUPPLY_COUNT_REVIEWED,PRINT_MATERIALS_READY,ROOM_BOOKINGS_REVIEWED,MATERIALS_RETURNED,
    LOST_PROPERTY_STORED,WORKSPACE_TIDIED,SHARED_RESOURCES_RESET,NEXT_DAY_SETUP_READY }
record OperationalChecklistCapabilities(boolean canRead,boolean canConfigure,boolean canComplete,boolean canClose,LocalDate schoolToday){}
record OperationalChecklistTemplate(UUID id,String kind,long revision,long version,String state,List<String> itemCodes){}
record OperationalChecklistHeader(UUID id,String kind,long revision,long version,String state){
    OperationalChecklistReceipt receipt(){return new OperationalChecklistReceipt(id,revision,state);}
}
record OperationalChecklistDailyRow(UUID id,long templateVersion,String state,long revision){
    OperationalChecklistReceipt receipt(){return new OperationalChecklistReceipt(id,revision,state);}
}
record OperationalChecklistDay(UUID id,String kind,LocalDate day,long templateVersion,String state,long revision,List<OperationalChecklistItem> items){}
record OperationalChecklistItem(String code,boolean checked){}
record OperationalChecklistHistorySelection(UUID run,long revision,Long after){
    static LocalDate canonicalDay(String input){
        if(!input.matches("(?!0000)[0-9]{4}-[0-9]{2}-[0-9]{2}"))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        try{return LocalDate.parse(input);}
        catch(DateTimeParseException invalid){throw new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    }
    static OperationalChecklistHistorySelection parse(MultiValueMap<String,String> query){
        if(!query.containsKey("run")||!query.containsKey("revision")||
                query.keySet().stream().anyMatch(k->!k.equals("run")&&!k.equals("revision")&&!k.equals("after"))||
                query.values().stream().anyMatch(v->v.size()!=1))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        var id=query.getFirst("run");
        if(id==null||!id.matches("[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}"))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        Long after=query.containsKey("after")?number(query.getFirst("after"),2):null;
        return new OperationalChecklistHistorySelection(UUID.fromString(id),number(query.getFirst("revision"),1),after);
    }
    private static long number(String input,long minimum){
        if(input==null||!input.matches("[1-9][0-9]{0,15}"))throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        long value=Long.parseLong(input);
        if(value<minimum||value>9007199254740990L)throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return value;
    }
}
record OperationalChecklistHistory(UUID id,String kind,LocalDate day,long templateVersion,String state,long revision,
    List<OperationalChecklistHistoryItem> changes,Long nextAfter){}
record OperationalChecklistHistoryItem(long revision,String code,boolean checked){}
record OperationalChecklistReceipt(UUID id,long revision,String state){}
record OperationalChecklistConfiguration(
    @JsonDeserialize(using=OperationalChecklistRevisionToken.class) @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision,
    @NotNull @Size(min=1,max=12) List<@NotNull @Pattern(regexp="SHARED_AREAS_READY|CLASSROOM_LAYOUT_READY|LEARNING_SUPPLIES_READY|"
        +"EQUIPMENT_STORED|SUPPLY_COUNT_REVIEWED|PRINT_MATERIALS_READY|ROOM_BOOKINGS_REVIEWED|MATERIALS_RETURNED|"
        +"LOST_PROPERTY_STORED|WORKSPACE_TIDIED|SHARED_RESOURCES_RESET|NEXT_DAY_SETUP_READY") String> itemCodes){
    @JsonAnySetter void reject(String ignored,JsonNode value){throw new IllegalArgumentException("Unexpected routine field");}
}
record OperationalChecklistRevision(
    @JsonDeserialize(using=OperationalChecklistRevisionToken.class) @NotNull @Min(1) @Max(9007199254740990L) Long expectedRevision){
    @JsonAnySetter void reject(String ignored,JsonNode value){throw new IllegalArgumentException("Unexpected routine field");}
}
record OperationalChecklistMark(
    @JsonDeserialize(using=OperationalChecklistRevisionToken.class) @NotNull @Min(1) @Max(9007199254740990L) Long expectedRevision,
    @NotNull @Pattern(regexp="CHECKED|UNCHECKED") String state){
    @JsonAnySetter void reject(String ignored,JsonNode value){throw new IllegalArgumentException("Unexpected routine field");}
}
final class OperationalChecklistRevisionToken extends JsonDeserializer<Long> {
    @Override public Long deserialize(JsonParser parser,DeserializationContext context)throws IOException{
        if(!parser.hasToken(JsonToken.VALUE_NUMBER_INT))return context.reportInputMismatch(Long.class,"Expected a routine revision integer");
        return parser.getLongValue();
    }
}

@Service
class OperationalChecklistService {
    private static final String MODULE="operational_checklists", READ=MODULE+".read", CONFIGURE=MODULE+".configure",
        COMPLETE=MODULE+".complete", CLOSE=MODULE+".close";
    private static final long MAX=9007199254740990L;
    private static final int HISTORY_PAGE=12;
    private static final String HEADERS="select id,kind,revision,version,state from school_checklist_template where school_id=:school";
    private static final String DAILY="""
        select id,template_version,state,revision from school_checklist_day
        where school_id=:school and template_id=:template and on_day=:day
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    OperationalChecklistService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional(readOnly=true)
    OperationalChecklistCapabilities capabilities(String actor,UUID school){
        scope(school);
        boolean read=schools.hasPermission(actor,school,READ),configure=schools.hasPermission(actor,school,CONFIGURE),
            complete=schools.hasPermission(actor,school,COMPLETE),close=schools.hasPermission(actor,school,CLOSE);
        if(!read&&!configure&&!complete&&!close)throw forbidden();
        LocalDate today=db.sql("select (clock_timestamp() at time zone timezone)::date from school where id=:school and active")
            .param("school",school).query(LocalDate.class).optional().orElseThrow(OperationalChecklistService::forbidden);
        return new OperationalChecklistCapabilities(read,configure,complete,close,today);
    }

    @Transactional(readOnly=true)
    List<OperationalChecklistTemplate> templates(String actor,UUID school){
        access(actor,school,READ);
        var heads=db.sql(HEADERS+" order by kind").param("school",school).query(OperationalChecklistHeader.class).list();
        var result=heads.stream().map(head->new OperationalChecklistTemplate(head.id(),head.kind(),head.revision(),head.version(),
            head.state(),codes(school,head.id(),head.version()))).toList();
        schools.require(actor,school,READ);
        return result;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    OperationalChecklistReceipt configure(String actor,UUID school,OperationalChecklistKind kind,
            OperationalChecklistConfiguration input){
        if(new HashSet<>(input.itemCodes()).size()!=input.itemCodes().size())
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Duplicate routine item");
        lockMutation(actor,school,kind,CONFIGURE);
        var existing=header(school,kind,true);
        schools.require(actor,school,CONFIGURE);
        UUID id;
        long revision;
        if(existing.isEmpty()){
            assertRevision(0,input.expectedRevision());
            id=UUID.randomUUID();revision=1;
            db.sql("""
                insert into school_checklist_template(school_id,id,kind,state,revision,version)
                values(:school,:template,:kind,'ACTIVE',1,1)
                """).param("school",school).param("template",id).param("kind",kind.name()).update();
        }else{
            var old=existing.get();
            assertRevision(old.revision(),input.expectedRevision());
            if(!old.state().equals("ACTIVE"))throw conflict();
            var previousCodes=codes(school,old.id(),old.version());
            // The immutable manifest query may wait independently of the template lock.
            schools.require(actor,school,CONFIGURE);
            if(previousCodes.equals(input.itemCodes()))return old.receipt();
            id=old.id();revision=next(old.revision());
        }

        db.sql("insert into school_checklist_version(school_id,template_id,version) values(:school,:template,:version)")
            .param("school",school).param("template",id).param("version",revision).update();
        int ordinal=0;
        for(String code:input.itemCodes())db.sql("""
            insert into school_checklist_item(school_id,template_id,version,ordinal,code)
            values(:school,:template,:version,:ordinal,:code)
            """).param("school",school).param("template",id).param("version",revision)
                .param("ordinal",++ordinal).param("code",code).update();
        if(existing.isPresent())templateUpdate(school,id,"ACTIVE",input.expectedRevision(),revision,revision);
        schools.require(actor,school,CONFIGURE);
        audit(actor,school,id,null,"checklist.template.configured");
        // A late audit wait can lose authority. Keep the receipt and immutable
        // manifest tied to this exact selected kind, not a refreshed list.
        schools.require(actor,school,CONFIGURE);
        var confirmed=header(school,kind,false);
        schools.require(actor,school,CONFIGURE);
        if(confirmed.isEmpty()||!confirmed.get().equals(new OperationalChecklistHeader(id,kind.name(),revision,revision,"ACTIVE")))
            throw conflict();
        var savedCodes=codes(school,id,revision);
        schools.require(actor,school,CONFIGURE);
        if(!savedCodes.equals(input.itemCodes()))throw conflict();
        return confirmed.get().receipt();
    }

    @Transactional
    OperationalChecklistReceipt retire(String actor,UUID school,OperationalChecklistKind kind,long expected){
        lockMutation(actor,school,kind,CONFIGURE);
        var head=header(school,kind,true).orElseThrow(OperationalChecklistService::notFound);
        schools.require(actor,school,CONFIGURE);
        assertRevision(head.revision(),expected);
        if(!head.state().equals("ACTIVE"))throw conflict();
        long revision=next(head.revision());
        templateUpdate(school,head.id(),"RETIRED",expected,revision,head.version());
        schools.require(actor,school,CONFIGURE);
        audit(actor,school,head.id(),null,"checklist.template.retired");
        return new OperationalChecklistReceipt(head.id(),revision,"RETIRED");
    }

    @Transactional(readOnly=true)
    OperationalChecklistDay day(String actor,UUID school,OperationalChecklistKind kind,LocalDate day){
        access(actor,school,READ);
        var head=header(school,kind,false).orElseThrow(OperationalChecklistService::notFound);
        var row=daily(school,head.id(),day,false).orElseThrow(OperationalChecklistService::notFound);
        var items=items(school,head.id(),day,row);
        schools.require(actor,school,READ);
        return new OperationalChecklistDay(row.id(),head.kind(),day,row.templateVersion(),row.state(),row.revision(),items);
    }

    @Transactional
    OperationalChecklistHistory history(String actor,UUID school,OperationalChecklistKind kind,LocalDate day,
            OperationalChecklistHistorySelection selection){
        access(actor,school,READ);
        var head=header(school,kind,false).orElseThrow(OperationalChecklistService::notFound);
        // Hold only the exact current run. The final authorization holds no additional domain locks.
        var run=dayScope(DAILY+" and id=:run for share",school,head.id(),day).param("run",selection.run())
            .query(OperationalChecklistDailyRow.class).optional().orElseThrow(OperationalChecklistService::notFound);
        schools.require(actor,school,READ);
        assertRevision(run.revision(),selection.revision());
        long lastChange=run.revision()-(run.state().equals("CLOSED")?1:0);
        long after=selection.after()==null?1:selection.after();
        if(selection.after()!=null){
            if(after>=lastChange)throw notFound();
            if(!dayScope("""
                select exists(select 1 from school_checklist_change where school_id=:school and template_id=:template
                    and on_day=:day and template_version=:version and revision=:after)
                """,school,head.id(),day).param("version",run.templateVersion()).param("after",after)
                .query(Boolean.class).single())throw historyUnavailable();
        }
        var rows=dayScope("""
            select revision,code,checked from school_checklist_change
            where school_id=:school and template_id=:template and on_day=:day and template_version=:version
                and revision>:after and revision<=:last
            order by revision limit :limit
            """,school,head.id(),day).param("version",run.templateVersion()).param("after",after)
            .param("last",lastChange).param("limit",HISTORY_PAGE+1).query(OperationalChecklistHistoryItem.class).list();
        schools.require(actor,school,READ);
        // Start is revision one and closing has no item transition. Missing or noncontiguous evidence
        // is not an empty history; only a bounded verified page receives a continuation.
        if(rows.size()!=Math.min(HISTORY_PAGE+1,lastChange-after))throw historyUnavailable();
        for(int i=0;i<rows.size();i++)if(rows.get(i).revision()!=after+i+1)throw historyUnavailable();
        Long nextAfter=rows.size()>HISTORY_PAGE?rows.get(HISTORY_PAGE-1).revision():null;
        return new OperationalChecklistHistory(run.id(),head.kind(),day,run.templateVersion(),run.state(),run.revision(),
            List.copyOf(rows.subList(0,Math.min(rows.size(),HISTORY_PAGE))),nextAfter);
    }
    private static ResponseStatusException historyUnavailable(){
        return new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE,"Recorded item changes could not be verified");
    }

    @Transactional
    OperationalChecklistReceipt start(String actor,UUID school,OperationalChecklistKind kind,LocalDate day,long expected){
        ZoneId zone=lockMutation(actor,school,kind,COMPLETE);
        var head=header(school,kind,true).orElseThrow(OperationalChecklistService::notFound);
        var previous=daily(school,head.id(),day,true);
        stillToday(actor,school,COMPLETE,zone,day);
        if(previous.isPresent()){
            assertRevision(previous.get().templateVersion(),expected);
            return previous.get().receipt();
        }
        assertRevision(head.revision(),expected);
        if(!head.state().equals("ACTIVE"))throw conflict();
        UUID id=UUID.randomUUID();
        dayScope("""
            insert into school_checklist_day(school_id,template_id,on_day,id,template_version,state,revision)
            values(:school,:template,:day,:id,:version,'OPEN',1)
            """,school,head.id(),day).param("id",id).param("version",head.version()).update();
        stillToday(actor,school,COMPLETE,zone,day);
        audit(actor,school,id,head.id(),"checklist.day.started");
        return new OperationalChecklistReceipt(id,1,"OPEN");
    }

    @Transactional
    OperationalChecklistReceipt check(String actor,UUID school,OperationalChecklistKind kind,LocalDate day,
            OperationalChecklistCode code,OperationalChecklistMark input){
        ZoneId zone=lockMutation(actor,school,kind,COMPLETE);
        var head=header(school,kind,true).orElseThrow(OperationalChecklistService::notFound);
        var row=daily(school,head.id(),day,true).orElseThrow(OperationalChecklistService::notFound);
        stillToday(actor,school,COMPLETE,zone,day);
        openAt(row,input.expectedRevision());
        var before=items(school,head.id(),day,row).stream().filter(i->i.code().equals(code.name())).findFirst()
            .orElseThrow(OperationalChecklistService::notFound);
        boolean checked=input.state().equals("CHECKED");
        if(before.checked()==checked)return row.receipt();
        long revision=next(row.revision());
        dayScope("""
            insert into school_checklist_change(school_id,template_id,on_day,template_version,code,revision,checked)
            values(:school,:template,:day,:version,:code,:revision,:checked)
            """,school,head.id(),day).param("version",row.templateVersion()).param("code",code.name())
            .param("revision",revision).param("checked",checked).update();
        dayUpdate(school,head.id(),day,"OPEN",row.revision(),revision);
        stillToday(actor,school,COMPLETE,zone,day);
        audit(actor,school,row.id(),head.id(),checked?"checklist.day.checked":"checklist.day.unchecked");
        return new OperationalChecklistReceipt(row.id(),revision,"OPEN");
    }

    @Transactional
    OperationalChecklistReceipt close(String actor,UUID school,OperationalChecklistKind kind,LocalDate day,long expected){
        ZoneId zone=lockMutation(actor,school,kind,CLOSE);
        var head=header(school,kind,true).orElseThrow(OperationalChecklistService::notFound);
        var row=daily(school,head.id(),day,true).orElseThrow(OperationalChecklistService::notFound);
        stillToday(actor,school,CLOSE,zone,day);
        openAt(row,expected);
        var current=items(school,head.id(),day,row);
        if(current.isEmpty()||current.stream().anyMatch(item->!item.checked()))
            throw new ResponseStatusException(HttpStatus.CONFLICT,"Only a fully checked routine can be closed");
        long revision=next(row.revision());
        dayUpdate(school,head.id(),day,"CLOSED",row.revision(),revision);
        stillToday(actor,school,CLOSE,zone,day);
        audit(actor,school,row.id(),head.id(),"checklist.day.closed");
        return new OperationalChecklistReceipt(row.id(),revision,"CLOSED");
    }

    private List<String> codes(UUID school,UUID template,long version){
        return db.sql("""
            select code from school_checklist_item where school_id=:school and template_id=:template and version=:version order by ordinal
            """).param("school",school).param("template",template).param("version",version).query(String.class).list();
    }

    private List<OperationalChecklistItem> items(UUID school,UUID template,LocalDate day,OperationalChecklistDailyRow row){
        // Bound by the immutable manifest, with each index lookup limited to the exact returned run revision.
        // A new checkoff committed after the head read cannot change this projection.
        return dayScope("""
            select i.code,coalesce(latest.checked,false) as checked from school_checklist_item i
            left join lateral (
                select c.checked from school_checklist_change c
                where c.school_id=i.school_id and c.template_id=i.template_id and c.on_day=:day
                  and c.template_version=i.version and c.code=i.code and c.revision<=:revision
                order by c.revision desc limit 1
            ) latest on true
            where i.school_id=:school and i.template_id=:template and i.version=:version order by i.ordinal
            """,school,template,day).param("version",row.templateVersion()).param("revision",row.revision())
            .query(OperationalChecklistItem.class).list();
    }

    private void templateUpdate(UUID school,UUID id,String state,long expected,long revision,long version){
        if(db.sql("""
            update school_checklist_template set state=:state,revision=:revision,version=:version
            where school_id=:school and id=:template and state='ACTIVE' and revision=:expected
            """).param("school",school).param("template",id).param("state",state).param("revision",revision)
            .param("version",version).param("expected",expected).update()!=1)throw conflict();
    }
    private void dayUpdate(UUID school,UUID template,LocalDate day,String state,long expected,long revision){
        if(dayScope("""
            update school_checklist_day set state=:state,revision=:revision
            where school_id=:school and template_id=:template and on_day=:day and state='OPEN' and revision=:expected
            """,school,template,day).param("state",state).param("revision",revision).param("expected",expected).update()!=1)throw conflict();
    }
    private Optional<OperationalChecklistHeader> header(UUID school,OperationalChecklistKind kind,boolean lock){
        return db.sql(HEADERS+" and kind=:kind"+(lock?" for update":"")).param("school",school).param("kind",kind.name())
            .query(OperationalChecklistHeader.class).optional();
    }
    private Optional<OperationalChecklistDailyRow> daily(UUID school,UUID template,LocalDate day,boolean lock){
        return dayScope(DAILY+(lock?" for update":""),school,template,day).query(OperationalChecklistDailyRow.class).optional();
    }
    private JdbcClient.StatementSpec dayScope(String sql,UUID school,UUID template,LocalDate day){
        return db.sql(sql).param("school",school).param("template",template).param("day",day);
    }
    private void scope(UUID school){schools.scope(school);SchoolModuleService.lock(db,school,MODULE,true);}
    private void access(String actor,UUID school,String permission){scope(school);schools.require(actor,school,permission);}
    private ZoneId lockMutation(String actor,UUID school,OperationalChecklistKind kind,String permission){
        // All mutators use module -> school timezone -> exact kind -> template -> day. The school branding
        // writer takes only the school row; this slice never acquires another module/key afterward.
        access(actor,school,permission);
        var zone=db.sql("select timezone from school where id=:school and active for share").param("school",school)
            .query(String.class).optional().orElseThrow(OperationalChecklistService::forbidden);
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as checklist_kind_lock")
            .param("key","eduverse:operational-checklists:"+school+":"+kind.name()).query(Integer.class).single();
        schools.require(actor,school,permission);
        return ZoneId.of(zone);
    }
    private void stillToday(String actor,UUID school,String permission,ZoneId zone,LocalDate date){
        schools.require(actor,school,permission);
        LocalDate today=db.sql("select (clock_timestamp() at time zone :zone)::date").param("zone",zone.getId()).query(LocalDate.class).single();
        if(!today.equals(date))throw new ResponseStatusException(HttpStatus.CONFLICT,"This action requires the current school day");
    }
    private void audit(String actor,UUID school,UUID id,UUID parent,String action){
        var statement=db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,occurred_at)
            values(:audit,:school,:actor,:action,:id,:parent,clock_timestamp())
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor).param("action",action).param("id",id);
        if(parent==null)statement.param("parent",null,java.sql.Types.OTHER);else statement.param("parent",parent);
        statement.update();
    }
    private static void openAt(OperationalChecklistDailyRow row,long expected){
        assertRevision(row.revision(),expected);
        if(!row.state().equals("OPEN"))throw conflict();
    }
    private static void assertRevision(long actual,long expected){if(actual!=expected)throw conflict();}
    private static long next(long current){if(current>=MAX)throw conflict();return current+1;}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
}
