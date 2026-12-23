package com.eduverse;

import com.fasterxml.jackson.core.JsonFactory;
import com.fasterxml.jackson.core.StreamReadConstraints;
import com.fasterxml.jackson.core.StreamReadFeature;
import com.fasterxml.jackson.databind.DeserializationFeature;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.util.Set;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpHeaders;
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

/** Reviewed exact accent change. The existing whole-brand route remains independent. */
@RestController
@RequestMapping("/api/v1/schools/{school}/branding/accent")
class ReviewedSchoolAccents {
    private final ReviewedSchoolAccentService service;
    ReviewedSchoolAccents(ReviewedSchoolAccentService service){this.service=service;}

    @GetMapping
    ResponseEntity<ReviewedSchoolAccent> review(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            HttpServletRequest request,HttpServletResponse output){
        privateExact(request,output);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.review(SchoolDirectory.subject(jwt),school));
    }
    @PutMapping(consumes=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<ReviewedSchoolAccent> change(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            HttpServletRequest request,HttpServletResponse output)throws IOException{
        privateExact(request,output);
        // Read a bounded raw document once; closed keys, no duplicate keys or
        // coercion/trailing data. This route cannot carry any other setting.
        MediaType media;
        try{media=MediaType.parseMediaType(request.getContentType());}
        catch(IllegalArgumentException malformed){throw ReviewedAccentInput.invalid();}
        if(!MediaType.APPLICATION_JSON.includes(media)||
            (media.getCharset()!=null&&!StandardCharsets.UTF_8.equals(media.getCharset()))||
            media.getParameters().keySet().stream().anyMatch(key->!key.equalsIgnoreCase("charset")))
            throw ReviewedAccentInput.invalid();
        long length=request.getContentLengthLong();
        if(length>ReviewedAccentInput.MAX_BYTES)throw ReviewedAccentInput.invalid();
        byte[] raw=request.getInputStream().readNBytes(ReviewedAccentInput.MAX_BYTES+1);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(
            service.change(SchoolDirectory.subject(jwt),school,ReviewedAccentInput.parse(raw)));
    }
    private static void privateExact(HttpServletRequest request,HttpServletResponse output){
        output.setHeader(HttpHeaders.CACHE_CONTROL,CacheControl.noStore().getHeaderValue());
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw ReviewedAccentInput.invalid();
    }
}

record ReviewedSchoolAccent(UUID schoolId,String slug,String displayName,String brandColor,
        String timezone,String locale,boolean publicEnabled,long brandRevision){}
record ReviewedAccentInput(String expectedSlug,String expectedColor,long expectedRevision,
        boolean expectedPublicEnabled,String brandColor){
    static final int MAX_BYTES=2048;
    private static final long MAX_EXPECTED=9_007_199_254_740_990L;
    private static final Set<String> KEYS=Set.of("expectedSlug","expectedColor","expectedRevision","expectedPublicEnabled","brandColor");
    private static final JsonFactory INPUT=JsonFactory.builder().enable(StreamReadFeature.STRICT_DUPLICATE_DETECTION)
        .streamReadConstraints(StreamReadConstraints.builder().maxNestingDepth(2).maxStringLength(128)
            .maxNameLength(32).maxNumberLength(16).build()).build();
    private static final ObjectMapper JSON=new ObjectMapper(INPUT);

    static ReviewedAccentInput parse(byte[] bytes){
        if(bytes==null||bytes.length==0||bytes.length>MAX_BYTES)throw invalid();
        try{
            String raw=StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(bytes)).toString();
            try(var parser=INPUT.createParser(raw)){
                JsonNode root=JSON.reader().with(DeserializationFeature.FAIL_ON_TRAILING_TOKENS).readTree(parser);
                if(root==null||!root.isObject()||root.size()!=KEYS.size()||
                    !KEYS.stream().allMatch(root::hasNonNull))throw invalid();
                var slug=root.get("expectedSlug");var old=root.get("expectedColor");var next=root.get("brandColor");
                var revision=root.get("expectedRevision");var published=root.get("expectedPublicEnabled");
                if(!slug.isTextual()||slug.textValue().length()>63||!slug.textValue().matches("[a-z0-9]+(?:-[a-z0-9]+)*")
                    ||!old.isTextual()||!old.textValue().matches("#[0-9A-Fa-f]{6}")
                    ||!next.isTextual()||!next.textValue().matches("#[0-9A-Fa-f]{6}")||old.textValue().equalsIgnoreCase(next.textValue())
                    ||!revision.isIntegralNumber()||!revision.canConvertToLong()||revision.longValue()<0||revision.longValue()>MAX_EXPECTED
                    ||!published.isBoolean())throw invalid();
                return new ReviewedAccentInput(slug.textValue(),old.textValue(),revision.longValue(),published.booleanValue(),next.textValue());
            }
        }catch(IOException malformed){throw invalid();}
    }
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
}

@Service
class ReviewedSchoolAccentService {
    private static final String GRANT="schools.brand.configure";
    private static final String EXACT="""
        select id as school_id,slug,display_name,brand_color,timezone,locale,public_enabled,brand_revision
        from school where id=:school and active
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    ReviewedSchoolAccentService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED,timeout=30)
    ReviewedSchoolAccent review(String actor,UUID school){
        require(actor,school);
        var result=read(school,false);
        schools.require(actor,school,GRANT);
        return result;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED,timeout=30)
    ReviewedSchoolAccent change(String actor,UUID school,ReviewedAccentInput input){
        require(actor,school);
        // Hold only the existing exact school row. Reprove after any wait and
        // before deciding stale review, not merely before entering the lock.
        var before=read(school,true);
        schools.require(actor,school,GRANT);
        if(!before.slug().equals(input.expectedSlug())||!before.brandColor().equals(input.expectedColor())||
            before.brandRevision()!=input.expectedRevision()||before.publicEnabled()!=input.expectedPublicEnabled())throw conflict();
        var changed=db.sql("""
            update school set brand_color=:target,brand_revision=brand_revision+1
            where id=:school and active and slug=:slug and brand_color=:before and brand_revision=:revision and public_enabled=:published
            returning id as school_id,slug,display_name,brand_color,timezone,locale,public_enabled,brand_revision
            """).param("target",input.brandColor()).param("school",school).param("slug",input.expectedSlug())
            .param("before",input.expectedColor()).param("revision",input.expectedRevision()).param("published",input.expectedPublicEnabled())
            .query(ReviewedSchoolAccent.class).optional().orElseThrow(ReviewedSchoolAccentService::conflict);
        var expected=new ReviewedSchoolAccent(school,before.slug(),before.displayName(),input.brandColor(),
            before.timezone(),before.locale(),before.publicEnabled(),before.brandRevision()+1);
        if(!changed.equals(expected))throw conflict();
        schools.require(actor,school,GRANT);
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id)
            values(:id,:school,:actor,'school.branding.updated',:school)
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor).update();
        var observed=read(school,false);
        schools.require(actor,school,GRANT);
        if(!observed.equals(expected))throw conflict();
        return observed;
    }
    private void require(String actor,UUID school){
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        // Same existing effective school grant; no new configuration authority.
        schools.require(actor,school,GRANT);
        schools.scope(school);
    }
    private ReviewedSchoolAccent read(UUID school,boolean lock){
        var result=db.sql(EXACT+(lock?" for update":"")).param("school",school)
            .query(ReviewedSchoolAccent.class).optional().orElseThrow(()->new ResponseStatusException(HttpStatus.FORBIDDEN));
        if(result.brandRevision()<0||result.brandRevision()>9_007_199_254_740_991L)throw conflict();
        return result;
    }
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
