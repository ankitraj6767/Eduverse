package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.io.IOException;
import java.math.BigDecimal;
import java.math.BigInteger;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.Currency;
import java.util.List;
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
@RequestMapping("/api/v1/schools/{school}/fee-invoices/{invoice}/recorded-payments")
class FeeRecordedPayments {
    private final FeeRecordedPaymentService fees;
    FeeRecordedPayments(FeeRecordedPaymentService fees) { this.fees=fees; }

    @GetMapping
    ResponseEntity<RecordedFeeLedger> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID invoice,
        @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(fees.list(SchoolDirectory.subject(jwt),school,invoice,limit,after));
    }

    @GetMapping("/integrity")
    ResponseEntity<RecordedInvoiceIntegrity> integrity(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID invoice) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(fees.integrity(SchoolDirectory.subject(jwt),school,invoice));
    }

    @PostMapping
    ResponseEntity<RecordedFeePayment> record(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID invoice,
        @Valid @RequestBody NewRecordedFeePayment input) {
        var result=fees.record(SchoolDirectory.subject(jwt),school,invoice,input);
        return ResponseEntity.status(result.created()?HttpStatus.CREATED:HttpStatus.OK).cacheControl(CacheControl.noStore()).body(result.payment());
    }

    @PutMapping("/{payment}/reverse")
    ResponseEntity<RecordedFeePayment> reverse(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID invoice,
        @PathVariable UUID payment,@Valid @RequestBody ReverseRecordedFeePayment input) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(fees.reverse(SchoolDirectory.subject(jwt),school,invoice,payment,input));
    }
}

@RestController
@RequestMapping("/api/v1/schools/{school}/my-fee-invoices/{invoice}/recorded-payments")
class FamilyRecordedFees {
    private final FeeRecordedPaymentService fees;
    FamilyRecordedFees(FeeRecordedPaymentService fees) { this.fees=fees; }

    @GetMapping
    ResponseEntity<RecordedFeeLedger> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID invoice,
        @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(fees.familyLedger(SchoolDirectory.subject(jwt),school,invoice,limit,after));
    }
}

record NewRecordedFeePayment(@NotNull UUID operationId,@NotBlank @Pattern(regexp="CASH|BANK_TRANSFER|CHEQUE|OTHER") String method,
                             @JsonDeserialize(using=NewRecordedFeePayment.AmountToken.class)
                             @NotNull @Min(1) @Max(9007199254740991L) Long amountMinor,@NotNull LocalDate receivedOn) {
    static final class AmountToken extends JsonDeserializer<Long> {
        @Override public Long deserialize(JsonParser parser,DeserializationContext context) throws IOException {
            if(!parser.hasToken(JsonToken.VALUE_NUMBER_INT))
                return context.reportInputMismatch(Long.class,"Expected whole minor units as a JSON integer");
            return parser.getLongValue();
        }
    }
}
record ReverseRecordedFeePayment(@NotBlank @Size(max=300) String reason) {}
record RecordedFeePayment(UUID id,String receiptReference,String method,LocalDate receivedOn,long amountMinor,
                          OffsetDateTime createdAt,boolean reversed,OffsetDateTime reversedAt) {}
record RecordedFeeBalance(String currency,long invoiceMinor,long recordedMinor,long remainingMinor) {
    @com.fasterxml.jackson.annotation.JsonProperty("currencyMinorDigits")
    public int currencyMinorDigits() { return java.util.Currency.getInstance(currency).getDefaultFractionDigits(); }
}
record RecordedFeeLedger(RecordedFeeBalance balance,List<RecordedFeePayment> payments) {}
enum RecordedIntegrityStatus { UNRECORDED,PARTIALLY_RECORDED,FULLY_RECORDED,NEEDS_REVIEW }
enum RecordedIntegrityIssue {
    MISSING_ISSUED_LINES,INVALID_LINE_SEQUENCE,INVALID_LINE_SCHEDULE,UNSUPPORTED_CURRENCY,
    RECEIPT_PARTITION_MISMATCH,RECEIPT_EXCEEDS_INVOICE,ACTIVE_EXCEEDS_INVOICE
}
@JsonInclude(JsonInclude.Include.ALWAYS)
record RecordedInvoiceIntegrity(String currency,Integer currencyMinorDigits,LocalDate schoolToday,String invoiceMinor,
    String scheduledThroughTodayMinor,String grossRecordedMinor,String reversedMinor,String activeRecordedMinor,
    String remainingMinor,RecordedIntegrityStatus status,List<RecordedIntegrityIssue> discrepancies) {}
record RecordedInvoiceSums(String currency,LocalDate schoolToday,int lineCount,Integer firstPosition,Integer lastPosition,
    boolean invalidSchedule,BigDecimal invoiceMinor,BigDecimal scheduledMinor,BigDecimal grossMinor,
    BigDecimal maxReceiptMinor,BigDecimal reversedMinor,BigDecimal activeMinor) {}
record RecordedPaymentResult(RecordedFeePayment payment,boolean created) {}
record RecordedFeeInvoice(String currency,OffsetDateTime issuedAt,String timezone) {}
record FeeOperation(UUID id,UUID invoiceId,String method,LocalDate receivedOn,long amountMinor) {}

@Service
class FeeRecordedPaymentService {
    private static final String RECORD="fees.payments.record";
    private static final String REVERSE="fees.payments.reverse";
    private static final String PROJECTION="""
        select p.id,p.receipt_reference,p.method,p.received_on,p.amount_minor,p.created_at,
            (r.payment_id is not null) as reversed,r.reversed_at
        from fee_recorded_payment p left join fee_recorded_payment_reversal r
          on r.school_id=p.school_id and r.payment_id=p.id and r.invoice_id=p.invoice_id
        where p.school_id=:school and p.invoice_id=:invoice
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    private final FamilyFeeService family;
    FeeRecordedPaymentService(JdbcClient db,SchoolService schools,FamilyFeeService family) {
        this.db=db; this.schools=schools; this.family=family;
    }

    @Transactional
    RecordedFeeLedger list(String actor,UUID school,UUID invoice,int limit,UUID after) {
        access(actor,school,null);
        var result=ledger(school,invoice,limit,after);
        // As for integrity and family reads, require current authority before delivery.
        schools.require(actor,school,"fees.read");
        return result;
    }

    @Transactional(readOnly=true)
    RecordedInvoiceIntegrity integrity(String actor,UUID school,UUID invoice) {
        access(actor,school,null);
        // One PostgreSQL statement snapshot reads the exact issued lines and three independent
        // receipt aggregates. Do not call the paged ledger or take its invoice-share lock:
        // a concurrent atomic receipt/reversal is observed wholly before or wholly after commit.
        var sums=key("""
            with account as materialized(
              select f.school_id,f.id,f.currency,(clock_timestamp() at time zone s.timezone)::date as school_today,
                     y.starts_on as year_starts_on,y.ends_on as year_ends_on
              from fee_invoice f join school s on s.id=f.school_id and s.active
              left join fee_plan plan on plan.school_id=f.school_id and plan.id=f.plan_id
              left join academic_year y on y.school_id=plan.school_id and y.id=plan.year_id
              where f.school_id=:school and f.id=:invoice and f.state='ISSUED'
            )
            select a.currency,a.school_today,l.line_count,l.first_position,l.last_position,
                   (a.year_starts_on is null or a.year_ends_on is null or l.invalid_schedule) as invalid_schedule,
                   l.invoice_minor,l.scheduled_minor,g.gross_minor,g.max_receipt_minor,r.reversed_minor,p.active_minor
            from account a
            cross join lateral (
              select count(*)::integer as line_count,min(line.position)::integer as first_position,
                     max(line.position)::integer as last_position,
                     coalesce(bool_or(line.due_on not between a.year_starts_on and a.year_ends_on),false) as invalid_schedule,
                     coalesce(sum(line.amount_minor),0::numeric) as invoice_minor,
                     coalesce(sum(line.amount_minor) filter(where line.due_on<=a.school_today),0::numeric) as scheduled_minor
              from fee_invoice_line line where line.school_id=a.school_id and line.invoice_id=a.id
            ) l
            cross join lateral (
              select coalesce(sum(all_payments.amount_minor),0::numeric) as gross_minor,
                     coalesce(max(all_payments.amount_minor)::numeric,0::numeric) as max_receipt_minor
              from fee_recorded_payment all_payments where all_payments.school_id=a.school_id and all_payments.invoice_id=a.id
            ) g
            cross join lateral (
              select coalesce(sum(receipt.amount_minor),0::numeric) as reversed_minor
              from fee_recorded_payment_reversal reversal join fee_recorded_payment receipt
                on receipt.school_id=reversal.school_id and receipt.invoice_id=reversal.invoice_id and receipt.id=reversal.payment_id
              where reversal.school_id=a.school_id and reversal.invoice_id=a.id
            ) r
            cross join lateral (
              select coalesce(sum(receipt.amount_minor),0::numeric) as active_minor
              from fee_recorded_payment receipt where receipt.school_id=a.school_id and receipt.invoice_id=a.id
                and not exists(select 1 from fee_recorded_payment_reversal reversal where reversal.school_id=receipt.school_id
                  and reversal.invoice_id=receipt.invoice_id and reversal.payment_id=receipt.id)
            ) p
            """,school,invoice).query(RecordedInvoiceSums.class).optional();
        access(actor,school,null);
        return integrityView(sums.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND)));
    }

    private static RecordedInvoiceIntegrity integrityView(RecordedInvoiceSums row) {
        var issues=new ArrayList<RecordedIntegrityIssue>();
        boolean scheduleValid=true;
        if(row.lineCount()==0){
            issues.add(RecordedIntegrityIssue.MISSING_ISSUED_LINES);scheduleValid=false;
        }else if(row.firstPosition()==null||row.lastPosition()==null||row.firstPosition()!=1||row.lastPosition()!=row.lineCount()){
            issues.add(RecordedIntegrityIssue.INVALID_LINE_SEQUENCE);scheduleValid=false;
        }
        if(row.invalidSchedule()){
            issues.add(RecordedIntegrityIssue.INVALID_LINE_SCHEDULE);scheduleValid=false;
        }
        Integer digits=integrityCurrencyDigits(row.currency());
        if(digits==null)issues.add(RecordedIntegrityIssue.UNSUPPORTED_CURRENCY);
        var invoice=row.invoiceMinor().toBigIntegerExact();
        var gross=row.grossMinor().toBigIntegerExact();
        var reversed=row.reversedMinor().toBigIntegerExact();
        var active=row.activeMinor().toBigIntegerExact();
        if(!gross.equals(active.add(reversed)))issues.add(RecordedIntegrityIssue.RECEIPT_PARTITION_MISMATCH);
        if(row.maxReceiptMinor().toBigIntegerExact().compareTo(invoice)>0)issues.add(RecordedIntegrityIssue.RECEIPT_EXCEEDS_INVOICE);
        if(active.compareTo(invoice)>0)issues.add(RecordedIntegrityIssue.ACTIVE_EXCEEDS_INVOICE);
        var status=!issues.isEmpty()?RecordedIntegrityStatus.NEEDS_REVIEW
            :active.signum()==0?RecordedIntegrityStatus.UNRECORDED
            :active.equals(invoice)?RecordedIntegrityStatus.FULLY_RECORDED:RecordedIntegrityStatus.PARTIALLY_RECORDED;
        return new RecordedInvoiceIntegrity(row.currency(),digits,row.schoolToday(),minor(invoice),
            scheduleValid?minor(row.scheduledMinor().toBigIntegerExact()):null,minor(gross),minor(reversed),minor(active),
            issues.isEmpty()?minor(invoice.subtract(active)):null,status,List.copyOf(issues));
    }

    private static Integer integrityCurrencyDigits(String code) {
        // Same supported minor precision as the fee-plan writer; never guess for an invalid stored code.
        try{
            int digits=Currency.getInstance(code).getDefaultFractionDigits();
            return digits>=0&&digits<=3?digits:null;
        }catch(IllegalArgumentException invalid){return null;}
    }

    private static String minor(BigInteger exact) {
        // The storage bounds (signed BIGINT key space times capped individual receipts) fit at
        // most 35 decimal digits even across fully reversed history. Keep the wire explicitly bounded.
        String canonical=exact.toString();
        if(exact.signum()<0||canonical.length()>36)throw new IllegalStateException("Invalid exact recorded ledger total");
        return canonical;
    }

    @Transactional
    RecordedFeeLedger familyLedger(String actor,UUID school,UUID invoice,int limit,UUID after) {
        family.requireInvoice(actor,school,invoice);
        var result=ledger(school,invoice,limit,after);
        family.requireInvoice(actor,school,invoice);
        return result;
    }

    private RecordedFeeLedger ledger(UUID school,UUID invoice,int limit,UUID after) {
        var account=issued(school,invoice,false);
        var query=key(PROJECTION+(after==null?"":" and p.id>:after")+" order by p.id limit :limit",school,invoice).param("limit",limit);
        if(after!=null) query.param("after",after);
        return new RecordedFeeLedger(balance(school,invoice,account.currency()),query.query(RecordedFeePayment.class).list());
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    RecordedPaymentResult record(String actor,UUID school,UUID invoice,NewRecordedFeePayment input) {
        schools.scope(school);
        recordAuthority(actor,school);
        var account=recordIssued(actor,school,invoice,true);
        recordOperationLock(school,input.operationId());
        recordAuthority(actor,school);
        var same=recordOperation(school,input.operationId());
        recordAuthority(actor,school);
        if(same.isPresent()) {
            var old=same.get();
            if(!matches(old,invoice,input)) throw conflict();
            return new RecordedPaymentResult(recordReceipt(actor,school,invoice,old.id()),false);
        }
        var zone=ZoneId.of(account.timezone());
        if(input.receivedOn().isAfter(LocalDate.now(zone))||input.receivedOn().isBefore(account.issuedAt().atZoneSameInstant(zone).toLocalDate()))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        RecordedFeeBalance available;
        try {
            available=balance(school,invoice,account.currency());
        } catch(ResponseStatusException denied){
            recordAuthority(actor,school);
            throw denied;
        }
        recordAuthority(actor,school);
        if(input.amountMinor()>available.remainingMinor()) throw conflict();
        UUID payment=UUID.randomUUID();
        key("""
            insert into fee_recorded_payment(school_id,invoice_id,id,operation_id,receipt_reference,method,received_on,amount_minor)
            values(:school,:invoice,:id,:operation,:reference,:method,:day,:amount)
            """,school,invoice).param("id",payment).param("operation",input.operationId())
            .param("reference","RCPT-"+payment.toString().replace("-","").toUpperCase(java.util.Locale.ROOT))
            .param("method",input.method()).param("day",input.receivedOn()).param("amount",input.amountMinor()).update();
        recordAuthority(actor,school);
        audit(actor,school,invoice,payment,"fees.payment.offline-recorded");
        return new RecordedPaymentResult(recordReceipt(actor,school,invoice,payment),true);
    }

    /** Read-only business observation; the share lock orders against existing invoice writers.
     * V42 operations are school-wide, not actor-bound. This is never proof of a caller's send. */
    @Transactional(isolation=Isolation.READ_COMMITTED)
    RecordedFeePayment observeRecorded(String actor,UUID school,UUID invoice,NewRecordedFeePayment input){
        schools.scope(school);
        recordAuthority(actor,school);
        recordIssued(actor,school,invoice,false);
        recordOperationLock(school,input.operationId());
        recordAuthority(actor,school);
        var same=recordOperation(school,input.operationId());
        recordAuthority(actor,school);
        var old=same.filter(row->matches(row,invoice,input))
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        // No new receipt eligibility, balance or date test on recorded history.
        return recordReceipt(actor,school,invoice,old.id());
    }

    private java.util.Optional<FeeOperation> recordOperation(UUID school,UUID operation){
        return db.sql("""
            select id,invoice_id,method,received_on,amount_minor from fee_recorded_payment where school_id=:school and operation_id=:operation
            """).param("school",school).param("operation",operation).query(FeeOperation.class).optional();
    }

    private static boolean matches(FeeOperation old,UUID invoice,NewRecordedFeePayment input){
        return old.invoiceId().equals(invoice)&&old.method().equals(input.method())
            &&old.receivedOn().equals(input.receivedOn())&&old.amountMinor()==input.amountMinor();
    }

    private void recordOperationLock(UUID school,UUID operation){
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as fee_record_lock")
            .param("key","eduverse:fee-record-operation:"+school+":"+operation).query(Integer.class).single();
    }

    private RecordedFeeInvoice recordIssued(String actor,UUID school,UUID invoice,boolean lock){
        var account=key("""
            select f.currency,f.issued_at,s.timezone from fee_invoice f join school s on s.id=f.school_id and s.active
            where f.school_id=:school and f.id=:invoice and f.state='ISSUED'
            """+(lock?" for update of f":" for share of f"),school,invoice).query(RecordedFeeInvoice.class).optional();
        recordAuthority(actor,school);
        return account.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    private RecordedFeePayment recordReceipt(String actor,UUID school,UUID invoice,UUID payment){
        var row=key(PROJECTION+" and p.id=:payment",school,invoice).param("payment",payment)
            .query(RecordedFeePayment.class).optional();
        recordAuthority(actor,school);
        return row.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    private void recordAuthority(String actor,UUID school){
        boolean permitted=db.sql("""
            select count(distinct rp.permission)=2
            from school_membership m
            join school s on s.id=m.school_id and s.active
            join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
            join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
            left join school_module_catalog mod on mod.module_key=split_part(rp.permission,'.',1)
            left join school_module_setting pref on pref.school_id=m.school_id and pref.module_key=mod.module_key
            where m.school_id=:school and m.subject=:actor and m.active
              and rp.permission in ('fees.read','fees.payments.record') and coalesce(pref.enabled,mod.default_enabled,true)
            """).param("school",school).param("actor",actor).query(Boolean.class).single();
        if(!permitted)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    RecordedFeePayment reverse(String actor,UUID school,UUID invoice,UUID payment,ReverseRecordedFeePayment input) {
        schools.scope(school);
        reverseAuthority(actor,school);
        var account=key("""
            select f.currency,f.issued_at,s.timezone from fee_invoice f join school s on s.id=f.school_id and s.active
            where f.school_id=:school and f.id=:invoice and f.state='ISSUED' for update of f
            """,school,invoice).query(RecordedFeeInvoice.class).optional();
        reverseAuthority(actor,school);
        account.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        var row=reverseReceipt(actor,school,invoice,payment);
        String explanation=input.reason().strip();
        // Replays compare the exact saved reason; do not accept text that UTF-8 storage would change.
        if(explanation.isBlank()||explanation.codePoints().anyMatch(ch->Character.isISOControl(ch)
                ||Character.getType(ch)==Character.FORMAT||Character.getType(ch)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        if(row.reversed()) {
            String old=key("""
                select reason from fee_recorded_payment_reversal where school_id=:school and invoice_id=:invoice and payment_id=:payment
                """,school,invoice).param("payment",payment).query(String.class).single();
            reverseAuthority(actor,school);
            if(!old.equals(explanation)) throw conflict();
            return row;
        }
        key("""
            insert into fee_recorded_payment_reversal(school_id,invoice_id,payment_id,reason)
            values(:school,:invoice,:payment,:reason)
            """,school,invoice).param("payment",payment).param("reason",explanation).update();
        reverseAuthority(actor,school);
        audit(actor,school,invoice,payment,"fees.payment.offline-reversed");
        reverseAuthority(actor,school);
        return reverseReceipt(actor,school,invoice,payment);
    }

    private RecordedFeePayment reverseReceipt(String actor,UUID school,UUID invoice,UUID payment) {
        var row=key(PROJECTION+" and p.id=:payment",school,invoice).param("payment",payment)
            .query(RecordedFeePayment.class).optional();
        reverseAuthority(actor,school);
        return row.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    // Keep the two existing permissions in one current snapshot. The invoice
    // lock orders ledger writes, not membership/grant changes. A late denial
    // rolls back the reversal and audit without changing the recorded receipt.
    private void reverseAuthority(String actor,UUID school) {
        boolean permitted=db.sql("""
            select count(distinct rp.permission)=2
            from school_membership m
            join school s on s.id=m.school_id and s.active
            join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
            join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
            left join school_module_catalog mod on mod.module_key=split_part(rp.permission,'.',1)
            left join school_module_setting pref on pref.school_id=m.school_id and pref.module_key=mod.module_key
            where m.school_id=:school and m.subject=:actor and m.active
              and rp.permission in ('fees.read','fees.payments.reverse') and coalesce(pref.enabled,mod.default_enabled,true)
            """).param("school",school).param("actor",actor).query(Boolean.class).single();
        if(!permitted)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    private void access(String actor,UUID school,String extra) {
        schools.scope(school);
        schools.require(actor,school,"fees.read");
        if(extra!=null) schools.require(actor,school,extra);
    }

    private RecordedFeeInvoice issued(UUID school,UUID invoice,boolean lock) {
        return key("""
            select f.currency,f.issued_at,s.timezone from fee_invoice f join school s on s.id=f.school_id and s.active
            where f.school_id=:school and f.id=:invoice and f.state='ISSUED'
            """+(lock?" for update of f":" for share of f"),school,invoice).query(RecordedFeeInvoice.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    private RecordedFeeBalance balance(UUID school,UUID invoice,String currency) {
        long invoiceMinor=key("""
            select coalesce(sum(amount_minor),0) from fee_invoice_line where school_id=:school and invoice_id=:invoice
            """,school,invoice).query(Long.class).single();
        // Every issued invoice has at least one strictly positive line. A missing line basis
        // is an integrity conflict, not a valid ledger reporting zero owed.
        if(invoiceMinor<=0) throw conflict();
        // PostgreSQL sums bigint receipts as numeric; bound the exact total before narrowing.
        BigDecimal paid=key("""
            select coalesce(sum(p.amount_minor),0) from fee_recorded_payment p
            where p.school_id=:school and p.invoice_id=:invoice and not exists (
                select 1 from fee_recorded_payment_reversal r where r.school_id=p.school_id and r.payment_id=p.id)
            """,school,invoice).query(BigDecimal.class).single();
        if(paid.signum()<0||paid.compareTo(BigDecimal.valueOf(invoiceMinor))>0) throw conflict();
        long recorded=paid.longValueExact();
        return new RecordedFeeBalance(currency,invoiceMinor,recorded,invoiceMinor-recorded);
    }

    private RecordedFeePayment find(UUID school,UUID invoice,UUID payment) {
        return key(PROJECTION+" and p.id=:payment",school,invoice).param("payment",payment)
            .query(RecordedFeePayment.class).optional().orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
    }

    private JdbcClient.StatementSpec key(String sql,UUID school,UUID invoice) {
        return db.sql(sql).param("school",school).param("invoice",invoice);
    }

    private void audit(String actor,UUID school,UUID invoice,UUID payment,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,:action,:payment,:invoice)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action",action).param("invoice",invoice).param("payment",payment).update();
    }

    private static ResponseStatusException conflict() { return new ResponseStatusException(HttpStatus.CONFLICT); }
}
