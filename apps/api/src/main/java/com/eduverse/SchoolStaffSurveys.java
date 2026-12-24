package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import com.fasterxml.jackson.databind.node.JsonNodeFactory;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import java.io.IOException;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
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

@RestController
@RequestMapping("/api/v1/schools/{school}")
class SchoolStaffSurveys {
    private static final String STAFF="/staff-surveys", ITEM=STAFF+"/{survey}", MINE="/my-staff-surveys", BALLOT=MINE+"/{survey}";
    private final SchoolStaffSurveyService service;
    SchoolStaffSurveys(SchoolStaffSurveyService service){this.service=service;}

    @GetMapping(STAFF+"/capabilities")
    ResponseEntity<StaffSurveyCapabilities> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school){
        return ok(service.capabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping(STAFF)
    ResponseEntity<List<StaffSurveySummary>> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after){
        return ok(service.list(SchoolDirectory.subject(jwt),school,limit,after));
    }
    @PostMapping(STAFF)
    ResponseEntity<StaffSurveyReceipt> create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@RequestBody StaffSurveyInput input){
        input.exact("title","questions");
        return result(HttpStatus.CREATED,service.save(SchoolDirectory.subject(jwt),school,null,input.title(),input.questions(),0));
    }
    @GetMapping(ITEM)
    ResponseEntity<StaffSurveyDefinition> author(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID survey){
        return ok(service.author(SchoolDirectory.subject(jwt),school,survey));
    }
    @PutMapping(ITEM)
    ResponseEntity<StaffSurveyReceipt> edit(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID survey,
        @RequestBody StaffSurveyInput input){
        input.exact("title","questions","expectedRevision");
        return ok(service.save(SchoolDirectory.subject(jwt),school,survey,input.title(),input.questions(),input.revision()));
    }
    @PutMapping(ITEM+"/state")
    ResponseEntity<StaffSurveyReceipt> state(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID survey,
        @RequestBody StaffSurveyInput input){
        input.exact("state","expectedRevision");
        return ok(service.change(SchoolDirectory.subject(jwt),school,survey,input.target(),input.revision()));
    }
    @GetMapping(ITEM+"/results")
    ResponseEntity<StaffSurveyResults> results(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID survey){
        return ok(service.results(SchoolDirectory.subject(jwt),school,survey));
    }
    @GetMapping(MINE)
    ResponseEntity<List<StaffSurveyInvitation>> invitations(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after){
        return ok(service.invitations(SchoolDirectory.subject(jwt),school,limit,after));
    }
    @GetMapping(BALLOT)
    ResponseEntity<StaffSurveyBallotView> ballot(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID survey){
        return ok(service.ballot(SchoolDirectory.subject(jwt),school,survey));
    }
    @PostMapping(BALLOT+"/responses")
    ResponseEntity<StaffSurveySubmitted> submit(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID survey,
        @RequestBody StaffSurveyInput input){
        input.exact("operationId","picks");
        boolean created=service.submit(SchoolDirectory.subject(jwt),school,survey,input.operation(),input.picks());
        return result(created?HttpStatus.CREATED:HttpStatus.OK,new StaffSurveySubmitted(true));
    }
    private static <T> ResponseEntity<T> result(HttpStatus status,T data){return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(data);}
    private static <T> ResponseEntity<T> ok(T data){return result(HttpStatus.OK,data);}
}

record StaffSurveyCapabilities(boolean canManage,boolean canRespond,boolean canReadResults,String privacyNotice,String authorGuidance) {}
record StaffSurveyQuestion(String prompt,List<String> choices) {}
record StaffSurveySummary(UUID id,String title,String state,long revision) {}
record StaffSurveyReceipt(UUID id,String state,long revision) {}
record StaffSurveyDefinition(UUID id,String title,String state,long revision,List<StaffSurveyQuestion> questions) {}
record StaffSurveyInvitation(UUID id,String title) {}
record StaffSurveyBallotView(UUID id,String title,String state,boolean submitted,List<StaffSurveyQuestion> questions,String privacyNotice) {}
record StaffSurveySubmitted(boolean submitted) {}
record StaffSurveyCount(int choiceIndex,String label,long count) {}
record StaffSurveyResultItem(int questionIndex,String prompt,String status,@JsonInclude(JsonInclude.Include.ALWAYS) List<StaffSurveyCount> counts) {}
record StaffSurveyResults(UUID id,String title,String privacyNotice,List<StaffSurveyResultItem> questions) {}
record StaffSurveyRow(UUID id,String title,String state,long revision,String definition) {}
record StaffSurveyStoredPick(int questionIndex,int choiceIndex,long count) {}

@JsonDeserialize(using=StaffSurveyInput.Decoder.class)
record StaffSurveyInput(JsonNode body) {
    void exact(String...fields){exact(body,fields);}
    private static void exact(JsonNode object,String...fields){
        var names=new HashSet<String>();object.fieldNames().forEachRemaining(names::add);
        if(!object.isObject()||!names.equals(Set.of(fields)))throw SchoolStaffSurveyService.invalid();
    }
    private static String text(JsonNode field,int max) {
        if(field==null||!field.isTextual())throw SchoolStaffSurveyService.invalid();
        var value=field.textValue();
        if(value.isBlank()||value.length()>max||value.codePoints().anyMatch(c->Character.isISOControl(c)
             ||Character.getType(c)==Character.FORMAT||Character.getType(c)==Character.LINE_SEPARATOR||Character.getType(c)==Character.PARAGRAPH_SEPARATOR))
            throw SchoolStaffSurveyService.invalid();
        return value.strip();
    }
    String title(){return text(body.get("title"),120);}
    long revision(){
        var value=body.get("expectedRevision");
        if(value==null||!value.isIntegralNumber()||!value.canConvertToLong()||value.longValue()<0||value.longValue()>9_007_199_254_740_990L)
            throw SchoolStaffSurveyService.invalid();
        return value.longValue();
    }
    String target(){
        var value=text(body.get("state"),8);
        if(!Set.of("OPEN","CLOSED").contains(value))throw SchoolStaffSurveyService.invalid();
        return value;
    }
    UUID operation(){
        var value=text(body.get("operationId"),36);
        if(!value.matches("[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}"))throw SchoolStaffSurveyService.invalid();
        return UUID.fromString(value);
    }
    List<StaffSurveyQuestion> questions(){
        var questions=body.get("questions");
        if(questions==null||!questions.isArray()||questions.isEmpty()||questions.size()>8)throw SchoolStaffSurveyService.invalid();
        var prepared=new ArrayList<StaffSurveyQuestion>();
        for(var node:questions) {
            exact(node,"prompt","choices");
            var values=node.get("choices");
            if(!values.isArray()||values.size()<2||values.size()>5)throw SchoolStaffSurveyService.invalid();
            var seen=new HashSet<String>();var choices=new ArrayList<String>();
            for(var value:values) {
                var choice=text(value,80);
                if(!seen.add(choice.toLowerCase(Locale.ROOT)))throw SchoolStaffSurveyService.invalid();
                choices.add(choice);
            }
            prepared.add(new StaffSurveyQuestion(text(node.get("prompt"),200),List.copyOf(choices)));
        }
        return List.copyOf(prepared);
    }
    List<Integer> picks(){
        var nodes=body.get("picks");
        if(nodes==null||!nodes.isArray()||nodes.isEmpty()||nodes.size()>8)throw SchoolStaffSurveyService.invalid();
        var list=new ArrayList<Integer>();
        for(var v:nodes) {
            if(!v.isIntegralNumber()||!v.canConvertToInt()||v.intValue()<0||v.intValue()>4)throw SchoolStaffSurveyService.invalid();
            list.add(v.intValue());
        }
        return List.copyOf(list);
    }
    static class Decoder extends JsonDeserializer<StaffSurveyInput> {
        @Override public StaffSurveyInput deserialize(JsonParser parser,DeserializationContext context)throws IOException {
            if(!parser.isExpectedStartObjectToken())return invalid(context);
            return new StaffSurveyInput(node(parser,context,0,new int[]{0}));
        }
        private static JsonNode node(JsonParser p,DeserializationContext ctx,int depth,int[] count)throws IOException {
            if(depth>4||++count[0]>120||p.currentToken()==null)return invalid(ctx);
            var factory=JsonNodeFactory.instance;
            return switch(p.currentToken()) {
                case START_OBJECT -> {
                    var o=factory.objectNode();
                    while(p.nextToken()==JsonToken.FIELD_NAME) {
                        var key=p.currentName();
                        if(o.size()>=3||key.length()>24||o.has(key))yield invalid(ctx);
                        p.nextToken();o.set(key,node(p,ctx,depth+1,count));
                    }
                    if(p.currentToken()!=JsonToken.END_OBJECT)yield invalid(ctx);
                    yield o;
                }
                case START_ARRAY -> {
                    var a=factory.arrayNode();
                    while(p.nextToken()!=JsonToken.END_ARRAY) {
                        if(a.size()>=8)yield invalid(ctx);
                        a.add(node(p,ctx,depth+1,count));
                    }
                    yield a;
                }
                case VALUE_STRING -> p.getTextLength()<=200?factory.textNode(p.getText()):invalid(ctx);
                case VALUE_NUMBER_INT -> p.getTextLength()<=17?factory.numberNode(p.getBigIntegerValue()):invalid(ctx);
                default -> invalid(ctx);
            };
        }
        private static <T> T invalid(DeserializationContext context)throws IOException {
            return context.reportInputMismatch(StaffSurveyInput.class,"Invalid bounded staff survey request");
        }
    }
}

@Service
class SchoolStaffSurveyService {
    private static final String MANAGE="surveys.manage", RESPOND="surveys.respond", RESULTS="surveys.results.read";
    private static final String SCOPE=" where school_id=:school and id=:survey";
    private static final String SURVEY=" from school_staff_survey where school_id=:school";
    private static final String BALLOT=" from school_staff_survey_ballot where school_id=:school and survey_id=:survey";
    private static final String OWN=BALLOT+" and respondent_subject=:actor";
    private static final String RECEIPT="id,state,revision";
    static final String NOTICE="Confidential, not anonymous. Your staff account is used to prevent duplicate responses. Only sufficiently large combined results are available to authorized staff.";
    static final String GUIDANCE="Ask about school work only. Do not include student or staff names, contact details, health information, or other sensitive personal information.";
    private static final long MINIMUM_GROUP=5;
    private final JdbcClient db;
    private final SchoolService schools;
    private final ObjectMapper json;
    SchoolStaffSurveyService(JdbcClient db,SchoolService schools,ObjectMapper json){this.db=db;this.schools=schools;this.json=json;}

    @Transactional
    StaffSurveyCapabilities capabilities(String actor,UUID school){
        scope(school);
        boolean manage=schools.hasPermission(actor,school,MANAGE),respond=schools.hasPermission(actor,school,RESPOND),
            read=schools.hasPermission(actor,school,RESULTS);
        if(!manage&&!respond&&!read)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        return new StaffSurveyCapabilities(manage,respond,read,NOTICE,GUIDANCE);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<StaffSurveySummary> list(String actor,UUID school,int limit,UUID after) {
        currentManageScope(actor,school);
        var rows=page("select id,title,state,revision"+SURVEY,school,limit,after).query(StaffSurveySummary.class).list();
        schools.require(actor,school,MANAGE);
        return rows;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    StaffSurveyDefinition author(String actor,UUID school,UUID survey){
        currentManageScope(actor,school);
        final StaffSurveyRow row;
        try {
            row=survey(school,survey,false);
        } catch(ResponseStatusException absent){
            if(absent.getStatusCode()==HttpStatus.NOT_FOUND) schools.require(actor,school,MANAGE);
            throw absent;
        }
        schools.require(actor,school,MANAGE);
        return new StaffSurveyDefinition(row.id(),row.title(),row.state(),row.revision(),definition(row));
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    StaffSurveyReceipt save(String actor,UUID school,UUID survey,String title,List<StaffSurveyQuestion> questions,long expected){
        boolean creating=survey==null;
        if(creating)currentManageScope(actor,school);
        else access(actor,school,MANAGE);
        var definition=encode(questions);
        if(creating)survey=UUID.randomUUID();
        else {
            var row=survey(school,survey,true);
            schools.require(actor,school,MANAGE);
            if(!row.state().equals("DRAFT")||row.revision()!=expected)throw conflict();
        }
        var statement=creating?db.sql("""
            insert into school_staff_survey(school_id,id,title,definition)
              values(:school,:survey,:title,cast(:definition as jsonb)) returning id,state,revision
            """):db.sql("update school_staff_survey set title=:title,definition=cast(:definition as jsonb),revision=revision+1"+
                SCOPE+" returning "+RECEIPT);
        var saved=exact(statement,school,survey).param("title",title).param("definition",definition).query(StaffSurveyReceipt.class).single();
        schools.require(actor,school,MANAGE);
        audit(actor,school,survey,creating?"survey.draft.created":"survey.draft.edited");
        if(creating){
            // The audit insert may wait after draft insertion. Do not commit
            // or return a receipt under a former effective manager grant.
            schools.require(actor,school,MANAGE);
            var current=survey(school,survey,false);
            schools.require(actor,school,MANAGE);
            if(!saved.equals(new StaffSurveyReceipt(survey,"DRAFT",0))||
                !current.id().equals(saved.id())||!current.state().equals(saved.state())||
                current.revision()!=saved.revision()||!current.title().equals(title)||
                !definition(current).equals(questions))throw conflict();
        }
        return saved;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    StaffSurveyReceipt change(String actor,UUID school,UUID survey,String target,long expected){
        currentManageScope(actor,school);
        final StaffSurveyRow row;
        try {
            row=survey(school,survey,true);
        } catch(ResponseStatusException absent){
            if(absent.getStatusCode()==HttpStatus.NOT_FOUND) schools.require(actor,school,MANAGE);
            throw absent;
        }
        schools.require(actor,school,MANAGE);
        boolean valid=(row.state().equals("DRAFT")&&target.equals("OPEN"))||(row.state().equals("OPEN")&&target.equals("CLOSED"));
        if(!valid||row.revision()!=expected)throw conflict();
        var saved=exact(db.sql("update school_staff_survey set state=:state,revision=revision+1"+
            SCOPE+" returning "+RECEIPT),school,survey).param("state",target).query(StaffSurveyReceipt.class).single();
        schools.require(actor,school,MANAGE);
        if(!saved.equals(new StaffSurveyReceipt(survey,target,expected+1)))throw conflict();
        audit(actor,school,survey,target.equals("OPEN")?"survey.published":"survey.closed");
        // The audit insert may wait after the state update. Lose the entire
        // transition rather than commit it under a former effective grant.
        schools.require(actor,school,MANAGE);
        var current=survey(school,survey,false);
        schools.require(actor,school,MANAGE);
        if(!current.id().equals(saved.id())||!current.state().equals(saved.state())||
            current.revision()!=saved.revision()||!current.title().equals(row.title())||
            !current.definition().equals(row.definition()))throw conflict();
        return saved;
    }
    @Transactional
    List<StaffSurveyInvitation> invitations(String actor,UUID school,int limit,UUID after){
        access(actor,school,RESPOND);
        return page("select id,title"+SURVEY+" and state='OPEN'",school,limit,after).query(StaffSurveyInvitation.class).list();
    }
    @Transactional
    StaffSurveyBallotView ballot(String actor,UUID school,UUID survey){
        access(actor,school,RESPOND);
        var row=survey(school,survey,false);
        schools.require(actor,school,RESPOND);
        if(row.state().equals("DRAFT"))throw notFound();
        var submitted=exact(db.sql("select exists(select 1"+OWN+")"),school,survey).param("actor",actor).query(Boolean.class).single();
        return new StaffSurveyBallotView(row.id(),row.title(),row.state(),submitted,
            row.state().equals("OPEN")?definition(row):List.of(),NOTICE);
    }
    @Transactional
    boolean submit(String actor,UUID school,UUID survey,UUID operation,List<Integer> picks){
        access(actor,school,RESPOND);
        var row=survey(school,survey,true);
        schools.require(actor,school,RESPOND);
        if(row.state().equals("DRAFT"))throw notFound();
        var encoded=encode(picks);
        var prior=exact(db.sql("select (operation_id=:op and picks=cast(:picks as jsonb)) matches"+OWN),school,survey)
            .param("op",operation).param("picks",encoded).param("actor",actor).query(Boolean.class).optional();
        if(prior.isPresent()) {
            if(!prior.get())throw conflict();
            return false;
        }
        if(!row.state().equals("OPEN"))throw conflict();
        var questions=definition(row);
        if(picks.size()!=questions.size())throw invalid();
        for(int index=0;index<picks.size();index++)if(picks.get(index)>=questions.get(index).choices().size())throw invalid();
        exact(db.sql("""
            insert into school_staff_survey_ballot(school_id,survey_id,respondent_subject,operation_id,picks)
            values(:school,:survey,:actor,:op,cast(:picks as jsonb))
            """),school,survey).param("actor",actor).param("op",operation).param("picks",encoded).update();
        // Ballot rows are intentionally not copied into the general school audit.
        schools.require(actor,school,RESPOND);
        return true;
    }
    @Transactional
    StaffSurveyResults results(String actor,UUID school,UUID survey) {
        access(actor,school,RESULTS);
        var row=survey(school,survey,false);
        schools.require(actor,school,RESULTS);
        if(!row.state().equals("CLOSED"))throw notFound();
        var questions=definition(row);
        var counts=exact(db.sql("""
            select (pick.seq-1)::integer question_index,pick.item::text::integer choice_index,count(*) vote_count
            from school_staff_survey_ballot b cross join lateral jsonb_array_elements(b.picks) with ordinality as pick(item,seq)
            where b.school_id=:school and b.survey_id=:survey group by pick.seq,pick.item
            """),school,survey).query((r,n)->new StaffSurveyStoredPick(r.getInt("question_index"),r.getInt("choice_index"),r.getLong("vote_count")))
            .list();
        long[][] tally=new long[questions.size()][];
        for(int i=0;i<tally.length;i++)tally[i]=new long[questions.get(i).choices().size()];
        for(var cell:counts)tally[cell.questionIndex()][cell.choiceIndex()]=cell.count();
        var published=new ArrayList<StaffSurveyResultItem>();
        for(int idx=0;idx<tally.length;idx++) {
            int nonzero=0;boolean sparse=false;
            for(long cell:tally[idx])if(cell>0){nonzero++;if(cell<MINIMUM_GROUP)sparse=true;}
            List<StaffSurveyCount> histogram=null;
            if(nonzero>=2&&!sparse) {
                var visible=new ArrayList<StaffSurveyCount>();
                for(int choice=0;choice<tally[idx].length;choice++)visible.add(new StaffSurveyCount(choice,questions.get(idx).choices().get(choice),tally[idx][choice]));
                histogram=List.copyOf(visible);
            }
            published.add(new StaffSurveyResultItem(idx,questions.get(idx).prompt(),histogram==null?"SUPPRESSED":"AVAILABLE",histogram));
        }
        schools.require(actor,school,RESULTS);
        return new StaffSurveyResults(survey,row.title(),NOTICE,List.copyOf(published));
    }
    private StaffSurveyRow survey(UUID school,UUID survey,boolean writing){
        return exact(db.sql("select id,title,state,revision,definition::text from school_staff_survey"+SCOPE+
            (writing?" for update":" for share")),school,survey).query(StaffSurveyRow.class).optional().orElseThrow(SchoolStaffSurveyService::notFound);
    }
    private List<StaffSurveyQuestion> definition(StaffSurveyRow row){
        try{return json.readValue(row.definition(),new TypeReference<List<StaffSurveyQuestion>>(){});}
        catch(IOException invalid){throw new IllegalStateException("Invalid stored survey definition",invalid);}
    }
    private String encode(Object value) {
        try{return json.writeValueAsString(value);}
        catch(IOException invalid){throw new IllegalStateException("Cannot encode survey value",invalid);}
    }
    private JdbcClient.StatementSpec page(String base,UUID school,int limit,UUID after){
        var q=db.sql(base+(after==null?"":" and id>:after")+" order by id limit :limit").param("school",school).param("limit",limit);
        return after==null?q:q.param("after",after);
    }
    private static JdbcClient.StatementSpec exact(JdbcClient.StatementSpec q,UUID school,UUID survey){return q.param("school",school).param("survey",survey);}
    private void scope(UUID school){schools.scope(school);SchoolModuleService.lock(db,school,"surveys",true);}
    private void access(String actor,UUID school,String p){scope(school);schools.require(actor,school,p);}
    private void currentManageScope(String actor,UUID school){
        schools.scope(school);
        // Denied callers must not wait on a module writer. Recheck the same
        // existing effective permission after the shared module key.
        schools.require(actor,school,MANAGE);
        SchoolModuleService.lock(db,school,"surveys",true);
        schools.require(actor,school,MANAGE);
    }
    private void audit(String actor,UUID school,UUID survey,String action){
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,occurred_at)
            values(:id,:school,:actor,:action,:survey,clock_timestamp())
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor).param("action",action).param("survey",survey).update();
    }
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
}
