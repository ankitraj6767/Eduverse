package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.io.ByteArrayOutputStream;
import java.io.DataOutputStream;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.HexFormat;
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
@Import(AcademicRolloverCohortCurrentAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class AcademicRolloverCohortCurrentAuthorityTest {
    private static final UUID SOURCE=id(1),SOURCE_CLASS=id(2),EMPTY_CLASS=id(3),TARGET=id(4),TARGET_CLASS=id(5),OTHER_TARGET=id(6),
        TIED=id(7),TIED_CLASS=id(8),A=id(11),B=id(12),ABSENT=id(13);
    private static final String PLANNER="synthetic-cohort-current-planner",PEER="synthetic-cohort-current-peer",
        SOURCE_LABEL="Synthetic café year",TARGET_LABEL="Synthetic next year",SOURCE_CLASS_LABEL="Synthetic source class",
        TARGET_CLASS_LABEL="Synthetic target class";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID role,String actor){
        String route(UUID sourceClass){return "/api/v1/schools/"+school+"/academic-years/"+SOURCE+"/classes/"+sourceClass+"/rollover-preview";}
        String exact(UUID student){return route(SOURCE_CLASS)+"/students/"+student;}
    }

    @Test void unchangedFingerprintBytesReasonPriorityTiedYearAndEmptyCohortRemainPrivateAndReadOnly()throws Exception{
        var f=fixture(PLANNER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
        var summary=json.readTree(read(f.route(SOURCE_CLASS),PLANNER,TARGET,TARGET_CLASS,null,null)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.policy").value("manual-next-year-v1")).andExpect(jsonPath("$.targetIsNextYear").value(true))
            .andExpect(jsonPath("$.counts.total").value(2)).andExpect(jsonPath("$.counts.readyNewPlacement").value(1))
            .andExpect(jsonPath("$.counts.targetClassConflict").value(1)).andReturn().getResponse().getContentAsString());
        assertThat(summary.path("snapshot").asText()).isEqualTo(expectedFingerprint(f));
        assertThat(summary.toString()).doesNotContain(A.toString(),B.toString(),"studentId","Synthetic learner");
        String snapshot=summary.path("snapshot").asText(),day=summary.path("schoolToday").asText();
        read(f.exact(A),PLANNER,TARGET,TARGET_CLASS,snapshot,day).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(3))
            .andExpect(jsonPath("$.reason").value("READY_NEW_PLACEMENT"))
            .andExpect(jsonPath("$.canUseManualPromotion").value(true)).andExpect(jsonPath("$.snapshot").value(snapshot));
        read(f.exact(B),PLANNER,TARGET,TARGET_CLASS,snapshot,day).andExpect(status().isOk())
            .andExpect(jsonPath("$.reason").value("TARGET_CLASS_CONFLICT")).andExpect(jsonPath("$.canUseManualPromotion").value(false));
        read(f.route(SOURCE_CLASS),PLANNER,TIED,TIED_CLASS,null,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.targetIsNextYear").value(true)).andExpect(jsonPath("$.counts.readyNewPlacement").value(2));
        read(f.route(EMPTY_CLASS),PLANNER,TARGET,TARGET_CLASS,null,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.counts.total").value(0));
        read(f.exact(ABSENT),PLANNER,TARGET,TARGET_CLASS,null,null).andExpect(status().isNotFound());
        read(f.route(ABSENT),PLANNER,TARGET,TARGET_CLASS,null,null).andExpect(status().isNotFound());
        read(peer.route(SOURCE_CLASS),PLANNER,TARGET,TARGET_CLASS,null,null).andExpect(status().isForbidden());
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void actualPlacementRelationWaitDeniesWholeCohortAndExactReasonAfterCurrentAuthorityLoss()throws Exception{
        for(String route:List.of("summary","exact","missing"))
            for(String loss:List.of("preview","manage","students","module","member")){
                var f=fixture(PLANNER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
                String path=switch(route){
                    case "summary"->f.route(SOURCE_CLASS);
                    case "exact"->f.exact(A);
                    default->f.route(ABSENT);
                };
                try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                    blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                    exec(blocker,"lock table student_placement in access exclusive mode");
                    var pending=pool.submit(()->read(path,PLANNER,TARGET,TARGET_CLASS,null,null).andReturn().getResponse());
                    try{await(observer,pid,"%with authority as materialized (%count(distinct rp.permission)%",pending);lose(blocker,f,loss);blocker.commit();}
                    finally{blocker.rollback();}
                    var response=pending.get(30,TimeUnit.SECONDS);
                    assertThat(response.getStatus()).as(route+" "+loss).isEqualTo(403);
                    assertThat(json.readTree(response.getContentAsString())).isEqualTo(json.createObjectNode()
                        .put("type","about:blank").put("title","Forbidden").put("status",403).put("instance",path));
                }
                assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
            }
    }

    @Test void currentPromotionAfterActualRelationWaitChangesSummaryAndRejectsPriorExactFingerprint()throws Exception{
        for(boolean exact:List.of(false,true)){
            var f=fixture(PLANNER);var peer=fixture(PEER);var protectedBefore=protectedRows(f);var peerBefore=stored(peer);
            var before=json.readTree(read(f.route(SOURCE_CLASS),PLANNER,TARGET,TARGET_CLASS,null,null).andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString());
            String fingerprint=before.path("snapshot").asText(),day=before.path("schoolToday").asText();
            var path=exact?f.exact(A):f.route(SOURCE_CLASS);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table student_placement in access exclusive mode");
                var pending=pool.submit(()->read(path,PLANNER,TARGET,TARGET_CLASS,exact?fingerprint:null,exact?day:null).andReturn().getResponse());
                try{await(observer,pid,"%with authority as materialized (%count(distinct rp.permission)%",pending);
                    // One deliberate synthetic owner transaction changes only
                    // the exact successor tuple and its corresponding promotion.
                    exec(blocker,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",f.school(),TARGET,A,TARGET_CLASS);
                    exec(blocker,"insert into student_promotion(school_id,student_id,source_year_id,target_year_id,target_class_id) values (?,?,?,?,?)",f.school(),A,SOURCE,TARGET,TARGET_CLASS);
                    blocker.commit();
                }finally{blocker.rollback();}
                var response=pending.get(30,TimeUnit.SECONDS);
                if(exact)assertThat(response.getStatus()).isEqualTo(409);
                else{
                    assertThat(response.getStatus()).isEqualTo(200);
                    var row=json.readTree(response.getContentAsString());
                    assertThat(row.path("counts").path("alreadyPromoted").asInt()).isOne();
                    assertThat(row.path("counts").path("readyNewPlacement").asInt()).isZero();
                    assertThat(row.path("snapshot").asText()).isNotEqualTo(fingerprint);
                }
            }
            read(f.exact(A),PLANNER,TARGET,TARGET_CLASS,null,null).andExpect(status().isOk())
                .andExpect(jsonPath("$.reason").value("ALREADY_PROMOTED"));
            try(var c=db()){
                assertThat(count(c,"select count(*) from student_placement where school_id=? and year_id=? and student_id=? and class_id=?",f.school(),SOURCE,A,SOURCE_CLASS)).isOne();
                assertThat(count(c,"select count(*) from student_placement where school_id=? and year_id=? and student_id=? and class_id=?",f.school(),TARGET,A,TARGET_CLASS)).isOne();
                assertThat(count(c,"select count(*) from student_promotion where school_id=?",f.school())).isOne();
            }
            assertThat(protectedRows(f)).isEqualTo(protectedBefore);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    @Test void currentSchoolDayAfterActualRelationWaitKeepsSnapshotHashButRejectsOldPairedDay()throws Exception{
        var f=fixture(PLANNER);var peer=fixture(PEER);var before=stored(f);var peerBefore=stored(peer);
        String earlier="Pacific/Honolulu",later="Pacific/Kiritimati";
        try(var c=db()){
            if(count(c,"select case when extract(hour from clock_timestamp() at time zone 'Pacific/Honolulu')=23 then 1 else 0 end")==1){
                earlier="Pacific/Pago_Pago";later="Pacific/Apia";
            }
            exec(c,"update school set timezone=? where id=?",earlier,f.school());
        }
        var prior=json.readTree(read(f.route(SOURCE_CLASS),PLANNER,TARGET,TARGET_CLASS,null,null).andExpect(status().isOk())
            .andReturn().getResponse().getContentAsString());
        String snapshot=prior.path("snapshot").asText(),day=prior.path("schoolToday").asText();
        try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            exec(blocker,"lock table student_placement in access exclusive mode");
            var pending=pool.submit(()->read(f.exact(A),PLANNER,TARGET,TARGET_CLASS,snapshot,day).andReturn().getResponse().getStatus());
            try{await(observer,pid,"%with authority as materialized (%count(distinct rp.permission)%",pending);exec(blocker,"update school set timezone=? where id=?",later,f.school());blocker.commit();}
            finally{blocker.rollback();}
            assertThat(pending.get(30,TimeUnit.SECONDS)).isEqualTo(409);
        }
        var newDay=LocalDate.parse(day).plusDays(1).toString();
        read(f.route(SOURCE_CLASS),PLANNER,TARGET,TARGET_CLASS,null,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.schoolToday").value(newDay)).andExpect(jsonPath("$.snapshot").value(snapshot));
        read(f.exact(A),PLANNER,TARGET,TARGET_CLASS,snapshot,newDay).andExpect(status().isOk())
            .andExpect(jsonPath("$.reason").value("READY_NEW_PLACEMENT"));
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    private ResultActions read(String path,String actor,UUID year,UUID clazz,String snapshot,String day)throws Exception{
        var request=get(path).with(jwt().jwt(j->j.subject(actor))).queryParam("targetYearId",year.toString()).queryParam("targetClassId",clazz.toString());
        if(snapshot!=null)request.queryParam("expectedSnapshot",snapshot);
        if(day!=null)request.queryParam("expectedSchoolDay",day);
        return mvc.perform(request);
    }
    private static String expectedFingerprint(Fixture f)throws Exception{
        var bytes=new ByteArrayOutputStream();
        try(var out=new DataOutputStream(bytes)){
            for(String value:List.of("manual-next-year-v1",f.school().toString(),SOURCE.toString(),SOURCE_CLASS.toString(),TARGET.toString(),TARGET_CLASS.toString(),
                "2020-01-01","2020-12-31",SOURCE_LABEL,SOURCE_CLASS_LABEL,"A",
                "2021-01-01","2021-12-31",TARGET_LABEL,TARGET_CLASS_LABEL,"B","true",
                A.toString(),"READY_NEW_PLACEMENT",B.toString(),"TARGET_CLASS_CONFLICT")){
                byte[] part=value.getBytes(StandardCharsets.UTF_8);out.writeInt(part.length);out.write(part);
            }
        }
        return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(bytes.toByteArray()));
    }
    private static void lose(Connection c,Fixture f,String loss)throws Exception{
        switch(loss){
            case "preview","manage","students"->exec(c,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),
                switch(loss){case "preview"->"academic_rollover.preview";case "manage"->"academics.manage";default->"students.read";});
            case "member"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),f.actor());
            case "module"->exec(c,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='academic_rollover'",f.school());
            default->throw new AssertionError(loss);
        }
    }
    private static Fixture fixture(String actor)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic cohort','#164E63','UTC','en-IN',false)",school,"synth-cohort-current-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'academic_rollover',true,1)",school);
            exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,"Synthetic cohort planner");
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
            for(String grant:List.of("academic_rollover.preview","academics.manage","students.read"))
                exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,grant);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,?,date '2020-01-01',date '2020-12-31'),(?,?,?,date '2021-01-01',date '2021-12-31'),(?,?,'Synthetic tied target',date '2021-01-01',date '2021-11-30')",school,SOURCE,SOURCE_LABEL,school,TARGET,TARGET_LABEL,school,TIED);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,?,'A'),(?,?,?,'Empty class','A'),(?,?,?,?,'B'),(?,?,?,'Other target','C'),(?,?,?,'Tied class','D')",school,SOURCE,SOURCE_CLASS,SOURCE_CLASS_LABEL,school,SOURCE,EMPTY_CLASS,school,TARGET,TARGET_CLASS,TARGET_CLASS_LABEL,school,TARGET,OTHER_TARGET,school,TIED,TIED_CLASS);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'COHORT-A','Synthetic learner A'),(?,?,'COHORT-B','Synthetic learner B')",school,A,school,B);
            exec(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?),(?,?,?,?),(?,?,?,?)",school,SOURCE,A,SOURCE_CLASS,school,SOURCE,B,SOURCE_CLASS,school,TARGET,B,OTHER_TARGET);
            c.commit();return new Fixture(school,role,actor);
        }
    }
    private static List<String> stored(Fixture f)throws Exception{return digest(f,List.of("student","student_placement","student_promotion","academic_class","academic_year","audit_event"));}
    private static List<String> protectedRows(Fixture f)throws Exception{return digest(f,List.of("student","academic_class","academic_year","audit_event"));}
    private static List<String> digest(Fixture f,List<String> tables)throws Exception{
        try(var c=db()){
            var out=new ArrayList<String>();
            for(String table:tables){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var result=p.executeQuery()){result.next();out.add(result.getString(1));}
                }
            }
            return List.copyOf(out);
        }
    }
    private static void await(Connection observer,long blocker,String marker,Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected cohort preview wait: "+marker);
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var result=p.executeQuery()){result.next();return result.getLong(1);}}
    }
    private static UUID id(int n){return UUID.fromString("a2780000-0000-4000-8000-%012d".formatted(n));}
}
