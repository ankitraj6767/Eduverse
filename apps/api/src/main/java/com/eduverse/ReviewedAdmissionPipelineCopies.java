package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import java.io.ByteArrayOutputStream;
import java.io.DataOutputStream;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.HexFormat;
import java.util.List;
import java.util.UUID;
import org.springframework.dao.DuplicateKeyException;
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

/** Copy one immutable configured admission graph into a new independently
 * named pipeline. No form or existing applicant/case is moved. */
@RestController
@RequestMapping("/api/v1/schools/{school}/admission-pipelines/{source}")
class ReviewedAdmissionPipelineCopies{
    private final ReviewedAdmissionPipelineCopyService copies;
    ReviewedAdmissionPipelineCopies(ReviewedAdmissionPipelineCopyService copies){this.copies=copies;}

    @PostMapping("/copy-review")
    ResponseEntity<AdmissionPipelineCopyReview> review(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String source,@RequestBody PipelineCopyReviewInput input,HttpServletRequest request){
        PipelineCopyInputCodec.noQuery(request);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(
            copies.review(SchoolDirectory.subject(jwt),PipelineCopyInputCodec.id(school),PipelineCopyInputCodec.id(source),input.label()));
    }
    @PostMapping("/reviewed-copy")
    ResponseEntity<AdmissionPipelineCopyReceipt> copy(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String source,@RequestBody PipelineCopyConfirmInput input,HttpServletRequest request){
        PipelineCopyInputCodec.noQuery(request);
        try{
            var result=copies.copy(SchoolDirectory.subject(jwt),PipelineCopyInputCodec.id(school),PipelineCopyInputCodec.id(source),input);
            return ResponseEntity.status(result.created()?HttpStatus.CREATED:HttpStatus.OK).cacheControl(CacheControl.noStore()).body(result.receipt());
        }catch(DuplicateKeyException conflict){throw new ResponseStatusException(HttpStatus.CONFLICT);}
    }
    @GetMapping("/copy-receipt/{operation}")
    ResponseEntity<AdmissionPipelineCopyReceipt> receipt(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String source,@PathVariable String operation,HttpServletRequest request){
        PipelineCopyInputCodec.noQuery(request);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(copies.receipt(SchoolDirectory.subject(jwt),
            PipelineCopyInputCodec.id(school),PipelineCopyInputCodec.id(source),PipelineCopyInputCodec.id(operation)));
    }
}

record AdmissionPipelineCopyReview(AdmissionPipelineView source,String newLabel,String sourceFingerprint,UUID operationId){}
record AdmissionPipelineCopyReceipt(UUID sourcePipelineId,String sourceFingerprint,UUID operationId,AdmissionPipelineView pipeline){}
record AdmissionPipelineCopyResult(boolean created,AdmissionPipelineCopyReceipt receipt){}

@Service
class ReviewedAdmissionPipelineCopyService{
    private static final String CONFIGURE="admissions.configure",ACTION="admissions.pipeline.created";
    private final JdbcClient db;
    private final SchoolService schools;
    private final AdmissionPipelineService pipelines;
    ReviewedAdmissionPipelineCopyService(JdbcClient db,SchoolService schools,AdmissionPipelineService pipelines){
        this.db=db;this.schools=schools;this.pipelines=pipelines;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    AdmissionPipelineCopyReview review(String actor,UUID school,UUID source,String label){
        authority(actor,school);
        lock(school,source);
        authority(actor,school);
        var view=source(actor,school,source);
        String target=PipelineCopyInputCodec.label(label);
        if(view.label().equals(target))throw conflict();
        String fingerprint=fingerprint(actor,school,view);
        var operation=operation(actor,school,source,fingerprint,target);
        if(!view.equals(source(actor,school,source)))throw conflict();
        authority(actor,school);
        return new AdmissionPipelineCopyReview(view,target,fingerprint,operation);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    AdmissionPipelineCopyResult copy(String actor,UUID school,UUID source,PipelineCopyConfirmInput input){
        authority(actor,school);
        lock(school,source);
        authority(actor,school);
        var view=source(actor,school,source);
        String target=PipelineCopyInputCodec.label(input.label());
        String fingerprint=fingerprint(actor,school,view);
        if(view.label().equals(target)||!fingerprint.equals(input.expectedFingerprint())||
                !operation(actor,school,source,fingerprint,target).equals(input.operationId()))throw conflict();
        UUID destination=destination(actor,school,source,input.operationId());
        UUID marker=marker(actor,school,source,input.operationId());
        var event=auditAction(school,marker);
        boolean exists=exists(school,destination);
        if(event.isPresent()||exists){
            if(!event.filter(ACTION::equals).isPresent()||!exists)throw conflict();
            var prior=pipelines.view(actor,school,destination);
            if(!exactGraph(view,prior,target))throw conflict();
            if(!view.equals(source(actor,school,source)))throw conflict();
            authority(actor,school);
            return new AdmissionPipelineCopyResult(false,new AdmissionPipelineCopyReceipt(source,fingerprint,input.operationId(),prior));
        }
        var inputGraph=new NewAdmissionPipeline(target,view.stages(),view.transitions());
        // Same graph validation, inserts and canonical existing audit action
        // as legacy native creation. No mutation of the selected source.
        var created=pipelines.createWithId(actor,school,inputGraph,destination,marker,source);
        if(!exactGraph(view,created,target)||!view.equals(source(actor,school,source)))throw conflict();
        authority(actor,school);
        return new AdmissionPipelineCopyResult(true,new AdmissionPipelineCopyReceipt(source,fingerprint,input.operationId(),created));
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    AdmissionPipelineCopyReceipt receipt(String actor,UUID school,UUID source,UUID operation){
        authority(actor,school);
        lock(school,source);
        authority(actor,school);
        var view=source(actor,school,source);
        UUID destination=destination(actor,school,source,operation);
        var event=auditAction(school,marker(actor,school,source,operation));
        if(event.isEmpty()||!ACTION.equals(event.get())||!exists(school,destination))throw notFound();
        var prior=pipelines.view(actor,school,destination);
        String fingerprint=fingerprint(actor,school,view);
        if(!operation(actor,school,source,fingerprint,prior.label()).equals(operation)||
            view.label().equals(prior.label())||!exactGraph(view,prior,prior.label()))throw notFound();
        if(!view.equals(source(actor,school,source)))throw conflict();
        authority(actor,school);
        return new AdmissionPipelineCopyReceipt(source,fingerprint,operation,prior);
    }

    private void authority(String actor,UUID school){
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        schools.require(actor,school,CONFIGURE);
        schools.scope(school);
    }
    private void lock(UUID school,UUID source){
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as pipeline_copy_lock")
            .param("key","eduverse:admission-pipeline-copy:"+school+":"+source).query(Integer.class).single();
    }
    private AdmissionPipelineView source(String actor,UUID school,UUID id){
        var view=pipelines.view(actor,school,id);
        if(!view.id().equals(id)||view.stages().size()<2||view.stages().size()>24||view.transitions().isEmpty()||
            view.transitions().size()>96||!validExactLabel(view.label())||
            view.stages().stream().anyMatch(s->!validExactLabel(s.label())))throw conflict();
        // Legacy native graph validation also verifies one open entry,
        // reachability and exit paths; do not copy a malformed old graph.
        try{pipelines.validate(new NewAdmissionPipeline(view.label(),view.stages(),view.transitions()));}
        catch(ResponseStatusException invalid){throw conflict();}
        return view;
    }
    private static boolean validExactLabel(String label){
        try{return label.equals(PipelineCopyInputCodec.label(label));}
        catch(ResponseStatusException invalid){return false;}
    }
    private static boolean exactGraph(AdmissionPipelineView source,AdmissionPipelineView target,String label){
        return !source.id().equals(target.id())&&target.label().equals(label)&&source.stages().equals(target.stages())&&
            source.transitions().equals(target.transitions());
    }
    private boolean exists(UUID school,UUID pipeline){
        return db.sql("select exists(select 1 from admission_pipeline where school_id=:school and id=:pipeline)")
            .param("school",school).param("pipeline",pipeline).query(Boolean.class).single();
    }
    private java.util.Optional<String> auditAction(UUID school,UUID marker){
        return db.sql("select action from audit_event where school_id=:school and id=:marker")
            .param("school",school).param("marker",marker).query(String.class).optional();
    }
    static String fingerprint(String actor,UUID school,AdmissionPipelineView source){
        try{
            var bytes=new ByteArrayOutputStream();
            try(var out=new DataOutputStream(bytes)){
                field(out,"eduverse-admission-pipeline-copy-source-v1");
                field(out,actor);field(out,school.toString());field(out,source.id().toString());field(out,source.label());
                field(out,source.createdAt().toInstant().toString());
                out.writeInt(source.stages().size());
                for(var stage:source.stages()){
                    field(out,stage.key());field(out,stage.label());out.writeBoolean(stage.entryPoint());field(out,stage.outcome());
                }
                out.writeInt(source.transitions().size());
                for(var transition:source.transitions()){field(out,transition.fromStage());field(out,transition.toStage());}
            }
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(bytes.toByteArray()));
        }catch(java.io.IOException|java.security.NoSuchAlgorithmException impossible){throw new IllegalStateException(impossible);}
    }
    static UUID operation(String actor,UUID school,UUID source,String fingerprint,String label){
        return derived("eduverse-admission-pipeline-copy-operation-v1",actor,school,source,fingerprint,label);
    }
    static UUID destination(String actor,UUID school,UUID source,UUID operation){
        return derived("eduverse-admission-pipeline-copy-destination-v1",actor,school,source,operation.toString(),"");
    }
    static UUID marker(String actor,UUID school,UUID source,UUID operation){
        return derived("eduverse-admission-pipeline-copy-audit-v1",actor,school,source,operation.toString(),"");
    }
    private static UUID derived(String kind,String actor,UUID school,UUID source,String a,String b){
        try{
            var bytes=new ByteArrayOutputStream();
            try(var out=new DataOutputStream(bytes)){
                field(out,kind);field(out,actor);field(out,school.toString());field(out,source.toString());field(out,a);field(out,b);
            }
            byte[] d=MessageDigest.getInstance("SHA-256").digest(bytes.toByteArray());
            d[6]=(byte)((d[6]&15)|128);d[8]=(byte)((d[8]&63)|128);var buffer=ByteBuffer.wrap(d);
            return new UUID(buffer.getLong(),buffer.getLong());
        }catch(java.io.IOException|java.security.NoSuchAlgorithmException impossible){throw new IllegalStateException(impossible);}
    }
    private static void field(DataOutputStream out,String value)throws java.io.IOException{
        byte[] bytes=value.getBytes(StandardCharsets.UTF_8);out.writeInt(bytes.length);out.write(bytes);
    }
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
}
