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
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import java.io.IOException;
import java.time.*;
import java.time.temporal.ChronoUnit;
import java.util.*;
import java.util.regex.Pattern;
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
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}")
class SchoolCanteen {
    private static final String CATEGORIES="/canteen/categories", CAT=CATEGORIES+"/{category}", MENUS=CAT+"/menus", MENU=MENUS+"/{menu}",
        MEMBER="/my-canteen/menus";
    private final SchoolCanteenService service;
    SchoolCanteen(SchoolCanteenService service){this.service=service;}

    @GetMapping("/canteen/capabilities")
    ResponseEntity<CanteenCapabilities> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school){
        return ok(service.capabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping("/my-canteen/capabilities")
    ResponseEntity<CanteenMemberCapability> memberCapabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school){
        return ok(service.memberCapability(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping(CATEGORIES)
    ResponseEntity<List<CanteenCategory>> categories(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after){
        return ok(service.categories(SchoolDirectory.subject(jwt),school,limit,after));
    }
    @PostMapping(CATEGORIES)
    ResponseEntity<CanteenCategoryReceipt> createCategory(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@RequestBody CanteenInput body) {
        body.exact("code","label");
        return created(service.createCategory(SchoolDirectory.subject(jwt),school,body.code(),body.label()));
    }
    @GetMapping(CAT)
    ResponseEntity<CanteenCategory> exactCategory(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category){
        return ok(service.exactCategory(SchoolDirectory.subject(jwt),school,category));
    }
    @PutMapping(CAT)
    ResponseEntity<CanteenCategoryReceipt> editCategory(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,
        @RequestBody CanteenInput body) {
        body.exact("label","enabled","expectedRevision");
        return ok(service.editCategory(SchoolDirectory.subject(jwt),school,category,body.label(),body.enabled(),body.revision()));
    }
    @GetMapping(CAT+"/context")
    ResponseEntity<CanteenCategoryContext> categoryContext(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category){
        return ok(service.categoryContext(SchoolDirectory.subject(jwt),school,category));
    }
    @GetMapping(MENU+"/actions")
    ResponseEntity<CanteenMenuActions> actions(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,@PathVariable UUID menu){
        return ok(service.actions(SchoolDirectory.subject(jwt),school,category,menu));
    }
    @GetMapping(CAT+"/current-on-date")
    ResponseEntity<CanteenServingDay> currentOnDate(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID category,HttpServletRequest request){
        return ok(service.currentOnDate(SchoolDirectory.subject(jwt),school,category,
            SchoolCanteenService.servingLookupDay(request.getParameterValues("day"))));
    }
    @GetMapping(MENUS)
    ResponseEntity<List<CanteenStaffMenu>> menus(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after){
        return ok(service.menus(SchoolDirectory.subject(jwt),school,category,limit,after));
    }
    @PostMapping(MENUS)
    ResponseEntity<CanteenMenuReceipt> draft(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,
        @RequestBody CanteenInput body){
        body.exact("servingOn","startsAt","endsAt","foods");
        return created(service.save(SchoolDirectory.subject(jwt),school,category,null,body.day(),body.starts(),body.ends(),body.foods(),0));
    }
    @GetMapping(MENU)
    ResponseEntity<CanteenStaffMenu> exact(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,@PathVariable UUID menu){
        return ok(service.menu(SchoolDirectory.subject(jwt),school,category,menu));
    }
    @GetMapping(MENU+"/archived-disposition")
    ResponseEntity<CanteenArchivedMenuDisposition> archivedDisposition(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID category,@PathVariable UUID menu,HttpServletRequest request){
        return ok(service.archivedDisposition(SchoolDirectory.subject(jwt),school,category,menu,
            SchoolCanteenService.servingLookupDay(request.getParameterValues("day"))));
    }
    @PutMapping(MENU)
    ResponseEntity<CanteenMenuReceipt> edit(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,@PathVariable UUID menu,
        @RequestBody CanteenInput body){
        body.exact("startsAt","endsAt","foods","expectedRevision");
        return ok(service.save(SchoolDirectory.subject(jwt),school,category,menu,null,body.starts(),body.ends(),body.foods(),body.revision()));
    }
    @PutMapping(MENU+"/state")
    ResponseEntity<CanteenMenuReceipt> state(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,@PathVariable UUID menu,
        @RequestBody CanteenInput body){
        body.exact("state","expectedRevision");
        return ok(service.change(SchoolDirectory.subject(jwt),school,category,menu,body.state(),body.revision()));
    }
    @GetMapping(MEMBER)
    ResponseEntity<List<CanteenPublishedMenu>> published(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate from,
        @RequestParam @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate to,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after){
        return ok(service.published(SchoolDirectory.subject(jwt),school,from,to,limit,after));
    }
    @GetMapping(MEMBER+"/{menu}")
    ResponseEntity<CanteenPublishedMenu> publishedExact(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID menu){
        return ok(service.publishedExact(SchoolDirectory.subject(jwt),school,menu));
    }
    private static <T> ResponseEntity<T> ok(T value){return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(value);}
    private static <T> ResponseEntity<T> created(T value){return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore()).body(value);}
}

record CanteenCapabilities(boolean canRead,boolean canConfigureCategories,boolean canDraft,boolean canPublish,LocalDate schoolToday,
    String timezone,String guidance) {}
record CanteenMemberCapability(boolean enabled,@JsonInclude(JsonInclude.Include.ALWAYS) LocalDate schoolToday,String disclaimer) {}
record CanteenCategoryContext(UUID id,String label,boolean enabled) {}
record CanteenMenuActions(boolean canEdit,boolean canPublish,boolean canAbandon,boolean canWithdraw) {}
record CanteenCategory(UUID id,String code,String label,boolean enabled,long revision) {}
record CanteenCategoryReceipt(UUID id,long revision) {}
record CanteenMenuReceipt(UUID id,String state,long revision) {}
record CanteenServingDay(UUID schoolId,UUID categoryId,LocalDate servingOn,
    @JsonInclude(JsonInclude.Include.ALWAYS) CanteenMenuReceipt current) {}
record CanteenArchivedMenuDisposition(UUID schoolId,UUID categoryId,UUID menuId,LocalDate servingOn,long revision,String disposition) {}
record CanteenArchivedMenuRow(long revision,String disposition) {}
record CanteenMenuRow(UUID id,String categoryLabel,LocalDate servingOn,String startsAt,String endsAt,String timezone,String foods,
    String state,long revision) {}
record CanteenMenuState(String authorSubject,String editorSubject,String timezone,LocalDate servingOn,
    LocalTime startsAt,LocalTime endsAt,OffsetDateTime startsInstant,OffsetDateTime endsInstant,String state,long revision) {}
record CanteenStaffMenu(UUID id,String categoryLabel,LocalDate servingOn,String startsAt,String endsAt,String timezone,List<String> foods,
    String state,long revision) {}
record CanteenPublishedMenu(UUID id,String categoryLabel,LocalDate servingOn,String startsAt,String endsAt,String timezone,List<String> foods,
    String disclaimer) {}
record CanteenSchedule(OffsetDateTime start,OffsetDateTime end) {}

@JsonDeserialize(using=CanteenInput.Decoder.class)
record CanteenInput(Map<String,Object> fields) {
    private static final Pattern NON_MENU_CLAIM=Pattern.compile(
        "\\b(?:(?:allergen|peanut|nuts?|gluten|dairy|lactose|sugar|soy|egg|fat)[\\s-]*free|allerg(?:y|ies|ens?)|safe\\s+for|diabet(?:ic|es)|heart[ -]healthy)\\b",
        Pattern.CASE_INSENSITIVE|Pattern.UNICODE_CASE);
    void exact(String... keys){if(!fields.keySet().equals(Set.of(keys)))throw SchoolCanteenService.invalid();}
    private String field(String key){
        if(!(fields.get(key) instanceof String s))throw SchoolCanteenService.invalid();
        return s;
    }
    private static String name(String s,int max) {
        if(s.isBlank()||s.length()>max||s.codePoints().anyMatch(c->Character.isISOControl(c)||c=='<'||c=='>'||c=='₹'||c=='$'||c=='€'||c=='£'
            ||Character.getType(c)==Character.FORMAT||Character.getType(c)==Character.LINE_SEPARATOR||Character.getType(c)==Character.PARAGRAPH_SEPARATOR)
            ||NON_MENU_CLAIM.matcher(s).find())throw SchoolCanteenService.invalid();
        return s.strip();
    }
    String label(){return name(field("label"),100);}
    String code(){
        var raw=field("code");
        if(raw.length()>32||!raw.strip().matches("[A-Za-z0-9][A-Za-z0-9_-]{0,31}"))throw SchoolCanteenService.invalid();
        return raw.strip().toUpperCase(Locale.ROOT);
    }
    boolean enabled(){
        if(!(fields.get("enabled") instanceof Boolean value))throw SchoolCanteenService.invalid();
        return value;
    }
    long revision(){
        if(!(fields.get("expectedRevision") instanceof Long r)||r<0||r>9_007_199_254_740_990L)throw SchoolCanteenService.invalid();
        return r;
    }
    String state(){
        var raw=field("state");
        if(!raw.equals("PUBLISHED")&&!raw.equals("WITHDRAWN"))throw SchoolCanteenService.invalid();
        return raw;
    }
    LocalDate day(){
        var d=field("servingOn");
        if(!d.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}"))throw SchoolCanteenService.invalid();
        try{return LocalDate.parse(d);}catch(DateTimeException e){throw SchoolCanteenService.invalid();}
    }
    private LocalTime time(String key){
        var t=field(key);
        if(!t.matches("(?:[01][0-9]|2[0-3]):[0-5][0-9]"))throw SchoolCanteenService.invalid();
        return LocalTime.parse(t);
    }
    LocalTime starts(){return time("startsAt");}
    LocalTime ends(){return time("endsAt");}
    List<String> foods(){
        if(!(fields.get("foods") instanceof List<?> values)||values.isEmpty())throw SchoolCanteenService.invalid();
        var seen=new HashSet<String>();var output=new ArrayList<String>();
        for(var value:values) {
            if(!(value instanceof String text))throw SchoolCanteenService.invalid();
            String food=name(text,80);
            if(!seen.add(food.toLowerCase(Locale.ROOT)))throw SchoolCanteenService.invalid();
            output.add(food);
        }
        return List.copyOf(output);
    }
    static class Decoder extends JsonDeserializer<CanteenInput>{
        @Override public CanteenInput deserialize(JsonParser p,DeserializationContext ctx)throws IOException {
            if(!p.isExpectedStartObjectToken())return invalid(ctx);
            Map<String,Object> fields=new HashMap<>();
            while(p.nextToken()==JsonToken.FIELD_NAME) {
                String key=p.currentName();
                if(fields.size()>=4||key.length()>20||fields.containsKey(key))return invalid(ctx);
                var token=p.nextToken();
                if(token==null)return invalid(ctx);
                var value=switch(token) {
                    case VALUE_STRING -> p.getTextLength()<=100?p.getText():null;
                    case VALUE_TRUE -> Boolean.TRUE;
                    case VALUE_FALSE -> Boolean.FALSE;
                    case VALUE_NUMBER_INT -> p.getTextLength()<=17&&p.getBigIntegerValue().bitLength()<=63?p.getLongValue():null;
                    case START_ARRAY -> foods(p,ctx);
                    default -> null;
                };
                if(value==null)return invalid(ctx);
                fields.put(key,value);
            }
            if(p.currentToken()!=JsonToken.END_OBJECT)return invalid(ctx);
            return new CanteenInput(Map.copyOf(fields));
        }
        private static List<String> foods(JsonParser p,DeserializationContext ctx)throws IOException {
            var values=new ArrayList<String>();
            while(p.nextToken()!=JsonToken.END_ARRAY) {
                if(values.size()>=12||p.currentToken()!=JsonToken.VALUE_STRING||p.getTextLength()>80)
                    return ctx.reportInputMismatch(CanteenInput.class,"Expected a bounded list of food names");
                values.add(p.getText());
            }
            return List.copyOf(values);
        }
        private static CanteenInput invalid(DeserializationContext ctx)throws IOException {
            return ctx.reportInputMismatch(CanteenInput.class,"Expected exact canteen fields and bounded food names");
        }
    }
}

@Service
class SchoolCanteenService {
    private static final String MODULE="canteen", READ=MODULE+".read", CAT_MANAGE=MODULE+".categories.manage",
        DRAFT=MODULE+".menus.manage", PUBLISH=MODULE+".menus.publish";
    private static final String CATS=" from school_canteen_category where school_id=:school", MENUS=" from school_canteen_menu where school_id=:school",
        EXACT=" and category_id=:category and id=:menu", FIELDS="id,category_label,serving_on,substring(starts_at::text,1,5) starts_at,"+
        "substring(ends_at::text,1,5) ends_at,timezone,foods::text,state,revision";
    private static final String RECEIPT="id,state,revision";
    static final String GUIDANCE="Enter food names only. Do not add prices, ordering details, personal information, or dietary, allergy, or health claims.";
    static final String DISCLAIMER="This menu lists planned foods only. It does not provide allergy, dietary or health information.";
    private final JdbcClient db;
    private final SchoolService schools;
    private final ObjectMapper json;
    SchoolCanteenService(JdbcClient db,SchoolService schools,ObjectMapper json){this.db=db;this.schools=schools;this.json=json;}

    @Transactional
    CanteenCapabilities capabilities(String actor,UUID school){
        scope(school);
        boolean read=schools.hasPermission(actor,school,READ),cat=schools.hasPermission(actor,school,CAT_MANAGE),
            write=schools.hasPermission(actor,school,DRAFT),publish=schools.hasPermission(actor,school,PUBLISH);
        if(!read&&!cat&&!write&&!publish)throw forbidden();
        var zone=zone(school,false);
        return new CanteenCapabilities(read,cat,write,publish,day(now(),zone),zone.getId(),GUIDANCE);
    }
    @Transactional
    CanteenMemberCapability memberCapability(String actor,UUID school){
        scope(school);
        boolean active=enabled(school)&&isMember(actor,school);
        return new CanteenMemberCapability(active,active?day(now(),zone(school,false)):null,DISCLAIMER);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<CanteenCategory> categories(String actor,UUID school,int limit,UUID after){
        scope(school);requireCategories(actor,school);
        var rows=page(tenant(db.sql("select id,code,label,enabled,revision"+CATS+suffix(after)),school),limit,after)
            .query(CanteenCategory.class).list();
        requireCategories(actor,school);
        return rows;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    CanteenCategoryReceipt createCategory(String actor,UUID school,String code,String label) {
        access(actor,school,CAT_MANAGE);
        UUID id=UUID.randomUUID();
        var result=tenant(db.sql("""
            insert into school_canteen_category(school_id,id,code,label) values(:school,:id,:code,:label)
            on conflict do nothing returning id,revision
            """),school).param("id",id).param("code",code).param("label",label)
            .query(CanteenCategoryReceipt.class).optional();
        schools.require(actor,school,CAT_MANAGE);
        var saved=result.orElseThrow(SchoolCanteenService::conflict);
        var receipt=new CanteenCategoryReceipt(id,0);
        if(!receipt.equals(saved))throw conflict();
        audit(actor,school,id,"canteen.category.created");
        // Keep the original category-manager capability independent of menu
        // reading or publishing, including after the audit and exact readback.
        schools.require(actor,school,CAT_MANAGE);
        var recorded=tenant(db.sql("select id,code,label,enabled,revision"+CATS+" and id=:category"),school)
            .param("category",id).query(CanteenCategory.class).optional();
        schools.require(actor,school,CAT_MANAGE);
        if(recorded.isEmpty()||!new CanteenCategory(id,code,label,true,0).equals(recorded.get()))throw conflict();
        return receipt;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    CanteenCategory exactCategory(String actor,UUID school,UUID category){
        access(actor,school,CAT_MANAGE);
        return readCategory(school,category,()->schools.require(actor,school,CAT_MANAGE));
    }
    @Transactional
    CanteenCategoryReceipt editCategory(String actor,UUID school,UUID category,String label,boolean enabled,long expected){
        access(actor,school,CAT_MANAGE);
        var row=category(school,category," for update");
        schools.require(actor,school,CAT_MANAGE);
        if(row.revision()!=expected)throw conflict();
        if(row.enabled()==enabled&&row.label().equals(label))return new CanteenCategoryReceipt(category,expected);
        var saved=tenant(db.sql("""
            update school_canteen_category set label=:label,enabled=:enabled,revision=revision+1
            where school_id=:school and id=:category returning id,revision
            """),school).param("category",category).param("label",label).param("enabled",enabled).query(CanteenCategoryReceipt.class).single();
        audit(actor,school,saved.id(),"canteen.category.edited");
        return saved;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    CanteenCategoryContext categoryContext(String actor,UUID school,UUID category) {
        scope(school);
        requireCategoryContext(actor,school);
        var parent=readCategory(school,category,()->requireCategoryContext(actor,school));
        return new CanteenCategoryContext(parent.id(),parent.label(),parent.enabled());
    }
    @Transactional
    CanteenMenuActions actions(String actor,UUID school,UUID category,UUID menu) {
        access(actor,school,READ);
        if(!schools.hasPermission(actor,school,DRAFT)&&!schools.hasPermission(actor,school,PUBLISH))throw forbidden();
        var zone=zone(school,true);
        var parent=category(school,category," for share");
        var row=state(school,category,menu,false);
        schools.require(actor,school,READ);
        boolean draft=schools.hasPermission(actor,school,DRAFT),publish=schools.hasPermission(actor,school,PUBLISH);
        if(!draft&&!publish)throw forbidden();
        var observed=now();
        boolean isDraft=row.state().equals("DRAFT");
        return new CanteenMenuActions(draft&&isDraft&&editableDate(row.servingOn(),observed,zone),
            publish&&canPublish(actor,parent,row,zone,observed),draft&&isDraft,publish&&row.state().equals("PUBLISHED"));
    }
    static LocalDate servingLookupDay(String[] days){
        if(days==null||days.length!=1)throw invalid();
        String raw=days[0];
        if(raw==null||!raw.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}"))throw invalid();
        try {
            LocalDate day=LocalDate.parse(raw);
            if(day.getYear()<1900)throw invalid();
            return day;
        } catch(DateTimeException cause) {throw invalid();}
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    CanteenServingDay currentOnDate(String actor,UUID school,UUID category,LocalDate day){
        if(day==null||day.getYear()<1900||day.getYear()>9999)throw invalid();
        access(actor,school,READ);
        readCategory(school,category,()->schools.require(actor,school,READ));
        // V72 enforces one non-withdrawn menu per school, category and civil serving date.
        var current=tenant(db.sql("select "+RECEIPT+MENUS+
            " and category_id=:category and serving_on=:day and state<>'WITHDRAWN'"),school)
            .param("category",category).param("day",day).query(CanteenMenuReceipt.class).optional();
        schools.require(actor,school,READ);
        return new CanteenServingDay(school,category,day,current.orElse(null));
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<CanteenStaffMenu> menus(String actor,UUID school,UUID category,int limit,UUID after){
        access(actor,school,READ);
        readCategory(school,category,()->schools.require(actor,school,READ));
        var rows=page(tenant(db.sql("select "+FIELDS+MENUS+" and category_id=:category"+suffix(after)),school).param("category",category),limit,after)
            .query(CanteenMenuRow.class).list().stream().map(this::staff).toList();
        schools.require(actor,school,READ);
        return rows;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    CanteenStaffMenu menu(String actor,UUID school,UUID category,UUID menu){
        access(actor,school,READ);
        var row=exact(db.sql("select "+FIELDS+MENUS+EXACT+" for share"),school,category,menu)
            .query(CanteenMenuRow.class).optional();
        schools.require(actor,school,READ);
        return staff(row.orElseThrow(SchoolCanteenService::notFound));
    }
    @Transactional
    CanteenMenuReceipt save(String actor,UUID school,UUID category,UUID menu,LocalDate startDay,LocalTime start,LocalTime end,List<String> foods,long revision){
        access(actor,school,DRAFT);
        // Calendar branding takes only the school row. All V72 schedule writes
        // take module -> school -> exact category -> exact menu, never reverse.
        var zone=zone(school,true);
        var categoryRow=category(school,category," for share");
        boolean create=menu==null;
        if(create&&!categoryRow.enabled())throw conflict();
        if(create)menu=UUID.randomUUID();
        else {
            var prior=state(school,category,menu);
            if(prior.revision()!=revision||!prior.state().equals("DRAFT"))throw conflict();
            startDay=prior.servingOn();
        }
        schools.require(actor,school,DRAFT);
        var when=now();
        requireDraftDate(startDay,zone,when);
        var schedule=schedule(startDay,start,end,zone);
        requireDraftStart(schedule,when);
        var q=create?db.sql("""
            insert into school_canteen_menu(school_id,id,category_id,category_label,serving_on,starts_at,ends_at,
                timezone,starts_instant,ends_instant,foods,author_subject,editor_subject)
            values(:school,:menu,:category,:label,:day,:start,:end,:zone,:startInstant,:endInstant,cast(:foods as jsonb),:actor,:actor)
            on conflict do nothing returning id,state,revision
            """):db.sql("""
                update school_canteen_menu set category_label=:label,starts_at=:start,ends_at=:end,timezone=:zone,
                    starts_instant=:startInstant,ends_instant=:endInstant,foods=cast(:foods as jsonb),editor_subject=:actor,revision=revision+1
                where school_id=:school
            """+EXACT+" returning "+RECEIPT);
        var bound=exact(q,school,category,menu).param("label",categoryRow.label()).param("start",start).param("end",end)
            .param("zone",zone.getId()).param("startInstant",schedule.start()).param("endInstant",schedule.end())
            .param("foods",encode(foods)).param("actor",actor);
        if(create)bound.param("day",startDay);
        var saved=bound.query(CanteenMenuReceipt.class).optional().orElseThrow(SchoolCanteenService::conflict);
        schools.require(actor,school,DRAFT);
        audit(actor,school,saved.id(),create?"canteen.menu.drafted":"canteen.menu.edited");
        if(create) {
            // The audit insert or exact readback can wait while the author's
            // current authority changes. Reprove only the existing draft
            // grant; do not require the separate staff-read or publish grant.
            schools.require(actor,school,DRAFT);
            if(!saved.id().equals(menu))throw conflict();
            var recorded=exact(db.sql("select "+FIELDS+MENUS+EXACT),school,category,saved.id())
                .query(CanteenMenuRow.class).optional().orElseThrow(SchoolCanteenService::conflict);
            var identity=state(school,category,saved.id(),false);
            schools.require(actor,school,DRAFT);
            if(!saved.equals(new CanteenMenuReceipt(recorded.id(),recorded.state(),recorded.revision()))
                ||!recorded.state().equals("DRAFT")||recorded.revision()!=0
                ||!recorded.categoryLabel().equals(categoryRow.label())||!recorded.servingOn().equals(startDay)
                ||!recorded.startsAt().equals(start.toString())||!recorded.endsAt().equals(end.toString())
                ||!recorded.timezone().equals(zone.getId())||!contents(recorded.foods()).equals(foods)
                ||!identity.authorSubject().equals(actor)||!identity.editorSubject().equals(actor)
                ||!identity.timezone().equals(zone.getId())||!identity.servingOn().equals(startDay)
                ||!identity.startsAt().equals(start)||!identity.endsAt().equals(end)
                ||!identity.startsInstant().isEqual(schedule.start())||!identity.endsInstant().isEqual(schedule.end())
                ||!identity.state().equals("DRAFT")||identity.revision()!=0)throw conflict();
            var receiptTime=now();
            requireDraftDate(startDay,zone,receiptTime);
            requireDraftStart(schedule,receiptTime);
            schools.require(actor,school,DRAFT);
        }
        return saved;
    }
    @Transactional
    CanteenMenuReceipt change(String actor,UUID school,UUID category,UUID menu,String target,long expected){
        scope(school);
        boolean publishing=target.equals("PUBLISHED");
        if(publishing)schools.require(actor,school,PUBLISH);
        else if(!schools.hasPermission(actor,school,DRAFT)&&!schools.hasPermission(actor,school,PUBLISH))throw forbidden();
        var schoolZone=publishing?zone(school,true):null;
        var parent=category(school,category," for share");
        var row=state(school,category,menu);
        if(publishing)schools.require(actor,school,PUBLISH);
        else schools.require(actor,school,row.state().equals("DRAFT")?DRAFT:PUBLISH);
        if(row.revision()!=expected||row.state().equals("WITHDRAWN"))throw conflict();
        if(publishing&&!canPublish(actor,parent,row,schoolZone,now()))throw conflict();
        var updates=publishing?",publisher_subject=:actor,category_label=:label":"";
        var command=exact(db.sql("update school_canteen_menu set state=:state,revision=revision+1"+updates+
            " where school_id=:school"+EXACT+" returning "+RECEIPT),school,category,menu).param("state",target);
        if(publishing)command.param("actor",actor).param("label",parent.label());
        var saved=command.query(CanteenMenuReceipt.class).single();
        audit(actor,school,saved.id(),"canteen.menu."+target.toLowerCase(Locale.ROOT));
        return saved;
    }
    @Transactional
    CanteenArchivedMenuDisposition archivedDisposition(String actor,UUID school,UUID category,UUID menu,LocalDate day){
        if(day==null||day.getYear()<1900||day.getYear()>9999)throw invalid();
        access(actor,school,READ);
        // On ordinary V72 writes only publication sets this marker, and terminal
        // withdrawal keeps it unchanged. Project its meaning, not the subject.
        var row=exact(db.sql("""
            select revision,case when publisher_subject is null then 'ABANDONED_DRAFT'
                else 'PUBLISHED_THEN_WITHDRAWN' end as disposition
            from school_canteen_menu where school_id=:school
                and category_id=:category and id=:menu and serving_on=:day and state='WITHDRAWN'
                and revision>=case when publisher_subject is null then 1 else 2 end
            for share
            """),school,category,menu).param("day",day).query(CanteenArchivedMenuRow.class).optional();
        schools.require(actor,school,READ);
        var recorded=row.orElseThrow(SchoolCanteenService::notFound);
        return new CanteenArchivedMenuDisposition(school,category,menu,day,recorded.revision(),recorded.disposition());
    }
    @Transactional
    List<CanteenPublishedMenu> published(String actor,UUID school,LocalDate from,LocalDate to,int limit,UUID after){
        member(actor,school);
        var today=day(now(),zone(school,false));
        if(from.isAfter(to)||from.isBefore(today.minusDays(30))||to.isAfter(today.plusDays(90))||ChronoUnit.DAYS.between(from,to)>=31)
            throw invalid();
        var rows=page(tenant(db.sql("select "+FIELDS+MENUS+
            " and state='PUBLISHED' and serving_on between :from and :to"+suffix(after)+" for share"),school)
            .param("from",from).param("to",to),limit,after).query(CanteenMenuRow.class).list();
        if(!isMember(actor,school))throw forbidden();
        return rows.stream().map(this::memberMenu).toList();
    }
    @Transactional
    CanteenPublishedMenu publishedExact(String actor,UUID school,UUID menu){
        member(actor,school);
        var today=day(now(),zone(school,false));
        var row=tenant(db.sql("select "+FIELDS+MENUS+
            " and id=:menu and state='PUBLISHED' and serving_on between :from and :to for share"),school)
            .param("menu",menu).param("from",today.minusDays(30)).param("to",today.plusDays(90)).query(CanteenMenuRow.class)
            .optional().orElseThrow(SchoolCanteenService::notFound);
        if(!isMember(actor,school))throw forbidden();
        return memberMenu(row);
    }
    private CanteenCategory readCategory(UUID school,UUID category,Runnable proof){
        CanteenCategory row;
        try {
            row=category(school,category,"");
        }catch(ResponseStatusException missing){
            proof.run();
            throw missing;
        }
        proof.run();
        return row;
    }
    private CanteenCategory category(UUID school,UUID category,String lock){
        return tenant(db.sql("select id,code,label,enabled,revision"+CATS+" and id=:category"+lock),school).param("category",category)
            .query(CanteenCategory.class).optional().orElseThrow(SchoolCanteenService::notFound);
    }
    private CanteenMenuState state(UUID school,UUID category,UUID menu){return state(school,category,menu,true);}
    private CanteenMenuState state(UUID school,UUID category,UUID menu,boolean writing){
        return exact(db.sql("select author_subject,editor_subject,timezone,serving_on,starts_at,ends_at,starts_instant,ends_instant,state,revision"+
            MENUS+EXACT+(writing?" for update":" for share")),school,category,menu)
            .query(CanteenMenuState.class).optional().orElseThrow(SchoolCanteenService::notFound);
    }
    private static boolean canPublish(String actor,CanteenCategory parent,CanteenMenuState row,ZoneId zone,OffsetDateTime now){
        if(!row.state().equals("DRAFT")||!parent.enabled()||!row.timezone().equals(zone.getId())||!row.startsInstant().isAfter(now)
            ||row.authorSubject().equals(actor)||row.editorSubject().equals(actor))return false;
        // The same zone ID can resolve reviewed wall times differently after a rule update.
        try {
            var current=schedule(row.servingOn(),row.startsAt(),row.endsAt(),zone);
            return current.start().isEqual(row.startsInstant())&&current.end().isEqual(row.endsInstant());
        } catch(ResponseStatusException invalidSchedule) {
            if(invalidSchedule.getStatusCode()!=HttpStatus.BAD_REQUEST)throw invalidSchedule;
            return false;
        }
    }
    private static boolean editableDate(LocalDate offer,OffsetDateTime now,ZoneId zone) {
        var local=now.atZoneSameInstant(zone);
        if(offer.isBefore(local.toLocalDate())||offer.isAfter(local.toLocalDate().plusDays(90)))return false;
        int first=offer.equals(local.toLocalDate())?local.toLocalTime().toSecondOfDay()/60:0;
        for(int index=first;index<1439;index++){
            var start=offer.atTime(LocalTime.ofSecondOfDay(index*60L));
            var end=start.plusMinutes(1);
            var a=zone.getRules().getValidOffsets(start);var b=zone.getRules().getValidOffsets(end);
            if(a.size()!=1||b.size()!=1)continue;
            var begin=start.atOffset(a.getFirst());var finish=end.atOffset(b.getFirst());
            long duration=Duration.between(begin,finish).toMinutes();
            if(begin.isAfter(now)&&duration>=1&&duration<=480)return true;
        }
        return false;
    }
    private void requireCategoryContext(String actor,UUID school){
        if(!schools.hasPermission(actor,school,READ)&&!schools.hasPermission(actor,school,CAT_MANAGE)
            &&!schools.hasPermission(actor,school,DRAFT))throw forbidden();
    }
    private void requireCategories(String actor,UUID school){
        if(!schools.hasPermission(actor,school,READ)&&!schools.hasPermission(actor,school,CAT_MANAGE))throw forbidden();
    }
    private void member(String actor,UUID school){scope(school);if(!enabled(school)||!isMember(actor,school))throw forbidden();}
    private boolean isMember(String actor,UUID school){
        return tenant(db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active)
            """),school).param("actor",actor).query(Boolean.class).single();
    }
    private boolean enabled(UUID school){
        return tenant(db.sql("""
            select coalesce(s.enabled,c.default_enabled) from school_module_catalog c
            left join school_module_setting s on s.school_id=:school and s.module_key=c.module_key where c.module_key='canteen'
            """),school).query(Boolean.class).single();
    }
    private CanteenStaffMenu staff(CanteenMenuRow row){
        return new CanteenStaffMenu(row.id(),row.categoryLabel(),row.servingOn(),row.startsAt(),row.endsAt(),row.timezone(),
            contents(row.foods()),row.state(),row.revision());
    }
    private CanteenPublishedMenu memberMenu(CanteenMenuRow row){
        return new CanteenPublishedMenu(row.id(),row.categoryLabel(),row.servingOn(),row.startsAt(),row.endsAt(),row.timezone(),
            contents(row.foods()),DISCLAIMER);
    }
    private List<String> contents(String stored) {
        try{return json.readValue(stored,new TypeReference<List<String>>(){});}
        catch(IOException e){throw new IllegalStateException("Invalid menu array",e);}
    }
    private String encode(List<String> foods){
        try{return json.writeValueAsString(foods);}
        catch(IOException e){throw new IllegalStateException("Cannot encode menu array",e);}
    }
    static void requireDraftDate(LocalDate offered,ZoneId zone,OffsetDateTime observed){
        var today=day(observed,zone);
        if(offered.isBefore(today)||offered.isAfter(today.plusDays(90)))throw invalid();
    }
    static void requireDraftStart(CanteenSchedule schedule,OffsetDateTime observed){
        if(!schedule.start().isAfter(observed))throw conflict();
    }
    static CanteenSchedule schedule(LocalDate day,LocalTime start,LocalTime end,ZoneId zone){
        if(!end.isAfter(start))throw invalid();
        var begin=day.atTime(start);var finish=day.atTime(end);var starts=zone.getRules().getValidOffsets(begin);var ends=zone.getRules().getValidOffsets(finish);
        if(starts.size()!=1||ends.size()!=1)throw invalid();
        var window=new CanteenSchedule(begin.atOffset(starts.getFirst()),finish.atOffset(ends.getFirst()));
        long duration=Duration.between(window.start(),window.end()).toMinutes();
        if(duration<1||duration>480)throw invalid();
        return window;
    }
    private ZoneId zone(UUID school,boolean lock){
        return ZoneId.of(tenant(db.sql("select timezone from school where id=:school and active"+(lock?" for share":"")),school)
            .query(String.class).optional().orElseThrow(SchoolCanteenService::forbidden));
    }
    private OffsetDateTime now(){return db.sql("select clock_timestamp()").query(OffsetDateTime.class).single();}
    private static LocalDate day(OffsetDateTime t,ZoneId zone){return t.atZoneSameInstant(zone).toLocalDate();}
    private void scope(UUID school){schools.scope(school);SchoolModuleService.lock(db,school,"canteen",true);}
    private void access(String actor,UUID school,String p){scope(school);schools.require(actor,school,p);}
    private static String suffix(UUID after){return (after==null?"":" and id>:after")+" order by id limit :limit";}
    private static JdbcClient.StatementSpec page(JdbcClient.StatementSpec s,int limit,UUID after){
        s.param("limit",limit);return after==null?s:s.param("after",after);
    }
    private static JdbcClient.StatementSpec tenant(JdbcClient.StatementSpec s,UUID school){return s.param("school",school);}
    private static JdbcClient.StatementSpec exact(JdbcClient.StatementSpec s,UUID school,UUID category,UUID menu){
        return tenant(s,school).param("category",category).param("menu",menu);
    }
    private void audit(String actor,UUID school,UUID id,String action){
        tenant(db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,occurred_at)
            values(:id,:school,:actor,:action,:resource,clock_timestamp())
            """),school).param("id",UUID.randomUUID()).param("actor",actor).param("action",action).param("resource",id).update();
    }
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
