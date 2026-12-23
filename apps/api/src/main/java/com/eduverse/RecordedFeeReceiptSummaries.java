package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.math.BigDecimal;
import java.math.BigInteger;
import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
import java.util.Currency;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpHeaders;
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

/** Exact historically received-on cohorts, not historical balance, settlement or income. */
@RestController
@RequestMapping("/api/v1/schools/{school}/fee-recorded-receipt-summary")
class RecordedFeeReceiptSummaries {
    private final RecordedFeeReceiptSummaryService service;
    RecordedFeeReceiptSummaries(RecordedFeeReceiptSummaryService service){this.service=service;}

    @GetMapping
    ResponseEntity<RecordedFeeReceiptSummary> summary(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            HttpServletRequest request,HttpServletResponse output){
        output.setHeader(HttpHeaders.CACHE_CONTROL,CacheControl.noStore().getHeaderValue());
        var params=request.getParameterMap();
        if(!params.keySet().equals(Set.of("from","to","currency"))||params.values().stream().anyMatch(v->v.length!=1))
            throw invalid();
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.summary(SchoolDirectory.subject(jwt),school,
            date(params.get("from")[0]),date(params.get("to")[0]),params.get("currency")[0]));
    }
    private static LocalDate date(String value){
        if(value==null||!value.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}"))throw invalid();
        try{var day=LocalDate.parse(value);if(day.getYear()<1900)throw invalid();return day;}
        catch(java.time.DateTimeException malformed){throw invalid();}
    }
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
}
record RecordedFeeReceiptDay(LocalDate receivedOn,long grossCount,String grossMinor,
        long currentlyReversedCount,String currentlyReversedMinor,long currentlyActiveCount,String currentlyActiveMinor){}
record RecordedFeeReceiptSummary(UUID schoolId,String currency,int currencyMinorDigits,LocalDate from,LocalDate to,
        LocalDate schoolToday,String timezone,List<RecordedFeeReceiptDay> days){}

@Service
class RecordedFeeReceiptSummaryService {
    static final int MAX_RECEIPTS=10_000;
    private final JdbcClient db;
    private final SchoolService schools;
    RecordedFeeReceiptSummaryService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}
    private record ClockBasis(String timezone,LocalDate schoolDay){}
    private record StoredDay(LocalDate receivedOn,long grossCount,BigDecimal grossMinor,long currentlyReversedCount,
        BigDecimal currentlyReversedMinor,long currentlyActiveCount,BigDecimal currentlyActiveMinor){}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED,timeout=30)
    RecordedFeeReceiptSummary summary(String actor,UUID school,LocalDate from,LocalDate to,String currency){
        if(from.isAfter(to)||ChronoUnit.DAYS.between(from,to)>30)throw RecordedFeeReceiptSummaries.invalid();
        int digits=currencyDigits(currency);
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        schools.scope(school);
        var before=clock(actor,school);
        requirePast(before,to);
        // LIMIT is a completeness sentinel, not pagination: the entire result is
        // rejected if more than MAX_RECEIPTS source records match. No receipt IDs leave SQL.
        // One statement sees each committed receipt together with its current reversal.
        var rows=db.sql("""
            with receipt_cohort as materialized (
                select p.received_on,p.amount_minor,(r.payment_id is not null) as reversed
                from fee_recorded_payment p join fee_invoice f on f.school_id=p.school_id and f.id=p.invoice_id
                left join fee_recorded_payment_reversal r on r.school_id=p.school_id and r.invoice_id=p.invoice_id and r.payment_id=p.id
                where p.school_id=:school and f.state='ISSUED' and f.currency=:currency
                    and p.received_on between :from and :to
                limit :maximum
            )
            select received_on,count(*) as gross_count,sum(amount_minor) as gross_minor,
                count(*) filter(where reversed) as currently_reversed_count,
                coalesce(sum(amount_minor) filter(where reversed),0::numeric) as currently_reversed_minor,
                count(*) filter(where not reversed) as currently_active_count,
                coalesce(sum(amount_minor) filter(where not reversed),0::numeric) as currently_active_minor
            from receipt_cohort group by received_on order by received_on
            """).param("school",school).param("currency",currency).param("from",from).param("to",to)
            .param("maximum",MAX_RECEIPTS+1).query(StoredDay.class).list();
        var after=clock(actor,school);
        if(!before.equals(after))throw unavailable();
        requirePast(after,to);
        if(rows.size()>31||rows.stream().mapToLong(StoredDay::grossCount).sum()>MAX_RECEIPTS)
            throw unavailable();
        var result=rows.stream().map(row->project(row,from,to)).toList();
        return new RecordedFeeReceiptSummary(school,currency,digits,from,to,after.schoolDay(),after.timezone(),result);
    }
    private ClockBasis clock(String actor,UUID school){
        // Same single effective fees.read scope as the exact invoice ledger.
        // Include active school, membership and current local day in one snapshot.
        return db.sql("""
            select s.timezone,(clock_timestamp() at time zone s.timezone)::date as school_day
            from school s join school_membership m on m.school_id=s.id and m.subject=:actor and m.active
            where s.id=:school and s.active and exists(
                select 1 from membership_role mr join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                where mr.school_id=s.id and mr.subject=:actor and rp.permission='fees.read'
                  and not exists(select 1 from school_module_catalog cat
                    left join school_module_setting pref on pref.school_id=s.id and pref.module_key=cat.module_key
                    where cat.module_key='fees' and not coalesce(pref.enabled,cat.default_enabled)))
            """).param("actor",actor).param("school",school).query(ClockBasis.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.FORBIDDEN));
    }
    private static void requirePast(ClockBasis basis,LocalDate to){
        if(!to.isBefore(basis.schoolDay()))throw RecordedFeeReceiptSummaries.invalid();
    }
    private static int currencyDigits(String currency){
        if(currency==null||!currency.matches("[A-Z]{3}"))throw RecordedFeeReceiptSummaries.invalid();
        try{
            int digits=Currency.getInstance(currency).getDefaultFractionDigits();
            if(digits<0||digits>3)throw RecordedFeeReceiptSummaries.invalid();
            return digits;
        }catch(IllegalArgumentException malformed){throw RecordedFeeReceiptSummaries.invalid();}
    }
    private static RecordedFeeReceiptDay project(StoredDay row,LocalDate from,LocalDate to){
        var gross=exact(row.grossMinor());var reversed=exact(row.currentlyReversedMinor());var active=exact(row.currentlyActiveMinor());
        if(row.receivedOn().isBefore(from)||row.receivedOn().isAfter(to)||row.grossCount()<1||row.grossCount()>MAX_RECEIPTS
            ||row.currentlyReversedCount()<0||row.currentlyActiveCount()<0
            ||row.grossCount()!=row.currentlyReversedCount()+row.currentlyActiveCount()||!gross.equals(reversed.add(active))
            ||(row.currentlyReversedCount()==0)!=(reversed.signum()==0)||(row.currentlyActiveCount()==0)!=(active.signum()==0)
            ||reversed.compareTo(BigInteger.valueOf(row.currentlyReversedCount()))<0||active.compareTo(BigInteger.valueOf(row.currentlyActiveCount()))<0)
            throw unavailable();
        return new RecordedFeeReceiptDay(row.receivedOn(),row.grossCount(),gross.toString(),row.currentlyReversedCount(),
            reversed.toString(),row.currentlyActiveCount(),active.toString());
    }
    private static BigInteger exact(BigDecimal amount){
        try{var value=amount.toBigIntegerExact();if(value.signum()<0||value.toString().length()>36)throw unavailable();return value;}
        catch(ArithmeticException malformed){throw unavailable();}
    }
    private static ResponseStatusException unavailable(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
