package com.eduverse;

import com.fasterxml.jackson.core.JsonFactory;
import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.annotation.JsonInclude;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.UUID;
import java.util.stream.Collectors;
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

/** Explicit known subject selections only; no draft, delivery or progress report. */
@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/terms/{term}/classes/{classId}/curriculum-objectives/selected-publication-summary")
class SelectedCurriculumPublicationSummaries {
    private final SelectedCurriculumPublicationSummaryService service;
    SelectedCurriculumPublicationSummaries(SelectedCurriculumPublicationSummaryService service){this.service=service;}

    @PostMapping(consumes=MediaType.APPLICATION_JSON_VALUE,produces=MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<SelectedCurriculumPublicationSummary> selected(@AuthenticationPrincipal Jwt jwt,@PathVariable String school,
            @PathVariable String year,@PathVariable String term,@PathVariable String classId,
            HttpServletRequest request,HttpServletResponse output){
        output.setHeader(HttpHeaders.CACHE_CONTROL,CacheControl.noStore().getHeaderValue());
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty())throw SelectedCurriculumPublicationInput.invalid();
        var ids=SelectedCurriculumPublicationInput.read(request);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.selected(SchoolDirectory.subject(jwt),
            SelectedCurriculumPublicationInput.id(school),SelectedCurriculumPublicationInput.id(year),
            SelectedCurriculumPublicationInput.id(term),SelectedCurriculumPublicationInput.id(classId),ids));
    }
}
final class SelectedCurriculumPublicationInput {
    private static final int MAX_SELECTION=50,MAX_BODY=4096;
    private static final JsonFactory JSON=new JsonFactory();
    private SelectedCurriculumPublicationInput(){}
    static List<UUID> read(HttpServletRequest request){
        if(request.getContentLengthLong()>MAX_BODY||
            (request.getHeader(HttpHeaders.CONTENT_ENCODING)!=null&&
                !"identity".equalsIgnoreCase(request.getHeader(HttpHeaders.CONTENT_ENCODING))))throw invalid();
        try{
            byte[] bytes=request.getInputStream().readNBytes(MAX_BODY+1);
            if(bytes.length>MAX_BODY)throw invalid();
            String raw=StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(bytes)).toString();
            try(JsonParser p=JSON.createParser(raw)){
                if(p.nextToken()!=JsonToken.START_OBJECT||p.nextToken()!=JsonToken.FIELD_NAME||
                   !"subjectIds".equals(p.currentName())||p.nextToken()!=JsonToken.START_ARRAY)throw invalid();
                var ids=new ArrayList<UUID>();var unique=new HashSet<UUID>();
                while(p.nextToken()!=JsonToken.END_ARRAY){
                    if(p.currentToken()!=JsonToken.VALUE_STRING||ids.size()>=MAX_SELECTION)throw invalid();
                    var subject=id(p.getText());
                    if(!unique.add(subject))throw invalid();
                    ids.add(subject);
                }
                if(ids.isEmpty()||p.nextToken()!=JsonToken.END_OBJECT||p.nextToken()!=null)throw invalid();
                return List.copyOf(ids);
            }
        }catch(IOException malformed){throw invalid();}
    }
    static UUID id(String value){
        if(value==null||value.length()!=36)throw invalid();
        try{
            var id=UUID.fromString(value);
            if(!id.toString().equals(value)||id.equals(new UUID(0,0)))throw invalid();
            return id;
        }catch(IllegalArgumentException malformed){throw invalid();}
    }
    static ResponseStatusException invalid(){return new ResponseStatusException(HttpStatus.BAD_REQUEST);}
}
record SelectedCurriculumPublicationRow(UUID subjectId,@JsonInclude(JsonInclude.Include.ALWAYS) Integer publishedObjectiveCount){}
record SelectedCurriculumPublicationSummary(UUID schoolId,UUID yearId,UUID termId,UUID classId,
        List<SelectedCurriculumPublicationRow> subjects){}

@Service
class SelectedCurriculumPublicationSummaryService {
    private final JdbcClient db;
    private final SchoolService schools;
    SelectedCurriculumPublicationSummaryService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}
    private record StoredPublication(UUID subjectId,boolean published,Integer objectiveCount){}

    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED,timeout=30)
    SelectedCurriculumPublicationSummary selected(String actor,UUID school,UUID year,UUID term,UUID classId,List<UUID> ids){
        if(actor.codePoints().anyMatch(cp->cp==0||Character.getType(cp)==Character.SURROGATE))
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        schools.scope(school);
        requireCurrent(actor,school);
        SchoolModuleService.lock(db,school,"curriculum_objectives",true);
        requireCurrent(actor,school);
        // Exact already-known subjects only, bound UUID array, one statement.
        // A NULL current published pointer has the same minimal observation
        // whether there has never been a draft or a publication was withdrawn.
        String selected=ids.stream().map(UUID::toString).collect(Collectors.joining(",","{","}"));
        var rows=db.sql("""
            with selected as materialized (select unnest(cast(:selected as uuid[])) subject_id),
            basis as materialized (
                select y.id as year_id from academic_year y
                join academic_term t on t.school_id=y.school_id and t.year_id=y.id and t.id=:term
                join academic_class c on c.school_id=y.school_id and c.year_id=y.id and c.id=:class
                where y.school_id=:school and y.id=:year
            )
            select a.id as subject_id,(p.published_id is not null) as published,
                jsonb_array_length(s.objectives) as objective_count
            from selected q cross join basis b
            join academic_subject a on a.school_id=:school and a.year_id=b.year_id and a.id=q.subject_id
            left join school_objective_pointer p on p.school_id=:school and p.year_id=b.year_id
                and p.term_id=:term and p.class_id=:class and p.subject_id=a.id
            left join school_objective_snapshot s on s.school_id=p.school_id and s.year_id=p.year_id and s.term_id=p.term_id
                and s.class_id=p.class_id and s.subject_id=p.subject_id and s.id=p.published_id
            order by a.id
            """).param("selected",selected).param("school",school).param("year",year).param("term",term).param("class",classId)
            .query(StoredPublication.class).list();
        requireCurrent(actor,school);
        if(rows.size()!=ids.size())throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        var actual=new HashSet<UUID>();
        for(var row:rows){
            if(!actual.add(row.subjectId())||!ids.contains(row.subjectId())||
                row.published()!=(row.objectiveCount()!=null)||
                (row.objectiveCount()!=null&&(row.objectiveCount()<1||row.objectiveCount()>12)))
                throw new ResponseStatusException(HttpStatus.CONFLICT);
        }
        return new SelectedCurriculumPublicationSummary(school,year,term,classId,
            rows.stream().map(r->new SelectedCurriculumPublicationRow(r.subjectId(),r.objectiveCount())).toList());
    }

    private void requireCurrent(String actor,UUID school){
        // The same existing academic catalogue read + published-objective read
        // must coexist in one current active member/school/module observation.
        if(!db.sql("""
            select exists(select 1 from school_membership m join school s on s.id=m.school_id and s.active
                where m.school_id=:school and m.subject=:actor and m.active
                and exists(select 1 from school_module_catalog cat
                    left join school_module_setting pref on pref.school_id=m.school_id and pref.module_key=cat.module_key
                    where cat.module_key='curriculum_objectives' and coalesce(pref.enabled,cat.default_enabled,false))
                and (select count(distinct rp.permission) from membership_role mr
                    join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
                    where mr.school_id=m.school_id and mr.subject=m.subject
                    and rp.permission in ('academics.read','curriculum_objectives.read')
                    and not exists(select 1 from school_module_catalog mod
                        left join school_module_setting pref on pref.school_id=m.school_id and pref.module_key=mod.module_key
                        where mod.module_key=split_part(rp.permission,'.',1)
                            and not coalesce(pref.enabled,mod.default_enabled)))=2)
            """).param("school",school).param("actor",actor).query(Boolean.class).single())
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }
}
