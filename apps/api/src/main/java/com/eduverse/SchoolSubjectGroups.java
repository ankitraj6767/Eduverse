package com.eduverse;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.JsonDeserializer;
import com.fasterxml.jackson.databind.annotation.JsonDeserialize;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import java.io.IOException;
import java.text.Normalizer;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Optional;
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
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/subject-groups")
class SchoolSubjectGroups {
    private final SubjectGroupService service;
    SchoolSubjectGroups(SubjectGroupService service){this.service=service;}

    @GetMapping
    ResponseEntity<List<SubjectGroupHeader>> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @RequestParam(required=false) String after,@RequestParam(defaultValue="30") @Min(1) @Max(100) int limit){
        return reply(HttpStatus.OK,service.list(SchoolDirectory.subject(jwt),school,year,after==null?null:code(after),limit));
    }
    @GetMapping("/{code}")
    ResponseEntity<SubjectGroupDetail> exact(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable String code){
        return reply(HttpStatus.OK,service.exact(SchoolDirectory.subject(jwt),school,year,code(code)));
    }
    @PostMapping(value="/{code}/creation-review",consumes=org.springframework.http.MediaType.APPLICATION_JSON_VALUE)
    ResponseEntity<SubjectGroupCreationReview> creationReview(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable UUID year,@PathVariable String code,@RequestBody SaveSubjectGroup input,HttpServletRequest request){
        if(request.getQueryString()!=null||!request.getParameterMap().isEmpty()||input.expectedRevision()!=0)
            return reply(HttpStatus.BAD_REQUEST,null);
        try{return reply(HttpStatus.OK,service.creationReview(SchoolDirectory.subject(jwt),school,year,code(code),input));}
        catch(ResponseStatusException denied){
            if(denied.getStatusCode().equals(HttpStatus.FORBIDDEN)||denied.getStatusCode().equals(HttpStatus.NOT_FOUND)||
                denied.getStatusCode().equals(HttpStatus.CONFLICT)||denied.getStatusCode().equals(HttpStatus.BAD_REQUEST))
                return ResponseEntity.status(denied.getStatusCode()).cacheControl(CacheControl.noStore()).build();
            throw denied;
        }
    }
    @PutMapping("/{code}")
    ResponseEntity<SubjectGroupHeader> save(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable String code,@RequestBody SaveSubjectGroup input){
        var result=service.save(SchoolDirectory.subject(jwt),school,year,code(code),input);
        return reply(result.created()?HttpStatus.CREATED:HttpStatus.OK,result.header());
    }
    @PostMapping("/{code}/retire")
    ResponseEntity<SubjectGroupHeader> retire(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,
        @PathVariable String code,@RequestBody RetireSubjectGroup input){
        return reply(HttpStatus.OK,service.retire(SchoolDirectory.subject(jwt),school,year,code(code),input.expectedRevision()));
    }
    private static String code(String value){
        if(!value.matches("[A-Z0-9][A-Z0-9_-]{0,23}"))throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return value;
    }
    private static <T> ResponseEntity<T> reply(HttpStatus code,T body){
        return ResponseEntity.status(code).cacheControl(CacheControl.noStore()).body(body);
    }
}

record SubjectGroupHeader(String code,String label,String state,long revision){}
record SubjectGroupCatalogSubject(UUID id,String code,String label){}
record SubjectGroupDetail(String code,String label,String state,long revision,List<SubjectGroupCatalogSubject> subjects){}
record SubjectGroupSave(boolean created,SubjectGroupHeader header){}
record SubjectGroupCreationReview(UUID schoolId,UUID yearId,String code,String label,long expectedRevision,
    List<SubjectGroupCatalogSubject> subjects,String observation){}
record StoredSubjectGroup(UUID id,String code,String state,long version,long revision){}
@JsonDeserialize(using=SaveSubjectGroup.Decode.class)
record SaveSubjectGroup(long expectedRevision,String label,List<UUID> subjectIds){
    static final class Decode extends JsonDeserializer<SaveSubjectGroup>{
        @Override public SaveSubjectGroup deserialize(JsonParser p,DeserializationContext c)throws IOException{
            if(p.currentToken()!=JsonToken.START_OBJECT)return SubjectGroupJson.bad(c);
            var seen=new HashSet<String>();
            long revision=-1;
            String label=null;
            List<UUID> subjects=null;
            while(p.nextToken()!=JsonToken.END_OBJECT){
                if(p.currentToken()!=JsonToken.FIELD_NAME||!seen.add(p.currentName()))return SubjectGroupJson.bad(c);
                var key=p.currentName();
                p.nextToken();
                switch(key){
                    case "expectedRevision" -> revision=SubjectGroupJson.revision(p,c,0);
                    case "label" -> label=SubjectGroupJson.label(p,c);
                    case "subjectIds" -> subjects=SubjectGroupJson.subjects(p,c);
                    default -> {return SubjectGroupJson.bad(c);}
                }
            }
            if(revision<0||label==null||subjects==null||p.nextToken()!=null)return SubjectGroupJson.bad(c);
            return new SaveSubjectGroup(revision,label,subjects);
        }
    }
}
@JsonDeserialize(using=RetireSubjectGroup.Decode.class)
record RetireSubjectGroup(long expectedRevision){
    static final class Decode extends JsonDeserializer<RetireSubjectGroup>{
        @Override public RetireSubjectGroup deserialize(JsonParser p,DeserializationContext c)throws IOException{
            if(p.currentToken()!=JsonToken.START_OBJECT||p.nextToken()!=JsonToken.FIELD_NAME||!"expectedRevision".equals(p.currentName()))
                return SubjectGroupJson.bad(c);
            p.nextToken();
            long revision=SubjectGroupJson.revision(p,c,1);
            if(p.nextToken()!=JsonToken.END_OBJECT||p.nextToken()!=null)return SubjectGroupJson.bad(c);
            return new RetireSubjectGroup(revision);
        }
    }
}
final class SubjectGroupJson {
    static final long MAX_EXPECTED=9007199254740990L;
    private SubjectGroupJson(){}
    static long revision(JsonParser p,DeserializationContext c,long min)throws IOException{
        if(p.currentToken()!=JsonToken.VALUE_NUMBER_INT)return bad(c);
        long n=p.getLongValue();
        if(n<min||n>MAX_EXPECTED)return bad(c);
        return n;
    }
    static String label(JsonParser p,DeserializationContext c)throws IOException{
        if(p.currentToken()!=JsonToken.VALUE_STRING||p.getTextLength()>256)return bad(c);
        String value=Normalizer.normalize(p.getText().strip(),Normalizer.Form.NFC);
        if(value.codePointCount(0,value.length())>80||!value.matches("[\\p{L}\\p{N}][\\p{L}\\p{M}\\p{N} .&()/'’+\\-]*")
            ||value.toLowerCase(java.util.Locale.ROOT).contains("www."))return bad(c);
        return value;
    }
    static List<UUID> subjects(JsonParser p,DeserializationContext c)throws IOException{
        if(p.currentToken()!=JsonToken.START_ARRAY)return bad(c);
        List<UUID> ids=new ArrayList<>();
        var seen=new HashSet<UUID>();
        while(p.nextToken()!=JsonToken.END_ARRAY){
            if(ids.size()>=16||p.currentToken()!=JsonToken.VALUE_STRING||p.getTextLength()!=36)return bad(c);
            var raw=p.getText();
            try{
                UUID id=UUID.fromString(raw);
                if(!id.toString().equalsIgnoreCase(raw)||!seen.add(id))return bad(c);
                ids.add(id);
            }catch(IllegalArgumentException invalid){return bad(c);}
        }
        if(ids.isEmpty())return bad(c);
        return List.copyOf(ids);
    }
    static <T> T bad(DeserializationContext c)throws IOException{
        return c.reportInputMismatch(SubjectGroupJson.class,"Invalid exact subject-group review fields");
    }
}

@Service
class SubjectGroupService {
    private static final String MOD="subject_groups", READ=MOD+".read", MANAGE=MOD+".manage";
    private static final String GROUP=" from school_subject_group where school_id=:school and year_id=:year and code=:code";
    private static final String HEADERS="""
        select g.code,v.label,g.state,g.revision
        from school_subject_group g join school_subject_group_version v using (school_id,year_id,code,version)
        where g.school_id=:school and g.year_id=:year
        """;
    private final JdbcClient db;
    private final SchoolService schools;
    SubjectGroupService(JdbcClient db,SchoolService schools){this.db=db;this.schools=schools;}

    @Transactional(readOnly=true)
    List<SubjectGroupHeader> list(String actor,UUID school,UUID year,String after,int limit){
        access(actor,school,year,false);
        var q=year(HEADERS+(after==null?"":" and g.code>:after")+" order by g.code limit :limit",school,year)
            .param("limit",limit);
        if(after!=null)q.param("after",after);
        var result=q.query(SubjectGroupHeader.class).list();
        require(actor,school,false);
        return result;
    }
    @Transactional(readOnly=true)
    SubjectGroupDetail exact(String actor,UUID school,UUID year,String code){
        access(actor,school,year,false);
        var group=stored(school,year,code,false).orElseThrow(SubjectGroupService::missing);
        var header=header(school,year,group);
        var subjects=members(school,year,group);
        require(actor,school,false);
        return new SubjectGroupDetail(header.code(),header.label(),header.state(),header.revision(),subjects);
    }
    /** Review only: no durable operation, reservation, grant or new group. */
    @Transactional(readOnly=true,isolation=Isolation.READ_COMMITTED)
    SubjectGroupCreationReview creationReview(String actor,UUID school,UUID year,String code,SaveSubjectGroup input){
        if(input.expectedRevision()!=0)throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        schools.scope(school);
        requireSave(actor,school);
        SchoolModuleService.lock(db,school,MOD,true);
        requireSave(actor,school);
        reviewYear(actor,school,year);
        // Same native code key, shared only for this read-only transaction.
        db.sql("select 1 from (select pg_advisory_xact_lock_shared(hashtextextended(:key,0))) as subject_group_code_review_lock")
            .param("key","eduverse:subject-group:"+school+":"+year+":"+code).query(Integer.class).single();
        requireSave(actor,school);
        reviewYear(actor,school,year);
        reviewUnused(actor,school,year,code);
        var subjects=reviewSubjects(actor,school,year,input.subjectIds());
        // Native subject labels and authority may change across real reads.
        // Even orphan version/member history is a conflict, never an
        // assertion that a code is reusable.
        reviewYear(actor,school,year);
        reviewUnused(actor,school,year,code);
        var current=reviewSubjects(actor,school,year,input.subjectIds());
        if(!subjects.equals(current))throw conflict();
        reviewYear(actor,school,year);
        reviewUnused(actor,school,year,code);
        requireSave(actor,school);
        return new SubjectGroupCreationReview(school,year,code,input.label(),0,List.copyOf(current),"UNUSED_AT_REVIEW");
    }
    private void reviewYear(String actor,UUID school,UUID year){
        boolean exists=year("select exists(select 1 from academic_year where school_id=:school and id=:year)",school,year)
            .query(Boolean.class).single();
        requireSave(actor,school);
        if(!exists)throw missing();
    }
    private void reviewUnused(String actor,UUID school,UUID year,String code){
        boolean unused=scope("""
            select not exists(select 1 from school_subject_group where school_id=:school and year_id=:year and code=:code)
               and not exists(select 1 from school_subject_group_version where school_id=:school and year_id=:year and code=:code)
               and not exists(select 1 from school_subject_group_member where school_id=:school and year_id=:year and code=:code)
            """,school,year,code).query(Boolean.class).single();
        requireSave(actor,school);
        if(!unused)throw conflict();
    }
    private List<SubjectGroupCatalogSubject> reviewSubjects(String actor,UUID school,UUID year,List<UUID> requested){
        var rows=year("select id,code,label from academic_subject where school_id=:school and year_id=:year and id in (:subjects)",school,year)
            .param("subjects",requested).query(SubjectGroupCatalogSubject.class).list();
        requireSave(actor,school);
        if(rows.size()!=requested.size())throw missing();
        var byId=rows.stream().collect(java.util.stream.Collectors.toMap(SubjectGroupCatalogSubject::id,java.util.function.Function.identity()));
        if(!byId.keySet().containsAll(requested))throw missing();
        return requested.stream().map(byId::get).toList();
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    SubjectGroupSave save(String actor,UUID school,UUID year,String code,SaveSubjectGroup input){
        schools.scope(school);
        requireSave(actor,school);
        SchoolModuleService.lock(db,school,MOD,true);
        requireSave(actor,school);
        boolean yearExists=year("select exists(select 1 from academic_year where school_id=:school and id=:year)",school,year)
            .query(Boolean.class).single();
        requireSave(actor,school);
        if(!yearExists)throw missing();
        lockCode(school,year,code);
        var prior=stored(school,year,code,true);
        requireSave(actor,school);
        if(prior.isEmpty()&&input.expectedRevision()!=0||prior.isPresent()
            &&(!prior.get().state().equals("ACTIVE")||prior.get().revision()!=input.expectedRevision()))throw conflict();
        // Do not look up submitted subject IDs for stale, absent-reviewed or retired groups.
        var count=year("select count(*) from academic_subject where school_id=:school and year_id=:year and id in (:subjects)",school,year)
            .param("subjects",input.subjectIds()).query(Long.class).single();
        requireSave(actor,school);
        if(count!=input.subjectIds().size())throw missing();

        if(prior.isPresent()){
            var current=prior.get();
            var currentHeader=header(school,year,current);
            var currentIds=members(school,year,current).stream().map(SubjectGroupCatalogSubject::id).toList();
            requireSave(actor,school);
            if(input.label().equals(currentHeader.label())&&input.subjectIds().equals(currentIds)){
                return new SubjectGroupSave(false,currentHeader);
            }
        }
        long next=input.expectedRevision()+1;
        var id=prior.map(StoredSubjectGroup::id).orElseGet(UUID::randomUUID);
        sealVersion(school,year,code,next,input);
        requireSave(actor,school);
        int changed=prior.isEmpty()?scope("""
            insert into school_subject_group(school_id,year_id,code,id,version,revision)
            values(:school,:year,:code,:id,:next,:next)
            """,school,year,code).param("id",id).param("next",next).update()
            :scope("""
            update school_subject_group set version=:next,revision=:next
             where school_id=:school and year_id=:year and code=:code and state='ACTIVE' and revision=:previous
            """,school,year,code).param("next",next).param("previous",input.expectedRevision()).update();
        requireSave(actor,school);
        if(changed!=1)throw conflict();
        audit(actor,school,id,prior.isEmpty()?"academic.subject-group.created":"academic.subject-group.updated");
        requireSave(actor,school);
        var readback=stored(school,year,code,false);
        requireSave(actor,school);
        if(readback.isEmpty())throw conflict();
        var exact=readback.get();
        var saved=header(school,year,exact);
        var savedIds=members(school,year,exact).stream().map(SubjectGroupCatalogSubject::id).toList();
        requireSave(actor,school);
        if(!exact.id().equals(id)||exact.version()!=next||
            !saved.equals(new SubjectGroupHeader(code,input.label(),"ACTIVE",next))||!savedIds.equals(input.subjectIds()))throw conflict();
        return new SubjectGroupSave(prior.isEmpty(),saved);
    }
    private void requireSave(String actor,UUID school){
        // All four existing configuration grants are effective in the same
        // current active membership/module snapshot. No lock is reacquired
        // after the exact code/group and version writes have been taken.
        boolean permitted=db.sql("""
            select count(distinct rp.permission)=4
            from school_membership m
            join school s on s.id=m.school_id and s.active
            join membership_role mr on mr.school_id=m.school_id and mr.subject=m.subject
            join role_permission rp on rp.school_id=mr.school_id and rp.role_id=mr.role_id
            where m.school_id=:school and m.subject=:actor and m.active
              and rp.permission in ('academics.read','subject_groups.read','academics.manage','subject_groups.manage')
              and not exists (
                select 1 from school_module_catalog module
                left join school_module_setting setting on setting.school_id=m.school_id and setting.module_key=module.module_key
                where module.module_key=split_part(rp.permission,'.',1) and not coalesce(setting.enabled,module.default_enabled))
            """).param("school",school).param("actor",actor).query(Boolean.class).single();
        if(!permitted)throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }

    @Transactional
    SubjectGroupHeader retire(String actor,UUID school,UUID year,String code,long expected){
        access(actor,school,year,true);
        lockCode(school,year,code);
        var old=stored(school,year,code,true).orElseThrow(SubjectGroupService::missing);
        require(actor,school,true);
        if(!old.state().equals("ACTIVE")||old.revision()!=expected)throw conflict();
        var header=header(school,year,old);
        int changed=scope("""
            update school_subject_group set state='RETIRED',revision=revision+1
            where school_id=:school and year_id=:year and code=:code and revision=:expected and state='ACTIVE'
            """,school,year,code).param("expected",expected).update();
        if(changed!=1)throw conflict();
        require(actor,school,true);
        audit(actor,school,old.id(),"academic.subject-group.retired");
        return new SubjectGroupHeader(code,header.label(),"RETIRED",expected+1);
    }
    private void sealVersion(UUID school,UUID year,String code,long next,SaveSubjectGroup input){
        scope("""
            insert into school_subject_group_version(school_id,year_id,code,version,label)
            values(:school,:year,:code,:version,:label)
            """,school,year,code).param("version",next).param("label",input.label()).update();
        var selected=String.join(",",input.subjectIds().stream().map(UUID::toString).toList());
        scope("""
            insert into school_subject_group_member(school_id,year_id,code,version,ordinal,subject_id)
            select :school,:year,:code,:version,idx,subject
            from unnest(cast(string_to_array(:selected,',') as uuid[])) with ordinality s(subject,idx)
            """,school,year,code).param("version",next).param("selected",selected).update();
    }
    private Optional<StoredSubjectGroup> stored(UUID school,UUID year,String code,boolean lock){
        return scope("select id,code,state,version,revision"+GROUP+(lock?" for update":""),school,year,code)
            .query(StoredSubjectGroup.class).optional();
    }
    private SubjectGroupHeader header(UUID school,UUID year,StoredSubjectGroup group){
        return scope("""
            select code,label,cast(:state as varchar) state,cast(:revision as bigint) revision
            from school_subject_group_version where school_id=:school and year_id=:year and code=:code and version=:version
            """,school,year,group.code()).param("state",group.state()).param("revision",group.revision()).param("version",group.version())
            .query(SubjectGroupHeader.class).single();
    }
    private List<SubjectGroupCatalogSubject> members(UUID school,UUID year,StoredSubjectGroup group){
        return scope("""
            select s.id,s.code,s.label from school_subject_group_member m
              join academic_subject s on s.school_id=m.school_id and s.year_id=m.year_id and s.id=m.subject_id
            where m.school_id=:school and m.year_id=:year and m.code=:code and m.version=:version order by m.ordinal
            """,school,year,group.code()).param("version",group.version()).query(SubjectGroupCatalogSubject.class).list();
    }
    private void access(String actor,UUID school,UUID year,boolean write){
        schools.scope(school);
        SchoolModuleService.lock(db,school,MOD,true);
        require(actor,school,write);
        if(!year("select exists(select 1 from academic_year where school_id=:school and id=:year)",school,year)
            .query(Boolean.class).single())throw missing();
        require(actor,school,write);
    }
    private void require(String actor,UUID school,boolean write){
        schools.require(actor,school,"academics.read");
        schools.require(actor,school,READ);
        if(write){schools.require(actor,school,"academics.manage");schools.require(actor,school,MANAGE);}
    }
    private void lockCode(UUID school,UUID year,String code){
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as subject_group_code_lock")
            .param("key","eduverse:subject-group:"+school+":"+year+":"+code).query(Integer.class).single();
    }
    private void audit(String actor,UUID school,UUID id,String action){
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id,occurred_at)
            values(:audit,:school,:actor,:action,:id,clock_timestamp())
            """).param("school",school).param("audit",UUID.randomUUID()).param("actor",actor)
            .param("id",id).param("action",action).update();
    }
    private JdbcClient.StatementSpec year(String sql,UUID school,UUID year){return db.sql(sql).param("school",school).param("year",year);}
    private JdbcClient.StatementSpec scope(String sql,UUID school,UUID year,String code){return year(sql,school,year).param("code",code);}
    private static ResponseStatusException missing(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
}
