package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ProblemDetail;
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
@RequestMapping("/api/v1/schools/{school}/exam-grading-scales")
class ExamGradingScales {
    private final ExamGradingScaleService scales;
    ExamGradingScales(ExamGradingScaleService scales) { this.scales=scales; }

    @GetMapping
    ResponseEntity<?> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return privateRead(()->scales.list(SchoolDirectory.subject(jwt),school,limit,after));
    }

    @GetMapping("/{id}")
    ResponseEntity<?> get(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id) {
        return privateRead(()->scales.get(SchoolDirectory.subject(jwt),school,id));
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
    ResponseEntity<ExamGradeScale> create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestBody @Valid SaveExamGradeScale input) {
        return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore())
            .contentType(MediaType.APPLICATION_JSON).body(scales.create(SchoolDirectory.subject(jwt),school,input));
    }
}

record ExamGradeBand(@NotNull @DecimalMin("0") @DecimalMax("100") @Digits(integer=3,fraction=2) BigDecimal minimumPercent,
                    @NotBlank @Size(max=24) String gradeLabel) {}
record SaveExamGradeScale(@NotBlank @Pattern(regexp="^[a-z][a-z0-9-]{0,39}$") String key,
                         @NotBlank @Size(max=100) String label,
                         @NotNull @Min(0) @Max(9007199254740990L) Long expectedVersion,
                         @NotNull @Size(min=1,max=20) List<@NotNull @Valid ExamGradeBand> bands) {}
record ExamGradeScaleSummary(UUID id,String key,String label,long version) {}
record ExamGradeScale(UUID id,String key,String label,long version,List<ExamGradeBand> bands) {}

@Service
class ExamGradingScaleService {
    private final JdbcClient db;
    private final SchoolService schools;
    ExamGradingScaleService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<ExamGradeScaleSummary> list(String actor,UUID school,int limit,UUID after) {
        allow(actor,school);
        var sql="""
            select scale.id,scale.scale_key as key,scale.label,scale.version from exam_grading_scale scale
            where scale.school_id=:school and not exists (
                select 1 from exam_grading_scale newer where newer.school_id=scale.school_id
                and newer.scale_key=scale.scale_key and newer.version>scale.version)
            """;
        var query=db.sql(sql+(after==null?"":" and scale.id>:after")+" order by scale.id limit :limit")
            .param("school",school).param("limit",limit);
        if(after!=null) query.param("after",after);
        var rows=query.query(ExamGradeScaleSummary.class).list();
        schools.require(actor,school,"exams.manage");
        return rows;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ExamGradeScale get(String actor,UUID school,UUID id) {
        allow(actor,school);
        var selected=db.sql("select id,scale_key as key,label,version from exam_grading_scale where school_id=:school and id=:id")
            .param("school",school).param("id",id).query(ExamGradeScaleSummary.class).optional();
        // A relation wait must not expose either the exact version or its absence.
        schools.require(actor,school,"exams.manage");
        var scale=selected.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        var bands=db.sql("""
            select minimum_percent,grade_label from exam_grading_band where school_id=:school and scale_id=:id
            order by minimum_percent desc
            """).param("school",school).param("id",id).query(ExamGradeBand.class).list();
        schools.require(actor,school,"exams.manage");
        return new ExamGradeScale(id,scale.key(),scale.label(),scale.version(),bands);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ExamGradeScale create(String actor,UUID school,SaveExamGradeScale input) {
        allow(actor,school);
        var bands=validated(input.bands());
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as grade_lock")
            .param("key","eduverse:grade-scale:"+school+":"+input.key()).query(Integer.class).single();
        // The scale lock may have waited behind another writer. Reprove authority before reading its revision.
        schools.require(actor,school,"exams.manage");
        long previous=db.sql("""
            select coalesce(max(version),0) from exam_grading_scale where school_id=:school and scale_key=:key
            """).param("school",school).param("key",input.key()).query(Long.class).single();
        schools.require(actor,school,"exams.manage");
        if(previous!=input.expectedVersion()) throw new ResponseStatusException(HttpStatus.CONFLICT);
        UUID id=UUID.randomUUID();
        String label=input.label().strip();
        if(label.isBlank()) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        db.sql("""
            insert into exam_grading_scale(school_id,id,scale_key,label,version) values(:school,:id,:key,:label,:version)
            """).param("school",school).param("id",id).param("key",input.key()).param("label",label).param("version",previous+1).update();
        schools.require(actor,school,"exams.manage");
        for(var band:bands) {
            db.sql("""
                insert into exam_grading_band(school_id,scale_id,minimum_percent,grade_label) values(:school,:id,:threshold,:grade)
                """).param("school",school).param("id",id).param("threshold",band.minimumPercent()).param("grade",band.gradeLabel()).update();
            schools.require(actor,school,"exams.manage");
        }
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id)
            values(:audit,:school,:actor,'exams.grading-scale.version-created',:id)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor).param("id",id).update();
        schools.require(actor,school,"exams.manage");
        // The immutable receipt is for this newly allocated version, not a
        // latest-key scan. Recheck after every exact read and fail closed.
        var saved=db.sql("select id,scale_key as key,label,version from exam_grading_scale where school_id=:school and id=:id")
            .param("school",school).param("id",id).query(ExamGradeScaleSummary.class).optional();
        schools.require(actor,school,"exams.manage");
        if(saved.isEmpty()||!saved.get().equals(new ExamGradeScaleSummary(id,input.key(),label,previous+1)))
            throw new ResponseStatusException(HttpStatus.CONFLICT);
        var savedBands=db.sql("""
            select minimum_percent,grade_label from exam_grading_band where school_id=:school and scale_id=:id
            order by minimum_percent desc
            """).param("school",school).param("id",id).query(ExamGradeBand.class).list();
        schools.require(actor,school,"exams.manage");
        if(savedBands.size()!=bands.size())throw new ResponseStatusException(HttpStatus.CONFLICT);
        for(int i=0;i<bands.size();i++){
            // PostgreSQL's fixed decimal scale can add trailing zeros; its
            // numerical value and exact label (and order) must match.
            if(savedBands.get(i).minimumPercent().compareTo(bands.get(i).minimumPercent())!=0||
                    !savedBands.get(i).gradeLabel().equals(bands.get(i).gradeLabel()))
                throw new ResponseStatusException(HttpStatus.CONFLICT);
        }
        return new ExamGradeScale(id,input.key(),label,previous+1,bands);
    }

    private static List<ExamGradeBand> validated(List<ExamGradeBand> input) {
        var bands=new ArrayList<ExamGradeBand>();
        var thresholds=new HashSet<BigDecimal>();
        var labels=new HashSet<String>();
        for(var band:input) {
            String label=band.gradeLabel().strip();
            if(label.isBlank() || label.codePoints().anyMatch(ch->Character.isISOControl(ch)||Character.getType(ch)==Character.FORMAT)
                    || !labels.add(label.toUpperCase(Locale.ROOT)) || !thresholds.add(band.minimumPercent().stripTrailingZeros()))
                throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
            bands.add(new ExamGradeBand(band.minimumPercent(),label));
        }
        if(!thresholds.contains(BigDecimal.ZERO)) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        bands.sort(Comparator.comparing(ExamGradeBand::minimumPercent).reversed());
        return List.copyOf(bands);
    }

    private void allow(String actor,UUID school) {
        schools.scope(school);
        schools.require(actor,school,"exams.manage");
        SchoolModuleService.lock(db,school,"exams",true);
        schools.require(actor,school,"exams.manage");
    }
}
