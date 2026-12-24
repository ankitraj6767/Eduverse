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
@AutoConfigureMockMvc
@Import(ManualExamCreationAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ManualExamCreationAuthorityTest {
    private static final UUID YEAR=id(1),TERM=id(2),CLASS=id(3),SUBJECT=id(4),ROLE=id(5);
    private static final String ACTOR="synthetic-manual-exam-author";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }
    @Test void exactPrivateDraftCreationAndReadbackWithOriginalConflictPolicy()throws Exception{
        UUID school=fixture(),peer=fixture();
        var response=create(school,TERM).andExpect(status().isCreated()).andReturn().getResponse();
        JsonNode saved=privateEnvelope(response);
        var fields=new java.util.HashSet<String>();saved.fieldNames().forEachRemaining(fields::add);
        assertThat(fields).containsExactlyInAnyOrder("id","yearId","termId","classId","subjectId","classLabel","section","subjectLabel","title","examOn","startsAt","endsAt","room","state","revision");
        UUID exam=UUID.fromString(saved.path("id").asText());
        assertThat(saved.path("yearId").asText()).isEqualTo(YEAR.toString());
        assertThat(saved.path("termId").asText()).isEqualTo(TERM.toString());
        assertThat(saved.path("classId").asText()).isEqualTo(CLASS.toString());
        assertThat(saved.path("subjectId").asText()).isEqualTo(SUBJECT.toString());
        assertThat(saved.path("classLabel").asText()).isEqualTo("Synthetic class");
        assertThat(saved.path("section").asText()).isEqualTo("A");
        assertThat(saved.path("subjectLabel").asText()).isEqualTo("Synthetic subject");
        assertThat(saved.path("title").asText()).isEqualTo("Synthetic exam");
        assertThat(saved.path("examOn").asText()).isEqualTo("2032-06-01");
        assertThat(saved.path("startsAt").asText()).isEqualTo("09:00");
        assertThat(saved.path("endsAt").asText()).isEqualTo("10:00");
        assertThat(saved.path("room").asText()).isEqualTo("Room A");
        assertThat(saved.path("state").asText()).isEqualTo("DRAFT");
        assertThat(saved.path("revision").asLong()).isZero();
        var read=mvc.perform(get(base(school)+"/"+exam).with(jwt().jwt(j->j.subject(ACTOR))))
            .andExpect(status().isOk()).andReturn().getResponse();
        assertThat(privateEnvelope(read)).isEqualTo(saved);
        create(school,TERM).andExpect(status().isConflict());
        mvc.perform(get(base(peer)+"/"+exam).with(jwt().jwt(j->j.subject(ACTOR)))).andExpect(status().isNotFound());
        try(var c=owner()){
            assertThat(count(c,"select count(*) from exam_session where school_id=? and id=? and state='DRAFT' and revision=0 and room_key='room a'",school,exam)).isOne();
            assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and actor_subject=? and action='exams.session.created'",school,exam,ACTOR)).isOne();
        }
        empty(peer);
    }
    @Test void initialDenialAndLateRevocationAtExistingClassAndRoomKeys()throws Exception{
        for(String resource:List.of("class:"+CLASS,"room:room a")){
            UUID school=fixture();
            try(var blocker=owner();var pool=Executors.newFixedThreadPool(2)){
                blocker.setAutoCommit(false);
                try{
                    count(blocker,"select 1 from (select pg_advisory_xact_lock(hashtextextended(?,0))) as held", "eduverse:exams:"+school+":2032-06-01:"+resource);
                    var waiting=pool.submit(()->create(school,TERM).andReturn().getResponse().getStatus());
                    await(blocker,"%exam_lock%",waiting);
                    revoke(school);
                    var denied=pool.submit(()->create(school,TERM).andReturn().getResponse().getStatus());
                    assertThat(denied.get(5,TimeUnit.SECONDS)).isEqualTo(403);
                    blocker.rollback();
                    assertThat(waiting.get(15,TimeUnit.SECONDS)).isEqualTo(403);
                }finally{blocker.rollback();}
            }
            empty(school);
        }
    }
    @Test void lateGrantLossWhileTermReadWouldReturnAbsentDeniesBeforeDisclosure()throws Exception{
        UUID school=fixture();
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"lock table academic_term in access exclusive mode");
            var waiting=pool.submit(()->create(school,id(9)).andReturn().getResponse().getStatus());
            try{await(blocker,"%from academic_term%",waiting);revoke(school);}
            finally{blocker.rollback();}
            assertThat(waiting.get(15,TimeUnit.SECONDS)).isEqualTo(403);
        }
        empty(school);
    }
    @Test void lateAuthorityLossAtAuditRollsBackCreatedDraft()throws Exception{
        UUID school=fixture(),peer=fixture();
        create(peer,TERM).andExpect(status().isCreated());
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"lock table audit_event in access exclusive mode");
            var waiting=pool.submit(()->create(school,TERM).andReturn().getResponse().getStatus());
            try{await(blocker,"%insert into audit_event%",waiting);revoke(school);}
            finally{blocker.rollback();}
            assertThat(waiting.get(15,TimeUnit.SECONDS)).isEqualTo(403);
        }
        empty(school);
        try(var c=owner()){
            assertThat(count(c,"select count(*) from exam_session where school_id=? and state='DRAFT' and revision=0",peer)).isOne();
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='exams.session.created'",peer)).isOne();
        }
    }
    private JsonNode privateEnvelope(org.springframework.mock.web.MockHttpServletResponse response)throws Exception{
        assertThat(response.getHeaders("Content-Type")).hasSize(1);
        assertThat(response.getContentType()).matches("(?i)application/json(?:;\\s*charset=\\s*utf-8)?");
        var directives=response.getHeaders("Cache-Control").stream().flatMap(v->java.util.Arrays.stream(v.split(",",-1)))
            .map(v->v.trim().toLowerCase(java.util.Locale.ROOT)).toList();
        assertThat(directives).contains("no-store").doesNotHaveDuplicates().allMatch(java.util.Set.of("no-store","private","no-cache","max-age=0","must-revalidate")::contains);
        assertThat(response.getHeaders("Age")).isEmpty();
        assertThat(response.getHeaders("Content-Range")).isEmpty();
        assertThat(response.getHeaders("Content-Encoding")).isEmpty();
        byte[] bytes=response.getContentAsByteArray();
        assertThat(bytes.length).isBetween(1,4096);
        var lengths=response.getHeaders("Content-Length");
        assertThat(lengths.size()).isLessThanOrEqualTo(1);
        if(!lengths.isEmpty())assertThat(lengths.getFirst().trim()).isEqualTo(Integer.toString(bytes.length));
        return json.reader().with(com.fasterxml.jackson.core.JsonParser.Feature.STRICT_DUPLICATE_DETECTION)
            .with(com.fasterxml.jackson.databind.DeserializationFeature.FAIL_ON_TRAILING_TOKENS).readTree(bytes);
    }
    private ResultActions create(UUID school,UUID term)throws Exception{
        String input=json.writeValueAsString(json.createObjectNode().put("yearId",YEAR.toString()).put("termId",term.toString())
            .put("classId",CLASS.toString()).put("subjectId",SUBJECT.toString()).put("title"," Synthetic exam ")
            .put("examOn","2032-06-01").put("startsAt","09:00").put("endsAt","10:00").put("room"," Room A "));
        return mvc.perform(post(base(school)).with(jwt().jwt(j->j.subject(ACTOR))).contentType(MediaType.APPLICATION_JSON).content(input));
    }
    private static String base(UUID school){return "/api/v1/schools/"+school+"/exam-sessions";}
    private static UUID fixture()throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=owner()){
            c.setAutoCommit(false);
            execute(c,"insert into school(id,slug,display_name,brand_color,timezone,locale) values (?,?,'Synthetic manual exam','#164E63','UTC','en-IN')",school,"synth-manual-exam-"+school);
            execute(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'exams',true,1),(?,'calendar',true,1)",school,school);
            execute(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2032-01-01',date '2032-12-31')",school,YEAR);
            execute(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',date '2032-01-01',date '2032-12-31')",school,YEAR,TERM);
            execute(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
            execute(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SYN','Synthetic subject')",school,YEAR,SUBJECT);
            execute(c,"insert into school_membership(school_id,subject) values (?,?)",school,ACTOR);
            execute(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager')",school,ROLE);
            execute(c,"insert into membership_role values (?,?,?)",school,ACTOR,ROLE);
            execute(c,"insert into role_permission values (?,?,'exams.manage')",school,ROLE);
            c.commit();
        }
        return school;
    }
    private static void revoke(UUID school)throws Exception{try(var c=owner()){execute(c,"delete from role_permission where school_id=? and role_id=? and permission='exams.manage'",school,ROLE);}}
    private static void empty(UUID school)throws Exception{try(var c=owner()){
        assertThat(count(c,"select count(*) from exam_session where school_id=?",school)).isZero();
        assertThat(count(c,"select count(*) from audit_event where school_id=? and action='exams.session.created'",school)).isZero();
    }}
    private static void await(Connection blocker,String query,Future<?> pending)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",pid,query)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected exact exam create wait: "+query);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection owner()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection db,String sql,Object...args)throws Exception{try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}}}
    private static void execute(Connection db,String sql,Object...args)throws Exception{try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}}
    private static UUID id(int n){return UUID.fromString("a173ca1e-0000-4000-8000-%012d".formatted(n));}
}
