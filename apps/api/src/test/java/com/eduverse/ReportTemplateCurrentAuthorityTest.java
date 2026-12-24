package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.autoconfigure.web.servlet.MockMvcPrint;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(ReportTemplateCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class ReportTemplateCurrentAuthorityTest {
    private static final String CONFIGURE="reports.cards.template",DRAFT="reports.cards.draft",
        AUTHOR="synthetic-template-author",READER="synthetic-template-reader",OTHER="synthetic-template-publisher";
    private static final UUID ORIGINAL=UUID.fromString("a1810000-0000-4000-8000-000000000001"),
        ABSENT=UUID.fromString("a1810000-0000-4000-8000-000000000002");
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID authorRole,UUID readerRole,String label){
        String path(){return "/api/v1/schools/"+school+"/report-card-templates";}
    }

    @Test void exactPrivateVersionAppendKeepsOldVersionAndExistingEitherReadGrant()throws Exception{
        var f=fixture("Synthetic original template");var peer=fixture("Synthetic peer template");
        var old=detailEnvelope(read(f,ORIGINAL,AUTHOR).andExpect(status().isOk()).andReturn().getResponse());
        assertThat(old.path("id").asText()).isEqualTo(ORIGINAL.toString());
        assertThat(old.path("label").asText()).isEqualTo(f.label());
        assertThat(old.path("version").longValue()).isEqualTo(1);
        assertThat(old.path("sections")).isEqualTo(json.readTree("[{\"kind\":\"TEACHER_REMARKS\",\"heading\":\"Synthetic previous heading\"}]"));
        assertThat(detailEnvelope(read(f,ORIGINAL,READER).andExpect(status().isOk()).andReturn().getResponse())).isEqualTo(old);
        read(f,ORIGINAL,OTHER).andExpect(status().isForbidden());
        list(f,OTHER).andExpect(status().isForbidden());
        create(f,READER,1).andExpect(status().isForbidden());
        var created=detailEnvelope(create(f,AUTHOR,1).andExpect(status().isCreated()).andReturn().getResponse());
        UUID id=UUID.fromString(created.path("id").asText());
        assertThat(id).isNotEqualTo(ORIGINAL);
        assertThat(id.toString()).isEqualTo(created.path("id").asText());
        assertThat(created.path("label").asText()).isEqualTo("Synthetic revised template");
        assertThat(created.path("version").longValue()).isEqualTo(2);
        assertThat(created.path("sections")).isEqualTo(json.readTree("""
            [{"kind":"ATTENDANCE_SUMMARY","heading":"Synthetic attendance heading"},
             {"kind":"TEACHER_REMARKS","heading":"Synthetic teacher heading"}]
            """));
        assertThat(detailEnvelope(read(f,id,AUTHOR).andExpect(status().isOk()).andReturn().getResponse())).isEqualTo(created);
        assertThat(detailEnvelope(read(f,id,READER).andExpect(status().isOk()).andReturn().getResponse())).isEqualTo(created);
        assertThat(detailEnvelope(read(f,ORIGINAL,READER).andExpect(status().isOk()).andReturn().getResponse())).isEqualTo(old);
        var summary=created.deepCopy();((com.fasterxml.jackson.databind.node.ObjectNode)summary).remove("sections");
        for(String actor:List.of(AUTHOR,READER)){
            var page=privateEnvelope(list(f,actor).andExpect(status().isOk()).andReturn().getResponse());
            assertThat(page.isArray()).isTrue();assertThat(page.size()).isOne();
            fields(page.get(0),"id","key","label","version");
            assertThat(page.get(0)).isEqualTo(summary);
        }
        create(f,AUTHOR,1).andExpect(status().isConflict());
        read(f,ABSENT,AUTHOR).andExpect(status().isNotFound());
        read(peer,id,AUTHOR).andExpect(status().isNotFound());
        try(var db=owner()){
            assertThat(count(db,"select count(*) from report_card_template where school_id=?",f.school())).isEqualTo(2);
            assertThat(count(db,"select count(*) from report_card_template_section where school_id=?",f.school())).isEqualTo(3);
            assertThat(count(db,"select count(*) from report_card_template_section where school_id=? and template_id=? and position=1 and section_key='ATTENDANCE_SUMMARY' and heading='Synthetic attendance heading'",f.school(),id)).isOne();
            assertThat(count(db,"select count(*) from report_card_template_section where school_id=? and template_id=? and position=2 and section_key='TEACHER_REMARKS' and heading='Synthetic teacher heading'",f.school(),id)).isOne();
            assertThat(count(db,"select count(*) from audit_event where school_id=? and actor_subject=? and resource_id=? and action='reports.cards.template.version-created'",f.school(),AUTHOR,id)).isOne();
            assertThat(count(db,"select count(*) from audit_event where school_id=?",f.school())).isOne();
        }
        originalRows(f);untouched(peer);
    }

    @Test void lostDraftOnlyReadGrantAtExactHeaderWaitHidesExistingAbsentAndList()throws Exception{
        for(String type:List.of("list","existing","absent")){
            var f=fixture("Synthetic original template");var peer=fixture("Synthetic peer template");
            try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                exec(blocker,"lock table report_card_template in access exclusive mode");
                var pending=pool.submit(()->(type.equals("list")?list(f,READER):
                    read(f,type.equals("existing")?ORIGINAL:ABSENT,READER)).andReturn().getResponse());
                try{
                    await(blocker,type.equals("list")?"%from report_card_template t%":"%from report_card_template where%",pending);
                    revoke(f,READER);
                }finally{blocker.rollback();}
                denied(pending.get(15,TimeUnit.SECONDS));
            }
            untouched(f);untouched(peer);
        }
    }

    @Test void lostConfigureReadGrantAtExistingOrderedSectionWaitHidesHeadings()throws Exception{
        var f=fixture("Synthetic original template");
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            exec(blocker,"lock table report_card_template_section in access exclusive mode");
            var pending=pool.submit(()->read(f,ORIGINAL,AUTHOR).andReturn().getResponse());
            try{await(blocker,"%from report_card_template_section%",pending);revoke(f,AUTHOR);}
            finally{blocker.rollback();}
            denied(pending.get(15,TimeUnit.SECONDS));
        }
        untouched(f);
        // The original alternate read permission remains independently valid.
        read(f,ORIGINAL,READER).andExpect(status().isOk());
    }

    @Test void lateConfigureLossAtVersionReadAndSectionInsertRollsBackWithoutDisclosure()throws Exception{
        for(boolean section:List.of(false,true)){
            var f=fixture("Synthetic original template");var peer=fixture("Synthetic peer template");
            try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                exec(blocker,section?"lock table report_card_template_section in access exclusive mode":"lock table report_card_template in access exclusive mode");
                var pending=pool.submit(()->create(f,AUTHOR,section?1:0).andReturn().getResponse());
                try{
                    await(blocker,section?"%insert into report_card_template_section%":"%select coalesce(max(version),0) from report_card_template%",pending);
                    revoke(f,AUTHOR);
                }finally{blocker.rollback();}
                denied(pending.get(15,TimeUnit.SECONDS));
            }
            untouched(f);untouched(peer);
        }
    }

    @Test void lateCurrentRoleMemberOrActiveSchoolLossAtAuditRollsBackWholeVersion()throws Exception{
        for(String loss:List.of("role","member","school")){
            var f=fixture("Synthetic original template");var peer=fixture("Synthetic peer template");
            try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->create(f,AUTHOR,1).andReturn().getResponse());
                try{
                    await(blocker,"%insert into audit_event%",pending);
                    if(loss.equals("role"))revoke(f,AUTHOR);
                    else try(var other=owner()){
                        if(loss.equals("member"))exec(other,"update school_membership set active=false where school_id=? and subject=?",f.school(),AUTHOR);
                        else exec(other,"update school set active=false where id=?",f.school());
                    }
                }finally{blocker.rollback();}
                denied(pending.get(15,TimeUnit.SECONDS));
            }
            untouched(f);untouched(peer);
        }
    }

    private ResultActions list(Fixture f,String actor)throws Exception{return mvc.perform(get(f.path()).with(jwt().jwt(j->j.subject(actor))));}
    private ResultActions read(Fixture f,UUID id,String actor)throws Exception{return mvc.perform(get(f.path()+"/"+id).with(jwt().jwt(j->j.subject(actor))));}
    private ResultActions create(Fixture f,String actor,long version)throws Exception{
        return mvc.perform(post(f.path()).with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON)
            .content("""
                {"key":"synthetic-template","label":" Synthetic revised template ","expectedVersion":%d,
                 "sections":[{"kind":"ATTENDANCE_SUMMARY","heading":" Synthetic attendance heading "},
                             {"kind":"TEACHER_REMARKS","heading":" Synthetic teacher heading "}]}
                """.formatted(version)));
    }
    private void denied(org.springframework.mock.web.MockHttpServletResponse response)throws Exception{
        assertThat(response.getStatus()).isEqualTo(403);
        String raw=response.getContentAsString();
        if(!raw.isBlank()){
            var problem=json.readTree(raw);assertThat(problem.isObject()).isTrue();
            if(problem.has("instance"))((com.fasterxml.jackson.databind.node.ObjectNode)problem).remove("instance");
            assertThat(problem.toString()).doesNotContain("Synthetic original template","Synthetic revised template","Synthetic previous heading","Synthetic attendance heading","Synthetic teacher heading","sections","version");
        }
    }
    private JsonNode detailEnvelope(org.springframework.mock.web.MockHttpServletResponse response)throws Exception{
        var value=privateEnvelope(response);fields(value,"id","key","label","version","sections");
        assertThat(value.path("id").isTextual()).isTrue();
        assertThat(value.path("key").asText()).isEqualTo("synthetic-template");
        assertThat(value.path("label").isTextual()).isTrue();assertThat(value.path("version").isIntegralNumber()).isTrue();
        assertThat(value.path("sections").isArray()).isTrue();
        for(var section:value.path("sections"))fields(section,"kind","heading");
        return value;
    }
    private static void fields(JsonNode value,String...names){
        assertThat(value.isObject()).isTrue();
        var found=new java.util.HashSet<String>();value.fieldNames().forEachRemaining(found::add);
        assertThat(found).containsExactlyInAnyOrder(names);
    }
    private JsonNode privateEnvelope(org.springframework.mock.web.MockHttpServletResponse response)throws Exception{
        assertThat(response.getHeaders("Content-Type")).hasSize(1);
        assertThat(response.getContentType()).matches("(?i)application/json(?:;\\s*charset=\\s*utf-8)?");
        var directives=response.getHeaders("Cache-Control").stream().flatMap(v->java.util.Arrays.stream(v.split(",",-1)))
            .map(v->v.trim().toLowerCase(java.util.Locale.ROOT)).toList();
        assertThat(directives).contains("no-store").doesNotHaveDuplicates().allMatch(java.util.Set.of("no-store","private","no-cache","max-age=0","must-revalidate")::contains);
        assertThat(response.getHeaders("Age")).isEmpty();assertThat(response.getHeaders("Content-Range")).isEmpty();assertThat(response.getHeaders("Content-Encoding")).isEmpty();
        byte[] bytes=response.getContentAsByteArray();assertThat(bytes.length).isBetween(1,48*1024);
        var lengths=response.getHeaders("Content-Length");assertThat(lengths.size()).isLessThanOrEqualTo(1);
        if(!lengths.isEmpty())assertThat(lengths.getFirst().trim()).isEqualTo(Integer.toString(bytes.length));
        return json.reader().with(com.fasterxml.jackson.core.JsonParser.Feature.STRICT_DUPLICATE_DETECTION)
            .with(com.fasterxml.jackson.databind.DeserializationFeature.FAIL_ON_TRAILING_TOKENS).readTree(bytes);
    }
    private static Fixture fixture(String label)throws Exception{
        UUID school=UUID.randomUUID();
        try(var db=owner()){
            db.setAutoCommit(false);
            exec(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic template school','#164E63','UTC','en-IN',false)",school,"synth-template-"+school);
            UUID author=grant(db,school,AUTHOR,CONFIGURE),reader=grant(db,school,READER,DRAFT);
            grant(db,school,OTHER,"reports.cards.publish");
            exec(db,"insert into report_card_template(school_id,id,template_key,label,version) values (?,?,'synthetic-template',?,1)",school,ORIGINAL,label);
            exec(db,"insert into report_card_template_section(school_id,template_id,position,section_key,heading) values (?,?,1,'TEACHER_REMARKS','Synthetic previous heading')",school,ORIGINAL);
            db.commit();return new Fixture(school,author,reader,label);
        }
    }
    private static UUID grant(Connection db,UUID school,String actor,String permission)throws Exception{
        UUID role=UUID.randomUUID();
        exec(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        exec(db,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        exec(db,"insert into membership_role values (?,?,?)",school,actor,role);
        exec(db,"insert into role_permission values (?,?,?)",school,role,permission);return role;
    }
    private static void revoke(Fixture f,String actor)throws Exception{
        try(var db=owner()){exec(db,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),actor.equals(AUTHOR)?f.authorRole():f.readerRole(),actor.equals(AUTHOR)?CONFIGURE:DRAFT);}
    }
    private static void originalRows(Fixture f)throws Exception{
        try(var db=owner()){
            assertThat(count(db,"select count(*) from report_card_template where school_id=? and id=? and template_key='synthetic-template' and label=? and version=1",f.school(),ORIGINAL,f.label())).isOne();
            assertThat(count(db,"select count(*) from report_card_template_section where school_id=? and template_id=? and position=1 and section_key='TEACHER_REMARKS' and heading='Synthetic previous heading'",f.school(),ORIGINAL)).isOne();
        }
    }
    private static void untouched(Fixture f)throws Exception{
        originalRows(f);
        try(var db=owner()){
            assertThat(count(db,"select count(*) from report_card_template where school_id=?",f.school())).isOne();
            assertThat(count(db,"select count(*) from report_card_template_section where school_id=?",f.school())).isOne();
            assertThat(count(db,"select count(*) from audit_event where school_id=?",f.school())).isZero();
        }
    }
    private static void await(Connection blocker,String query,Future<?> pending)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",pid,query)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected report template wait: "+query);
            Thread.sleep(25);exec(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection owner()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}}
    }
    private static void exec(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
}
