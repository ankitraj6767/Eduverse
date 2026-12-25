package com.eduverse;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.core.JsonFactory;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.core.StreamReadConstraints;
import com.fasterxml.jackson.core.StreamReadFeature;
import jakarta.servlet.http.HttpServletRequest;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.util.HashSet;
import java.util.Set;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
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
@RequestMapping("/api/v1/schools/{school}/institution-profile")
class SchoolInstitutionProfile {
    private final InstitutionProfileService profiles;
    SchoolInstitutionProfile(InstitutionProfileService profiles){this.profiles=profiles;}

    @GetMapping
    ResponseEntity<InstitutionProfileView> read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,HttpServletRequest request){
        InstitutionProfileInput.noQuery(request);
        return privateView(profiles.read(SchoolDirectory.subject(jwt),school));
    }

    @PutMapping(consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<InstitutionProfileView> save(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,HttpServletRequest request){
        InstitutionProfileInput.noQuery(request);
        return privateView(profiles.save(SchoolDirectory.subject(jwt),school,InstitutionProfileInput.read(request)));
    }

    private static ResponseEntity<InstitutionProfileView> privateView(InstitutionProfileView profile){
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).contentType(MediaType.APPLICATION_JSON).body(profile);
    }
}

enum InstitutionCategory { PRESCHOOL,PRIMARY,SECONDARY,HIGHER_SECONDARY,K12,INTERNATIONAL,RESIDENTIAL,BOARDING,COACHING_TRAINING,OTHER }
enum InstitutionCurriculum { CBSE,ICSE,STATE_BOARD,IB,CAMBRIDGE,CUSTOM_INTERNATIONAL,ACTIVITY_BASED,COMPETENCY_BASED,INSTITUTION_DEFINED,OTHER }
record InstitutionProfileValues(InstitutionCategory institutionCategory,InstitutionCurriculum curriculumFramework){
    InstitutionProfileValues {
        if((institutionCategory==null)!=(curriculumFramework==null))throw InstitutionProfileInput.invalid();
    }
}
@JsonInclude(JsonInclude.Include.ALWAYS)
record InstitutionProfileView(UUID schoolId,long revision,InstitutionCategory institutionCategory,InstitutionCurriculum curriculumFramework){}
record InstitutionProfileInput(long expectedRevision,InstitutionProfileValues expected,InstitutionProfileValues desired){
    private static final long MAX_EXPECTED=9007199254740990L;
    private static final int MAX_BYTES=2048;
    private static final Set<String> FIELDS=Set.of("expectedRevision","expectedInstitutionCategory","expectedCurriculumFramework",
        "institutionCategory","curriculumFramework");
    private static final JsonFactory INPUT=JsonFactory.builder()
        .enable(StreamReadFeature.STRICT_DUPLICATE_DETECTION)
        .streamReadConstraints(StreamReadConstraints.builder().maxNestingDepth(2).maxStringLength(40)
            .maxNameLength(40).maxNumberLength(16).build()).build();

    static void noQuery(HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw invalid();
    }
    static InstitutionProfileInput read(HttpServletRequest request){
        if(request.getContentLengthLong()>MAX_BYTES)throw tooLarge();
        try{
            byte[] bytes=request.getInputStream().readNBytes(MAX_BYTES+1);
            if(bytes.length>MAX_BYTES)throw tooLarge();
            if(request.getContentLengthLong()>=0&&request.getContentLengthLong()!=bytes.length)throw invalid();
            String text=StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(bytes)).toString();
            try(var parser=INPUT.createParser(text)){
                if(parser.nextToken()!=JsonToken.START_OBJECT)throw invalid();
                Set<String> seen=new HashSet<>();
                long revision=-1;
                InstitutionCategory beforeCategory=null,category=null;
                InstitutionCurriculum beforeCurriculum=null,curriculum=null;
                while(parser.nextToken()!=JsonToken.END_OBJECT){
                    if(!parser.hasToken(JsonToken.FIELD_NAME))throw invalid();
                    String field=parser.currentName();
                    if(!FIELDS.contains(field)||!seen.add(field))throw invalid();
                    JsonToken token=parser.nextToken();
                    if(field.equals("expectedRevision")){
                        if(token!=JsonToken.VALUE_NUMBER_INT||!parser.getText().matches("0|[1-9][0-9]{0,15}"))throw invalid();
                        revision=parser.getLongValue();
                        if(revision>MAX_EXPECTED)throw invalid();
                        continue;
                    }
                    if(token!=JsonToken.VALUE_NULL&&token!=JsonToken.VALUE_STRING)throw invalid();
                    String value=token==JsonToken.VALUE_NULL?null:parser.getText();
                    switch(field){
                        case "expectedInstitutionCategory" -> beforeCategory=value==null?null:InstitutionCategory.valueOf(value);
                        case "institutionCategory" -> category=value==null?null:InstitutionCategory.valueOf(value);
                        case "expectedCurriculumFramework" -> beforeCurriculum=value==null?null:InstitutionCurriculum.valueOf(value);
                        case "curriculumFramework" -> curriculum=value==null?null:InstitutionCurriculum.valueOf(value);
                        default -> throw invalid();
                    }
                }
                if(!seen.equals(FIELDS)||revision<0||parser.nextToken()!=null)throw invalid();
                return new InstitutionProfileInput(revision,new InstitutionProfileValues(beforeCategory,beforeCurriculum),
                    new InstitutionProfileValues(category,curriculum));
            }
        }catch(IOException|IllegalArgumentException malformed){throw invalid();}
    }
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
    private static ResponseStatusException tooLarge(){return new ResponseStatusException(HttpStatus.PAYLOAD_TOO_LARGE);}
}

record StoredInstitutionProfile(UUID id,long revision,InstitutionProfileValues values){}

@Service
class InstitutionProfileService {
    private static final String MODULE="institution_profile",PERMISSION="schools.profile.configure";
    private final JdbcClient db;
    private final SchoolService schools;
    InstitutionProfileService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    InstitutionProfileView read(String actor,UUID school){
        requireActor(actor);
        schools.scope(school);
        require(actor,school);
        SchoolModuleService.lock(db,school,MODULE,true);
        require(actor,school);
        var stored=snapshot(school);
        require(actor,school);
        return view(school,stored);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    InstitutionProfileView save(String actor,UUID school,InstitutionProfileInput input){
        requireActor(actor);
        schools.scope(school);
        require(actor,school);
        SchoolModuleService.lock(db,school,MODULE,true);
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as profile_lock")
            .param("key","eduverse:institution-profile:"+school).query(Integer.class).single();
        require(actor,school);
        var current=snapshot(school);
        require(actor,school);
        // Exact reviewed previous metadata as well as the revision. No auto-rebase.
        if(current.revision()!=input.expectedRevision()||!current.values().equals(input.expected()))throw conflict();
        if(current.values().equals(input.desired()))return view(school,current);
        var id=UUID.randomUUID();
        var revision=current.revision()+1;
        var values=input.desired();
        int inserted=db.sql("""
            insert into school_institution_profile(school_id,id,revision,predecessor_revision,institution_category,curriculum_framework,recorded_by)
            values(:school,:id,:revision,:predecessor,:category,:curriculum,:actor)
            """).param("school",school).param("id",id).param("revision",revision)
            .param("predecessor",current.revision()==0?null:current.revision(),java.sql.Types.BIGINT)
            .param("category",values.institutionCategory()==null?null:values.institutionCategory().name(),java.sql.Types.VARCHAR)
            .param("curriculum",values.curriculumFramework()==null?null:values.curriculumFramework().name(),java.sql.Types.VARCHAR)
            .param("actor",actor).update();
        require(actor,school);
        if(inserted!=1)throw conflict();
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,target_resource_id,occurred_at)
            values(:audit,:school,:actor,'school.institution-profile.changed',:profile,:school,clock_timestamp())
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor).param("profile",id).update();
        // Final exact receipt and current predicate after the last possible audit/row wait.
        var confirmed=snapshot(school);
        require(actor,school);
        if(!confirmed.equals(new StoredInstitutionProfile(id,revision,values)))throw conflict();
        return view(school,confirmed);
    }

    private static void requireActor(String actor){
        if(actor==null||actor.isBlank()||actor.length()>255||actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
    }

    // This NEW literal belongs to the schools namespace. The ordinary resolver
    // uses a first-segment module key; an explicit independent module check is
    // therefore required here without altering other school authorities.
    private void require(String actor,UUID school){
        boolean allowed=db.sql("""
            select exists(
                select 1 from school_membership m
                join school s on s.id=m.school_id and s.active
                join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
                join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                join school_module_catalog c on c.module_key=:module
                left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=c.module_key
                where m.school_id=:school and m.subject=:actor and m.active and rp.permission=:permission
                    and coalesce(setting.enabled,c.default_enabled)
            )
            """).param("module",MODULE).param("school",school).param("actor",actor).param("permission",PERMISSION)
            .query(Boolean.class).single();
        if(!allowed)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    private StoredInstitutionProfile snapshot(UUID school){
        return db.sql("""
            select id,revision,institution_category,curriculum_framework from school_institution_profile
            where school_id=:school order by revision desc limit 1
            """).param("school",school).query((rs,row)->{
                String category=rs.getString("institution_category"),framework=rs.getString("curriculum_framework");
                return new StoredInstitutionProfile(rs.getObject("id",UUID.class),rs.getLong("revision"),
                    new InstitutionProfileValues(category==null?null:InstitutionCategory.valueOf(category),
                        framework==null?null:InstitutionCurriculum.valueOf(framework)));
            }).optional().orElse(new StoredInstitutionProfile(null,0,new InstitutionProfileValues(null,null)));
    }
    private static InstitutionProfileView view(UUID school,StoredInstitutionProfile profile){
        return new InstitutionProfileView(school,profile.revision(),profile.values().institutionCategory(),profile.values().curriculumFramework());
    }
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
