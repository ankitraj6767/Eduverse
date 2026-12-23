package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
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
@AutoConfigureMockMvc
@Import(ClassActivityHistoryTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ClassActivityHistoryTest {
    private static final UUID YEAR=id(1),CLASS=id(2),SIBLING=id(3);
    private static final String READER="synthetic-activity-history-reader",PEER="synthetic-activity-history-peer",
        RECORD_ONLY="synthetic-activity-history-record-only",UNASSIGNED="synthetic-activity-history-unassigned";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic activity history");};}}
    record Fixture(UUID school,UUID role,String actor,LocalDate day){
        String root(UUID cls){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+cls;}
        String path(UUID cls){return root(cls)+"/activity-history";}
        LocalDate from(){return day.minusDays(3);}
        LocalDate to(){return day.minusDays(1);}
    }
    @Test void exactAssignedGroupHistoryMatchesExistingDayReadWithoutIndividualOrMissingDayInference()throws Exception{
        var f=fixture(READER,false,true);var peer=fixture(PEER,true,true);var off=fixture(READER,false,false);
        var result=json.readTree(read(f.path(CLASS),READER,f.from(),f.to()).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.schoolId").value(f.school().toString())).andExpect(jsonPath("$.yearId").value(YEAR.toString()))
            .andExpect(jsonPath("$.classId").value(CLASS.toString())).andExpect(jsonPath("$.timezone").value("Pacific/Kiritimati"))
            .andExpect(jsonPath("$.from").value(f.from().toString())).andExpect(jsonPath("$.to").value(f.to().toString()))
            .andExpect(jsonPath("$.days.length()").value(2)).andExpect(jsonPath("$.days[0].day").value(f.from().toString()))
            .andExpect(jsonPath("$.days[0].categories.length()").value(2)).andExpect(jsonPath("$.days[0].categories[0]").value("ART"))
            .andExpect(jsonPath("$.days[0].categories[1]").value("STORY_TIME")).andExpect(jsonPath("$.days[1].day").value(f.to().toString()))
            .andExpect(jsonPath("$.days[1].categories[0]").value("MUSIC")).andReturn().getResponse().getContentAsString());
        assertThat(result.size()).isEqualTo(7);
        for(var row:result.path("days"))assertThat(row.size()).isEqualTo(2);
        assertThat(result.toString()).doesNotContain("student","learner","actor","participation","attendance","assessment","GROUP_PLAY","OUTDOOR_PLAY",READER);
        var day=json.readTree(mvc.perform(get(f.root(CLASS)+"/activity-log/"+f.from()).with(jwt().jwt(j->j.subject(READER))))
            .andExpect(status().isOk()).andReturn().getResponse().getContentAsString());
        assertThat(result.path("days").get(0).path("categories")).isEqualTo(day.path("categories"));
        read(f.path(CLASS),RECORD_ONLY,f.from(),f.to()).andExpect(status().isForbidden());
        read(f.path(CLASS),UNASSIGNED,f.from(),f.to()).andExpect(status().isNotFound());
        read(f.path(SIBLING),READER,f.from(),f.to()).andExpect(status().isNotFound());
        read(peer.path(CLASS),READER,peer.from(),peer.to()).andExpect(status().isForbidden());
        read(peer.path(CLASS),PEER,peer.from(),peer.to()).andExpect(status().isOk()).andExpect(jsonPath("$.days.length()").value(1))
            .andExpect(jsonPath("$.days[0].categories[0]").value("GROUP_PLAY"));
        read(off.path(CLASS),READER,off.from(),off.to()).andExpect(status().isForbidden());
        read(f.path(CLASS),READER,f.from().plusDays(1),f.from().plusDays(1)).andExpect(status().isOk()).andExpect(jsonPath("$.days.length()").value(0));
        assertUnchanged(f,false);assertUnchanged(peer,true);assertUnchanged(off,false);
    }

    @Test void strictHistoricalDatesWithinExactYearAndQueryBounds()throws Exception{
        var f=fixture(READER,false,true);
        mvc.perform(get(f.path(CLASS)).param("from",f.from().toString()).param("to",f.to().toString())).andExpect(status().isUnauthorized());
        read(f.path(CLASS),READER,f.day().minusDays(31),f.to()).andExpect(status().isOk());
        read(f.path(CLASS),READER,f.day().minusDays(32),f.to()).andExpect(status().isBadRequest());
        read(f.path(CLASS),READER,f.to(),f.from()).andExpect(status().isBadRequest());
        read(f.path(CLASS),READER,f.to(),f.day()).andExpect(status().isBadRequest());
        read(f.path(CLASS),READER,f.day().minusDays(61),f.day().minusDays(60)).andExpect(status().isBadRequest());
        read(f.path(UUID.randomUUID()),READER,f.from(),f.to()).andExpect(status().isNotFound());
        mvc.perform(get(f.path(CLASS)).param("from",f.from().toString(),f.from().toString()).param("to",f.to().toString())
            .with(jwt().jwt(j->j.subject(READER)))).andExpect(status().isBadRequest());
        mvc.perform(get(f.path(CLASS)).param("from",f.from().toString()).param("to",f.to().toString()).param("student","wrong")
            .with(jwt().jwt(j->j.subject(READER)))).andExpect(status().isBadRequest());
        mvc.perform(get(f.path(CLASS)).param("from","1899-12-31").param("to",f.to().toString())
            .with(jwt().jwt(j->j.subject(READER)))).andExpect(status().isBadRequest());
        assertUnchanged(f,false);
    }

    @Test void categoryReadWaitThenCurrentGrantOrMembershipLossDeniesWithoutWriting()throws Exception{
        for(boolean revokeRole:List.of(true,false)){
            var f=fixture(READER,false,true);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);exec(blocker,"lock table school_class_activity in access exclusive mode");
                var pending=pool.submit(()->read(f.path(CLASS),READER,f.from(),f.to()).andReturn().getResponse());
                try{
                    await(blocker,"from school_class_activity");
                    try(var c=db()){
                        if(revokeRole)exec(c,"delete from role_permission where school_id=? and role_id=? and permission='class_activities.read'",f.school(),f.role());
                        else exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),READER);
                    }
                }finally{blocker.rollback();}
                var response=pending.get(30,TimeUnit.SECONDS);
                assertThat(response.getStatus()).isEqualTo(403);
                assertThat(response.getHeader("Cache-Control")).contains("no-store");
                assertThat(response.getContentAsString()).doesNotContain("STORY_TIME","ART","categories",READER);
            }
            assertUnchanged(f,false);
        }
    }
    private ResultActions read(String path,String actor,LocalDate from,LocalDate to)throws Exception{
        return mvc.perform(get(path).param("from",from.toString()).param("to",to.toString()).with(jwt().jwt(j->j.subject(actor))));
    }
    private static Fixture fixture(String actor,boolean peer,boolean enabled)throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic activity history','#164E63','Pacific/Kiritimati','en-IN',false)",school,"synthetic-activity-history-"+school);
            LocalDate day;
            try(var statement=c.createStatement();var rows=statement.executeQuery("select (clock_timestamp() at time zone 'Pacific/Kiritimati')::date")){
                rows.next();day=rows.getObject(1,LocalDate.class);
            }
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,day.minusDays(60),day.plusDays(30));
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic class','B')",school,YEAR,CLASS,school,YEAR,SIBLING);
            UUID role=grant(c,school,actor,true,"class_activities.read");
            grant(c,school,RECORD_ONLY,true,"class_activities.record","academics.manage","attendance.manage");
            grant(c,school,UNASSIGNED,false,"class_activities.read");
            if(enabled)exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'class_activities',true,1)",school);
            if(peer)category(c,school,CLASS,day.minusDays(3),"GROUP_PLAY");
            else{
                category(c,school,CLASS,day.minusDays(3),"STORY_TIME");
                category(c,school,CLASS,day.minusDays(3),"ART");
                category(c,school,CLASS,day.minusDays(1),"MUSIC");
                category(c,school,CLASS,day.minusDays(4),"OUTDOOR_PLAY");
                category(c,school,CLASS,day,"GROUP_PLAY");
            }
            category(c,school,SIBLING,day.minusDays(3),"OUTDOOR_PLAY");
            c.commit();return new Fixture(school,role,actor,day);
        }
    }
    private static UUID grant(Connection c,UUID school,String actor,boolean assigned,String...permissions)throws Exception{
        UUID role=UUID.randomUUID();
        exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        for(String permission:permissions)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
        if(assigned)exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",school,YEAR,CLASS,actor);
        return role;
    }
    private static void category(Connection c,UUID school,UUID cls,LocalDate day,String category)throws Exception{
        exec(c,"insert into school_class_activity(school_id,year_id,class_id,activity_on,category,id) values (?,?,?,?,?,?)",school,YEAR,cls,day,category,UUID.randomUUID());
    }
    private static void assertUnchanged(Fixture f,boolean peer)throws Exception{
        try(var c=db()){
            assertThat(count(c,"select count(*) from school_class_activity where school_id=?",f.school())).isEqualTo(peer?2:6);
            assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isZero();
        }
    }
    private static void await(Connection blocker,String marker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",pid,"%"+marker+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No exact blocked statement: "+marker);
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
    private static UUID id(int n){return UUID.fromString("a1460000-0000-4000-8000-%012d".formatted(n));}
}
