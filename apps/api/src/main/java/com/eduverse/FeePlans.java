package com.eduverse;

import com.fasterxml.jackson.annotation.JsonProperty;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import java.io.IOException;
import java.time.LocalDate;
import java.util.Currency;
import java.util.List;
import java.util.UUID;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ProblemDetail;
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
@RequestMapping("/api/v1/schools/{school}/fee-plans")
class FeePlans {
    private final FeePlanService plans;
    FeePlans(FeePlanService plans) { this.plans=plans; }

    @GetMapping
    ResponseEntity<?> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return privateRead(()->plans.list(SchoolDirectory.subject(jwt),school,limit,after));
    }
    @GetMapping("/currencies")
    ResponseEntity<?> currencies(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return privateRead(()->plans.currencies(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping("/{id}")
    ResponseEntity<?> read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id) {
        return privateRead(()->plans.read(SchoolDirectory.subject(jwt),school,id));
    }
    private static ResponseEntity<?> privateRead(java.util.function.Supplier<?> read) {
        try {
            return ResponseEntity.ok().cacheControl(CacheControl.noStore()).contentType(MediaType.APPLICATION_JSON).body(read.get());
        } catch(ResponseStatusException denied) {
            return ResponseEntity.status(denied.getStatusCode()).cacheControl(CacheControl.noStore())
                .contentType(MediaType.APPLICATION_PROBLEM_JSON).body(ProblemDetail.forStatus(denied.getStatusCode()));
        }
    }
    @PostMapping
    ResponseEntity<?> create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@Valid @RequestBody NewFeePlan body) {
        try {
            return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore())
                .contentType(MediaType.APPLICATION_JSON).body(plans.create(SchoolDirectory.subject(jwt),school,body));
        } catch(DuplicateKeyException duplicate) {
            return ResponseEntity.status(HttpStatus.CONFLICT).cacheControl(CacheControl.noStore())
                .contentType(MediaType.APPLICATION_PROBLEM_JSON).body(ProblemDetail.forStatus(HttpStatus.CONFLICT));
        } catch(ResponseStatusException rejected) {
            return ResponseEntity.status(rejected.getStatusCode()).cacheControl(CacheControl.noStore())
                .contentType(MediaType.APPLICATION_PROBLEM_JSON).body(ProblemDetail.forStatus(rejected.getStatusCode()));
        }
    }
    @PutMapping("/{id}/publication")
    FeePlanView publish(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id,
            @Valid @RequestBody FeePublication body) {
        return plans.publish(SchoolDirectory.subject(jwt),school,id,body);
    }
}

record FeePlanSummary(UUID id,UUID yearId,UUID classId,String label,String currency,boolean published,long revision) {
    @JsonProperty("currencyMinorDigits") public int currencyMinorDigits() { return Currency.getInstance(currency).getDefaultFractionDigits(); }
}
record FeeCurrency(String code,int currencyMinorDigits) {}
record FeePlanView(FeePlanSummary plan,List<FeeLine> lines,long totalMinor) {}
record FeeLine(@NotBlank @Size(max=100) String label,
               @JsonDeserialize(using=FeeLine.MinorAmountToken.class) @NotNull @Min(1) @Max(10000000000L) Long amountMinor,
               @NotNull LocalDate dueOn) {
    static final class MinorAmountToken extends JsonDeserializer<Long> {
        @Override public Long deserialize(JsonParser parser,DeserializationContext context)throws IOException {
            if(!parser.hasToken(JsonToken.VALUE_NUMBER_INT))
                return context.reportInputMismatch(Long.class,"Expected whole fee line minor units as a JSON integer");
            return parser.getLongValue();
        }
    }
}
record NewFeePlan(@NotNull UUID yearId,UUID classId,@NotBlank @Size(max=100) String label,
                  @NotBlank @Pattern(regexp="^[A-Z]{3}$") String currency,
                  @NotNull @Size(min=1,max=20) List<@NotNull @Valid FeeLine> lines) {}
record FeePublication(@NotNull Boolean published,@NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}

@Service
class FeePlanService {
    private static final String SELECT="""
        select id,year_id,class_id,label,currency,published,revision from fee_plan where school_id=:school
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    FeePlanService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<FeeCurrency> currencies(String actor,UUID school) {
        readable(actor,school);
        var result=Currency.getAvailableCurrencies().stream()
            .filter(c->c.getDefaultFractionDigits()>=0 && c.getDefaultFractionDigits()<=3)
            .sorted(java.util.Comparator.comparing(Currency::getCurrencyCode))
            .map(c->new FeeCurrency(c.getCurrencyCode(),c.getDefaultFractionDigits())).toList();
        requireReadable(actor,school);
        return result;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<FeePlanSummary> list(String actor,UUID school,int limit,UUID after) {
        readable(actor,school);
        var query=db.sql(SELECT+(after==null?"":" and id>:after")+" order by id limit :limit")
            .param("school",school).param("limit",limit);
        if(after!=null) query.param("after",after);
        var result=query.query(FeePlanSummary.class).list();
        requireReadable(actor,school);
        return result;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    FeePlanView read(String actor,UUID school,UUID id) {
        readable(actor,school);
        FeePlanView result;
        try {
            result=detail(school,id);
        } catch(ResponseStatusException missing) {
            // The exact header query can wait, including for unknown IDs.
            // Re-prove before disclosing an absence.
            requireReadable(actor,school);
            throw missing;
        }
        // Both header and immutable line reads can wait independently.
        requireReadable(actor,school);
        return result;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    FeePlanView create(String actor,UUID school,NewFeePlan body) {
        scopes(actor,school);
        verifyCurrency(body.currency());
        String label=labelForStorage(body.label());
        var lines=body.lines().stream()
            .map(line->new FeeLine(labelForStorage(line.label()),line.amountMinor(),line.dueOn())).toList();
        var selectedYear=db.sql("""
            select id,label,starts_on,ends_on from academic_year where school_id=:school and id=:year
            """).param("school",school).param("year",body.yearId()).query(AcademicYear.class).optional();
        schools.require(actor,school,"fees.manage");
        var year=selectedYear.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        if(body.classId()!=null) {
            boolean exists=db.sql("""
                select exists(select 1 from academic_class where school_id=:school and year_id=:year and id=:class)
                """).param("school",school).param("year",body.yearId()).param("class",body.classId()).query(Boolean.class).single();
            schools.require(actor,school,"fees.manage");
            if(!exists) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        }
        if(lines.stream().anyMatch(line->line.dueOn().isBefore(year.startsOn()) || line.dueOn().isAfter(year.endsOn())))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        UUID id=UUID.randomUUID();
        int created=db.sql("""
            insert into fee_plan(school_id,id,year_id,class_id,label,currency)
            values(:school,:id,:year,:class,:label,:currency)
            on conflict do nothing
            """).param("school",school).param("id",id).param("year",body.yearId()).param("class",body.classId())
            .param("label",label).param("currency",body.currency()).update();
        // The exact academic year/class FK or duplicate uniqueness check can wait.
        // Current authority must precede a conflict or any installment insert.
        schools.require(actor,school,"fees.manage");
        if(created!=1)throw new ResponseStatusException(HttpStatus.CONFLICT);
        for(int i=0;i<lines.size();i++) {
            var line=lines.get(i);
            db.sql("""
                insert into fee_plan_line(school_id,plan_id,position,label,amount_minor,due_on)
                values(:school,:id,:position,:label,:amount,:due)
                """).param("school",school).param("id",id).param("position",i+1)
                .param("label",line.label()).param("amount",line.amountMinor()).param("due",line.dueOn()).update();
        }
        schools.require(actor,school,"fees.manage");
        audit(actor,school,id,"fees.plan.created");
        // A late audit wait must not return the draft or its immutable lines.
        schools.require(actor,school,"fees.manage");
        FeePlanView view;
        try {
            view=detail(school,id);
        }catch(ResponseStatusException missing){
            schools.require(actor,school,"fees.manage");
            throw new ResponseStatusException(HttpStatus.CONFLICT);
        }
        schools.require(actor,school,"fees.manage");
        var expected=new FeePlanSummary(id,body.yearId(),body.classId(),label,body.currency(),false,0);
        if(!view.plan().equals(expected)||!view.lines().equals(lines)
                ||view.totalMinor()!=lines.stream().mapToLong(FeeLine::amountMinor).sum())
            throw new ResponseStatusException(HttpStatus.CONFLICT);
        return view;
    }

    @Transactional
    FeePlanView publish(String actor,UUID school,UUID id,FeePublication body) {
        scopes(actor,school);
        int count=db.sql("""
            update fee_plan set published=:published,revision=revision+1
            where school_id=:school and id=:id and revision=:expected
            """).param("school",school).param("id",id).param("published",body.published())
            .param("expected",body.expectedRevision()).update();
        // The revision CAS can wait on a concurrent row lock. Re-prove the
        // existing effective grant before reading the result or recording it.
        schools.require(actor,school,"fees.manage");
        var view=detail(school,id);
        if(count==0) throw new ResponseStatusException(HttpStatus.CONFLICT);
        audit(actor,school,id,body.published()?"fees.plan.published":"fees.plan.closed");
        // Audit insertion can also wait. Denial rolls back both the status
        // transition and its event within the existing transaction.
        schools.require(actor,school,"fees.manage");
        return view;
    }

    private FeePlanView detail(UUID school,UUID id) {
        var summary=db.sql(SELECT+" and id=:id").param("school",school).param("id",id).query(FeePlanSummary.class)
            .optional().orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        var lines=db.sql("""
            select label,amount_minor,due_on from fee_plan_line
            where school_id=:school and plan_id=:id order by position
            """).param("school",school).param("id",id).query(FeeLine.class).list();
        return new FeePlanView(summary,lines,lines.stream().mapToLong(FeeLine::amountMinor).sum());
    }

    private void scopes(String actor,UUID school) {
        schools.require(actor,school,"fees.manage");
        schools.scope(school);
    }

    private void readable(String actor,UUID school) {
        requireReadable(actor,school);
        schools.scope(school);
    }
    private void requireReadable(String actor,UUID school) {
        // Preserve the existing OR grant, including its current membership,
        // active school and module-availability predicates.
        if(!schools.hasPermission(actor,school,"fees.read")&&!schools.hasPermission(actor,school,"fees.manage"))
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    private static String labelForStorage(String input) {
        String label=input.strip();
        // PostgreSQL cannot store NUL, and unpaired surrogates do not represent Unicode text.
        // Validate every label before writing the draft or any installment.
        if(label.isBlank() || label.codePoints().anyMatch(ch->ch==0 ||
            (ch>=Character.MIN_SURROGATE && ch<=Character.MAX_SURROGATE)))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return label;
    }

    private void verifyCurrency(String code) {
        try {
            int digits=Currency.getInstance(code).getDefaultFractionDigits();
            if(digits<0 || digits>3) throw new IllegalArgumentException();
        } catch(IllegalArgumentException invalid) { throw new ResponseStatusException(HttpStatus.BAD_REQUEST); }
    }

    private void audit(String actor,UUID school,UUID id,String action) {
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id)
            values(:audit,:school,:actor,:action,:id)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action",action).param("id",id).update();
    }
}
