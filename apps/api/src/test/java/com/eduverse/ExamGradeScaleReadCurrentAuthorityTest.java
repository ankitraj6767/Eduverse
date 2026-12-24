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

/** Synthetic exact existing staff grade-scale reads; no version creation or grade calculation. */
@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(ExamGradeScaleReadCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
class ExamGradeScaleReadCurrentAuthorityTest {
    private static final UUID OLD=UUID.fromString("a7950000-0000-4000-8000-000000000001");
    private static final UUID LATEST=UUID.fromString("a7950000-0000-4000-8000-000000000002");
    private static final UUID MISSING=UUID.fromString("a7950000-0000-4000-8000-000000000003");
    private static final String ACTOR="synthetic-grade-read-manager", PEER="synthetic-grade-read-ungranted";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic grading read only");};}}
    record Fixture(UUID school,UUID role,String label){
        String root(){return "/api/v1/schools/"+school+"/exam-grading-scales";}
    }

    @Test void exactLatestPagingAndImmutableHistoricalDetailArePrivateAndTenantScoped()throws Exception {
        var f=fixture("Cedar");var peer=fixture("Willow");
        var before=snapshot(f);var peerBefore=snapshot(peer);
        var latest=wire(read(f.root()+"?limit=1",ACTOR));
        assertThat(latest.isArray()&&latest.size()==1).isTrue();
        fields(latest.get(0),"id","key","label","version");
        assertThat(latest.get(0)).isEqualTo(json.createObjectNode().put("id",LATEST.toString())
            .put("key","synthetic-manual").put("label","Cedar current scale").put("version",2));
        assertThat(wire(read(f.root()+"?limit=1&after="+LATEST,ACTOR)).isEmpty()).isTrue();
        var old=wire(read(f.root()+"/"+OLD,ACTOR));
        fields(old,"id","key","label","version","bands");
        assertThat(old.get("id").asText()).isEqualTo(OLD.toString());
        assertThat(old.get("label").asText()).isEqualTo("Cedar historical scale");
        assertThat(old.get("version").asInt()).isEqualTo(1);
        assertThat(old.get("bands").size()).isEqualTo(2);
        band(old.get("bands").get(0),"80","Cedar prior top");band(old.get("bands").get(1),"0","Cedar prior bottom");
        var current=wire(read(f.root()+"/"+LATEST,ACTOR));
        fields(current,"id","key","label","version","bands");
        assertThat(current.get("bands").size()).isEqualTo(2);
        band(current.get("bands").get(0),"72.25","Cedar current top");band(current.get("bands").get(1),"0","Cedar current bottom");
        denied(read(f.root()+"/"+MISSING,ACTOR),404);
        denied(read(f.root()+"/"+OLD,PEER),403);
        denied(read(f.root(),PEER),403);
        assertThat(wire(read(peer.root()+"/"+OLD,ACTOR)).get("label").asText()).isEqualTo("Willow historical scale");
        assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(peerBefore);
    }
    @Test void actualLatestRelationWaitReprovesAuthorityForHitAndEmptyPage()throws Exception{
        late("exam_grading_scale","select scale.id,scale.scale_key","grant","list");
        late("exam_grading_scale","select scale.id,scale.scale_key","member","empty");
    }
    @Test void actualExactVersionRelationWaitReprovesAuthorityForHitAndAbsence()throws Exception{
        late("exam_grading_scale","select id,scale_key as key,label,version","school","old");
        late("exam_grading_scale","select id,scale_key as key,label,version","grant","missing");
    }
    @Test void actualBandsRelationWaitReprovesAuthorityBeforeReturningPrivateOrderedBands()throws Exception{
        late("exam_grading_band","select minimum_percent,grade_label","member","old");
    }
    private void late(String table,String marker,String loss,String shape)throws Exception{
        var f=fixture("Primary");var peer=fixture("Peer");
        var before=snapshot(f);var peerBefore=snapshot(peer);
        String path=switch(shape){
            case "list" -> f.root();
            case "empty" -> f.root()+"?after="+LATEST;
            case "old" -> f.root()+"/"+OLD;
            case "missing" -> f.root()+"/"+MISSING;
            default -> throw new AssertionError("Unexpected read shape");
        };
        if(!Set.of("exam_grading_scale","exam_grading_band").contains(table))throw new AssertionError("Unexpected witness relation");
        try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);exec(blocker,"lock table "+table+" in access exclusive mode");
            var pending=pool.submit(()->read(path,ACTOR).andReturn());
            try{
                await(blocker,marker);
                try(var owner=db()){
                    exec(owner,"set lock_timeout='5s'");
                    if(loss.equals("grant"))exec(owner,"delete from role_permission where school_id=? and role_id=? and permission='exams.manage'",f.school(),f.role());
                    else if(loss.equals("member"))exec(owner,"update school_membership set active=false where school_id=? and subject=?",f.school(),ACTOR);
                    else exec(owner,"update school set active=false where id=?",f.school());
                }
            }finally{blocker.rollback();}
            assertDenied(pending.get(30,TimeUnit.SECONDS),403);
        }
        assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(peerBefore);
        try(var c=db()){
            if(loss.equals("grant"))exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'exams.manage')",f.school(),f.role());
            else if(loss.equals("member"))exec(c,"update school_membership set active=true where school_id=? and subject=?",f.school(),ACTOR);
            else exec(c,"update school set active=true where id=?",f.school());
        }
        if(shape.equals("missing"))denied(read(path,ACTOR),404);
        else wire(read(path,ACTOR));
        assertThat(snapshot(f)).isEqualTo(before);assertThat(snapshot(peer)).isEqualTo(peerBefore);
    }
    private ResultActions read(String path,String actor)throws Exception{
        // Supply the cursor separately so MockMvc decodes exactly as a real GET.
        int query=path.indexOf('?');
        var request=get(query<0?path:path.substring(0,query));
        if(query>=0)for(String pair:path.substring(query+1).split("&")){
            String[] parts=pair.split("=",2);request.param(parts[0],parts[1]);
        }
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private com.fasterxml.jackson.databind.JsonNode wire(ResultActions result)throws Exception{
        var response=result.andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON)).andReturn().getResponse();
        assertThat(response.getHeader("Content-Range")).isNull();
        assertThat(response.getContentAsByteArray().length).isBetween(1,65536);
        return json.reader().with(com.fasterxml.jackson.core.JsonParser.Feature.STRICT_DUPLICATE_DETECTION)
            .with(com.fasterxml.jackson.databind.DeserializationFeature.FAIL_ON_TRAILING_TOKENS).readTree(response.getContentAsByteArray());
    }
    private void denied(ResultActions result,int status)throws Exception{assertDenied(result.andReturn(),status);}
    private void assertDenied(org.springframework.test.web.servlet.MvcResult result,int status)throws Exception{
        var response=result.getResponse();assertThat(response.getStatus()).isEqualTo(status);
        assertThat(response.getHeader("Cache-Control")).isEqualTo("no-store");
        assertThat(MediaType.parseMediaType(response.getContentType()).isCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON)).isTrue();
        var problem=json.readTree(response.getContentAsByteArray());
        fields(problem,"type","title","status","instance");
        assertThat(problem.get("type").asText()).isEqualTo("about:blank");
        assertThat(problem.get("title").asText()).isEqualTo(status==403?"Forbidden":"Not Found");
        assertThat(problem.get("status").isIntegralNumber()&&problem.get("status").asInt()==status).isTrue();
        assertThat(problem.get("instance").asText()).isEqualTo(result.getRequest().getRequestURI());
    }
    private static void band(com.fasterxml.jackson.databind.JsonNode node,String threshold,String label){
        fields(node,"minimumPercent","gradeLabel");
        assertThat(node.get("minimumPercent").isNumber()).isTrue();
        assertThat(node.get("minimumPercent").decimalValue().compareTo(new java.math.BigDecimal(threshold))).isZero();
        assertThat(node.get("gradeLabel").asText()).isEqualTo(label);
    }
    private static void fields(com.fasterxml.jackson.databind.JsonNode node,String...expected){
        assertThat(node.isObject()).isTrue();
        var names=new HashSet<String>();node.fieldNames().forEachRemaining(names::add);
        assertThat(names).isEqualTo(Set.of(expected));
    }
    private static Fixture fixture(String label)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic grading read','#164E63','UTC','en-IN',false)",school,"synthetic-grade-read-"+school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,ACTOR,school,PEER);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic grading manager')",school,role);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,ACTOR,role);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'exams.manage')",school,role);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'exams',true,1)",school);
            exec(c,"insert into exam_grading_scale(school_id,id,scale_key,label,version) values (?,?,'synthetic-manual',?,1),(?,?,'synthetic-manual',?,2)",school,OLD,label+" historical scale",school,LATEST,label+" current scale");
            exec(c,"insert into exam_grading_band(school_id,scale_id,minimum_percent,grade_label) values (?,?,0,?),(?,?,80,?),(?,?,0,?),(?,?,72.25,?)",school,OLD,label+" prior bottom",school,OLD,label+" prior top",school,LATEST,label+" current bottom",school,LATEST,label+" current top");
            c.commit();return new Fixture(school,role,label);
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
            if(System.nanoTime()>=deadline)throw new AssertionError("No exact blocked grading-scale read");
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
