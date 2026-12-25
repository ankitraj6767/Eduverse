package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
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
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(SchoolInstitutionProfileTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class SchoolInstitutionProfileTest {
    private static final String ACTOR="synthetic-institution-profile-actor",OTHER="synthetic-institution-profile-other";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID role,String actor){
        String root(){return "/api/v1/schools/"+school+"/institution-profile";}
        String slug(){return "synth-profile-"+school;}
    }

    @Test void independentLiteralAndModuleGatesAndPrivateUnconfiguredEvidence()throws Exception{
        var off=fixture(ACTOR,true,false,false);
        var noGrant=fixture(ACTOR,false,true,false);
        // Mirrors the exact existing future-owner catalogue copy in a disposable
        // role fixture. This is not a provisioning/redemption acceptance test.
        var futureOwner=fixture(ACTOR,false,false,true);
        var allowed=fixture(ACTOR,true,true,false);
        var foreign=fixture(OTHER,true,true,false);
        for(var f:List.of(off,noGrant,futureOwner,foreign)){
            read(f,ACTOR).andExpect(status().isForbidden());
            write(f,ACTOR,body(0,null,null,"K12","CBSE")).andExpect(status().isForbidden());
            assertThat(profileRows(f)).isZero();
        }
        var baseline=read(allowed,ACTOR).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andReturn().getResponse();
        var value=json.readTree(baseline.getContentAsByteArray());
        assertThat(value.size()).isEqualTo(4);
        assertThat(value.get("schoolId").asText()).isEqualTo(allowed.school().toString());
        assertThat(value.get("revision").asLong()).isZero();
        assertThat(value.get("institutionCategory").isNull()).isTrue();
        assertThat(value.get("curriculumFramework").isNull()).isTrue();
        var noOp=write(allowed,ACTOR,body(0,null,null,null,null)).andExpect(status().isOk())
            .andExpect(jsonPath("$.revision").value(0));
        assertThat(noOp.andReturn().getResponse().getStatus()).isEqualTo(200);
        assertThat(profileRows(allowed)).isZero();
        assertThat(audits(allowed)).isZero();
    }

    @Test void malformedActorIsRejectedBeforeJdbcAndValidSupplementaryIdentityWorks()throws Exception{
        String valid="synthetic-profile-"+new String(Character.toChars(0x1F600));
        var f=fixture(valid,true,true,false);
        for(String malformed:List.of("synthetic-profile-"+Character.toString(0),"synthetic-profile-"+(char)0xD83D,"synthetic-profile-"+(char)0xDE00)){
            read(f,malformed).andExpect(status().isUnauthorized());
            write(f,malformed,body(0,null,null,"K12","CBSE")).andExpect(status().isUnauthorized());
            assertThat(profileRows(f)).isZero();assertThat(audits(f)).isZero();
        }
        read(f,valid).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(0));
        write(f,valid,body(0,null,null,"K12","CBSE")).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        try(var db=owner()){
            assertThat(count(db,"select count(*) from school_institution_profile where school_id=? and recorded_by=?",f.school(),valid)).isOne();
            assertThat(count(db,"select count(*) from audit_event where school_id=? and actor_subject=? and action='school.institution-profile.changed'",f.school(),valid)).isOne();
        }
    }

    @Test void exactThreeSchoolsRevisionHistoryExplicitClearAndNoOperationalChanges()throws Exception{
        var a=fixture(ACTOR,true,true,false);
        var b=fixture(OTHER,true,true,false);
        var c=fixture("synthetic-institution-profile-third",true,true,false);
        var schools=List.of(a,b,c);
        var classes=List.of("K12","INTERNATIONAL","PRESCHOOL");
        var curricula=List.of("CBSE","CUSTOM_INTERNATIONAL","ACTIVITY_BASED");
        var independent=new ArrayList<List<String>>();var publicBefore=new ArrayList<String>();
        for(var f:schools){independent.add(operational(f));publicBefore.add(publicSchool(f));}
        for(int i=0;i<schools.size();i++){
            var f=schools.get(i);
            write(f,f.actor(),body(0,null,null,classes.get(i),curricula.get(i))).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.schoolId").value(f.school().toString())).andExpect(jsonPath("$.revision").value(1))
                .andExpect(jsonPath("$.institutionCategory").value(classes.get(i)))
                .andExpect(jsonPath("$.curriculumFramework").value(curricula.get(i)));
            for(var foreign:schools){
                if(foreign.equals(f))continue;
                read(foreign,f.actor()).andExpect(status().isForbidden());
            }
        }
        for(int i=0;i<schools.size();i++){
            var f=schools.get(i);
            read(f,f.actor()).andExpect(status().isOk()).andExpect(jsonPath("$.curriculumFramework").value(curricula.get(i)));
            assertThat(operational(f)).isEqualTo(independent.get(i));
            assertThat(publicSchool(f)).isEqualTo(publicBefore.get(i));
            assertThat(profileRows(f)).isOne();
            assertThat(audits(f)).isOne();
        }
        write(a,ACTOR,body(0,null,null,"PRESCHOOL","ACTIVITY_BASED")).andExpect(status().isConflict());
        write(a,ACTOR,body(1,"K12","ICSE","PRESCHOOL","ACTIVITY_BASED")).andExpect(status().isConflict());
        write(a,ACTOR,body(1,"K12","CBSE","K12","CBSE")).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        assertThat(audits(a)).isOne();
        var cleared=write(a,ACTOR,body(1,"K12","CBSE",null,null)).andExpect(status().isOk())
            .andExpect(jsonPath("$.revision").value(2)).andReturn().getResponse();
        var clearValue=json.readTree(cleared.getContentAsByteArray());
        assertThat(clearValue.get("institutionCategory").isNull()).isTrue();
        assertThat(clearValue.get("curriculumFramework").isNull()).isTrue();
        assertThat(profileRows(a)).isEqualTo(2);
        assertThat(audits(a)).isEqualTo(2);
        try(var db=owner()){
            assertThat(count(db,"select count(*) from school_institution_profile where school_id=? and revision=1 and institution_category='K12' and curriculum_framework='CBSE'",a.school())).isOne();
            assertThat(count(db,"select count(*) from audit_event e join school_institution_profile p on p.school_id=e.school_id and p.id=e.resource_id where e.school_id=? and e.action='school.institution-profile.changed' and e.actor_subject=? and e.target_resource_id=? and p.recorded_by=?",a.school(),ACTOR,a.school(),ACTOR)).isEqualTo(2);
            assertThatThrownBy(()->exec(db,"delete from school_institution_profile where school_id=? and revision=1",a.school())).isInstanceOf(SQLException.class);
        }
        assertThat(operational(a)).isEqualTo(independent.getFirst());
        assertThat(operational(b)).isEqualTo(independent.get(1));
        assertThat(operational(c)).isEqualTo(independent.get(2));
    }

    @Test void strictReviewedBodyAndConcurrentCasCannotCreateDuplicateHistory()throws Exception{
        var f=fixture(ACTOR,true,true,false);
        String valid=body(0,null,null,"K12","CBSE");
        for(String malformed:List.of(valid.replace("\"expectedRevision\":0","\"expectedRevision\":\"0\""),
                valid.replace("\"expectedRevision\":0","\"expectedRevision\":-0"),
                valid.replace("\"expectedRevision\":0","\"expectedRevision\":0.0"),
                valid.replace("\"expectedRevision\":0","\"expectedRevision\":0,\"expectedRevision\":0"),
                valid.replace("\"K12\"","\"<b>school</b>\""),
                valid.replace("\"CBSE\"","null"),valid.replace("\"CBSE\"","\"Other\""),
                valid.replace("\"curriculumFramework\":\"CBSE\"","\"curriculumFramework\":\"CBSE\",\"enabled\":true"),
                valid+" {}",valid.replace("\"expectedInstitutionCategory\":null,",""))){
            write(f,ACTOR,malformed).andExpect(status().isBadRequest());
        }
        mvc.perform(get(f.root()+"?profile=1").with(jwt().jwt(j->j.subject(ACTOR)))).andExpect(status().isBadRequest());
        assertThat(profileRows(f)).isZero();assertThat(audits(f)).isZero();
        try(var workers=Executors.newFixedThreadPool(2)){
            var go=new CountDownLatch(1);
            var first=workers.submit(()->{go.await(5,TimeUnit.SECONDS);return write(f,ACTOR,valid).andReturn().getResponse().getStatus();});
            var second=workers.submit(()->{go.await(5,TimeUnit.SECONDS);return write(f,ACTOR,body(0,null,null,"PRESCHOOL","ACTIVITY_BASED")).andReturn().getResponse().getStatus();});
            go.countDown();
            assertThat(List.of(first.get(25,TimeUnit.SECONDS),second.get(25,TimeUnit.SECONDS))).containsExactlyInAnyOrder(200,409);
        }
        assertThat(profileRows(f)).isOne();assertThat(audits(f)).isOne();
        try(var db=runtime()){
            db.setAutoCommit(false);
            exec(db,"select set_config('eduverse.school_id',?,true)",UUID.randomUUID().toString());
            assertThat(count(db,"select count(*) from school_institution_profile where school_id=?",f.school())).isZero();
            db.rollback();
        }
    }

    @Test void realPostgresLateRevocationDeniesReadsAndRollsBackExactWrites()throws Exception{
        for(String mode:List.of("read","read-absent","no-op","stale","audit-insert","audit-update")){
            var f=fixture(ACTOR,true,true,false);
            var peer=fixture(OTHER,true,true,false);
            boolean existing=!mode.equals("read-absent")&&!mode.equals("audit-insert");
            if(existing)write(f,ACTOR,body(0,null,null,"K12","CBSE")).andExpect(status().isOk());
            var before=stored(f);var peerBefore=stored(peer);
            try(var blocker=owner();var observer=owner();var worker=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                long pid=count(blocker,"select pg_backend_pid()");
                boolean audit=mode.startsWith("audit");
                exec(blocker,audit?"lock table audit_event in access exclusive mode":"lock table school_institution_profile in access exclusive mode");
                String marker=audit?"%insert into audit_event%":"%from school_institution_profile%";
                var pending=worker.submit(()->switch(mode){
                    case "read","read-absent"->read(f,ACTOR).andReturn().getResponse();
                    case "no-op"->write(f,ACTOR,body(1,"K12","CBSE","K12","CBSE")).andReturn().getResponse();
                    case "stale"->write(f,ACTOR,body(0,null,null,"K12","CBSE")).andReturn().getResponse();
                    case "audit-insert"->write(f,ACTOR,body(0,null,null,"K12","CBSE")).andReturn().getResponse();
                    default->write(f,ACTOR,body(1,"K12","CBSE","PRESCHOOL","ACTIVITY_BASED")).andReturn().getResponse();
                });
                try{
                    await(observer,pid,marker,pending);
                    try(var other=owner()){
                        if(mode.equals("audit-update"))exec(other,"update school_membership set active=false where school_id=? and subject=?",f.school(),ACTOR);
                        else if(mode.equals("read-absent"))exec(other,"update school_module_setting set enabled=false where school_id=? and module_key='institution_profile'",f.school());
                        else exec(other,"delete from role_permission where school_id=? and role_id=? and permission='schools.profile.configure'",f.school(),f.role());
                    }
                }finally{blocker.rollback();}
                var denied=pending.get(30,TimeUnit.SECONDS);
                assertThat(denied.getStatus()).as(mode).isEqualTo(403);
                assertThat(denied.getHeader("Cache-Control")).contains("no-store");
                assertThat(denied.getContentAsString()).doesNotContain("institutionCategory","curriculumFramework","CBSE","PRESCHOOL");
            }
            assertThat(stored(f)).isEqualTo(before);
            assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    private String publicSchool(Fixture f)throws Exception{
        var response=mvc.perform(get("/api/v1/public/schools/"+f.slug())).andExpect(status().isOk()).andReturn().getResponse();
        String value=response.getContentAsString();
        assertThat(value).doesNotContain("institutionCategory","curriculumFramework","CBSE","PRESCHOOL");
        return value;
    }
    private static String body(int rev,String beforeCategory,String beforeCurriculum,String category,String curriculum){
        return """
            {"expectedRevision":%d,"expectedInstitutionCategory":%s,"expectedCurriculumFramework":%s,"institutionCategory":%s,"curriculumFramework":%s}
            """.formatted(rev,quoted(beforeCategory),quoted(beforeCurriculum),quoted(category),quoted(curriculum));
    }
    private static String quoted(String value){return value==null?"null":"\""+value+"\"";}
    private ResultActions read(Fixture f,String actor)throws Exception{
        return mvc.perform(get(f.root()).with(jwt().jwt(j->j.subject(actor))));
    }
    private ResultActions write(Fixture f,String actor,String body)throws Exception{
        return mvc.perform(put(f.root()).with(jwt().jwt(j->j.subject(actor))).contentType("application/json").content(body));
    }
    private static Fixture fixture(String actor,boolean grant,boolean enabled,boolean futureOwnerCopy)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        var f=new Fixture(school,role,actor);
        try(var db=owner()){
            db.setAutoCommit(false);
            exec(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic profile','#164E63','UTC','en-IN',true)",school,f.slug());
            exec(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic profile role')",school,role);
            exec(db,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            exec(db,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
            if(futureOwnerCopy)exec(db,"insert into role_permission(school_id,role_id,permission) select ?,?,permission from permission_catalog",school,role);
            else{
                exec(db,"insert into role_permission(school_id,role_id,permission) values (?,?,'schools.brand.configure'),(?,?,'academics.manage'),(?,?,'schools.modules.manage')",school,role,school,role,school,role);
                if(grant)exec(db,"insert into role_permission(school_id,role_id,permission) values (?,?,'schools.profile.configure')",school,role);
            }
            if(enabled)exec(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'institution_profile',true,1)",school);
            db.commit();
        }
        return f;
    }
    private static List<String> operational(Fixture f)throws Exception{
        var result=new ArrayList<String>();
        try(var db=owner()){
            for(String table:List.of("school","school_module_setting","academic_year","academic_class","fee_plan","exam_grading_scale","student")){
                String scope=table.equals("school")?"id":"school_id";
                try(var p=db.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where "+scope+"=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();result.add(r.getString(1));}
                }
            }
        }
        return List.copyOf(result);
    }
    private static List<String> stored(Fixture f)throws Exception{
        var result=new ArrayList<String>();
        try(var db=owner()){
            for(String table:List.of("school_institution_profile","audit_event")){
                try(var p=db.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();result.add(r.getString(1));}
                }
            }
        }
        return List.copyOf(result);
    }
    private static long profileRows(Fixture f)throws Exception{try(var db=owner()){return count(db,"select count(*) from school_institution_profile where school_id=?",f.school());}}
    private static long audits(Fixture f)throws Exception{try(var db=owner()){return count(db,"select count(*) from audit_event where school_id=? and action='school.institution-profile.changed'",f.school());}}
    private static void await(Connection observer,long blocker,String marker,Future<?> pending)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",blocker,marker)==0){
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected synthetic profile wait");
            Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection owner()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static Connection runtime()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_DB_USER"),System.getenv("EDU_DB_PASSWORD"));}
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
}
