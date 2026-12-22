package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
class SchoolAcademicProgramsPublication {
    private static final String ROUTE="/api/v1/schools/{school}/website/pages/academic-programs/publication";
    private final AcademicProgramsPublicationService service;
    SchoolAcademicProgramsPublication(AcademicProgramsPublicationService service){this.service=service;}

    @GetMapping(ROUTE)
    ResponseEntity<ProgramsPublicationReview> review(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school){
        return privateBody(service.review(SchoolDirectory.subject(jwt),school));
    }

    @PutMapping(ROUTE+"/{action}")
    ResponseEntity<ProgramsPublicationReceipt> change(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @PathVariable String action,@RequestBody JsonNode body){
        if(!body.isObject()||body.size()!=2||!("publish".equals(action)||"withdraw".equals(action)))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return privateBody(service.change(SchoolDirectory.subject(jwt),school,"publish".equals(action),
            revision(body.get("expectedPublicationRevision"),0),revision(body.get("expectedDraftRevision"),1)));
    }

    @GetMapping("/api/v1/public/schools/{slug}/academic-programs")
    ResponseEntity<PublicAcademicPrograms> publicPage(@PathVariable String slug){
        return privateBody(service.publicPage(slug));
    }

    private static long revision(JsonNode field,long minimum){
        if(field==null||!field.isIntegralNumber()||!field.canConvertToLong()||field.longValue()<minimum||
            field.longValue()>9007199254740991L)throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return field.longValue();
    }

    private static <T> ResponseEntity<T> privateBody(T result){
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(result);
    }
}

record PublicAcademicPrograms(String slug,String title,java.util.List<AcademicProgramsBlock> blocks) {}
record ProgramsPublicationReview(long publicationRevision,Long publishedDraftRevision,Long draftRevision,
    AcademicProgramsBody draft,boolean canPublish,boolean canWithdraw) {}
record ProgramsPublicationReceipt(long publicationRevision,Long publishedDraftRevision) {}
record ProgramsPublicationDraft(long revision,UUID id,String authorSubject,String document) {}

@Service
class AcademicProgramsPublicationService {
    private static final String PUBLISH="website.pages.publish";
    private static final long MAX_REVISION=9007199254740991L;
    private final JdbcClient db;
    private final SchoolService schools;
    private final ObjectMapper json;
    AcademicProgramsPublicationService(JdbcClient db,SchoolService schools,ObjectMapper json){
        this.db=db;this.schools=schools;this.json=json;
    }

    @Transactional
    ProgramsPublicationReview review(String actor,UUID school){
        boolean publicBrand=open(actor,school);
        var current=pointer(school);
        var draft=latest(school);
        var view=new ProgramsPublicationReview(current.publicationRevision(),current.publishedDraftRevision(),
            draft==null?null:draft.revision(),draft==null?null:AcademicProgramsInput.stored(draft.document(),json),
            publicBrand&&canPublish(actor,current,draft),current.publishedDraftRevision()!=null);
        schools.require(actor,school,PUBLISH);
        return view;
    }

    @Transactional
    ProgramsPublicationReceipt change(String actor,UUID school,boolean publish,long expectedPointer,long expectedDraft){
        boolean publicBrand=open(actor,school);
        var current=pointer(school);
        if(current.publicationRevision()!=expectedPointer||expectedPointer==MAX_REVISION)throw conflict();
        Long next=null;
        UUID resource;
        if(publish){
            var draft=latest(school);
            if(draft==null||draft.revision()!=expectedDraft||!publicBrand||!canPublish(actor,current,draft))throw conflict();
            next=draft.revision();
            resource=draft.id();
        }else{
            if(!Long.valueOf(expectedDraft).equals(current.publishedDraftRevision()))throw conflict();
            resource=db.sql("select id from school_academic_programs_draft where school_id=:school and revision=:revision")
                .param("school",school).param("revision",expectedDraft).query(UUID.class).single();
        }
        schools.require(actor,school,PUBLISH);
        db.sql("""
            insert into school_academic_programs_publication(school_id,revision,draft_revision,id)
            values(:school,:revision,:draft,:id)
            """).param("school",school).param("revision",expectedPointer+1).param("draft",next,java.sql.Types.BIGINT)
            .param("id",UUID.randomUUID()).update();
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id) values(:id,:school,:actor,:action,:resource)
            """).param("id",UUID.randomUUID()).param("school",school).param("actor",actor).param("resource",resource)
            .param("action",publish?"website.academic-programs.published":"website.academic-programs.withdrawn").update();
        schools.require(actor,school,PUBLISH);
        return new ProgramsPublicationReceipt(expectedPointer+1,next);
    }

    @Transactional(readOnly=true)
    PublicAcademicPrograms publicPage(String slug){
        var school=db.sql("select id from school where slug=:slug and active and public_enabled").param("slug",slug)
            .query(UUID.class).optional().orElseThrow(AcademicProgramsPublicationService::notFound);
        schools.scope(school);
        var stored=db.sql("""
            select d.document::text from school s
            join school_module_catalog c on c.module_key='website'
            left join school_module_setting setting on setting.school_id=s.id and setting.module_key=c.module_key
            join lateral (select draft_revision from school_academic_programs_publication
                where school_id=s.id order by revision desc limit 1) p on true
            join school_academic_programs_draft d on d.school_id=s.id and d.revision=p.draft_revision
            where s.id=:school and s.slug=:slug and s.active and s.public_enabled and coalesce(setting.enabled,c.default_enabled)
            """).param("school",school).param("slug",slug).query(String.class).optional()
            .orElseThrow(AcademicProgramsPublicationService::notFound);
        var draft=AcademicProgramsInput.stored(stored,json);
        return new PublicAcademicPrograms(slug,draft.title(),draft.blocks());
    }

    private boolean open(String actor,UUID school){
        schools.scope(school);
        schools.require(actor,school,PUBLISH);
        db.sql("select 1 from (select pg_advisory_xact_lock_shared(hashtextextended(:key,0))) as role_lock")
            .param("key","roles:"+school).query(Integer.class).single();
        SchoolModuleService.lock(db,school,"website",true);
        AcademicProgramsDraftService.lock(db,school);
        var brand=db.sql("select public_enabled from school where id=:school and active for share")
            .param("school",school).query(Boolean.class).optional()
            .orElseThrow(()->new ResponseStatusException(HttpStatus.FORBIDDEN));
        schools.require(actor,school,PUBLISH);
        return brand;
    }

    private ProgramsPublicationReceipt pointer(UUID school){
        return db.sql("""
            select revision publication_revision,draft_revision published_draft_revision
            from school_academic_programs_publication where school_id=:school order by revision desc limit 1
            """).param("school",school).query(ProgramsPublicationReceipt.class).optional()
            .orElse(new ProgramsPublicationReceipt(0,null));
    }

    private ProgramsPublicationDraft latest(UUID school){
        return db.sql("""
            select revision,id,author_subject,document::text document from school_academic_programs_draft
            where school_id=:school order by revision desc limit 1
            """).param("school",school).query(ProgramsPublicationDraft.class).optional().orElse(null);
    }

    private static boolean canPublish(String actor,ProgramsPublicationReceipt current,ProgramsPublicationDraft draft){
        return draft!=null&&!actor.equals(draft.authorSubject())&&!Long.valueOf(draft.revision()).equals(current.publishedDraftRevision());
    }

    private static ResponseStatusException conflict(){return new ResponseStatusException(HttpStatus.CONFLICT);}
    private static ResponseStatusException notFound(){return new ResponseStatusException(HttpStatus.NOT_FOUND);}
}
