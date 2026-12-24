package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.Executors;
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
@Import(SchoolLearningAppendAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class SchoolLearningAppendAuthorityTest {
    static final UUID YEAR=id(1),CLASS=id(2),SIBLING=id(3),SUBJECT=id(4),UNKNOWN=id(5),DRAFT=id(6),PUBLISHED=id(7),FULL=id(8);
    static final String MANAGER="synthetic-learning-append-manager",PEER="synthetic-learning-append-peer",
        TEACHER="synthetic-learning-append-teacher",READER="synthetic-learning-append-reader";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic learning append identities");};}}
    record Fixture(UUID school,UUID managerRole,UUID teacherRole,String manager){
        String path(UUID cls,UUID course){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+cls+"/learning-courses/"+course+"/lessons";}
    }

    @Test void existingOrderRevisionCapAndDraftOnlySemanticsRemain()throws Exception{
        var f=fixture(MANAGER);var peer=fixture(PEER);var peerBefore=stored(peer);
        var previous=readDraft(f,MANAGER);
        assertThat(previous.path("course").path("id").asText()).isEqualTo(DRAFT.toString());
        assertThat(previous.path("course").path("subjectId").asText()).isEqualTo(SUBJECT.toString());
        assertThat(previous.path("course").path("subjectLabel").asText()).isEqualTo("Synthetic science");
        assertThat(previous.path("course").path("title").asText()).isEqualTo("Synthetic course");
        assertThat(previous.path("course").path("summary").asText()).isEqualTo("Synthetic course summary");
        assertThat(previous.path("course").path("state").asText()).isEqualTo("DRAFT");
        assertThat(previous.path("course").path("revision").isIntegralNumber()).isTrue();
        assertThat(previous.path("course").path("revision").longValue()).isZero();
        assertThat(previous.path("lessons").size()).isZero();
        for(int revision=0;revision<2;revision++){
            String actor=revision==0?MANAGER:TEACHER;
            assertThat(readDraft(f,actor)).isEqualTo(previous);
            var response=append(f.path(CLASS,DRAFT),actor,revision).andExpect(status().isCreated())
                .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.position").value(revision+1))
                .andExpect(jsonPath("$.title").value("Synthetic private lesson"))
                .andExpect(jsonPath("$.body").value("Synthetic private content"))
                .andReturn().getResponse();
            // Native permits 18,000 UTF-16 body units plus 140 title units;
            // even six-byte JSON escaping per unit fits a 128 KiB lesson receipt.
            var receipt=privateEnvelope(response,128*1024);
            exactFields(receipt,"id","position","title","body");
            assertThat(receipt.path("id").isTextual()).isTrue();
            assertThat(receipt.path("position").isIntegralNumber()).isTrue();
            assertThat(receipt.path("position").intValue()).isEqualTo(revision+1);
            assertThat(receipt.path("title").isTextual()).isTrue();
            assertThat(receipt.path("title").asText()).isEqualTo("Synthetic private lesson");
            assertThat(receipt.path("body").isTextual()).isTrue();
            assertThat(receipt.path("body").asText()).isEqualTo("Synthetic private content");
            UUID lesson=UUID.fromString(receipt.path("id").asText());
            assertThat(lesson.toString()).isEqualTo(receipt.path("id").asText());
            for(var prior:previous.path("lessons"))assertThat(prior.path("id").asText()).isNotEqualTo(lesson.toString());
            var expected=previous.deepCopy();
            ((com.fasterxml.jackson.databind.node.ObjectNode)expected.path("course")).put("revision",revision+1);
            ((com.fasterxml.jackson.databind.node.ArrayNode)expected.path("lessons")).add(receipt);
            var fresh=readDraft(f,actor);
            assertThat(fresh).isEqualTo(expected);
            previous=fresh;
            try(var c=db()){
                assertThat(count(c,"select count(*) from learning_lesson where school_id=? and course_id=? and id=? and position=?",f.school(),DRAFT,lesson,revision+1)).isEqualTo(1);
                assertThat(count(c,"select revision from learning_course where school_id=? and id=?",f.school(),DRAFT)).isEqualTo(revision+1);
                assertThat(count(c,"select count(*) from audit_event where school_id=? and resource_id=? and target_resource_id=? and actor_subject=? and action='learning.lesson.created'",f.school(),lesson,DRAFT,actor)).isEqualTo(1);
            }
        }
        try(var c=db()){
            exec(c,"insert into learning_lesson(school_id,course_id,id,position,title,body) select ?,?,gen_random_uuid(),i,'Synthetic full lesson','Synthetic full content' from generate_series(1,200) i",f.school(),FULL);
        }
        var before=stored(f);
        append(f.path(CLASS,DRAFT),MANAGER,0).andExpect(status().isConflict());
        append(f.path(CLASS,PUBLISHED),MANAGER,1).andExpect(status().isConflict());
        append(f.path(CLASS,FULL),MANAGER,0).andExpect(status().isConflict());
        append(f.path(CLASS,UNKNOWN),MANAGER,0).andExpect(status().isNotFound());
        append(f.path(CLASS,DRAFT),READER,2).andExpect(status().isForbidden());
        append(f.path(SIBLING,DRAFT),TEACHER,2).andExpect(status().isForbidden());
        append(peer.path(CLASS,DRAFT),MANAGER,0).andExpect(status().isForbidden());
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void actualAuditWaitLateRoleMemberModuleAssignmentLossRollsBackLessonAndRevision()throws Exception{
        for(String failure:List.of("learning","academic","membership","module","assignment")){
            var f=fixture(MANAGER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
            String actor=failure.equals("assignment")?TEACHER:MANAGER;
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table audit_event in access exclusive mode");
                var pending=pool.submit(()->append(f.path(CLASS,DRAFT),actor,0).andReturn().getResponse());
                try{
                    await(observer,pid,"%insert into audit_event%",pending);
                    try(var c=db()){
                        switch(failure){
                            case "learning" -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission='learning.courses.manage'",f.school(),f.managerRole());
                            case "academic" -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission='academics.manage'",f.school(),f.managerRole());
                            case "membership" -> exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),actor);
                            case "module" -> exec(c,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='learning'",f.school());
                            case "assignment" -> exec(c,"delete from class_staff where school_id=? and year_id=? and class_id=? and subject=?",f.school(),YEAR,CLASS,actor);
                            default -> throw new AssertionError(failure);
                        }
                    }
                }finally{blocker.rollback();}
                assertDenied(pending.get(30,TimeUnit.SECONDS),f.path(CLASS,DRAFT));
            }
            assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void actualCourseRowWaitMustReproveManageBeforeStaleOrAppend()throws Exception{
        var f=fixture(MANAGER);var before=stored(f);
        try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"select id from learning_course where school_id=? and id=? for update",f.school(),DRAFT);
            var pending=pool.submit(()->append(f.path(CLASS,DRAFT),MANAGER,99).andReturn().getResponse());
            try{
                await(observer,pid,"%for update of c%",pending);
                try(var c=db()){exec(c,"delete from role_permission where school_id=? and role_id=? and permission='learning.courses.manage'",f.school(),f.managerRole());}
            }finally{blocker.rollback();}
            assertDenied(pending.get(30,TimeUnit.SECONDS),f.path(CLASS,DRAFT));
        }
        assertThat(stored(f)).isEqualTo(before);
    }

    @Test void initiallyAssignedReaderCannotUpgradeAndSurvivingAssignedManagerDoesNotRelockAfterAudit()throws Exception{
        var f=fixture(MANAGER);var before=stored(f);
        try(var c=db()){exec(c,"delete from role_permission where school_id=? and role_id=? and permission='learning.courses.manage'",f.school(),f.teacherRole());}
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:class-staff:"+f.school()+":"+YEAR+":"+CLASS+":"+TEACHER);
            try{
                var pending=pool.submit(()->append(f.path(CLASS,DRAFT),TEACHER,0).andReturn().getResponse());
                assertDenied(pending.get(10,TimeUnit.SECONDS),f.path(CLASS,DRAFT));
                try(var c=db()){exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'learning.courses.manage')",f.school(),f.teacherRole());}
            }finally{blocker.rollback();}
        }
        assertThat(stored(f)).isEqualTo(before);
        append(f.path(CLASS,DRAFT),TEACHER,0).andExpect(status().isCreated());
        try(var c=db()){exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",f.school(),YEAR,CLASS,MANAGER);}
        try(var blocker=db();var observer=db();var classBlocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);classBlocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table audit_event in access exclusive mode");
            var pending=pool.submit(()->append(f.path(CLASS,DRAFT),MANAGER,1).andReturn().getResponse());
            try{
                await(observer,pid,"%insert into audit_event%",pending);
                exec(classBlocker,"set local lock_timeout='5s'");
                exec(classBlocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:class-staff:"+f.school()+":"+YEAR+":"+CLASS+":"+MANAGER);
                try(var c=db()){exec(c,"delete from role_permission where school_id=? and role_id=? and permission='academics.manage'",f.school(),f.managerRole());}
                blocker.rollback();
                var response=pending.get(10,TimeUnit.SECONDS);
                assertThat(response.getStatus()).isEqualTo(201);
                assertThat(json.readTree(response.getContentAsString()).path("position").intValue()).isEqualTo(2);
            }finally{blocker.rollback();classBlocker.rollback();}
        }
        try(var c=db()){
            assertThat(count(c,"select revision from learning_course where school_id=? and id=?",f.school(),DRAFT)).isEqualTo(2);
            assertThat(count(c,"select count(*) from learning_lesson where school_id=? and course_id=?",f.school(),DRAFT)).isEqualTo(2);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='learning.lesson.created'",f.school())).isEqualTo(2);
        }
    }

    private com.fasterxml.jackson.databind.JsonNode readDraft(Fixture f,String actor)throws Exception{
        String path=f.path(CLASS,DRAFT);
        var response=mvc.perform(get(path.substring(0,path.length()-"/lessons".length())).with(jwt().jwt(j->j.subject(actor))))
            .andExpect(status().isOk()).andReturn().getResponse();
        // Existing bounded staff course detail clients permit 200 lessons.
        var result=privateEnvelope(response,24*1024*1024);
        exactFields(result,"course","lessons");
        exactFields(result.path("course"),"id","subjectId","subjectLabel","title","summary","state","revision");
        assertThat(result.path("lessons").isArray()).isTrue();
        for(var lesson:result.path("lessons"))exactFields(lesson,"id","position","title","body");
        return result;
    }
    private static void exactFields(com.fasterxml.jackson.databind.JsonNode value,String...names){
        assertThat(value.isObject()).isTrue();
        var fields=new java.util.HashSet<String>();value.fieldNames().forEachRemaining(fields::add);
        assertThat(fields).containsExactlyInAnyOrder(names);
    }
    private com.fasterxml.jackson.databind.JsonNode privateEnvelope(org.springframework.mock.web.MockHttpServletResponse response,int bound)throws Exception{
        assertThat(response.getHeaders("Content-Type")).hasSize(1);
        assertThat(response.getContentType()).matches("(?i)application/json(?:;\\s*charset=\\s*utf-8)?");
        var directives=response.getHeaders("Cache-Control").stream().flatMap(v->java.util.Arrays.stream(v.split(",",-1)))
            .map(v->v.trim().toLowerCase(java.util.Locale.ROOT)).toList();
        assertThat(directives).contains("no-store").doesNotHaveDuplicates().allMatch(java.util.Set.of("no-store","private","no-cache","max-age=0","must-revalidate")::contains);
        assertThat(response.getHeaders("Age")).isEmpty();
        assertThat(response.getHeaders("Content-Range")).isEmpty();
        assertThat(response.getHeaders("Content-Encoding")).isEmpty();
        byte[] bytes=response.getContentAsByteArray();
        assertThat(bytes.length).isBetween(1,bound);
        var lengths=response.getHeaders("Content-Length");
        assertThat(lengths.size()).isLessThanOrEqualTo(1);
        if(!lengths.isEmpty())assertThat(lengths.getFirst().trim()).isEqualTo(Integer.toString(bytes.length));
        return json.reader().with(com.fasterxml.jackson.core.JsonParser.Feature.STRICT_DUPLICATE_DETECTION)
            .with(com.fasterxml.jackson.databind.DeserializationFeature.FAIL_ON_TRAILING_TOKENS).readTree(bytes);
    }

    private void assertDenied(org.springframework.mock.web.MockHttpServletResponse response,String path)throws Exception{
        assertThat(response.getStatus()).isEqualTo(403);
        var raw=response.getContentAsString();
        if(!raw.isBlank()){
            var error=json.readTree(raw);
            assertThat(error.isObject()).isTrue();
            if(error.has("instance")){
                assertThat(error.path("instance").asText()).isEqualTo(path);
                ((com.fasterxml.jackson.databind.node.ObjectNode)error).remove("instance");
            }
            assertThat(error.toString()).doesNotContain("Synthetic private lesson","Synthetic private content","DRAFT",SUBJECT.toString());
        }
    }
    private ResultActions append(String path,String actor,long revision)throws Exception{
        return mvc.perform(post(path).with(jwt().jwt(j->j.subject(actor)))
            .contentType("application/json").content(json.writeValueAsString(Map.of(
                "expectedRevision",revision,"title","Synthetic private lesson","body","Synthetic private content"))));
    }
    private static void await(Connection observer,long blocker,String query,java.util.concurrent.Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",blocker,query)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected learning append wait: "+query);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic learning append','#164E63','UTC','en-IN',false)",school,"synth-learning-append-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'learning',true,1)",school);
            UUID mr=grant(c,school,manager,"academics.manage","academics.read","learning.courses.manage","learning.courses.read");
            UUID tr=grant(c,school,TEACHER,"learning.courses.manage","learning.courses.read");
            grant(c,school,READER,"academics.read","learning.courses.read");
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2032-01-01',date '2032-12-31')",school,YEAR);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic class','B')",school,YEAR,CLASS,school,YEAR,SIBLING);
            exec(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SCI','Synthetic science')",school,YEAR,SUBJECT);
            exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",school,YEAR,CLASS,TEACHER);
            for(UUID course:List.of(DRAFT,PUBLISHED,FULL)){
                String state=course.equals(PUBLISHED)?"PUBLISHED":"DRAFT";
                exec(c,"insert into learning_course(school_id,year_id,class_id,subject_id,id,title,summary,state,revision,published_at) values (?,?,?,?,?,'Synthetic course','Synthetic course summary',?,?,case when ?='DRAFT' then null else clock_timestamp() end)",school,YEAR,CLASS,SUBJECT,course,state,state.equals("DRAFT")?0:1,state);
            }
            c.commit();return new Fixture(school,mr,tr,manager);
        }
    }
    private static UUID grant(Connection c,UUID school,String actor,String...permissions)throws Exception{
        UUID role=UUID.randomUUID();
        exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        for(String permission:permissions)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
        return role;
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("learning_course","learning_lesson","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();out.add(r.getString(1));}
                }
            }return List.copyOf(out);
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static UUID id(int n){return UUID.fromString("a1670000-0000-4000-8000-%012d".formatted(n));}
}
