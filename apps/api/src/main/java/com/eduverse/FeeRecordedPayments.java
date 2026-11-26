package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneId;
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
                             @NotNull @Min(1) @Max(9007199254740991L) Long amountMinor,@NotNull LocalDate receivedOn) {}
record ReverseRecordedFeePayment(@NotBlank @Size(max=300) String reason) {}
record RecordedFeePayment(UUID id,String receiptReference,String method,LocalDate receivedOn,long amountMinor,
                          OffsetDateTime createdAt,boolean reversed,OffsetDateTime reversedAt) {}
record RecordedFeeBalance(String currency,long invoiceMinor,long recordedMinor,long remainingMinor) {
    @com.fasterxml.jackson.annotation.JsonProperty("currencyMinorDigits")
    public int currencyMinorDigits() { return java.util.Currency.getInstance(currency).getDefaultFractionDigits(); }
}
record RecordedFeeLedger(RecordedFeeBalance balance,List<RecordedFeePayment> payments) {}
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
        return ledger(school,invoice,limit,after);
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

    @Transactional
    RecordedPaymentResult record(String actor,UUID school,UUID invoice,NewRecordedFeePayment input) {
        access(actor,school,RECORD);
        var account=issued(school,invoice,true);
        access(actor,school,RECORD);
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as fee_record_lock")
            .param("key","eduverse:fee-record-operation:"+school+":"+input.operationId()).query(Integer.class).single();
        var same=db.sql("""
            select id,invoice_id,method,received_on,amount_minor from fee_recorded_payment where school_id=:school and operation_id=:operation
            """).param("school",school).param("operation",input.operationId()).query(FeeOperation.class).optional();
        if(same.isPresent()) {
            var old=same.get();
            if(!old.invoiceId().equals(invoice)||!old.method().equals(input.method())
                ||!old.receivedOn().equals(input.receivedOn())||old.amountMinor()!=input.amountMinor()) throw conflict();
            return new RecordedPaymentResult(find(school,invoice,old.id()),false);
        }
        var zone=ZoneId.of(account.timezone());
        if(input.receivedOn().isAfter(LocalDate.now(zone))||input.receivedOn().isBefore(account.issuedAt().atZoneSameInstant(zone).toLocalDate()))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        if(input.amountMinor()>balance(school,invoice,account.currency()).remainingMinor()) throw conflict();
        UUID payment=UUID.randomUUID();
        key("""
            insert into fee_recorded_payment(school_id,invoice_id,id,operation_id,receipt_reference,method,received_on,amount_minor)
            values(:school,:invoice,:id,:operation,:reference,:method,:day,:amount)
            """,school,invoice).param("id",payment).param("operation",input.operationId())
            .param("reference","RCPT-"+payment.toString().replace("-","").toUpperCase(java.util.Locale.ROOT))
            .param("method",input.method()).param("day",input.receivedOn()).param("amount",input.amountMinor()).update();
        audit(actor,school,invoice,payment,"fees.payment.offline-recorded");
        return new RecordedPaymentResult(find(school,invoice,payment),true);
    }

    @Transactional
    RecordedFeePayment reverse(String actor,UUID school,UUID invoice,UUID payment,ReverseRecordedFeePayment input) {
        access(actor,school,REVERSE);
        issued(school,invoice,true);
        access(actor,school,REVERSE);
        var row=find(school,invoice,payment);
        String explanation=input.reason().strip();
        if(explanation.isBlank()||explanation.codePoints().anyMatch(ch->Character.isISOControl(ch)||Character.getType(ch)==Character.FORMAT))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        if(row.reversed()) {
            String old=key("""
                select reason from fee_recorded_payment_reversal where school_id=:school and invoice_id=:invoice and payment_id=:payment
                """,school,invoice).param("payment",payment).query(String.class).single();
            if(!old.equals(explanation)) throw conflict();
            return row;
        }
        key("""
            insert into fee_recorded_payment_reversal(school_id,invoice_id,payment_id,reason)
            values(:school,:invoice,:payment,:reason)
            """,school,invoice).param("payment",payment).param("reason",explanation).update();
        audit(actor,school,invoice,payment,"fees.payment.offline-reversed");
        return find(school,invoice,payment);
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
        long paid=key("""
            select coalesce(sum(p.amount_minor),0) from fee_recorded_payment p
            where p.school_id=:school and p.invoice_id=:invoice and not exists (
                select 1 from fee_recorded_payment_reversal r where r.school_id=p.school_id and r.payment_id=p.id)
            """,school,invoice).query(Long.class).single();
        if(invoiceMinor<0||paid<0||paid>invoiceMinor) throw conflict();
        return new RecordedFeeBalance(currency,invoiceMinor,paid,invoiceMinor-paid);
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
