package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import java.io.IOException;
import java.util.List;
import java.util.Objects;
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
@RequestMapping("/api/v1/schools/{school}/inventory/stock")
class SchoolStockAlerts {
    private static final String CONFIG="/items/{item}/low-stock-threshold";
    private final SchoolStockAlertService service;
    SchoolStockAlerts(SchoolStockAlertService service){this.service=service;}

    @GetMapping("/low-stock/capabilities")
    ResponseEntity<StockAlertCapability> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return ok(service.capabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping("/low-stock")
    ResponseEntity<List<SchoolLowStockAlert>> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ok(service.list(SchoolDirectory.subject(jwt),school,limit,after));
    }
    @GetMapping(CONFIG)
    ResponseEntity<StockThresholdReceipt> detail(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID item) {
        return ok(service.detail(SchoolDirectory.subject(jwt),school,item));
    }
    @PutMapping(CONFIG)
    ResponseEntity<StockThresholdReceipt> set(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID item,
        @RequestBody SetStockThreshold input) {
        return ok(service.set(SchoolDirectory.subject(jwt),school,item,input));
    }
    private static <T> ResponseEntity<T> ok(T data) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(data);
    }
}

record StockAlertCapability(boolean canRead,boolean canManage) {}
record SchoolLowStockAlert(UUID itemId,String code,String label,String unitLabel,int quantity,int threshold) {}
record StockThresholdReceipt(UUID itemId,@JsonInclude(JsonInclude.Include.ALWAYS) Integer threshold,long revision) {}

@JsonDeserialize(using=SetStockThreshold.Deserializer.class)
record SetStockThreshold(Integer threshold,long expectedRevision) {
    static final int MAX_THRESHOLD=1_000_000_000;
    static final long MAX_EXPECTED_REVISION=9_007_199_254_740_990L;

    static class Deserializer extends JsonDeserializer<SetStockThreshold> {
        @Override public SetStockThreshold deserialize(JsonParser parser,DeserializationContext context) throws IOException {
            if(!parser.isExpectedStartObjectToken()) return invalid(context);
            Integer threshold=null;
            long revision=0;
            boolean hasThreshold=false,hasRevision=false;
            while(parser.nextToken()==JsonToken.FIELD_NAME) {
                var field=parser.currentName();
                var value=parser.nextToken();
                switch(field) {
                    case "threshold" -> {
                        if(hasThreshold||(value!=JsonToken.VALUE_NULL&&value!=JsonToken.VALUE_NUMBER_INT))return invalid(context);
                        hasThreshold=true;
                        if(value!=JsonToken.VALUE_NULL) {
                            var number=parser.getBigIntegerValue();
                            if(number.signum()<0||number.compareTo(java.math.BigInteger.valueOf(MAX_THRESHOLD))>0)return invalid(context);
                            threshold=number.intValue();
                        }
                    }
                    case "expectedRevision" -> {
                        if(hasRevision||value!=JsonToken.VALUE_NUMBER_INT)return invalid(context);
                        hasRevision=true;
                        var number=parser.getBigIntegerValue();
                        if(number.signum()<0||number.compareTo(java.math.BigInteger.valueOf(MAX_EXPECTED_REVISION))>0)return invalid(context);
                        revision=number.longValue();
                    }
                    default -> {return invalid(context);}
                }
            }
            if(parser.currentToken()!=JsonToken.END_OBJECT||!hasThreshold||!hasRevision)return invalid(context);
            return new SetStockThreshold(threshold,revision);
        }
        private static SetStockThreshold invalid(DeserializationContext context)throws IOException {
            return context.reportInputMismatch(SetStockThreshold.class,"Provide exact threshold and expectedRevision fields with bounded integers");
        }
    }
}

@Service
class SchoolStockAlertService {
    private static final String READ="inventory.stock.alerts.read", MANAGE="inventory.stock.alerts.manage";
    private static final String EXACT=" where school_id=:school and item_id=:item";
    private static final String RECEIPT="item_id,threshold,revision";
    private final JdbcClient db;
    private final SchoolService schools;
    SchoolStockAlertService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional
    StockAlertCapability capabilities(String actor,UUID school) {
        scope(school);
        boolean read=schools.hasPermission(actor,school,READ),manage=schools.hasPermission(actor,school,MANAGE);
        if(!read&&!manage)throw forbidden();
        return new StockAlertCapability(read,manage);
    }
    @Transactional
    List<SchoolLowStockAlert> list(String actor,UUID school,int limit,UUID after) {
        access(actor,school,READ);
        // One statement/snapshot: no stale persisted alert is ever acted on.
        var command=db.sql("""
            select c.item_id,i.code,i.label,i.unit_label,i.quantity,c.threshold
            from school_stock_alert_threshold c
            join school_stock_item i on i.school_id=c.school_id and i.id=c.item_id
            where c.school_id=:school and c.threshold is not null and i.active and i.quantity<=c.threshold
            """+(after==null?"":" and c.item_id>:after")+" order by c.item_id limit :limit")
            .param("school",school).param("limit",limit);
        if(after!=null)command.param("after",after);
        return command.query(SchoolLowStockAlert.class).list();
    }
    @Transactional
    StockThresholdReceipt detail(String actor,UUID school,UUID item) {
        access(actor,school,MANAGE);
        lockItem(school,item,false);
        schools.require(actor,school,MANAGE);
        return current(school,item);
    }
    @Transactional
    StockThresholdReceipt set(String actor,UUID school,UUID item,SetStockThreshold input) {
        access(actor,school,MANAGE);
        // Same lock order as V62: module, exact stock item, then auxiliary data.
        // All threshold changes, movements and retirement serialize on the item.
        boolean active=lockItem(school,item,true);
        schools.require(actor,school,MANAGE);
        if(!active)throw conflict();
        var before=current(school,item);
        if(before.revision()!=input.expectedRevision())throw conflict();
        if(Objects.equals(before.threshold(),input.threshold()))return before;
        long next=before.revision()+1;
        var statement=before.revision()==0
            ? db.sql("insert into school_stock_alert_threshold(school_id,item_id,threshold,revision) "+
                "values(:school,:item,:threshold,:revision) returning "+RECEIPT)
            : db.sql("update school_stock_alert_threshold set threshold=:threshold,revision=:revision"+EXACT+" returning "+RECEIPT);
        var saved=exact(statement,school,item)
            .param("threshold",input.threshold(),java.sql.Types.INTEGER).param("revision",next)
            .query(StockThresholdReceipt.class).single();
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,occurred_at)
            values(:id,:school,:actor,'inventory.stock.alert_threshold_changed',:item,clock_timestamp())
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor).param("item",item).update();
        return saved;
    }
    private StockThresholdReceipt current(UUID school,UUID item) {
        return exact(db.sql("select "+RECEIPT+" from school_stock_alert_threshold"+EXACT),school,item)
            .query(StockThresholdReceipt.class).optional().orElseGet(()->new StockThresholdReceipt(item,null,0));
    }
    private boolean lockItem(UUID school,UUID item,boolean writing) {
        return exact(db.sql("select active from school_stock_item where school_id=:school and id=:item"+
            (writing?" for update":" for share")),school,item).query(Boolean.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }
    private void scope(UUID school) {
        schools.scope(school);
        SchoolModuleService.lock(db,school,"inventory",true);
    }
    private void access(String actor,UUID school,String permission) {
        scope(school);
        schools.require(actor,school,permission);
    }
    private static JdbcClient.StatementSpec exact(JdbcClient.StatementSpec query,UUID school,UUID item) {
        return query.param("school",school).param("item",item);
    }
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
}
