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
import org.springframework.http.HttpStatus;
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
    List<FeePlanSummary> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return plans.list(SchoolDirectory.subject(jwt),school,limit,after);
    }
    @GetMapping("/currencies")
    List<FeeCurrency> currencies(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return plans.currencies(SchoolDirectory.subject(jwt),school);
    }
    @GetMapping("/{id}")
    FeePlanView read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id) {
        return plans.read(SchoolDirectory.subject(jwt),school,id);
    }
    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    FeePlanView create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@Valid @RequestBody NewFeePlan body) {
        try { return plans.create(SchoolDirectory.subject(jwt),school,body); }
        catch(DuplicateKeyException ignored) { throw new ResponseStatusException(HttpStatus.CONFLICT); }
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

    @Transactional
    List<FeeCurrency> currencies(String actor,UUID school) {
        readable(actor,school);
        return Currency.getAvailableCurrencies().stream()
            .filter(c->c.getDefaultFractionDigits()>=0 && c.getDefaultFractionDigits()<=3)
            .sorted(java.util.Comparator.comparing(Currency::getCurrencyCode))
            .map(c->new FeeCurrency(c.getCurrencyCode(),c.getDefaultFractionDigits())).toList();
    }

    @Transactional
    List<FeePlanSummary> list(String actor,UUID school,int limit,UUID after) {
        readable(actor,school);
        var query=db.sql(SELECT+(after==null?"":" and id>:after")+" order by id limit :limit")
            .param("school",school).param("limit",limit);
        if(after!=null) query.param("after",after);
        return query.query(FeePlanSummary.class).list();
    }

    @Transactional
    FeePlanView read(String actor,UUID school,UUID id) {
        readable(actor,school);
        return detail(school,id);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    FeePlanView create(String actor,UUID school,NewFeePlan body) {
        scopes(actor,school);
        verifyCurrency(body.currency());
        String label=labelForStorage(body.label());
        var lines=body.lines().stream()
            .map(line->new FeeLine(labelForStorage(line.label()),line.amountMinor(),line.dueOn())).toList();
        var year=db.sql("""
            select id,label,starts_on,ends_on from academic_year where school_id=:school and id=:year
            """).param("school",school).param("year",body.yearId()).query(AcademicYear.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        if(body.classId()!=null) {
            boolean exists=db.sql("""
                select exists(select 1 from academic_class where school_id=:school and year_id=:year and id=:class)
                """).param("school",school).param("year",body.yearId()).param("class",body.classId()).query(Boolean.class).single();
            if(!exists) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        }
        if(lines.stream().anyMatch(line->line.dueOn().isBefore(year.startsOn()) || line.dueOn().isAfter(year.endsOn())))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        UUID id=UUID.randomUUID();
        db.sql("""
            insert into fee_plan(school_id,id,year_id,class_id,label,currency)
            values(:school,:id,:year,:class,:label,:currency)
            """).param("school",school).param("id",id).param("year",body.yearId()).param("class",body.classId())
            .param("label",label).param("currency",body.currency()).update();
        // The exact academic year/class FK can wait. Current create authority
        // must still cover the complete planned schedule before adding lines.
        schools.require(actor,school,"fees.manage");
        for(int i=0;i<lines.size();i++) {
            var line=lines.get(i);
            db.sql("""
                insert into fee_plan_line(school_id,plan_id,position,label,amount_minor,due_on)
                values(:school,:id,:position,:label,:amount,:due)
                """).param("school",school).param("id",id).param("position",i+1)
                .param("label",line.label()).param("amount",line.amountMinor()).param("due",line.dueOn()).update();
        }
        audit(actor,school,id,"fees.plan.created");
        var view=detail(school,id);
        // Lines or the creation audit can wait separately. A late denial
        // rolls back the whole draft, all installments and its audit.
        schools.require(actor,school,"fees.manage");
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
        if(!schools.hasPermission(actor,school,"fees.read")&&!schools.hasPermission(actor,school,"fees.manage"))
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        schools.scope(school);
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
