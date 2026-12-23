package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.io.IOException;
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
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/inventory/stock")
class SchoolStock {
    private static final String ITEMS="/items", ITEM=ITEMS+"/{item}";
    private final SchoolStockService service;
    SchoolStock(SchoolStockService service) {this.service=service;}

    @GetMapping("/capabilities")
    ResponseEntity<StockCapability> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return ok(service.capabilities(SchoolDirectory.subject(jwt),school));
    }

    @GetMapping(ITEMS)
    ResponseEntity<List<SchoolStockItem>> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ok(service.list(SchoolDirectory.subject(jwt),school,limit,after));
    }
    @PostMapping(ITEMS)
    ResponseEntity<StockItemReceipt> create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@Valid @RequestBody NewStockItem input) {
        return result(HttpStatus.CREATED,service.create(SchoolDirectory.subject(jwt),school,input));
    }
    @GetMapping(ITEM)
    ResponseEntity<SchoolStockItem> detail(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID item) {
        return ok(service.detail(SchoolDirectory.subject(jwt),school,item));
    }
    // A read-only body lookup keeps the stock code out of the request URL.
    @PostMapping(path="/code-lookup",consumes="application/json",produces="application/json")
    ResponseEntity<SchoolStockItem> codeLookup(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestBody StockCodeLookup input) {
        return service.codeLookup(SchoolDirectory.subject(jwt),school,input.code()).map(SchoolStock::ok)
            .orElseGet(()->ResponseEntity.status(HttpStatus.NOT_FOUND).cacheControl(CacheControl.noStore()).build());
    }
    @PutMapping(ITEM+"/label")
    ResponseEntity<StockItemReceipt> rename(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID item,
        @Valid @RequestBody RenameStockItem input) {
        return ok(service.rename(SchoolDirectory.subject(jwt),school,item,input));
    }
    @PutMapping(ITEM+"/retirement")
    ResponseEntity<StockItemReceipt> retire(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID item,
        @Valid @RequestBody StockItemRevision input) {
        return ok(service.retire(SchoolDirectory.subject(jwt),school,item,input.expectedRevision()));
    }
    @GetMapping(ITEM+"/movements")
    ResponseEntity<List<SchoolStockMovement>> movements(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID item,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,
        @RequestParam(defaultValue="0") @Min(0) @Max(9007199254740991L) long after) {
        return ok(service.movements(SchoolDirectory.subject(jwt),school,item,limit,after));
    }
    @PostMapping(ITEM+"/movements")
    ResponseEntity<StockMovementReceipt> move(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID item,
        @Valid @RequestBody NewStockMovement input) {
        var saved=service.move(SchoolDirectory.subject(jwt),school,item,input);
        return result(saved.created()?HttpStatus.CREATED:HttpStatus.OK,saved.receipt());
    }
    private static <T> ResponseEntity<T> ok(T data) {return result(HttpStatus.OK,data);}
    private static <T> ResponseEntity<T> result(HttpStatus status,T data) {
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(data);
    }
}

record StockCapability(boolean canRead,boolean canManage) {}
record SchoolStockItem(UUID id,String code,String label,String unitLabel,int quantity,boolean active,long revision) {}
@JsonDeserialize(using=StockCodeLookup.Decoder.class)
record StockCodeLookup(String code) {
    static final class Decoder extends JsonDeserializer<StockCodeLookup> {
        @Override public StockCodeLookup deserialize(JsonParser parser,DeserializationContext context) throws IOException {
            if(!parser.isExpectedStartObjectToken()||parser.nextToken()!=JsonToken.FIELD_NAME||
                !"code".equals(parser.currentName())||parser.nextToken()!=JsonToken.VALUE_STRING) return invalid(context);
            String code=parser.getText();
            if(code.length()>40||parser.nextToken()!=JsonToken.END_OBJECT||parser.nextToken()!=null) return invalid(context);
            return new StockCodeLookup(code);
        }
        private static StockCodeLookup invalid(DeserializationContext context) throws IOException {
            return context.reportInputMismatch(StockCodeLookup.class,"Expected exactly one stock code");
        }
    }
}
record StockItemReceipt(UUID id,boolean active,long revision) {}
record StockMovementReceipt(UUID id,long itemRevision) {}
record StockMoveResult(StockMovementReceipt receipt,boolean created) {}
record SchoolStockMovement(UUID id,long itemRevision,String direction,int amount,int previousQuantity,int resultingQuantity,
    LocalDate movedOn,OffsetDateTime movedAt) {}
record StockReplay(UUID id,long itemRevision,boolean matches) {}
record StockClock(LocalDate schoolDay,OffsetDateTime happenedAt) {}
record StockLockedItem(int quantity,boolean active,long revision) {}
enum StockDirection { RECEIPT, USED }
record NewStockItem(@NotBlank @Size(max=40) String code,@NotBlank @Size(max=120) String label,
    @NotBlank @Size(max=32) String unitLabel) {}
record RenameStockItem(@NotBlank @Size(max=120) String label,@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record StockItemRevision(@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}
record NewStockMovement(@NotNull StockDirection direction,@NotNull @Min(1) @Max(1000000) Integer amount,
    @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision,@NotNull UUID operationId) {}

@Service
class SchoolStockService {
    private static final String READ="inventory.stock.read", MANAGE="inventory.stock.manage";
    private static final String ITEMS=" from school_stock_item where school_id=:school";
    private static final String MOVES=" from school_stock_movement where school_id=:school and item_id=:id";
    private static final String ITEM_FIELDS="id,code,label,unit_label,quantity,active,revision";
    private static final String RECEIPT="id,active,revision";
    private static final String MOVE_FIELDS="id,item_revision,direction,amount,previous_quantity,resulting_quantity,moved_on,moved_at";
    private final JdbcClient db;
    private final SchoolService schools;
    SchoolStockService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional
    StockCapability capabilities(String actor,UUID school) {
        scope(school);
        boolean read=schools.hasPermission(actor,school,READ),manage=schools.hasPermission(actor,school,MANAGE);
        if(!read&&!manage)throw forbidden();
        return new StockCapability(read,manage);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<SchoolStockItem> list(String actor,UUID school,int limit,UUID after) {
        beginStockRead(actor,school);
        var q=db.sql("select "+ITEM_FIELDS+ITEMS+(after==null?"":" and id>:after")+" order by id limit :limit")
            .param("school",school).param("limit",limit);
        if(after!=null)q.param("after",after);
        var selected=q.query(SchoolStockItem.class).list();
        stockReadAuthority(actor,school);
        return selected;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    SchoolStockItem detail(String actor,UUID school,UUID item) {
        beginStockRead(actor,school);
        var selected=exact(db.sql("select "+ITEM_FIELDS+ITEMS+" and id=:id"),school,item).query(SchoolStockItem.class).optional();
        stockReadAuthority(actor,school);
        return selected.orElseThrow(SchoolStockService::notFound);
    }
    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    Optional<SchoolStockItem> codeLookup(String actor,UUID school,String rawCode) {
        beginStockRead(actor,school);
        var match=db.sql("select "+ITEM_FIELDS+ITEMS+" and code=:code")
            .param("school",school).param("code",canonicalCode(rawCode)).query(SchoolStockItem.class).optional();
        stockReadAuthority(actor,school);
        return match;
    }
    @Transactional
    StockItemReceipt create(String actor,UUID school,NewStockItem input) {
        access(actor,school,MANAGE);
        var code=canonicalCode(input.code());
        var item=exact(db.sql("""
            insert into school_stock_item(school_id,id,code,label,unit_label)
            values(:school,:id,:code,:label,:unit) on conflict do nothing returning
            """+RECEIPT),school,UUID.randomUUID()).param("code",code)
            .param("label",text(input.label())).param("unit",text(input.unitLabel())).query(StockItemReceipt.class)
            .optional().orElseThrow(SchoolStockService::conflict);
        schools.require(actor,school,MANAGE);
        audit(actor,school,item.id(),null,"inventory.stock.created",null);
        return item;
    }
    @Transactional
    StockItemReceipt rename(String actor,UUID school,UUID item,RenameStockItem input) {
        access(actor,school,MANAGE);
        var row=locked(school,item,true);
        schools.require(actor,school,MANAGE);
        current(row,input.expectedRevision());
        var adjusted=exact(db.sql("update school_stock_item set label=:label,revision=revision+1 where school_id=:school and id=:id returning "
            +RECEIPT),school,item).param("label",text(input.label())).query(StockItemReceipt.class).single();
        audit(actor,school,item,null,"inventory.stock.renamed",null);
        return adjusted;
    }
    @Transactional
    StockItemReceipt retire(String actor,UUID school,UUID item,long expected) {
        access(actor,school,MANAGE);
        var row=locked(school,item,true);
        schools.require(actor,school,MANAGE);
        current(row,expected);
        if(row.quantity()!=0)throw conflict();
        var saved=exact(db.sql("""
            update school_stock_item set active=false,revision=revision+1 where school_id=:school and id=:id returning
            """+RECEIPT),school,item).query(StockItemReceipt.class).single();
        audit(actor,school,item,null,"inventory.stock.retired",null);
        return saved;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<SchoolStockMovement> movements(String actor,UUID school,UUID item,int limit,long after) {
        beginStockRead(actor,school);
        // Same existing shared item row lock and no active-state restriction:
        // retired item history remains independently readable.
        var exactItem=exact(db.sql("select quantity,active,revision"+ITEMS+" and id=:id for share"),school,item)
            .query(StockLockedItem.class).optional();
        stockReadAuthority(actor,school);
        if(exactItem.isEmpty())throw notFound();
        var selected=exact(db.sql("select "+MOVE_FIELDS+MOVES+" and item_revision>:after order by item_revision limit :limit"),school,item)
            .param("limit",limit).param("after",after).query(SchoolStockMovement.class).list();
        stockReadAuthority(actor,school);
        return selected;
    }

    private void beginStockRead(String actor,UUID school) {
        schools.scope(school);
        stockReadAuthority(actor,school);
        SchoolModuleService.lock(db,school,"inventory",true);
        stockReadAuthority(actor,school);
    }

    private void stockReadAuthority(String actor,UUID school) {
        boolean permitted=db.sql("""
            select exists(
                select 1 from school_membership m
                join school s on s.id=m.school_id and s.active
                join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                join school_module_catalog catalog on catalog.module_key='inventory'
                left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=catalog.module_key
                where m.school_id=:school and m.subject=:actor and m.active
                    and rp.permission='inventory.stock.read' and coalesce(setting.enabled,catalog.default_enabled)
            )
            """).param("school",school).param("actor",actor).query(Boolean.class).single();
        if(!permitted)throw forbidden();
    }
    @Transactional
    StockMoveResult move(String actor,UUID school,UUID item,NewStockMovement input) {
        access(actor,school,MANAGE);
        var row=locked(school,item,true);
        schools.require(actor,school,MANAGE);
        // The exact row lock serializes all stock mutations. Check the original
        // request before testing current state so safe retries survive later edits.
        long revision=input.expectedRevision()+1;
        var replay=exact(db.sql("""
            select id,item_revision,(actor_subject=:actor and item_revision=:revision and direction=:direction and amount=:amount) matches
            """+MOVES+" and operation_id=:operation"),school,item).param("actor",actor).param("revision",revision)
            .param("direction",input.direction().name()).param("amount",input.amount()).param("operation",input.operationId())
            .query(StockReplay.class).optional();
        if(replay.isPresent()) {
            var saved=replay.get();
            if(!saved.matches())throw conflict();
            return new StockMoveResult(new StockMovementReceipt(saved.id(),saved.itemRevision()),false);
        }
        current(row,input.expectedRevision());
        long delta=input.direction()==StockDirection.RECEIPT?input.amount():-input.amount();
        long quantity=row.quantity()+delta;
        if(quantity<0||quantity>1_000_000_000)throw conflict();
        var when=clock(school);
        exact(db.sql("update school_stock_item set quantity=:quantity,revision=:revision where school_id=:school and id=:id"),school,item)
            .param("quantity",(int)quantity).param("revision",revision).update();
        UUID id=UUID.randomUUID();
        var saved=exact(db.sql("""
            insert into school_stock_movement(school_id,item_id,id,operation_id,actor_subject,item_revision,direction,amount,
              previous_quantity,resulting_quantity,moved_on,moved_at)
            values(:school,:id,:movement,:operation,:actor,:revision,:direction,:amount,:before,:after,:date,:when)
            returning id,item_revision
            """),school,item).param("movement",id).param("operation",input.operationId()).param("actor",actor)
            .param("revision",revision).param("direction",input.direction().name()).param("amount",input.amount())
            .param("before",row.quantity()).param("after",(int)quantity).param("date",when.schoolDay()).param("when",when.happenedAt())
            .query(StockMovementReceipt.class).single();
        audit(actor,school,id,item,"inventory.stock.moved",when.happenedAt());
        return new StockMoveResult(saved,true);
    }
    private StockLockedItem locked(UUID school,UUID item,boolean writing) {
        return exact(db.sql("select quantity,active,revision"+ITEMS+" and id=:id"+(writing?" for update":" for share")),school,item)
            .query(StockLockedItem.class).optional().orElseThrow(SchoolStockService::notFound);
    }
    private StockClock clock(UUID school) {
        return db.sql("""
            select op.happened_at,(op.happened_at at time zone s.timezone)::date as school_day
            from school s cross join (select clock_timestamp() as happened_at) op where s.id=:school and s.active
            """).param("school",school).query(StockClock.class).optional().orElseThrow(SchoolStockService::forbidden);
    }
    private void access(String actor,UUID school,String permission) {
        scope(school);
        schools.require(actor,school,permission);
    }
    private void scope(UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"inventory",true);
    }
    private static void current(StockLockedItem row,long expected) {if(!row.active()||row.revision()!=expected)throw conflict();}
    private static String canonicalCode(String value) {
        var code=value.strip();
        if(!code.matches("[A-Za-z0-9][A-Za-z0-9._-]{0,39}"))throw invalid();
        return code.toUpperCase(Locale.ROOT);
    }
    private static String text(String value) {
        if(value.strip().isEmpty()||value.codePoints().anyMatch(Character::isISOControl))throw invalid();
        return value.strip();
    }
    private static JdbcClient.StatementSpec exact(JdbcClient.StatementSpec q,UUID school,UUID id) {
        return q.param("school",school).param("id",id);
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
