package com.eduverse;

import com.fasterxml.jackson.annotation.JsonAnySetter;
import com.fasterxml.jackson.annotation.JsonCreator;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import java.io.IOException;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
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
@RequestMapping("/api/v1/schools/{school}/inventory/assets")
class SchoolAssets {
    private static final String CATEGORIES="/categories", CATEGORY=CATEGORIES+"/{category}", ITEMS=CATEGORY+"/items", ITEM=ITEMS+"/{asset}";
    private final SchoolAssetService service;
    SchoolAssets(SchoolAssetService service){this.service=service;}

    @GetMapping("/capabilities")
    ResponseEntity<SchoolAssetCapability> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return ok(service.capabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping(CATEGORIES)
    ResponseEntity<List<SchoolAssetCategory>> categories(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ok(service.categories(SchoolDirectory.subject(jwt),school,limit,after));
    }
    @PostMapping(CATEGORIES)
    ResponseEntity<AssetWriteReceipt> createCategory(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @Valid @RequestBody NewAssetCategory input) {
        return result(HttpStatus.CREATED,service.createCategory(SchoolDirectory.subject(jwt),school,input));
    }
    @PutMapping(CATEGORY)
    ResponseEntity<AssetWriteReceipt> editCategory(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID category,@Valid @RequestBody EditAssetCategory input) {
        return ok(service.editCategory(SchoolDirectory.subject(jwt),school,category,input));
    }
    @GetMapping(ITEMS)
    ResponseEntity<List<SchoolAsset>> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ok(service.list(SchoolDirectory.subject(jwt),school,category,limit,after));
    }
    @PostMapping(ITEMS)
    ResponseEntity<AssetWriteReceipt> register(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,
        @Valid @RequestBody RegisterSchoolAsset input) {
        return result(HttpStatus.CREATED,service.register(SchoolDirectory.subject(jwt),school,category,input));
    }
    @GetMapping(ITEM)
    ResponseEntity<SchoolAsset> detail(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,@PathVariable UUID asset) {
        return ok(service.detail(SchoolDirectory.subject(jwt),school,category,asset));
    }
    // Read-only body lookup: the physical tag does not enter URL or query logs.
    @PostMapping(path="/tag-lookup",consumes="application/json",produces="application/json")
    ResponseEntity<SchoolAssetTagMatch> tagLookup(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestBody SchoolAssetTagLookup input) {
        return service.tagLookup(SchoolDirectory.subject(jwt),school,input.tag())
            .map(SchoolAssets::ok)
            .orElseGet(()->ResponseEntity.status(HttpStatus.NOT_FOUND).cacheControl(CacheControl.noStore()).build());
    }
    @PutMapping(ITEM+"/label")
    ResponseEntity<AssetWriteReceipt> rename(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,
        @PathVariable UUID asset,@Valid @RequestBody RenameSchoolAsset input) {
        return ok(service.rename(SchoolDirectory.subject(jwt),school,category,asset,input));
    }
    @GetMapping(ITEM+"/state-events")
    ResponseEntity<List<SchoolAssetEvent>> history(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,
        @PathVariable UUID asset,@RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,
        @RequestParam(defaultValue="0") @Min(0) @Max(9007199254740991L) long after) {
        return ok(service.history(SchoolDirectory.subject(jwt),school,category,asset,limit,after));
    }
    @PostMapping(ITEM+"/state-events")
    ResponseEntity<AssetEventReceipt> transition(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID category,
        @PathVariable UUID asset,@Valid @RequestBody ChangeAssetState input) {
        var change=service.transition(SchoolDirectory.subject(jwt),school,category,asset,input);
        return result(change.created()?HttpStatus.CREATED:HttpStatus.OK,change.receipt());
    }
    private static <T> ResponseEntity<T> ok(T data) {return result(HttpStatus.OK,data);}
    private static <T> ResponseEntity<T> result(HttpStatus status,T data) {
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(data);
    }
}
record SchoolAssetCapability(boolean canRead,boolean canManage) {}
record SchoolAssetCategory(UUID id,String code,String label,boolean enabled,long revision) {}
record SchoolAsset(UUID id,UUID categoryId,String tag,String label,String categoryLabel,String state,LocalDate registeredOn,long revision) {}
record SchoolAssetTagMatch(UUID id,UUID categoryId,String state) {}
@JsonDeserialize(using=SchoolAssetTagLookup.Decoder.class)
record SchoolAssetTagLookup(String tag) {
    static final class Decoder extends JsonDeserializer<SchoolAssetTagLookup> {
        @Override public SchoolAssetTagLookup deserialize(JsonParser parser,DeserializationContext context) throws IOException {
            if(!parser.isExpectedStartObjectToken()||parser.nextToken()!=JsonToken.FIELD_NAME||
                !"tag".equals(parser.currentName())||parser.nextToken()!=JsonToken.VALUE_STRING) return invalid(context);
            String tag=parser.getText();
            if(tag.length()>40||parser.nextToken()!=JsonToken.END_OBJECT||parser.nextToken()!=null) return invalid(context);
            return new SchoolAssetTagLookup(tag);
        }
        private static SchoolAssetTagLookup invalid(DeserializationContext context) throws IOException {
            return context.reportInputMismatch(SchoolAssetTagLookup.class,"Expected exactly one asset tag");
        }
    }
}
record SchoolAssetEvent(UUID id,long assetRevision,String beforeState,String afterState,LocalDate changedOn,OffsetDateTime changedAt) {}
record AssetWriteReceipt(UUID id,long revision) {}
record AssetEventReceipt(UUID id,long assetRevision) {}
record AssetEventChange(AssetEventReceipt receipt,boolean created) {}
record LockedSchoolAsset(String state,long revision) {}
record AssetEventReplay(UUID id,long assetRevision,boolean matches) {}
record SchoolAssetClock(LocalDate schoolDay,OffsetDateTime happenedAt) {}
enum AssetState {
    AVAILABLE, OUT_OF_SERVICE, RETIRED;
    @JsonCreator
    static AssetState parse(JsonNode value) {
        if(!value.isTextual())throw new IllegalArgumentException("Expected asset state");
        return valueOf(value.textValue());
    }
}
final class AssetTextToken extends JsonDeserializer<String> {
    @Override public String deserialize(JsonParser parser,DeserializationContext context) throws IOException {
        if(!parser.hasToken(JsonToken.VALUE_STRING))return context.reportInputMismatch(String.class,"Expected asset text");
        return parser.getText();
    }
}
record NewAssetCategory(@JsonDeserialize(using=AssetTextToken.class) @NotBlank @Size(max=32) String code,@JsonDeserialize(using=AssetTextToken.class) @NotBlank @Size(max=120) String label) {
    @JsonAnySetter void reject(String field,JsonNode ignored){throw new IllegalArgumentException("Unexpected category field");}
}
record EditAssetCategory(@JsonDeserialize(using=AssetTextToken.class) @NotBlank @Size(max=120) String label,@NotNull Boolean enabled,
    @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {
    @JsonAnySetter void reject(String field,JsonNode ignored){throw new IllegalArgumentException("Unexpected category field");}
}
record RegisterSchoolAsset(@JsonDeserialize(using=AssetTextToken.class) @NotBlank @Size(max=40) String tag,@JsonDeserialize(using=AssetTextToken.class) @NotBlank @Size(max=120) String label) {
    @JsonAnySetter void reject(String field,JsonNode ignored){throw new IllegalArgumentException("Unexpected asset field");}
}
record RenameSchoolAsset(@JsonDeserialize(using=AssetTextToken.class) @NotBlank @Size(max=120) String label,@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {
    @JsonAnySetter void reject(String field,JsonNode ignored){throw new IllegalArgumentException("Unexpected asset field");}
}
record ChangeAssetState(@NotNull AssetState state,@NotNull UUID operationId,
    @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {
    @JsonAnySetter void reject(String field,JsonNode ignored){throw new IllegalArgumentException("Unexpected asset field");}
}

@Service
class SchoolAssetService {
    private static final String READ="inventory.assets.read", MANAGE="inventory.assets.manage";
    private static final String CATEGORY_SCOPE=" from school_asset_category where school_id=:school";
    private static final String ASSET_SCOPE=" from school_asset where school_id=:school and category_id=:category";
    private static final String HISTORY_SCOPE=" from school_asset_state_event where school_id=:school and category_id=:category and asset_id=:asset";
    private static final String ASSET_FIELDS="id,category_id,tag,label,category_label,state,registered_on,revision";
    private final JdbcClient db;
    private final SchoolService schools;
    SchoolAssetService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional
    SchoolAssetCapability capabilities(String actor,UUID school) {
        scope(school);
        boolean read=schools.hasPermission(actor,school,READ),manage=schools.hasPermission(actor,school,MANAGE);
        if(!read&&!manage)throw forbidden();
        return new SchoolAssetCapability(read,manage);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<SchoolAssetCategory> categories(String actor,UUID school,int limit,UUID after) {
        access(actor,school,READ);
        var q=db.sql("select id,code,label,enabled,revision"+CATEGORY_SCOPE+pageSql(after)).param("school",school).param("limit",limit);
        if(after!=null)q.param("after",after);
        var rows=q.query(SchoolAssetCategory.class).list();
        schools.require(actor,school,READ);
        return rows;
    }
    @Transactional
    AssetWriteReceipt createCategory(String actor,UUID school,NewAssetCategory input) {
        access(actor,school,MANAGE);
        var item=db.sql("""
            insert into school_asset_category(school_id,id,code,label) values(:school,:id,:code,:label)
            on conflict do nothing returning id,revision
            """).param("school",school).param("id",UUID.randomUUID()).param("code",canonical(input.code(),false))
            .param("label",label(input.label())).query(AssetWriteReceipt.class).optional()
            .orElseThrow(SchoolAssetService::conflict);
        schools.require(actor,school,MANAGE);
        audit(actor,school,item.id(),null,"inventory.assets.category.created",null);
        return item;
    }
    @Transactional
    AssetWriteReceipt editCategory(String actor,UUID school,UUID category,EditAssetCategory input) {
        access(actor,school,MANAGE);
        long revision=category(db.sql("select revision"+CATEGORY_SCOPE+" and id=:category for update"),school,category)
            .query(Long.class).optional().orElseThrow(SchoolAssetService::notFound);
        schools.require(actor,school,MANAGE);
        if(revision!=input.expectedRevision())throw conflict();
        var saved=category(db.sql("""
            update school_asset_category set label=:label,enabled=:enabled,revision=revision+1
            where school_id=:school and id=:category returning id,revision
            """),school,category).param("label",label(input.label())).param("enabled",input.enabled()).query(AssetWriteReceipt.class).single();
        audit(actor,school,category,null,"inventory.assets.category.updated",null);
        return saved;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<SchoolAsset> list(String actor,UUID school,UUID category,int limit,UUID after) {
        access(actor,school,READ);
        requireCategory(actor,school,category);
        var q=category(db.sql("select "+ASSET_FIELDS+ASSET_SCOPE+pageSql(after)),school,category).param("limit",limit);
        if(after!=null)q.param("after",after);
        var rows=q.query(SchoolAsset.class).list();
        schools.require(actor,school,READ);
        return rows;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    SchoolAsset detail(String actor,UUID school,UUID category,UUID id) {
        access(actor,school,READ);
        var selected=asset(db.sql("select "+ASSET_FIELDS+ASSET_SCOPE+" and id=:asset"),school,category,id)
            .query(SchoolAsset.class).optional();
        schools.require(actor,school,READ);
        return selected.orElseThrow(SchoolAssetService::notFound);
    }
    @Transactional(readOnly=true)
    Optional<SchoolAssetTagMatch> tagLookup(String actor,UUID school,String rawTag) {
        access(actor,school,READ);
        var match=db.sql("""
            select id,category_id,state from school_asset
            where school_id=:school and tag=:tag
            """).param("school",school).param("tag",canonical(rawTag,true))
            .query(SchoolAssetTagMatch.class).optional();
        schools.require(actor,school,READ);
        return match;
    }
    @Transactional
    AssetWriteReceipt register(String actor,UUID school,UUID category,RegisterSchoolAsset input) {
        access(actor,school,MANAGE);
        String snapshot=category(db.sql("select label"+CATEGORY_SCOPE+" and id=:category and enabled for share"),school,category)
            .query(String.class).optional().orElseThrow(SchoolAssetService::notFound);
        schools.require(actor,school,MANAGE);
        var when=clock(school);
        var saved=asset(db.sql("""
            insert into school_asset(school_id,category_id,id,tag,label,category_label,registered_on)
            values(:school,:category,:asset,:tag,:label,:snapshot,:day)
            on conflict do nothing returning id,revision
            """),school,category,UUID.randomUUID()).param("tag",canonical(input.tag(),true)).param("label",label(input.label()))
            .param("snapshot",snapshot).param("day",when.schoolDay()).query(AssetWriteReceipt.class).optional()
            .orElseThrow(SchoolAssetService::conflict);
        schools.require(actor,school,MANAGE);
        audit(actor,school,saved.id(),category,"inventory.assets.registered",null);
        return saved;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    AssetWriteReceipt rename(String actor,UUID school,UUID category,UUID id,RenameSchoolAsset input) {
        schools.scope(school);
        schools.require(actor,school,MANAGE);
        access(actor,school,MANAGE);
        // Keep the existing nonretired CAS, but own the exact immutable
        // recorded asset basis while the label correction and its audit settle.
        var locked=asset(db.sql("select "+ASSET_FIELDS+ASSET_SCOPE+" and id=:asset for update"),school,category,id)
            .query(SchoolAsset.class).optional();
        schools.require(actor,school,MANAGE);
        var row=locked.orElseThrow(SchoolAssetService::notFound);
        if(row.revision()!=input.expectedRevision()||row.state().equals("RETIRED"))throw conflict();
        var normalized=label(input.label());
        var saved=asset(db.sql("""
            update school_asset set label=:label,revision=revision+1 where school_id=:school and category_id=:category and id=:asset
              returning id,revision
            """),school,category,id).param("label",normalized).query(AssetWriteReceipt.class).single();
        schools.require(actor,school,MANAGE);
        audit(actor,school,id,category,"inventory.assets.renamed",null);
        schools.require(actor,school,MANAGE);
        var point=asset(db.sql("select "+ASSET_FIELDS+ASSET_SCOPE+" and id=:asset"),school,category,id)
            .query(SchoolAsset.class).optional();
        schools.require(actor,school,MANAGE);
        var expected=new SchoolAsset(row.id(),row.categoryId(),row.tag(),normalized,row.categoryLabel(),
            row.state(),row.registeredOn(),row.revision()+1);
        if(!saved.id().equals(id)||saved.revision()!=expected.revision()||!point.equals(Optional.of(expected)))throw conflict();
        return saved;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<SchoolAssetEvent> history(String actor,UUID school,UUID category,UUID id,int limit,long after) {
        access(actor,school,READ);
        try {
            lock(school,category,id,false);
        } catch(ResponseStatusException missing) {
            schools.require(actor,school,READ);
            throw missing;
        }
        schools.require(actor,school,READ);
        var rows=asset(db.sql("""
            select id,asset_revision,before_state,after_state,changed_on,changed_at
            """+HISTORY_SCOPE+" and asset_revision>:after order by asset_revision limit :limit"),school,category,id)
            .param("after",after).param("limit",limit).query(SchoolAssetEvent.class).list();
        schools.require(actor,school,READ);
        return rows;
    }
    @Transactional(isolation=org.springframework.transaction.annotation.Isolation.READ_COMMITTED)
    AssetEventChange transition(String actor,UUID school,UUID category,UUID id,ChangeAssetState input) {
        access(actor,school,MANAGE);
        var row=lock(school,category,id,true);
        schools.require(actor,school,MANAGE);
        long next=input.expectedRevision()+1;
        var prior=recordedTransition(actor,school,category,id,input,next);
        schools.require(actor,school,MANAGE);
        if(prior.isPresent()){
            var saved=prior.get();
            if(!saved.matches())throw conflict();
            return new AssetEventChange(new AssetEventReceipt(saved.id(),saved.assetRevision()),false);
        }
        boolean legal=switch(row.state()){
            case "AVAILABLE" -> input.state()==AssetState.OUT_OF_SERVICE;
            case "OUT_OF_SERVICE" -> input.state()==AssetState.AVAILABLE||input.state()==AssetState.RETIRED;
            default -> false;
        };
        if(row.revision()!=input.expectedRevision()||!legal)throw conflict();
        var when=clock(school);
        asset(db.sql("""
            update school_asset set state=:target,revision=:next where school_id=:school and category_id=:category and id=:asset
            """),school,category,id).param("target",input.state().name()).param("next",next).update();
        var saved=asset(db.sql("""
            insert into school_asset_state_event(school_id,category_id,asset_id,id,operation_id,actor_subject,
                asset_revision,before_state,after_state,changed_on,changed_at)
            values(:school,:category,:asset,:event,:operation,:actor,:next,:before,:target,:day,:when) returning id,asset_revision
            """),school,category,id).param("event",UUID.randomUUID()).param("operation",input.operationId()).param("actor",actor)
            .param("next",next).param("before",row.state()).param("target",input.state().name())
            .param("day",when.schoolDay()).param("when",when.happenedAt()).query(AssetEventReceipt.class).single();
        audit(actor,school,saved.id(),id,"inventory.assets.state_changed",when.happenedAt());
        // Both the immutable event and the audit may wait independently.
        // Keep the exact asset lock and reprove the current manager before
        // returning either the stored transition or a conflict.
        schools.require(actor,school,MANAGE);
        var current=lock(school,category,id,true);
        var recorded=recordedTransition(actor,school,category,id,input,next);
        schools.require(actor,school,MANAGE);
        if(current.revision()!=next||!current.state().equals(input.state().name())||
            recorded.isEmpty()||!recorded.get().matches()||!recorded.get().id().equals(saved.id())||
            recorded.get().assetRevision()!=saved.assetRevision())throw conflict();
        return new AssetEventChange(saved,true);
    }
    private Optional<AssetEventReplay> recordedTransition(String actor,UUID school,UUID category,UUID id,ChangeAssetState input,long next){
        return asset(db.sql("""
            select id,asset_revision,(actor_subject=:actor and asset_revision=:next and after_state=:target) matches
            """+HISTORY_SCOPE+" and operation_id=:operation"),school,category,id).param("actor",actor).param("next",next)
            .param("target",input.state().name()).param("operation",input.operationId()).query(AssetEventReplay.class).optional();
    }
    private LockedSchoolAsset lock(UUID school,UUID category,UUID id,boolean writing) {
        return asset(db.sql("select state,revision"+ASSET_SCOPE+" and id=:asset"+(writing?" for update":" for share")),school,category,id)
            .query(LockedSchoolAsset.class).optional().orElseThrow(SchoolAssetService::notFound);
    }
    private void requireCategory(String actor,UUID school,UUID category) {
        boolean exists=category(db.sql("select exists(select 1 from school_asset_category where school_id=:school and id=:category)"),school,category)
            .query(Boolean.class).single();
        // The category query can wait before revealing even a missing category.
        schools.require(actor,school,READ);
        if(!exists)throw notFound();
    }
    private SchoolAssetClock clock(UUID school) {
        return db.sql("""
            select op.happened_at,(op.happened_at at time zone s.timezone)::date as school_day
            from school s cross join (select clock_timestamp() happened_at) op where s.id=:school and s.active
            """).param("school",school).query(SchoolAssetClock.class).optional().orElseThrow(SchoolAssetService::forbidden);
    }
    private void access(String actor,UUID school,String permission) {
        scope(school);
        schools.require(actor,school,permission);
    }
    private void scope(UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"inventory",true);
    }
    private static String pageSql(UUID after){return (after==null?"":" and id>:after")+" order by id limit :limit";}
    private static JdbcClient.StatementSpec category(JdbcClient.StatementSpec q,UUID school,UUID category) {
        return q.param("school",school).param("category",category);
    }
    private static JdbcClient.StatementSpec asset(JdbcClient.StatementSpec q,UUID school,UUID category,UUID id) {
        return category(q,school,category).param("asset",id);
    }
    private static String canonical(String input,boolean tag) {
        var text=input.strip();
        if(!text.matches(tag?"[A-Za-z0-9][A-Za-z0-9._-]{0,39}":"[A-Za-z0-9][A-Za-z0-9_-]{0,31}"))throw invalid();
        return text.toUpperCase(Locale.ROOT);
    }
    private static String label(String value) {
        if(value.strip().isEmpty()||value.codePoints().anyMatch(Character::isISOControl))throw invalid();
        return value.strip();
    }
    private void audit(String actor,UUID school,UUID id,UUID parent,String action,OffsetDateTime when) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,occurred_at)
            values(:audit,:school,:actor,:action,:id,:parent,coalesce(cast(:when as timestamptz),clock_timestamp()))
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor).param("action",action)
            .param("id",id).param("parent",parent).param("when",when).update();
    }
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
