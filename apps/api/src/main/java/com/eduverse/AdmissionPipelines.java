package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import java.time.OffsetDateTime;
import java.util.ArrayDeque;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/admission-pipelines")
class AdmissionPipelines {
    private final AdmissionPipelineService workflows;
    AdmissionPipelines(AdmissionPipelineService workflows) { this.workflows=workflows; }

    @GetMapping
    List<AdmissionPipelineSummary> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return workflows.list(SchoolDirectory.subject(jwt),school);
    }

    @GetMapping("/{pipeline}")
    AdmissionPipelineView view(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID pipeline) {
        return workflows.view(SchoolDirectory.subject(jwt),school,pipeline);
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    AdmissionPipelineView create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @Valid @RequestBody NewAdmissionPipeline input) {
        return workflows.create(SchoolDirectory.subject(jwt),school,input);
    }
}

record AdmissionPipelineSummary(UUID id,String label,OffsetDateTime createdAt) {}
record AdmissionPipelineView(UUID id,String label,OffsetDateTime createdAt,List<AdmissionStage> stages,List<AdmissionTransition> transitions) {}
record AdmissionStage(@NotBlank @Pattern(regexp="^[a-z][a-z0-9-]{0,23}$") String key,
                      @NotBlank @Size(max=100) String label,@NotNull Boolean entryPoint,
                      @NotBlank @Pattern(regexp="OPEN|ADMITTED|REJECTED|WITHDRAWN") String outcome) {}
record AdmissionTransition(@NotBlank @Pattern(regexp="^[a-z][a-z0-9-]{0,23}$") String fromStage,
                           @NotBlank @Pattern(regexp="^[a-z][a-z0-9-]{0,23}$") String toStage) {}
record NewAdmissionPipeline(@NotBlank @Size(max=100) String label,
                            @NotNull @Size(min=2,max=24) List<@NotNull @Valid AdmissionStage> stages,
                            @NotNull @Size(min=1,max=96) List<@NotNull @Valid AdmissionTransition> transitions) {}

@Service
class AdmissionPipelineService {
    private final JdbcClient db;
    private final SchoolService schools;
    AdmissionPipelineService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional
    List<AdmissionPipelineSummary> list(String actor,UUID school) {
        requireRead(actor,school);
        schools.scope(school);
        return db.sql("""
            select id,label,created_at from admission_pipeline
            where school_id=:school order by created_at desc,id limit 100
            """).param("school",school).query(AdmissionPipelineSummary.class).list();
    }

    @Transactional
    AdmissionPipelineView view(String actor,UUID school,UUID pipeline) {
        requireRead(actor,school);
        schools.scope(school);
        var summary=db.sql("""
            select id,label,created_at from admission_pipeline where school_id=:school and id=:pipeline
            """).param("school",school).param("pipeline",pipeline).query(AdmissionPipelineSummary.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        var stages=db.sql("""
            select stage_key as key,label,entry_point,outcome from admission_stage
            where school_id=:school and pipeline_id=:pipeline order by sort_order
            """).param("school",school).param("pipeline",pipeline).query(AdmissionStage.class).list();
        var transitions=db.sql("""
            select from_stage,to_stage from admission_transition
            where school_id=:school and pipeline_id=:pipeline order by from_stage,to_stage
            """).param("school",school).param("pipeline",pipeline).query(AdmissionTransition.class).list();
        return new AdmissionPipelineView(summary.id(),summary.label(),summary.createdAt(),stages,transitions);
    }

    @Transactional
    AdmissionPipelineView create(String actor,UUID school,NewAdmissionPipeline input) {
        return createWithId(actor,school,input,UUID.randomUUID(),UUID.randomUUID(),null);
    }

    // Reuse the existing validated immutable graph creation in one outer
    // transaction. Only the reviewed copy caller chooses deterministic IDs.
    AdmissionPipelineView createWithId(String actor,UUID school,NewAdmissionPipeline input,UUID pipeline,UUID auditId,UUID source){
        schools.require(actor,school,"admissions.configure");
        validate(input);
        schools.scope(school);
        var summary=db.sql("""
            insert into admission_pipeline(school_id,id,label) values(:school,:id,:label)
            returning id,label,created_at
            """).param("school",school).param("id",pipeline).param("label",input.label().strip())
            .query(AdmissionPipelineSummary.class).single();
        for (int i=0;i<input.stages().size();i++) {
            var stage=input.stages().get(i);
            db.sql("""
                insert into admission_stage(school_id,pipeline_id,stage_key,label,entry_point,outcome,sort_order)
                values(:school,:pipeline,:key,:label,:entry,:outcome,:sort)
                """).param("school",school).param("pipeline",pipeline).param("key",stage.key())
                .param("label",stage.label().strip()).param("entry",stage.entryPoint())
                .param("outcome",stage.outcome()).param("sort",i).update();
        }
        for (var transition:input.transitions()) db.sql("""
            insert into admission_transition(school_id,pipeline_id,from_stage,to_stage)
            values(:school,:pipeline,:origin,:destination)
            """).param("school",school).param("pipeline",pipeline).param("origin",transition.fromStage())
            .param("destination",transition.toStage()).update();
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:audit,:school,:actor,'admissions.pipeline.created',:pipeline,:source)
            """).param("audit",auditId).param("school",school).param("actor",actor)
            .param("pipeline",pipeline).param("source",source,java.sql.Types.OTHER).update();
        var recorded=view(actor,school,summary.id());
        // Read access alone is not configure authority. A concurrent grant
        // loss during the graph's FK or audit waits must roll back all writes.
        schools.require(actor,school,"admissions.configure");
        return recorded;
    }

    private void requireRead(String actor,UUID school) {
        if (!(schools.hasPermission(actor,school,"admissions.read") || schools.hasPermission(actor,school,"admissions.configure")))
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    void validate(NewAdmissionPipeline input) {
        var stages=new HashMap<String,AdmissionStage>();
        var terminal=new HashSet<String>();
        String entry=null;
        for(var stage:input.stages()) {
            if (stages.put(stage.key(),stage)!=null) invalid();
            if (!"OPEN".equals(stage.outcome())) terminal.add(stage.key());
            if (stage.entryPoint()) {
                if (entry!=null || !"OPEN".equals(stage.outcome())) invalid();
                entry=stage.key();
            }
        }
        if (entry==null || terminal.isEmpty()) invalid();
        var seen=new HashSet<AdmissionTransition>();
        var forward=new HashMap<String,Set<String>>();
        var reverse=new HashMap<String,Set<String>>();
        for(var edge:input.transitions()) {
            if (!stages.containsKey(edge.fromStage()) || !stages.containsKey(edge.toStage()) ||
                    edge.fromStage().equals(edge.toStage()) || terminal.contains(edge.fromStage()) || !seen.add(edge)) invalid();
            forward.computeIfAbsent(edge.fromStage(),ignored->new HashSet<>()).add(edge.toStage());
            reverse.computeIfAbsent(edge.toStage(),ignored->new HashSet<>()).add(edge.fromStage());
        }
        if (walk(Set.of(entry),forward).size()!=stages.size() || walk(terminal,reverse).size()!=stages.size()) invalid();
    }

    private Set<String> walk(Set<String> seeds,Map<String,Set<String>> graph) {
        var queue=new ArrayDeque<>(seeds);
        var visited=new HashSet<String>();
        while(!queue.isEmpty()) {
            String item=queue.removeFirst();
            if (visited.add(item)) queue.addAll(graph.getOrDefault(item,Set.of()));
        }
        return visited;
    }

    private void invalid() {
        throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Invalid admission workflow graph");
    }
}
