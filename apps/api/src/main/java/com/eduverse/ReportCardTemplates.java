package com.eduverse;

import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.util.HashSet;
import java.util.List;
import java.util.UUID;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/report-card-templates")
class ReportCardTemplates {
    private final ReportCardTemplateService templates;
    ReportCardTemplates(ReportCardTemplateService templates) { this.templates=templates; }

    @GetMapping
    ResponseEntity<List<ReportTemplateSummary>> list(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
            @RequestParam(defaultValue="50") @Min(1) @Max(100) int limit,@RequestParam(required=false) UUID after) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(templates.list(SchoolDirectory.subject(jwt),school,limit,after));
    }

    @GetMapping("/{id}")
    ResponseEntity<ReportTemplate> read(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID id) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(templates.get(SchoolDirectory.subject(jwt),school,id));
    }

    @PostMapping
    ResponseEntity<ReportTemplate> create(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@RequestBody @Valid NewReportTemplate input) {
        return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore())
            .body(templates.create(SchoolDirectory.subject(jwt),school,input));
    }
}

record ReportTemplateSection(@NotBlank @Pattern(regexp="EXAM_RESULTS|ATTENDANCE_SUMMARY|TEACHER_REMARKS|PRINCIPAL_REMARKS") String kind,
                             @NotBlank @Size(max=90) String heading) {}
record NewReportTemplate(@NotBlank @Pattern(regexp="^[a-z][a-z0-9-]{0,39}$") String key,
                         @NotBlank @Size(max=120) String label,
                         @NotNull @Min(0) @Max(9007199254740990L) Long expectedVersion,
                         @NotNull @Size(min=1,max=4) List<@NotNull @Valid ReportTemplateSection> sections) {}
record ReportTemplateSummary(UUID id,String key,String label,long version) {}
record ReportTemplate(UUID id,String key,String label,long version,List<ReportTemplateSection> sections) {}

@Service
class ReportCardTemplateService {
    private static final String CONFIGURE="reports.cards.template";
    private static final String DRAFT="reports.cards.draft";
    private final JdbcClient db;
    private final SchoolService schools;
    ReportCardTemplateService(JdbcClient db,SchoolService schools) { this.db=db; this.schools=schools; }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    List<ReportTemplateSummary> list(String actor,UUID school,int limit,UUID after) {
        scope(actor,school,false);
        var sql="""
            select t.id,t.template_key as key,t.label,t.version from report_card_template t
            where t.school_id=:school and not exists(select 1 from report_card_template newer
                where newer.school_id=t.school_id and newer.template_key=t.template_key and newer.version>t.version)
            """;
        var query=db.sql(sql+(after==null?"":" and t.id>:after")+" order by t.id limit :limit")
            .param("school",school).param("limit",limit);
        if(after!=null) query.param("after",after);
        var result=query.query(ReportTemplateSummary.class).list();
        authorize(actor,school,false);
        return result;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ReportTemplate get(String actor,UUID school,UUID id) {
        scope(actor,school,false);
        return exact(school,id,()->authorize(actor,school,false));
    }

    private ReportTemplate exact(UUID school,UUID id,Runnable current){
        var candidate=db.sql("select id,template_key as key,label,version from report_card_template where school_id=:school and id=:id")
            .param("school",school).param("id",id).query(ReportTemplateSummary.class).optional();
        // A relation wait can precede either a present or absent result.
        current.run();
        var template=candidate.orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND));
        var sections=db.sql("""
            select section_key as kind,heading from report_card_template_section
            where school_id=:school and template_id=:id order by position
            """).param("school",school).param("id",id).query(ReportTemplateSection.class).list();
        current.run();
        return new ReportTemplate(id,template.key(),template.label(),template.version(),sections);
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    ReportTemplate create(String actor,UUID school,NewReportTemplate input) {
        scope(actor,school,true);
        String label=plain(input.label());
        var seen=new HashSet<String>();
        var sections=input.sections().stream().map(section -> {
            if(!seen.add(section.kind())) throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
            return new ReportTemplateSection(section.kind(),plain(section.heading()));
        }).toList();
        db.sql("select 1 from (select pg_advisory_xact_lock(hashtextextended(:key,0))) as template_lock")
            .param("key","eduverse:report-template:"+school+":"+input.key()).query(Integer.class).single();
        schools.require(actor,school,CONFIGURE);
        long current=db.sql("""
            select coalesce(max(version),0) from report_card_template where school_id=:school and template_key=:key
            """).param("school",school).param("key",input.key()).query(Long.class).single();
        schools.require(actor,school,CONFIGURE);
        if(current!=input.expectedVersion()) throw new ResponseStatusException(HttpStatus.CONFLICT);
        UUID id=UUID.randomUUID();
        db.sql("""
            insert into report_card_template(school_id,id,template_key,label,version)
            values(:school,:id,:key,:label,:version)
            """).param("school",school).param("id",id).param("key",input.key()).param("label",label).param("version",current+1).update();
        schools.require(actor,school,CONFIGURE);
        int position=0;
        for(var section:sections) {
            db.sql("""
                insert into report_card_template_section(school_id,template_id,position,section_key,heading)
                values(:school,:id,:position,:kind,:heading)
                """).param("school",school).param("id",id).param("position",++position)
                .param("kind",section.kind()).param("heading",section.heading()).update();
            schools.require(actor,school,CONFIGURE);
        }
        db.sql("""
            insert into audit_event(id,school_id,actor_subject,action,resource_id)
            values(:audit,:school,:actor,'reports.cards.template.version-created',:id)
            """).param("audit",UUID.randomUUID()).param("school",school).param("actor",actor).param("id",id).update();
        schools.require(actor,school,CONFIGURE);
        // Header, ordered section rows and audit belong to one private
        // version creation. A current grant loss rolls all of them back.
        var recorded=exact(school,id,()->schools.require(actor,school,CONFIGURE));
        var expected=new ReportTemplate(id,input.key(),label,current+1,sections);
        if(!recorded.equals(expected))throw new ResponseStatusException(HttpStatus.CONFLICT);
        return recorded;
    }

    private static String plain(String input) {
        var cleaned=input.strip();
        if(cleaned.isBlank()||cleaned.codePoints().anyMatch(ch->Character.isISOControl(ch)||Character.getType(ch)==Character.FORMAT))
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return cleaned;
    }

    private void scope(String actor,UUID school,boolean write) {
        schools.scope(school);
        authorize(actor,school,write);
    }

    private void authorize(String actor,UUID school,boolean write) {
        if(write) schools.require(actor,school,CONFIGURE);
        else if(!schools.hasPermission(actor,school,CONFIGURE)&&!schools.hasPermission(actor,school,DRAFT))
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
    }
}
