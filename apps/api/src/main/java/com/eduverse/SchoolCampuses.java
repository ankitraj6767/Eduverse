package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import java.io.IOException;
import java.text.Normalizer;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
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

@RestController
@RequestMapping("/api/v1/schools/{school}/campuses")
class SchoolCampuses {
    private final SchoolCampusDirectory service;
    SchoolCampuses(SchoolCampusDirectory service){this.service=service;}

    @GetMapping("/capabilities")
    ResponseEntity<CampusDirectoryCapability> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school){
        return privateResult(HttpStatus.OK,service.capabilities(SchoolDirectory.subject(jwt),school));
    }

    @GetMapping
    ResponseEntity<List<CampusCatalogueRow>> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(defaultValue="30") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after){
        return privateResult(HttpStatus.OK,service.list(SchoolDirectory.subject(jwt),school,limit,after));
    }

    @GetMapping("/{campus}")
    ResponseEntity<CampusCatalogueRow> detail(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID campus){
        return privateResult(HttpStatus.OK,service.detail(SchoolDirectory.subject(jwt),school,campus));
    }

    @PostMapping
    ResponseEntity<CampusCatalogueReceipt> create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@RequestBody NewCampusCatalogueRow input){
        return privateResult(HttpStatus.CREATED,service.create(SchoolDirectory.subject(jwt),school,input));
    }

    @PostMapping("/creation/observation")
    ResponseEntity<CampusCatalogueReceipt> observeCreation(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@RequestBody NewCampusCatalogueRow input){
        return service.observeCreation(SchoolDirectory.subject(jwt),school,input)
            .map(receipt->privateResult(HttpStatus.OK,receipt))
            .orElseGet(()->ResponseEntity.status(HttpStatus.NOT_FOUND).cacheControl(CacheControl.noStore()).build());
    }

    @PutMapping("/{campus}/label")
    ResponseEntity<CampusCatalogueReceipt> rename(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID campus,
        @RequestBody ReviseCampusCatalogueLabel input){
        return privateResult(HttpStatus.OK,service.rename(SchoolDirectory.subject(jwt),school,campus,input));
    }

    @PutMapping("/{campus}/retirement")
    ResponseEntity<CampusCatalogueReceipt> retire(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID campus,
        @RequestBody RetireCampusCatalogueRow input){
        return privateResult(HttpStatus.OK,service.retire(SchoolDirectory.subject(jwt),school,campus,input.expectedRevision()));
    }

    private static <T> ResponseEntity<T> privateResult(HttpStatus status,T body){
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(body);
    }
}

record CampusDirectoryCapability(boolean canRead,boolean canManage){}
record CampusCatalogueRow(UUID id,String code,String label,String state,long revision){}
record CampusCatalogueReceipt(UUID id,long revision){}

@JsonDeserialize(using=NewCampusCatalogueRow.Input.class)
record NewCampusCatalogueRow(String code,String label){
    static final class Input extends JsonDeserializer<NewCampusCatalogueRow>{
        @Override public NewCampusCatalogueRow deserialize(JsonParser p,DeserializationContext c)throws IOException{
            var fields=CampusCatalogueInput.read(p,c,Set.of("code","label"));
            return new NewCampusCatalogueRow(fields.get("code"),fields.get("label"));
        }
    }
}

@JsonDeserialize(using=ReviseCampusCatalogueLabel.Input.class)
record ReviseCampusCatalogueLabel(String label,long expectedRevision){
    static final class Input extends JsonDeserializer<ReviseCampusCatalogueLabel>{
        @Override public ReviseCampusCatalogueLabel deserialize(JsonParser p,DeserializationContext c)throws IOException{
            var fields=CampusCatalogueInput.read(p,c,Set.of("label","expectedRevision"));
            return new ReviseCampusCatalogueLabel(fields.get("label"),Long.parseLong(fields.get("expectedRevision")));
        }
    }
}

@JsonDeserialize(using=RetireCampusCatalogueRow.Input.class)
record RetireCampusCatalogueRow(long expectedRevision){
    static final class Input extends JsonDeserializer<RetireCampusCatalogueRow>{
        @Override public RetireCampusCatalogueRow deserialize(JsonParser p,DeserializationContext c)throws IOException{
            var fields=CampusCatalogueInput.read(p,c,Set.of("expectedRevision"));
            return new RetireCampusCatalogueRow(Long.parseLong(fields.get("expectedRevision")));
        }
    }
}

final class CampusCatalogueInput {
    static final long MAX_REVISION=9_007_199_254_740_991L;
    private CampusCatalogueInput(){}
    static Map<String,String> read(JsonParser p,DeserializationContext c,Set<String> names)throws IOException{
        if(p.currentToken()!=JsonToken.START_OBJECT) return bad(c);
        var fields=new HashMap<String,String>();
        while(p.nextToken()!=JsonToken.END_OBJECT){
            if(p.currentToken()!=JsonToken.FIELD_NAME)return bad(c);
            var key=p.currentName();
            if(!names.contains(key)||fields.containsKey(key))return bad(c);
            boolean revision=key.equals("expectedRevision");
            if(p.nextToken()!=(revision?JsonToken.VALUE_NUMBER_INT:JsonToken.VALUE_STRING))return bad(c);
            String token=p.getText();
            if(revision){
                if(!token.matches("0|[1-9][0-9]{0,15}")||Long.parseLong(token)>MAX_REVISION)return bad(c);
            }else if(token.length()>(key.equals("code")?128:256))return bad(c);
            fields.put(key,token);
        }
        if(fields.size()!=names.size()||p.nextToken()!=null)return bad(c);
        return fields;
    }
    private static <T> T bad(DeserializationContext c)throws IOException{
        return c.reportInputMismatch(CampusCatalogueInput.class,"Expected one exact campus input object");
    }
}

@Service
class SchoolCampusDirectory {
    private static final String MODULE="campuses", READ="campuses.directory.read", MANAGE="campuses.directory.manage";
    private static final String EXACT="select id,code,label,state,revision from school_campus where school_id=:school";
    private final JdbcClient db;
    private final SchoolService schools;
    SchoolCampusDirectory(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional
    CampusDirectoryCapability capabilities(String actor,UUID school){
        schools.scope(school);
        boolean read=schools.hasPermission(actor,school,READ),manage=schools.hasPermission(actor,school,MANAGE);
        if(!read&&!manage)throw denied();
        SchoolModuleService.lock(db,school,MODULE,true);
        // Do not expand the initial proof after a wait, and read no campus record here.
        read=read&&schools.hasPermission(actor,school,READ);
        manage=manage&&schools.hasPermission(actor,school,MANAGE);
        if(!read&&!manage)throw denied();
        return new CampusDirectoryCapability(read,manage);
    }

    @Transactional
    List<CampusCatalogueRow> list(String actor,UUID school,int limit,UUID after){
        access(actor,school,READ);
        var q=db.sql(EXACT+(after==null?"":" and id>:after")+" order by id limit :limit")
            .param("school",school).param("limit",limit);
        if(after!=null)q.param("after",after);
        var rows=q.query(CampusCatalogueRow.class).list();
        schools.require(actor,school,READ);
        return rows;
    }

    @Transactional
    CampusCatalogueRow detail(String actor,UUID school,UUID campus){
        access(actor,school,READ);
        var row=exact(school,campus,false);
        schools.require(actor,school,READ);
        return row.orElseThrow(SchoolCampusDirectory::absent);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    CampusCatalogueReceipt create(String actor,UUID school,NewCampusCatalogueRow input){
        access(actor,school,MANAGE);
        String code=input.code().strip();
        if(!code.matches("[A-Za-z0-9][A-Za-z0-9_-]{0,31}"))throw invalid();
        code=code.toUpperCase(Locale.ROOT);
        String label=label(input.label());
        UUID id=UUID.randomUUID();
        int inserted=db.sql("""
            insert into school_campus(school_id,id,code,label)
            values(:school,:id,:code,:label) on conflict do nothing
            """).param("school",school).param("id",id)
            .param("code",code).param("label",label).update();
        schools.require(actor,school,MANAGE);
        if(inserted!=1)throw conflict();
        audit(actor,school,id,"campus.created");
        // Keep the existing manage-only authority; internal exact readback
        // is not a campus-read grant. Audit and readback can each wait.
        schools.require(actor,school,MANAGE);
        var saved=exact(school,id,false);
        schools.require(actor,school,MANAGE);
        if(saved.isEmpty()||!saved.get().equals(new CampusCatalogueRow(id,code,label,"ACTIVE",0)))throw conflict();
        return new CampusCatalogueReceipt(id,0);
    }

    // A current exact observation only, never a causal receipt for a prior attempt.
    @Transactional(isolation=Isolation.READ_COMMITTED)
    java.util.Optional<CampusCatalogueReceipt> observeCreation(String actor,UUID school,NewCampusCatalogueRow input){
        schools.scope(school);
        requireObservation(actor,school);
        SchoolModuleService.lock(db,school,MODULE,true);
        requireObservation(actor,school);
        String code=input.code().strip();
        if(!code.matches("[A-Za-z0-9][A-Za-z0-9_-]{0,31}"))throw invalid();
        code=code.toUpperCase(Locale.ROOT);
        String label=label(input.label());
        // Immutable school+code is unique. Lock the exact row against a concurrent
        // rename/retire, then use a fresh statement to reprove both existing grants.
        var row=db.sql(EXACT+" and code=:code for share")
            .param("school",school).param("code",code).query(CampusCatalogueRow.class).optional();
        requireObservation(actor,school);
        return row.filter(saved->saved.label().equals(label)&&saved.state().equals("ACTIVE")&&saved.revision()==0)
            .map(saved->new CampusCatalogueReceipt(saved.id(),0));
    }

    private void requireObservation(String actor,UUID school){
        // Both grants must coexist in one current active school/member observation.
        if(!db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active and (
                    select count(distinct rp.permission) from membership_role mr
                    join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    where mr.school_id=m.school_id and mr.subject=m.subject
                    and rp.permission in ('campuses.directory.read','campuses.directory.manage')
                    and not exists(select 1 from school_module_catalog mod
                        left join school_module_setting pref on pref.school_id=m.school_id and pref.module_key=mod.module_key
                        where mod.module_key=split_part(rp.permission,'.',1) and not coalesce(pref.enabled,mod.default_enabled))
                )=2)
            """).param("school",school).param("actor",actor).query(Boolean.class).single())throw denied();
    }

    @Transactional
    CampusCatalogueReceipt rename(String actor,UUID school,UUID campus,ReviseCampusCatalogueLabel input){
        access(actor,school,MANAGE);
        return change(actor,school,campus,input.expectedRevision(),label(input.label()));
    }

    @Transactional
    CampusCatalogueReceipt retire(String actor,UUID school,UUID campus,long expected){
        access(actor,school,MANAGE);
        return change(actor,school,campus,expected,null);
    }

    private CampusCatalogueReceipt change(String actor,UUID school,UUID campus,long expected,String newLabel){
        var selected=exact(school,campus,true);
        schools.require(actor,school,MANAGE);
        var row=selected.orElseThrow(SchoolCampusDirectory::absent);
        if(row.revision()!=expected||!row.state().equals("ACTIVE"))throw conflict();
        if(newLabel!=null&&newLabel.equals(row.label()))return new CampusCatalogueReceipt(campus,expected);
        if(expected==CampusCatalogueInput.MAX_REVISION)throw conflict();
        boolean retire=newLabel==null;
        var q=db.sql("update school_campus set "+(retire?"state='RETIRED'":"label=:label")
            +",revision=revision+1 where school_id=:school and id=:id and revision=:expected and state='ACTIVE'")
            .param("school",school).param("id",campus).param("expected",expected);
        if(!retire)q.param("label",newLabel);
        if(q.update()!=1)throw conflict();
        schools.require(actor,school,MANAGE);
        audit(actor,school,campus,retire?"campus.retired":"campus.label.updated");
        return new CampusCatalogueReceipt(campus,expected+1);
    }

    private java.util.Optional<CampusCatalogueRow> exact(UUID school,UUID campus,boolean write){
        return db.sql(EXACT+" and id=:campus"+(write?" for update":""))
            .param("school",school).param("campus",campus).query(CampusCatalogueRow.class).optional();
    }

    private void access(String actor,UUID school,String permission){
        schools.scope(school);
        schools.require(actor,school,permission);
        SchoolModuleService.lock(db,school,MODULE,true);
        schools.require(actor,school,permission);
    }

    private static String label(String raw){
        // Bound the raw input in the deserializer and the normalized value here.
        String normalized=Normalizer.normalize(raw.strip(),Normalizer.Form.NFC);
        if(normalized.codePointCount(0,normalized.length())>100||!normalized.matches("[\\p{L}\\p{M}\\p{N} .,'’()&_–—-]+")
            ||normalized.codePoints().noneMatch(Character::isLetterOrDigit))throw invalid();
        return normalized;
    }

    private void audit(String actor,UUID school,UUID campus,String action){
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id)
            values(:audit,:school,:actor,:action,:campus)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor)
            .param("action",action).param("campus",campus).update();
    }

    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static ResponseStatusException absent(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException denied(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
