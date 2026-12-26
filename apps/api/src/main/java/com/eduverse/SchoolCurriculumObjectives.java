package com.eduverse;

import com.fasterxml.jackson.annotation.JsonAnySetter;
import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.validation.Valid;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.constraints.*;
import java.io.IOException;
import java.text.Normalizer;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.UUID;
import java.util.regex.Pattern;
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
@RequestMapping("/api/v1/schools/{school}")
class SchoolCurriculumObjectives {
    private static final String ROOT="/curriculum-objectives";
    private static final String SCOPE="/academic-years/{year}/terms/{term}/classes/{classId}/subjects/{subject}"+ROOT;
    private final CurriculumObjectivesService service;
    SchoolCurriculumObjectives(CurriculumObjectivesService service){this.service=service;}

    @GetMapping(ROOT+"/capabilities")
    ResponseEntity<CurriculumObjectiveCapabilities> capabilities(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school){
        return ok(service.capabilities(SchoolDirectory.subject(jwt),school));
    }
    @GetMapping(SCOPE+"/context")
    ResponseEntity<CurriculumObjectiveContext> context(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID classId,@PathVariable UUID subject){
        return ok(service.context(SchoolDirectory.subject(jwt),new CurriculumObjectiveScope(school,year,term,classId,subject)));
    }
    @GetMapping(SCOPE+"/draft")
    ResponseEntity<CurriculumObjectiveDraft> draft(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID classId,@PathVariable UUID subject){
        return ok(service.draft(SchoolDirectory.subject(jwt),new CurriculumObjectiveScope(school,year,term,classId,subject)));
    }
    @GetMapping(SCOPE+"/publication-pointer")
    ResponseEntity<CurriculumPublicationPointer> publicationPointer(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID classId,@PathVariable UUID subject,HttpServletRequest request){
        if(request.getQueryString()!=null)throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        try{
            return ok(service.publicationPointer(SchoolDirectory.subject(jwt),new CurriculumObjectiveScope(school,year,term,classId,subject)));
        }catch(ResponseStatusException denied){
            return ResponseEntity.status(denied.getStatusCode()).cacheControl(CacheControl.noStore()).build();
        }
    }
    @GetMapping(SCOPE+"/published")
    ResponseEntity<CurriculumPublishedObjectives> published(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID classId,@PathVariable UUID subject){
        return ok(service.published(SchoolDirectory.subject(jwt),new CurriculumObjectiveScope(school,year,term,classId,subject)));
    }
    @PutMapping(SCOPE+"/draft")
    ResponseEntity<CurriculumObjectiveReceipt> edit(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID classId,@PathVariable UUID subject,
        @Valid @RequestBody DraftCurriculumObjectives input){
        return ok(service.edit(SchoolDirectory.subject(jwt),new CurriculumObjectiveScope(school,year,term,classId,subject),input));
    }
    @PostMapping(SCOPE+"/publish")
    ResponseEntity<CurriculumObjectiveReceipt> publish(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID classId,@PathVariable UUID subject,
        @Valid @RequestBody SetCurriculumObjectiveVisibility input){
        return ok(service.setVisibility(SchoolDirectory.subject(jwt),new CurriculumObjectiveScope(school,year,term,classId,subject),input,true));
    }
    @PostMapping(SCOPE+"/withdraw")
    ResponseEntity<CurriculumObjectiveReceipt> withdraw(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable UUID term,@PathVariable UUID classId,@PathVariable UUID subject,
        @Valid @RequestBody SetCurriculumObjectiveVisibility input){
        return ok(service.setVisibility(SchoolDirectory.subject(jwt),new CurriculumObjectiveScope(school,year,term,classId,subject),input,false));
    }
    private static <T> ResponseEntity<T> ok(T body){return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(body);}
}

record CurriculumObjectiveScope(UUID school,UUID year,UUID term,UUID classId,UUID subject){}
record CurriculumObjectiveCapabilities(boolean canRead,boolean canDraft,boolean canPublish){}
record CurriculumObjectiveContext(String academicYearLabel,String termLabel,String classLabel,String section,String subjectCode,String subjectLabel){}
record CurriculumObjectiveDraft(UUID snapshotId,long revision,List<String> objectives,
    @JsonInclude(JsonInclude.Include.ALWAYS) UUID publishedId,boolean canPublish,boolean canWithdraw){}
record CurriculumPublishedObjectives(UUID snapshotId,List<String> objectives){}
record CurriculumObjectiveReceipt(UUID snapshotId,long revision){}
record CurriculumObjectivePointer(UUID draftId,UUID publishedId,long revision){}
record CurriculumPublicationPointer(UUID draftId,@JsonInclude(JsonInclude.Include.ALWAYS) UUID publishedId,long revision,boolean canWithdraw){}
record StoredCurriculumDraft(UUID snapshotId,UUID publishedId,long revision,String authorSubject,String objectives){}
record StoredPublishedObjectives(UUID snapshotId,String objectives){}
record StoredCurriculumDraftReceipt(UUID snapshotId,String authorSubject,String objectives){}
record DraftCurriculumObjectives(
    @JsonDeserialize(using=ObjectiveRevisionToken.class) @NotNull @Min(0) @Max(9007199254740990L) Long expectedRevision,
    @JsonDeserialize(contentUsing=ObjectiveTextToken.class) @NotNull @Size(min=1,max=12) List<@NotNull String> objectives){
    @JsonAnySetter void reject(String ignored,JsonNode value){throw new IllegalArgumentException("Unexpected curriculum field");}
}
record SetCurriculumObjectiveVisibility(
    @JsonDeserialize(using=ObjectiveRevisionToken.class) @NotNull @Min(1) @Max(9007199254740991L) Long expectedRevision,
    @NotNull UUID snapshotId){
    @JsonAnySetter void reject(String ignored,JsonNode value){throw new IllegalArgumentException("Unexpected curriculum field");}
}
final class ObjectiveRevisionToken extends JsonDeserializer<Long> {
    @Override public Long deserialize(JsonParser parser,DeserializationContext context)throws IOException{
        if(!parser.hasToken(JsonToken.VALUE_NUMBER_INT))return context.reportInputMismatch(Long.class,"Expected objective revision integer");
        return parser.getLongValue();
    }
}
final class ObjectiveTextToken extends JsonDeserializer<String> {
    @Override public String deserialize(JsonParser parser,DeserializationContext context)throws IOException{
        if(!parser.hasToken(JsonToken.VALUE_STRING))return context.reportInputMismatch(String.class,"Expected plain objective text");
        return parser.getText();
    }
}

@Service
class CurriculumObjectivesService {
    private static final String MODULE="curriculum_objectives", READ=MODULE+".read", DRAFT=MODULE+".draft", PUBLISH=MODULE+".publish",
        SCOPE="school_id=:school and year_id=:year and term_id=:term and class_id=:class and subject_id=:subject",
        POINTER_FROM=" from school_objective_pointer where "+SCOPE;
    private static final long MAX_REVISION=9007199254740991L;
    private static final Pattern UNSUPPORTED_TEXT=Pattern.compile(
        "</?\\s*[\\p{L}][^>]*>|<!--|(?i)(?:\\b[a-z][a-z0-9+.-]*://|\\b(?:mailto|tel|javascript|data):|\\bwww\\.|"
        + "[\\p{L}0-9._%+-]+@[\\p{L}0-9.-]+|"
        + "\\b(?:[\\p{L}0-9](?:[\\p{L}0-9-]*[\\p{L}0-9])?\\.)+(?:[\\p{L}]{2,24}|xn--[a-z0-9-]{1,59})\\b)",Pattern.UNICODE_CASE);
    private final JdbcClient db;
    private final SchoolService schools;
    private final ObjectMapper json;
    CurriculumObjectivesService(JdbcClient db,SchoolService schools,ObjectMapper json){this.db=db;this.schools=schools;this.json=json;}

    @Transactional(readOnly=true)
    CurriculumObjectiveCapabilities capabilities(String actor,UUID school){
        scope(actor,school);
        return flags(actor,school);
    }
    @Transactional(readOnly=true)
    CurriculumObjectiveContext context(String actor,CurriculumObjectiveScope key){
        scope(actor,key.school());
        flags(actor,key.school());
        var context=collectContext(key);
        flags(actor,key.school());
        return context;
    }
    @Transactional(readOnly=true)
    CurriculumObjectiveDraft draft(String actor,CurriculumObjectiveScope key){
        scope(actor,key.school());
        requireAuthoring(actor,key.school());
        collectContext(key);
        var draft=bind("""
            select s.id as snapshot_id,p.published_id,p.revision,s.author_subject,s.objectives::text as objectives
            from school_objective_pointer p
            join school_objective_snapshot s on (p.school_id,p.year_id,p.term_id,p.class_id,p.subject_id,p.draft_id)
                 =(s.school_id,s.year_id,s.term_id,s.class_id,s.subject_id,s.id)
            where p.school_id=:school and p.year_id=:year and p.term_id=:term and p.class_id=:class and p.subject_id=:subject
            """,key).query(StoredCurriculumDraft.class).optional().orElseThrow(CurriculumObjectivesService::notFound);
        requireAuthoring(actor,key.school());
        boolean writer=schools.hasPermission(actor,key.school(),PUBLISH);
        var publish=writer&&!draft.authorSubject().equals(actor)&&!draft.snapshotId().equals(draft.publishedId());
        return new CurriculumObjectiveDraft(draft.snapshotId(),draft.revision(),objects(draft.objectives()),draft.publishedId(),
            publish,writer&&draft.publishedId()!=null);
    }
    @Transactional(readOnly=true)
    CurriculumPublishedObjectives published(String actor,CurriculumObjectiveScope key){
        scope(actor,key.school());
        require(actor,key.school(),READ);
        collectContext(key);
        var result=bind("""
            select s.id as snapshot_id,s.objectives::text as objectives from school_objective_pointer p
            join school_objective_snapshot s on (p.school_id,p.year_id,p.term_id,p.class_id,p.subject_id,p.published_id)
                 =(s.school_id,s.year_id,s.term_id,s.class_id,s.subject_id,s.id)
            where p.school_id=:school and p.year_id=:year and p.term_id=:term and p.class_id=:class and p.subject_id=:subject
            """,key).query(StoredPublishedObjectives.class).optional().orElseThrow(CurriculumObjectivesService::notFound);
        require(actor,key.school(),READ);
        return new CurriculumPublishedObjectives(result.snapshotId(),objects(result.objectives()));
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    CurriculumObjectiveReceipt edit(String actor,CurriculumObjectiveScope key,DraftCurriculumObjectives input){
        scope(actor,key.school());
        require(actor,key.school(),DRAFT);
        var normalized=validate(input.objectives());
        lock(key);
        var old=pointer(key);
        require(actor,key.school(),DRAFT);
        try {
            collectContext(key);
        } catch(ResponseStatusException missing) {
            // The exact parent tuple query may wait even when it is absent.
            require(actor,key.school(),DRAFT);
            throw missing;
        }
        require(actor,key.school(),DRAFT);
        long revision=old.map(CurriculumObjectivePointer::revision).orElse(0L);
        if(revision!=input.expectedRevision()||revision>=MAX_REVISION)throw conflict();
        UUID snapshot=UUID.randomUUID();
        bind("""
            insert into school_objective_snapshot(school_id,year_id,term_id,class_id,subject_id,id,author_subject,objectives)
            values(:school,:year,:term,:class,:subject,:snapshot,:actor,cast(:content as jsonb))
            """,key).param("snapshot",snapshot).param("actor",actor).param("content",asJson(normalized)).update();
        require(actor,key.school(),DRAFT);
        if(old.isPresent()){
            updatePointer(key,revision,"draft_id=:snapshot",snapshot);
        }else{
            bind("""
                insert into school_objective_pointer(school_id,year_id,term_id,class_id,subject_id,draft_id,revision)
                values(:school,:year,:term,:class,:subject,:snapshot,1)
                """,key).param("snapshot",snapshot).update();
        }
        require(actor,key.school(),DRAFT);
        audit(actor,key,snapshot,"curriculum.objectives.drafted");
        // The audit may wait. Reprove and confirm only this exact draft and
        // immutable normalized snapshot; publication remains independent.
        require(actor,key.school(),DRAFT);
        var confirmed=pointer(key);
        require(actor,key.school(),DRAFT);
        var expectedPublished=old.map(CurriculumObjectivePointer::publishedId).orElse(null);
        if(confirmed.isEmpty()||!confirmed.get().equals(new CurriculumObjectivePointer(snapshot,expectedPublished,revision+1)))
            throw conflict();
        var body=bind("select id as snapshot_id,author_subject,objectives::text as objectives from school_objective_snapshot where "+SCOPE+" and id=:snapshot",key)
            .param("snapshot",snapshot).query(StoredCurriculumDraftReceipt.class).optional();
        require(actor,key.school(),DRAFT);
        if(body.isEmpty()||!body.get().snapshotId().equals(snapshot)||!body.get().authorSubject().equals(actor)
                ||!objects(body.get().objectives()).equals(normalized))throw conflict();
        return new CurriculumObjectiveReceipt(snapshot,revision+1);
    }

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    CurriculumPublicationPointer publicationPointer(String actor,CurriculumObjectiveScope key){
        openPublisher(actor,key.school());
        // Exact current pointer only. Composite foreign keys establish the
        // configured same-year tuple; neither snapshot text nor authors are read.
        var selected=bind("select draft_id,published_id,revision"+POINTER_FROM,key)
            .query(CurriculumObjectivePointer.class).optional();
        requirePublisher(actor,key.school());
        var current=selected.orElseThrow(CurriculumObjectivesService::notFound);
        return new CurriculumPublicationPointer(current.draftId(),current.publishedId(),current.revision(),
            current.publishedId()!=null&&current.revision()<MAX_REVISION);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    CurriculumObjectiveReceipt setVisibility(String actor,CurriculumObjectiveScope key,SetCurriculumObjectiveVisibility input,boolean publish){
        openPublisher(actor,key.school());
        lock(key);
        requirePublisher(actor,key.school());
        var locked=pointer(key);
        requirePublisher(actor,key.school());
        var old=locked.orElseThrow(CurriculumObjectivesService::notFound);
        try{
            collectContext(key);
        }catch(ResponseStatusException missing){
            requirePublisher(actor,key.school());
            throw missing;
        }
        requirePublisher(actor,key.school());
        if(old.revision()!=input.expectedRevision()||old.revision()>=MAX_REVISION)throw conflict();
        UUID selected=input.snapshotId();
        if(publish){
            if(!selected.equals(old.draftId())||selected.equals(old.publishedId()))throw conflict();
            String author=bind("select author_subject from school_objective_snapshot where "+SCOPE+" and id=:snapshot",key)
                .param("snapshot",selected).query(String.class).single();
            requirePublisher(actor,key.school());
            if(author.equals(actor))throw conflict();
            updatePointer(key,old.revision(),"published_id=:snapshot",selected);
        }else{
            if(!selected.equals(old.publishedId()))throw conflict();
            updatePointer(key,old.revision(),"published_id=null",null);
        }
        requirePublisher(actor,key.school());
        audit(actor,key,selected,publish?"curriculum.objectives.published":"curriculum.objectives.withdrawn");
        requirePublisher(actor,key.school());
        var confirmed=pointer(key);
        requirePublisher(actor,key.school());
        var expected=new CurriculumObjectivePointer(old.draftId(),publish?selected:null,old.revision()+1);
        if(!confirmed.equals(java.util.Optional.of(expected)))throw conflict();
        // Snapshot records are immutable, bound by the pointer's exact
        // composite foreign keys. Only the visibility pointer was changed.
        return new CurriculumObjectiveReceipt(selected,expected.revision());
    }

    private void openPublisher(String actor,UUID school){
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        schools.scope(school);
        requirePublisher(actor,school);
        SchoolModuleService.lock(db,school,MODULE,true);
        requirePublisher(actor,school);
    }

    private void requirePublisher(String actor,UUID school){
        boolean allowed=db.sql("""
            select count(distinct rp.permission)=2
            from school_membership m join school s on s.id=m.school_id and s.active
            join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
            join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
            left join school_module_catalog mod on mod.module_key=split_part(rp.permission,'.',1)
            left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=mod.module_key
            where m.school_id=:school and m.subject=:actor and m.active
                and rp.permission in ('academics.read','curriculum_objectives.publish')
                and coalesce(setting.enabled,mod.default_enabled,true)
            """).param("school",school).param("actor",actor).query(Boolean.class).single();
        if(!allowed)throw forbidden();
    }

    private CurriculumObjectiveContext collectContext(CurriculumObjectiveScope key){
        // Parent tuple existence only: no current-term guessing, teacher allocation or student delivery is implied.
        return bind("""
            select y.label as academic_year_label,t.label as term_label,c.label as class_label,c.section,
                s.code as subject_code,s.label as subject_label
            from academic_year y join academic_term t on t.school_id=y.school_id and t.year_id=y.id
                join academic_class c on c.school_id=y.school_id and c.year_id=y.id
                join academic_subject s on s.school_id=y.school_id and s.year_id=y.id
            where y.school_id=:school and y.id=:year and t.id=:term and c.id=:class and s.id=:subject
            """,key).query(CurriculumObjectiveContext.class).optional().orElseThrow(CurriculumObjectivesService::notFound);
    }

    private java.util.Optional<CurriculumObjectivePointer> pointer(CurriculumObjectiveScope key){
        return bind("select draft_id,published_id,revision"+POINTER_FROM+" for update",key).query(CurriculumObjectivePointer.class).optional();
    }
    private void updatePointer(CurriculumObjectiveScope key,long expected,String assignment,UUID snapshot){
        var update=bind("update school_objective_pointer set "+assignment+",revision=revision+1 where "+SCOPE+" and revision=:expected",
            key).param("expected",expected);
        if(snapshot!=null)update.param("snapshot",snapshot);
        if(update.update()!=1)throw conflict();
    }
    private void lock(CurriculumObjectiveScope key){
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as curriculum_objective_lock")
            .param("key","eduverse:curriculum-objectives:"+key.school()+":"+key.year()+":"+key.term()+":"+key.classId()+":"+key.subject())
            .query(Integer.class).single();
    }
    private void scope(String actor,UUID school){
        schools.scope(school);
        SchoolModuleService.lock(db,school,MODULE,true);
        schools.require(actor,school,"academics.read");
    }
    private CurriculumObjectiveCapabilities flags(String actor,UUID school){
        schools.require(actor,school,"academics.read");
        boolean read=schools.hasPermission(actor,school,READ),draft=schools.hasPermission(actor,school,DRAFT),
            publish=schools.hasPermission(actor,school,PUBLISH);
        if(!read&&!draft&&!publish)throw forbidden();
        return new CurriculumObjectiveCapabilities(read,draft,publish);
    }
    private void require(String actor,UUID school,String permission){
        schools.require(actor,school,"academics.read");schools.require(actor,school,permission);
    }
    private void requireAuthoring(String actor,UUID school){
        schools.require(actor,school,"academics.read");
        if(!schools.hasPermission(actor,school,DRAFT)&&!schools.hasPermission(actor,school,PUBLISH))throw forbidden();
    }
    private void audit(String actor,CurriculumObjectiveScope key,UUID snapshot,String action){
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id)
            values(:id,:school,:actor,:action,:snapshot,:subject)
            """).param("id",UUID.randomUUID()).param("school",key.school()).param("actor",actor).param("action",action)
            .param("snapshot",snapshot).param("subject",key.subject()).update();
    }
    private JdbcClient.StatementSpec bind(String sql,CurriculumObjectiveScope key){
        return db.sql(sql).param("school",key.school()).param("year",key.year()).param("term",key.term())
            .param("class",key.classId()).param("subject",key.subject());
    }
    private static List<String> validate(List<String> input){
        var result=new ArrayList<String>(input.size());var seen=new HashSet<String>();
        for(String raw:input){
            if(raw.length()>1024||raw.codePoints().anyMatch(CurriculumObjectivesService::notPlain))throw invalid();
            String plain=Normalizer.normalize(raw.strip(),Normalizer.Form.NFC);
            if(plain.isBlank()||plain.codePointCount(0,plain.length())>240||UNSUPPORTED_TEXT.matcher(plain).find()
                    ||!seen.add(plain.toLowerCase(Locale.ROOT)))throw invalid();
            result.add(plain);
        }
        return List.copyOf(result);
    }
    private static boolean notPlain(int cp){
        return switch(Character.getType(cp)){
            case Character.CONTROL,Character.FORMAT,Character.LINE_SEPARATOR,Character.PARAGRAPH_SEPARATOR,Character.SURROGATE -> true;
            default -> false;
        };
    }
    private String asJson(List<String> text){
        try{return json.writeValueAsString(text);}catch(JsonProcessingException broken){throw new IllegalStateException("Invalid objective encoding",broken);}
    }
    private List<String> objects(String text){
        try{return json.readValue(text,new TypeReference<List<String>>(){});}
        catch(JsonProcessingException broken){throw new IllegalStateException("Invalid stored objective type",broken);}
    }
    private static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static ResponseStatusException forbidden(){return new ResponseStatusException(HttpStatus.FORBIDDEN);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
