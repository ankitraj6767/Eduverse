package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
import java.util.List;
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

/** Exact-item recorded movements only, not a physical stock or valuation report. */
@RestController
@RequestMapping("/api/v1/schools/{school}/inventory/stock/items/{item}/movement-summary")
class RecordedStockSummaries {
    private final RecordedStockSummaryService summaries;
    RecordedStockSummaries(RecordedStockSummaryService summaries){this.summaries=summaries;}

    @GetMapping
    ResponseEntity<RecordedStockSummary> summary(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID item,@RequestParam String from,@RequestParam String to,HttpServletRequest request){
        var params=request.getParameterMap();
        if(!params.keySet().equals(Set.of("from","to"))||params.values().stream().anyMatch(v->v.length!=1))throw invalid();
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(
            summaries.summary(SchoolDirectory.subject(jwt),school,item,date(from),date(to)));
    }
    private static LocalDate date(String raw){
        if(raw==null||!raw.matches("(?!0000)[0-9]{4}-[0-9]{2}-[0-9]{2}"))throw invalid();
        try{return LocalDate.parse(raw);}catch(java.time.DateTimeException malformed){throw invalid();}
    }
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
}
record RecordedStockDay(LocalDate day,long receiptCount,long receivedQuantity,long usedCount,long usedQuantity){}
record RecordedStockSummary(UUID schoolId,UUID itemId,String unitLabel,LocalDate from,LocalDate to,List<RecordedStockDay> days){}

@Service
class RecordedStockSummaryService {
    private static final String READ="inventory.stock.read";
    private static final long MAX_SAFE=9_007_199_254_740_991L;
    private final JdbcClient db;
    private final SchoolService schools;
    RecordedStockSummaryService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}
    private record ClockBasis(String timezone,LocalDate schoolDay){}
    private record StoredDay(LocalDate day,long receiptCount,BigDecimal receivedQuantity,long usedCount,BigDecimal usedQuantity){}

    @Transactional(isolation=Isolation.READ_COMMITTED)
    RecordedStockSummary summary(String actor,UUID school,UUID item,LocalDate from,LocalDate to){
        if(from.isAfter(to)||ChronoUnit.DAYS.between(from,to)>30)throw invalid();
        schools.scope(school);
        SchoolModuleService.lock(db,school,"inventory",true);
        schools.require(actor,school,READ);
        // Same module -> exact item shared locking order as the native movement ledger.
        // Retired items remain readable. No quantity or current-state projection.
        var unit=db.sql("select unit_label from school_stock_item where school_id=:school and id=:item for share")
            .param("school",school).param("item",item).query(String.class).optional();
        schools.require(actor,school,READ);
        if(unit.isEmpty())throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        var reviewed=clock(actor,school);
        requirePast(reviewed,to);
        var rows=db.sql("""
            select moved_on as "day",count(*) filter(where direction='RECEIPT') as receipt_count,
                coalesce(sum(amount::numeric) filter(where direction='RECEIPT'),0) as received_quantity,
                count(*) filter(where direction='USED') as used_count,
                coalesce(sum(amount::numeric) filter(where direction='USED'),0) as used_quantity
            from school_stock_movement where school_id=:school and item_id=:item
                and moved_on between :from and :to
            group by moved_on order by moved_on
            """).param("school",school).param("item",item).param("from",from).param("to",to)
            .query(StoredDay.class).list();
        var current=clock(actor,school);
        requirePast(current,to);
        if(!reviewed.equals(current))throw new ResponseStatusException(HttpStatus.CONFLICT);
        // Native amounts are bounded integers; numeric summation avoids bigint
        // overflow, and only exactly representable JSON integer totals leave the server.
        if(rows.size()>31)throw unsupported();
        var days=rows.stream().map(row->project(row,from,to)).toList();
        return new RecordedStockSummary(school,item,unit.orElseThrow(),from,to,days);
    }
    private static RecordedStockDay project(StoredDay row,LocalDate from,LocalDate to){
        long received=exact(row.receivedQuantity()),used=exact(row.usedQuantity());
        if(row.day().isBefore(from)||row.day().isAfter(to)
            ||row.receiptCount()<0||row.receiptCount()>MAX_SAFE||row.usedCount()<0||row.usedCount()>MAX_SAFE
            ||row.receiptCount()+row.usedCount()==0
            ||(row.receiptCount()==0)!=(received==0)||(row.usedCount()==0)!=(used==0)
            ||received<row.receiptCount()||used<row.usedCount())throw unsupported();
        return new RecordedStockDay(row.day(),row.receiptCount(),received,row.usedCount(),used);
    }
    static long exact(BigDecimal value){
        try{long result=value.longValueExact();if(result<0||result>MAX_SAFE)throw unsupported();return result;}
        catch(ArithmeticException invalid){throw unsupported();}
    }
    private ClockBasis clock(String actor,UUID school){
        // One current snapshot combines the existing effective READ permission
        // with school-local date; no separate grant or date observations are joined.
        return db.sql("""
            select s.timezone,(clock_timestamp() at time zone s.timezone)::date as school_day
            from school s join school_membership m on m.school_id=s.id and m.subject=:actor and m.active
            join school_module_catalog cat on cat.module_key='inventory'
            left join school_module_setting pref on pref.school_id=s.id and pref.module_key=cat.module_key
            where s.id=:school and s.active and coalesce(pref.enabled,cat.default_enabled,false)
              and exists(select 1 from membership_role mr join role_permission rp
                on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                where mr.school_id=s.id and mr.subject=:actor and rp.permission='inventory.stock.read')
            """).param("school",school).param("actor",actor).query(ClockBasis.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.FORBIDDEN));
    }
    private static void requirePast(ClockBasis clock,LocalDate to){if(!to.isBefore(clock.schoolDay()))throw invalid();}
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST,"Only up to 31 strictly past school-local dates are available");}
    private static ResponseStatusException unsupported(){return new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY);}
}
