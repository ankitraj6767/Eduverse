package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestInstance;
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

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(ClassStaffInspectionTest.ClaimsOnly.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ClassStaffInspectionTest {
    private static final UUID A=id(1),B=id(2),YEAR=id(3),CLASS=id(4),EMPTY=id(5),MANAGE=id(6),MEMBERS=id(7);
    private static final String ADMIN="synthetic-class-staff-admin",CLASS_ONLY="synthetic-class-staff-class-only",
        MEMBERS_ONLY="synthetic-class-staff-members-only",READ_RACER="synthetic-class-staff-racer",
        ONE="synthetic-class-staff-one",TWO="synthetic-class-staff-two",UNASSIGNED="synthetic-class-staff-unassigned",
        INACTIVE="synthetic-class-staff-inactive",FOREIGN="synthetic-class-staff-foreign";
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic injected principal only");};}
    }

    @BeforeAll void fixtures()throws Exception{
        try(var db=owner()){
            db.setAutoCommit(false);
            for(UUID school:new UUID[]{A,B}){
                execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic class staff school','#164E63','UTC','en-IN',false)",school,"synthetic-class-staff-"+school.toString().substring(34));
                execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2031-01-01',date '2031-12-31')",school,YEAR);
                for(UUID clazz:new UUID[]{CLASS,EMPTY})
                    execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,?,'SYNTH')",school,YEAR,clazz,"Synthetic class "+clazz.toString().substring(34));
            }
            for(String member:new String[]{ADMIN,CLASS_ONLY,MEMBERS_ONLY,READ_RACER,ONE,TWO,UNASSIGNED,INACTIVE})
                execute(db,"insert into school_membership(school_id,subject,active) values (?,?,?)",A,member,!member.equals(INACTIVE));
            execute(db,"insert into school_membership(school_id,subject) values (?,?)",B,FOREIGN);
            execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic class manager'),(?,?,'Synthetic member manager')",A,MANAGE,A,MEMBERS);
            for(String permission:new String[]{"academics.class-staff.manage","academics.manage","academics.read"})
                execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",A,MANAGE,permission);
            execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,'schools.roles.manage')",A,MEMBERS);
            for(String actor:new String[]{ADMIN,CLASS_ONLY,READ_RACER})
                execute(db,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",A,actor,MANAGE);
            for(String actor:new String[]{ADMIN,MEMBERS_ONLY,READ_RACER})
                execute(db,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",A,actor,MEMBERS);
            assign(db,A,CLASS,ONE,false);assign(db,A,CLASS,TWO,true);assign(db,A,CLASS,INACTIVE,true);
            assign(db,B,CLASS,FOREIGN,true);
            execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'attendance',false,1)",A);
            db.commit();
        }
    }

    @Test void managerInspectionIsExactBoundedAndNoStoreWithoutWideningMembershipDiscovery()throws Exception{
        String path=path(A,CLASS);
        mvc.perform(get(path)).andExpect(status().isUnauthorized());
        for(String deny:new String[]{CLASS_ONLY,MEMBERS_ONLY,ONE,FOREIGN}){
            mvc.perform(get(path).with(auth(deny))).andExpect(status().isForbidden());
            mvc.perform(get(path+"/inspection").param("subject",ONE).with(auth(deny))).andExpect(status().isForbidden());
        }
        mvc.perform(get(path(B,CLASS)).with(auth(ADMIN))).andExpect(status().isForbidden());
        mvc.perform(get(path(A,UUID.randomUUID())).with(auth(ADMIN))).andExpect(status().isNotFound());
        mvc.perform(get(path(A,EMPTY)).with(auth(ADMIN))).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(0));
        mvc.perform(get(path).param("limit","1").with(auth(ADMIN))).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].subject").value(ONE))
            .andExpect(jsonPath("$[0].canMarkAttendance").value(false));
        mvc.perform(get(path).param("limit","1").param("after",ONE).with(auth(ADMIN))).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].subject").value(TWO))
            .andExpect(jsonPath("$[0].canMarkAttendance").value(true));
        mvc.perform(get(path).param("after",TWO).with(auth(ADMIN))).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(0));
        mvc.perform(get(path).with(auth(ADMIN))).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(2))
            .andExpect(jsonPath("$[0].length()").value(2)).andExpect(jsonPath("$[1].length()").value(2));
        for(String bad:new String[]{"0","01","101","-1"," ","1.5"})
            mvc.perform(get(path).param("limit",bad).with(auth(ADMIN))).andExpect(status().isBadRequest());
        mvc.perform(get(path).param("limit","1","1").with(auth(ADMIN))).andExpect(status().isBadRequest());
        mvc.perform(get(path).param("after",ONE,TWO).with(auth(ADMIN))).andExpect(status().isBadRequest());
        mvc.perform(get(path).param("after","a".repeat(256)).with(auth(ADMIN))).andExpect(status().isBadRequest());
        mvc.perform(get(path).param("unexpected","1").with(auth(ADMIN))).andExpect(status().isBadRequest());

        String inspect=path+"/inspection";
        mvc.perform(get(inspect).with(auth(ADMIN))).andExpect(status().isBadRequest());
        mvc.perform(get(inspect).param("subject",ONE,TWO).with(auth(ADMIN))).andExpect(status().isBadRequest());
        mvc.perform(get(inspect).param("subject",ONE).param("limit","1").with(auth(ADMIN))).andExpect(status().isBadRequest());
        nullable(ONE,false,true);
        nullable(TWO,true,true);
        nullable(UNASSIGNED,false,false);
        for(String absent:new String[]{INACTIVE,FOREIGN,"synthetic-unknown-staff"})
            mvc.perform(get(inspect).param("subject",absent).with(auth(ADMIN))).andExpect(status().isNotFound());
        try(var db=owner()){
            assertThat(count(db,"select count(*) from class_staff where school_id in (?,?)",A,B)).isEqualTo(4);
            assertThat(count(db,"select count(*) from audit_event where school_id in (?,?)",A,B)).isZero();
        }
    }

    @Test void exactInspectionRechecksPermissionAfterRealClassAssignmentLockWait()throws Exception{
        try(var db=owner();var pool=Executors.newSingleThreadExecutor()){
            db.setAutoCommit(false);
            execute(db,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:class-staff:"+A+":"+YEAR+":"+CLASS+":"+ONE);
            long blocker=count(db,"select pg_backend_pid()");
            var waiting=pool.submit(()->mvc.perform(get(path(A,CLASS)+"/inspection").param("subject",ONE)
                .with(auth(READ_RACER))).andReturn().getResponse());
            try{
                long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(10);
                while(count(db,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid))",blocker)==0){
                    if(System.nanoTime()>=deadline)throw new AssertionError("Inspection never waited for its exact class staff lock");
                    Thread.sleep(20);
                    execute(db,"select pg_stat_clear_snapshot()");
                }
                try(var other=owner()){
                    execute(other,"delete from membership_role where school_id=? and subject=? and role_id=?",A,READ_RACER,MEMBERS);
                }
            } finally {db.rollback();}
            var response=waiting.get(10,TimeUnit.SECONDS);
            assertThat(response.getStatus()).isEqualTo(403);
            assertThat(response.getContentAsString()).doesNotContain(ONE,"canMarkAttendance");
        }
        try(var db=owner()){
            assertThat(count(db,"select count(*) from class_staff where school_id in (?,?)",A,B)).isEqualTo(4);
            assertThat(count(db,"select count(*) from audit_event where school_id in (?,?)",A,B)).isZero();
        }
    }

    private void nullable(String subject,boolean marking,boolean assigned)throws Exception{
        mvc.perform(get(path(A,CLASS)+"/inspection").param("subject",subject).with(auth(ADMIN)))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(2)).andExpect(jsonPath("$.assigned").value(assigned))
            .andExpect(jsonPath("$.canMarkAttendance").value(marking));
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){
        return jwt().jwt(j->j.subject(actor));
    }
    private static String path(UUID school,UUID clazz){
        return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+clazz+"/staff";
    }
    private static void assign(Connection db,UUID school,UUID clazz,String subject,boolean canMark)throws Exception{
        execute(db,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,?)",school,YEAR,clazz,subject,canMark);
    }
    private static UUID id(int n){return UUID.fromString("a128f001-8f27-4018-8000-%012d".formatted(n));}
    private static Connection owner()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static long count(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            try(var rows=p.executeQuery()){rows.next();return rows.getLong(1);}
        }
    }
    private static void execute(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            p.execute();
        }
    }
}
