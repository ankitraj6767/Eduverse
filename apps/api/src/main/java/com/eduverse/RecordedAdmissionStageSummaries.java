package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.util.HashSet;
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

/** Current recorded exact-pipeline stage counts, not historical movement or enrollment. */
@RestController
@RequestMapping("/api/v1/schools/{school}/admission-pipelines/{pipeline}/recorded-stage-summary")
class RecordedAdmissionStageSummaries {
    private final RecordedAdmissionStageSummaryService service;
    RecordedAdmissionStageSummaries(RecordedAdmissionStageSummaryService service){this.service=service;}

    @GetMapping
    ResponseEntity<RecordedAdmissionStageSummary> summary(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @PathVariable UUID pipeline,HttpServletRequest request,HttpServletResponse output){
        output.setHeader(HttpHeaders.CACHE_CONTROL,CacheControl.noStore().getHeaderValue());
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.summary(SchoolDirectory.subject(jwt),school,pipeline));
    }
}
record RecordedAdmissionStage(String stageKey,String stageLabel,String outcome,long recordedCaseCount){}
record RecordedAdmissionStageSummary(UUID schoolId,UUID pipelineId,long recordedCaseCount,List<RecordedAdmissionStage> stages){}

@Service
class RecordedAdmissionStageSummaryService {
    static final int MAX_CASES=10_000;
    private final JdbcClient db;
    private final SchoolService schools;
    RecordedAdmissionStageSummaryService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}
    private record StoredStage(String stageKey,String stageLabel,String outcome,Integer sortOrder,Boolean entryPoint,
        long recordedCaseCount,long totalCaseCount){}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED,timeout=30)
    RecordedAdmissionStageSummary summary(String actor,UUID school,UUID pipeline){
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        schools.scope(school);
        schools.require(actor,school,"admissions.read");
        // Existing immutable catalogue and current case rows are observed in
        // one statement, not inferred from a paged case queue or its history.
        // The cap is a completeness check; no partial counts are returned.
        var rows=db.sql("""
            with exact_pipeline as materialized (
                select id from admission_pipeline where school_id=:school and id=:pipeline
            ), stage_rows as materialized (
                select s.stage_key,s.label,s.outcome,s.sort_order,s.entry_point
                from exact_pipeline p join admission_stage s on s.school_id=:school and s.pipeline_id=p.id
                order by s.sort_order limit 25
            ), case_rows as materialized (
                select a.stage_key from exact_pipeline p join admission_case a on a.school_id=:school and a.pipeline_id=p.id
                limit :maximum
            ), stage_counts as (
                select stage_key,count(*) as recorded_case_count from case_rows group by stage_key
            ), totals as (select count(*) as total_case_count from case_rows)
            select s.stage_key,s.label as stage_label,s.outcome,s.sort_order,s.entry_point,
                coalesce(c.recorded_case_count,0) as recorded_case_count,t.total_case_count
            from exact_pipeline p cross join totals t
            left join stage_rows s on true
            left join stage_counts c on c.stage_key=s.stage_key
            order by s.sort_order
            """).param("school",school).param("pipeline",pipeline).param("maximum",MAX_CASES+1)
            .query(StoredStage.class).list();
        // The read can wait on catalogue or case relations. No caller without
        // the current same-school effective permission gets a result or zero.
        schools.require(actor,school,"admissions.read");
        if(rows.isEmpty())throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        long total=rows.getFirst().totalCaseCount();
        if(total<0||total>MAX_CASES||rows.size()<2||rows.size()>24)throw unavailable();
        var keys=new HashSet<String>();int previousSort=-1,entries=0;long counted=0;
        for(var row:rows){
            if(row.stageKey()==null||!row.stageKey().matches("[a-z][a-z0-9-]{0,23}")||!keys.add(row.stageKey())
                ||row.stageLabel()==null||row.stageLabel().isBlank()||row.stageLabel().length()>100
                ||row.outcome()==null||!Set.of("OPEN","ADMITTED","REJECTED","WITHDRAWN").contains(row.outcome())
                ||row.sortOrder()==null||row.sortOrder()<=previousSort||row.sortOrder()>23||row.entryPoint()==null
                ||row.recordedCaseCount()<0||row.recordedCaseCount()>total||row.totalCaseCount()!=total)
                throw unavailable();
            if(row.entryPoint()){if(!row.outcome().equals("OPEN"))throw unavailable();entries++;}
            previousSort=row.sortOrder();counted+=row.recordedCaseCount();
        }
        if(entries!=1||counted!=total)throw unavailable();
        return new RecordedAdmissionStageSummary(school,pipeline,total,rows.stream().map(row->
            new RecordedAdmissionStage(row.stageKey(),row.stageLabel(),row.outcome(),row.recordedCaseCount())).toList());
    }
    private static ResponseStatusException unavailable(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
