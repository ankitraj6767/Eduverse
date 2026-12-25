package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.Valid;
import jakarta.servlet.http.HttpServletRequest;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;
import java.io.IOException;
import java.util.List;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.http.CacheControl;
import org.springframework.http.ResponseEntity;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/modules")
class SchoolModules {
    private final SchoolModuleService modules;
    SchoolModules(SchoolModuleService modules) { this.modules=modules; }

    @GetMapping
    ResponseEntity<List<SchoolModule>> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(modules.list(SchoolDirectory.subject(jwt),school));
    }

    @GetMapping("/{module}/reviewed-change")
    ResponseEntity<ReviewedModuleReview> review(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String module,HttpServletRequest request){
        ReviewedModuleInput.noQuery(request);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(
            modules.review(SchoolDirectory.subject(jwt),ReviewedModuleInput.id(school),ReviewedModuleInput.module(module)));
    }

    @PostMapping("/{module}/reviewed-change")
    ResponseEntity<ReviewedModuleReceipt> change(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String module,@RequestBody ReviewedModuleInput input,HttpServletRequest request){
        ReviewedModuleInput.noQuery(request);
        try{
            var result=modules.reviewedChange(SchoolDirectory.subject(jwt),ReviewedModuleInput.id(school),
                ReviewedModuleInput.module(module),input);
            return ResponseEntity.status(result.created()?HttpStatus.CREATED:HttpStatus.OK).cacheControl(CacheControl.noStore()).body(result.receipt());
        }catch(DuplicateKeyException conflict){throw new ResponseStatusException(HttpStatus.CONFLICT);}
    }

    @GetMapping("/{module}/reviewed-change/receipt/{operation}/{beforeRevision}/{beforeEnabled}/{enabled}")
    ResponseEntity<ReviewedModuleReceipt> receipt(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,@PathVariable String module,
            @PathVariable String operation,@PathVariable String beforeRevision,@PathVariable String beforeEnabled,@PathVariable String enabled,
            HttpServletRequest request){
        ReviewedModuleInput.noQuery(request);
        var input=ReviewedModuleInput.parseReceipt(operation,beforeRevision,beforeEnabled,enabled);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(
            modules.reviewedReceipt(SchoolDirectory.subject(jwt),ReviewedModuleInput.id(school),ReviewedModuleInput.module(module),input));
    }

    @PutMapping("/{module}")
    SchoolModule save(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable String module,
            @Valid @RequestBody ModuleUpdate body) {
        return modules.save(SchoolDirectory.subject(jwt),school,module,body);
    }
}

record SchoolModule(String key,boolean enabled,long revision) {}
record ModuleUpdate(
    @JsonDeserialize(using=ModuleEnabledToken.class) @NotNull Boolean enabled,
    @JsonDeserialize(using=ModuleRevisionToken.class) @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision) {}

// A feature switch and its compare-and-set revision must be exact JSON scalars.
final class ModuleEnabledToken extends JsonDeserializer<Boolean> {
    @Override public Boolean deserialize(JsonParser parser,DeserializationContext context)throws IOException {
        return switch(parser.currentToken()) {
            case VALUE_TRUE -> true;
            case VALUE_FALSE -> false;
            default -> context.reportInputMismatch(Boolean.class,"Expected a JSON boolean for enabled");
        };
    }
}
final class ModuleRevisionToken extends JsonDeserializer<Long> {
    @Override public Long deserialize(JsonParser parser,DeserializationContext context)throws IOException {
        if(!parser.hasToken(JsonToken.VALUE_NUMBER_INT))
            return context.reportInputMismatch(Long.class,"Expected a JSON integer for expectedRevision");
        return parser.getLongValue();
    }
}

@Service
class SchoolModuleService {
    private static final String MANAGE="schools.modules.manage";
    private final JdbcClient db;
    private final SchoolService schools;

    SchoolModuleService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    List<SchoolModule> list(String actor,UUID school) {
        schools.require(actor,school,MANAGE);
        var rows=db.sql("""
            select catalog.module_key as key,coalesce(setting.enabled,catalog.default_enabled) as enabled,
                coalesce(setting.revision,0) as revision
            from school_module_catalog catalog
            left join school_module_setting setting on setting.school_id=:school and setting.module_key=catalog.module_key
            order by catalog.module_key
            """).param("school",school).query(SchoolModule.class).list();
        // Catalog defaults and stored settings remain distinct; neither
        // implies continued authorization after the projection completed.
        schools.require(actor,school,MANAGE);
        return rows;
    }

    @Transactional
    SchoolModule save(String actor,UUID school,String module,ModuleUpdate body) {
        schools.require(actor,school,MANAGE);
        if (!db.sql("select exists(select 1 from school_module_catalog where module_key=:key)")
            .param("key",module).query(Boolean.class).single()) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        lock(db,school,module,false);
        schools.require(actor,school,MANAGE);
        schools.scope(school);
        var result=writeSetting(school,module,body.expectedRevision(),body.enabled(),null);
        audit(actor,school,module,result.enabled(),UUID.randomUUID());
        // The setting FK and audit insert can wait after the initial
        // permission check; neither a revoked manager nor an inactive school
        // may commit a new setting through the legacy endpoint.
        schools.require(actor,school,MANAGE);
        return result;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ReviewedModuleReview review(String actor,UUID school,String module){
        reviewedAuthority(actor,school);
        lock(db,school,module,true);
        reviewedAuthority(actor,school);
        var result=current(school,module);
        reviewedAuthority(actor,school);
        if(result.revision()>9007199254740990L)throw reviewedConflict();
        UUID operation=moduleOperation(actor,school,module,result.revision(),result.enabled(),!result.enabled());
        return new ReviewedModuleReview(module,result.enabled(),result.revision(),!result.enabled(),operation);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ReviewedModuleResult reviewedChange(String actor,UUID school,String module,ReviewedModuleInput input){
        reviewedAuthority(actor,school);
        lock(db,school,module,false);
        reviewedAuthority(actor,school);
        var before=current(school,module);
        if(input.beforeEnabled()==input.enabled()||!validOperation(actor,school,module,input))throw reviewedConflict();
        var marker=moduleMarker(actor,school,module,input);
        var event=recordedAction(school,marker);
        if(event.isPresent()){
            var receipt=historicalReceipt(module,input,before,event.get());
            reviewedAuthority(actor,school);
            return new ReviewedModuleResult(false,receipt);
        }
        if(input.beforeEnabled()==input.enabled()||before.enabled()!=input.beforeEnabled()||before.revision()!=input.beforeRevision())
            throw reviewedConflict();
        var result=writeSetting(school,module,input.beforeRevision(),input.enabled(),input.beforeEnabled());
        audit(actor,school,module,result.enabled(),marker);
        if(!result.equals(current(school,module)))throw reviewedConflict();
        reviewedAuthority(actor,school);
        return new ReviewedModuleResult(true,reviewedReceiptValue(module,input));
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ReviewedModuleReceipt reviewedReceipt(String actor,UUID school,String module,ReviewedModuleInput input){
        reviewedAuthority(actor,school);
        lock(db,school,module,true);
        reviewedAuthority(actor,school);
        var current=current(school,module);
        if(input.beforeEnabled()==input.enabled()||!validOperation(actor,school,module,input))throw reviewedNotFound();
        var event=recordedAction(school,moduleMarker(actor,school,module,input)).orElseThrow(SchoolModuleService::reviewedNotFound);
        var receipt=historicalReceipt(module,input,current,event);
        reviewedAuthority(actor,school);
        return receipt;
    }

    private void reviewedAuthority(String actor,UUID school){
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        schools.require(actor,school,MANAGE);
        schools.scope(school);
    }

    private SchoolModule current(UUID school,String module){
        return db.sql("""
            select catalog.module_key as key,coalesce(setting.enabled,catalog.default_enabled) as enabled,
                coalesce(setting.revision,0) as revision
            from school_module_catalog catalog
            left join school_module_setting setting on setting.school_id=:school and setting.module_key=catalog.module_key
            where catalog.module_key=:module
            """).param("school",school).param("module",module).query(SchoolModule.class).optional()
            .orElseThrow(SchoolModuleService::reviewedNotFound);
    }

    private SchoolModule writeSetting(UUID school,String module,long expected,boolean enabled,Boolean beforeEnabled){
        var query=expected==0 ? """
            insert into school_module_setting(school_id,module_key,enabled,revision)
            values(:school,:module,:enabled,1) on conflict do nothing
            returning module_key as key,enabled,revision
            """ : """
            update school_module_setting set enabled=:enabled,revision=revision+1
            where school_id=:school and module_key=:module and revision=:expected
            """+(beforeEnabled==null?"":" and enabled=:before\n")+"""
            returning module_key as key,enabled,revision
            """;
        var change=db.sql(query).param("school",school).param("module",module).param("enabled",enabled);
        if(expected!=0){
            change.param("expected",expected);
            if(beforeEnabled!=null)change.param("before",beforeEnabled);
        }
        return change.query(SchoolModule.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.CONFLICT,"Module setting changed; reload before saving"));
    }

    private void audit(String actor,UUID school,String module,boolean enabled,UUID marker){
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id)
            values(:id,:school,:actor,:action,:school)
            """).param("id",marker).param("school",school).param("actor",actor)
            .param("action",action(module,enabled)).update();
    }

    private java.util.Optional<String> recordedAction(UUID school,UUID marker){
        // Existing redacted audit SELECT; no actor or resource discovery.
        return db.sql("select action from audit_event where school_id=:school and id=:id")
            .param("school",school).param("id",marker).query(String.class).optional();
    }

    private ReviewedModuleReceipt historicalReceipt(String module,ReviewedModuleInput input,SchoolModule current,String event){
        if(input.beforeEnabled()==input.enabled()||!event.equals(action(module,input.enabled()))
                ||current.revision()<input.beforeRevision()+1
                ||(current.revision()==input.beforeRevision()+1&&current.enabled()!=input.enabled()))throw reviewedConflict();
        return reviewedReceiptValue(module,input);
    }

    private static ReviewedModuleReceipt reviewedReceiptValue(String module,ReviewedModuleInput input){
        return new ReviewedModuleReceipt(module,input.operationId(),input.beforeEnabled(),input.beforeRevision(),
            input.enabled(),input.beforeRevision()+1);
    }

    private static String action(String module,boolean enabled){return "school.module."+module+(enabled?".enabled":".disabled");}

    private static boolean validOperation(String actor,UUID school,String module,ReviewedModuleInput input){
        return input.operationId().equals(moduleOperation(actor,school,module,input.beforeRevision(),input.beforeEnabled(),input.enabled()));
    }
    static UUID moduleOperation(String actor,UUID school,String module,long revision,boolean before,boolean enabled){
        return scopedModuleId("eduverse-reviewed-module-operation-v1:"+school+":"+module+":"+revision+":"+before+":"+enabled+":",actor);
    }
    static UUID moduleMarker(String actor,UUID school,String module,ReviewedModuleInput input){
        return scopedModuleId("eduverse-reviewed-module-change-v1:"+school+":"+module+":"+input.operationId()+":"
                +input.beforeRevision()+":"+input.beforeEnabled()+":"+input.enabled()+":",actor);
    }
    private static UUID scopedModuleId(String namespace,String actor){
        try{
            byte[] raw=actor.getBytes(StandardCharsets.UTF_8);
            var digest=MessageDigest.getInstance("SHA-256");
            digest.update(namespace.getBytes(StandardCharsets.US_ASCII));
            digest.update(ByteBuffer.allocate(4).putInt(raw.length).array());digest.update(raw);
            byte[] bytes=digest.digest();bytes[6]=(byte)((bytes[6]&15)|128);bytes[8]=(byte)((bytes[8]&63)|128);
            var buffer=ByteBuffer.wrap(bytes);return new UUID(buffer.getLong(),buffer.getLong());
        }catch(java.security.NoSuchAlgorithmException impossible){throw new IllegalStateException(impossible);}
    }
    private static ResponseStatusException reviewedNotFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException reviewedConflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}

    static void lock(JdbcClient db,UUID school,String module,boolean shared) {
        String operation=shared?"pg_advisory_xact_lock_shared":"pg_advisory_xact_lock";
        db.sql("select 1 from (select "+operation+"(hashtextextended(:key,0))) as module_lock")
            .param("key","eduverse:school-module:"+school+":"+module).query(Integer.class).single();
    }
}
