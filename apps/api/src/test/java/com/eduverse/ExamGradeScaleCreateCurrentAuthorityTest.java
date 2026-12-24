package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.Set;
import java.util.List;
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
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

/** Synthetic manually supplied immutable grade-scale versions; no mark, exam or GPA policy. */
@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(ExamGradeScaleCreateCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
class ExamGradeScaleCreateCurrentAuthorityTest {
    private static final UUID OLD=UUID.fromString("a7940000-0000-4000-8000-000000000001");
    private static final String ACTOR="synthetic-grade-version-manager", PEER="synthetic-grade-version-reader";
    private static final String KEY="synthetic-manual";
    private static final String INPUT="{\"key\":\""+KEY+"\",\"label\":\" Reviewed scale \",\"expectedVersion\":1,\"bands\":[{\"minimumPercent\":0,\"gradeLabel\":\" Low \"},{\"minimumPercent\":72.25,\"gradeLabel\":\" High \"}]}";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic grading version creation only");};}}
    record Fixture(UUID school,UUID role){
        String root(){return "/api/v1/schools/"+school+"/exam-grading-scales";}
    }

    @Test void exactPrivateVersionAppendAndOrderedBandsPreserveHistoricalScaleAndPeer()throws Exception {
        var f=fixture();var peer=fixture();
        var peerBefore=snapshot(peer);
        var original=read(f,OLD);
        create(f,PEER,INPUT).andExpect(status().isForbidden());
        var created=wire(create(f,ACTOR,INPUT));
        fields(created,"id","key","label","version","bands");
        UUID id=UUID.fromString(created.get("id").asText());
        assertThat(id).isNotEqualTo(OLD);
        assertThat(created.get("version").isIntegralNumber()&&created.get("version").asLong()==2).isTrue();
        assertThat(created.get("key").asText()).isEqualTo(KEY);
        assertThat(created.get("label").asText()).isEqualTo("Reviewed scale");
        assertThat(created.get("bands").size()).isEqualTo(2);
        band(created.get("bands").get(0),"72.25","High");
        band(created.get("bands").get(1),"0","Low");
        var persisted=read(f,id);
        fields(persisted,"id","key","label","version","bands");
        for(String field:List.of("id","key","label","version"))assertThat(persisted.get(field)).isEqualTo(created.get(field));
        assertThat(persisted.get("bands").size()).isEqualTo(2);
        band(persisted.get("bands").get(0),"72.25","High");band(persisted.get("bands").get(1),"0","Low");
        assertThat(read(f,OLD)).isEqualTo(original);
        var saved=snapshot(f);
        create(f,ACTOR,INPUT).andExpect(status().isConflict());
        assertThat(snapshot(f)).isEqualTo(saved);assertThat(snapshot(peer)).isEqualTo(peerBefore);
        mvc.perform(get(peer.root()+"/"+id).with(jwt().jwt(j->j.subject(ACTOR)))).andExpect(status().isNotFound());
        try(var c=db()){
            assertThat(count(c,"select count(*) from exam_grading_scale where school_id=?",f.school())).isEqualTo(2);
            assertThat(count(c,"select count(*) from exam_grading_band where school_id=? and scale_id=?",f.school(),id)).isEqualTo(2);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and actor_subject=? and action='exams.grading-scale.version-created' and resource_id=? and target_subject is null and target_resource_id is null",f.school(),ACTOR,id)).isEqualTo(1);
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isEqualTo(1);
        }
    }

    @Test void actualAuditWaitRollsBackHeaderAllBandsAndAuditAfterCurrentAuthorityLoss()throws Exception {
        for(String lost:List.of("grant","member","school"))late("audit_event","insert into audit_event",lost);
    }
    @Test void actualVersionRelationWaitReprovesCurrentAuthorityBeforeConflictOrInsertion()throws Exception {
        late("exam_grading_scale","select coalesce(max(version),0)","grant");
    }
    @Test void actualBandRelationWaitRollsBackHeaderAndAuditAfterCurrentAuthorityLoss()throws Exception {
        late("exam_grading_band","insert into exam_grading_band","member");
    }

    private void late(String table,String marker,String lost)throws Exception {
        var f=fixture();var peer=fixture();
        var before=snapshot(f);var peerBefore=snapshot(peer);
        if(!Set.of("audit_event","exam_grading_scale","exam_grading_band").contains(table))throw new AssertionError("Unexpected witness relation");
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);exec(blocker,"lock table "+table+" in access exclusive mode");
            var pending=pool.submit(()->create(f,ACTOR,INPUT).andReturn().getResponse());
            try{
                await(blocker,marker);
                try(var owner=db()){
                    exec(owner,"set lock_timeout='5s'");
                    if(lost.equals("grant"))exec(owner,"delete from role_permission where school_id=? and role_id=? and permission='exams.manage'",f.school(),f.role());
                    else if(lost.equals("member"))exec(owner,"update school_membership set active=false where school_id=? and subject=?",f.school(),ACTOR);
                    else exec(owner,"update school set active=false where id=?",f.school());
                }
            }finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS).getStatus()).isEqualTo(403);
        }
        assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(peerBefore);
        try(var c=db()){
            assertThat(count(c,"select count(*) from exam_grading_scale where school_id=? and version=2",f.school())).isZero();
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isZero();
            if(lost.equals("grant"))exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'exams.manage')",f.school(),f.role());
            else if(lost.equals("member"))exec(c,"update school_membership set active=true where school_id=? and subject=?",f.school(),ACTOR);
            else exec(c,"update school set active=true where id=?",f.school());
        }
        fields(wire(create(f,ACTOR,INPUT)),"id","key","label","version","bands");
        assertThat(snapshot(peer)).isEqualTo(peerBefore);
    }
    private ResultActions create(Fixture f,String actor,String input)throws Exception{
        return mvc.perform(post(f.root()).with(jwt().jwt(j->j.subject(actor))).contentType(MediaType.APPLICATION_JSON).content(input));
    }
    // Existing exact historical GET is unchanged by this writer-only work.
    private com.fasterxml.jackson.databind.JsonNode read(Fixture f,UUID id)throws Exception{
        return json.readTree(mvc.perform(get(f.root()+"/"+id).with(jwt().jwt(j->j.subject(ACTOR))))
            .andExpect(status().isOk()).andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON))
            .andReturn().getResponse().getContentAsByteArray());
    }
    private com.fasterxml.jackson.databind.JsonNode wire(ResultActions result)throws Exception{
        var response=result.andExpect(status().isCreated()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON)).andReturn().getResponse();
        assertThat(response.getHeader("Content-Range")).isNull();
        assertThat(response.getContentAsByteArray().length).isBetween(1,8192);
        return json.reader().with(com.fasterxml.jackson.core.JsonParser.Feature.STRICT_DUPLICATE_DETECTION)
            .with(com.fasterxml.jackson.databind.DeserializationFeature.FAIL_ON_TRAILING_TOKENS).readTree(response.getContentAsByteArray());
    }
    private static void band(com.fasterxml.jackson.databind.JsonNode node,String minimum,String label){
        fields(node,"minimumPercent","gradeLabel");
        assertThat(node.get("minimumPercent").isNumber()).isTrue();
        assertThat(node.get("minimumPercent").decimalValue().compareTo(new java.math.BigDecimal(minimum))).isZero();
        assertThat(node.get("gradeLabel").asText()).isEqualTo(label);
    }
    private static void fields(com.fasterxml.jackson.databind.JsonNode node,String...expected){
        assertThat(node.isObject()).isTrue();
        var names=new HashSet<String>();node.fieldNames().forEachRemaining(names::add);
        assertThat(names).isEqualTo(Set.of(expected));
    }
    private static Fixture fixture()throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic grading version','#164E63','UTC','en-IN',false)",school,"synthetic-grade-version-"+school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,ACTOR,school,PEER);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic grading manager')",school,role);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,ACTOR,role);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'exams.manage')",school,role);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'exams',true,1)",school);
            exec(c,"insert into exam_grading_scale(school_id,id,scale_key,label,version) values (?,?,?,'Historical scale',1)",school,OLD,KEY);
            exec(c,"insert into exam_grading_band(school_id,scale_id,minimum_percent,grade_label) values (?,?,0,'Prior bottom'),(?,?,80,'Prior top')",school,OLD,school,OLD);
            c.commit();return new Fixture(school,role);
        }
    }
    private static List<String> snapshot(Fixture f)throws Exception{
        try(var c=db()){
            List<String> result=new ArrayList<>();
            for(String table:List.of("exam_grading_scale","exam_grading_band","exam_mark_policy","audit_event","student","student_placement","membership_role")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());
                    try(var rows=p.executeQuery()){rows.next();result.add(rows.getString(1));}
                }
            }
            return List.copyOf(result);
        }
    }
    private static void await(Connection blocker,String marker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and usename='edu_app' and datname=current_database() and wait_event_type='Lock' and query ilike ?",pid,"%"+marker+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No exact blocked grading-scale creation");
            Thread.sleep(25);exec(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}}
    }
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
}
