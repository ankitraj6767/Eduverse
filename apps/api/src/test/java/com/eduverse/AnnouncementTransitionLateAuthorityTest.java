package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.util.List;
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
@Import(AnnouncementTransitionLateAuthorityTest.ClaimsOnly.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class AnnouncementTransitionLateAuthorityTest {
    private static final UUID GLOBAL=id(1),ASSIGNED=id(2),BROAD=id(3),NORMAL_GLOBAL=id(4),NORMAL_ASSIGNED=id(5),
        NORMAL_BROAD=id(6),ROLE=id(7),YEAR=id(8),CLASS=id(9),NOTICE=id(10);
    private static final String ACTOR="synthetic-announcement-transition-manager";
    @Autowired MockMvc mvc;

    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}
    }

    @BeforeAll void seed()throws Exception{
        try(var db=owner()){
            db.setAutoCommit(false);
            for(var school:List.of(GLOBAL,ASSIGNED,BROAD,NORMAL_GLOBAL,NORMAL_ASSIGNED,NORMAL_BROAD)){
                boolean global=school.equals(GLOBAL)||school.equals(NORMAL_GLOBAL);
                boolean assigned=school.equals(ASSIGNED)||school.equals(NORMAL_ASSIGNED);
                boolean published=school.equals(ASSIGNED);
                execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic announcements school','#164E63','UTC','en-IN',false)",
                    school,"synthetic-announcement-late-"+school.toString().substring(34));
                execute(db,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'announcements',true,1)",school);
                execute(db,"insert into school_membership(school_id,subject) values (?,?)",school,ACTOR);
                execute(db,"insert into school_role(school_id,id,label) values (?,?,'Synthetic notice manager')",school,ROLE);
                execute(db,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,ACTOR,ROLE);
                execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,'announcements.manage')",school,ROLE);
                if(global) {
                    execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,'schools.modules.manage')",school,ROLE);
                } else {
                    execute(db,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2031-01-01',date '2031-12-31')",school,YEAR);
                    execute(db,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic notice class','A')",school,YEAR,CLASS);
                    if(assigned)execute(db,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",school,YEAR,CLASS,ACTOR);
                    else execute(db,"insert into role_permission(school_id,role_id,permission) values (?,?,'academics.manage')",school,ROLE);
                }
                execute(db,"""
                    insert into school_announcement(school_id,id,year_id,class_id,title,body,state,published_at)
                    values (?,?,?,?,'Synthetic notice','Synthetic notice body',?,case when ? then timestamptz '2031-06-01 00:00:00+00' else null end)
                    """,school,NOTICE,global?null:YEAR,global?null:CLASS,published?"PUBLISHED":"DRAFT",published);
            }
            db.commit();
        }
    }

    @Test void schoolWidePublicationLateGlobalGrantLossRollsBack(){
        deniedAfterAuditWait(GLOBAL,true,"PUBLISHED","schools.modules.manage","DRAFT");
    }

    @Test void assignedClassWithdrawalLateManageGrantLossRollsBack(){
        deniedAfterAuditWait(ASSIGNED,false,"WITHDRAWN","announcements.manage","PUBLISHED");
    }

    @Test void broadClassPublicationLateAcademicGrantLossRollsBack(){
        deniedAfterAuditWait(BROAD,false,"PUBLISHED","academics.manage","DRAFT");
    }

    private void deniedAfterAuditWait(UUID school,boolean global,String desired,String permission,String original){
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);
            execute(blocker,"lock table audit_event in access exclusive mode");
            var pending=pool.submit(()->save(school,global,desired,0).andReturn().getResponse().getStatus());
            try{
                await(blocker,"insert into audit_event");
                try(var other=owner()){
                    execute(other,"delete from role_permission where school_id=? and role_id=? and permission=?",school,ROLE,permission);
                }
            }finally{blocker.rollback();}
            assertThat(pending.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            try(var db=owner()){
                assertThat(count(db,"select count(*) from school_announcement where school_id=? and id=? and title='Synthetic notice' and body='Synthetic notice body' and state=? and revision=0",school,NOTICE,original)).isEqualTo(1);
                assertThat(count(db,original.equals("DRAFT")?
                    "select count(*) from school_announcement where school_id=? and id=? and published_at is null":
                    "select count(*) from school_announcement where school_id=? and id=? and published_at=timestamptz '2031-06-01 00:00:00+00'",school,NOTICE)).isEqualTo(1);
                assertThat(count(db,"select count(*) from audit_event where school_id=? and resource_id=? and action in ('announcements.published','announcements.withdrawn')",school,NOTICE)).isZero();
            }
        }catch(Exception failure){throw new IllegalStateException(failure);}
    }

    @Test void authorizedNativeScopesAndTransitionsRemainUnchanged()throws Exception{
        for(var school:List.of(NORMAL_GLOBAL,NORMAL_ASSIGNED,NORMAL_BROAD)){
            boolean global=school.equals(NORMAL_GLOBAL);
            save(school,global,"PUBLISHED",0).andExpect(status().isOk())
                .andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.state").value("PUBLISHED")).andExpect(jsonPath("$.revision").value(1));
            save(school,global,"WITHDRAWN",0).andExpect(status().isConflict());
            save(school,global,"WITHDRAWN",1).andExpect(status().isOk())
                .andExpect(jsonPath("$.state").value("WITHDRAWN")).andExpect(jsonPath("$.revision").value(2));
            try(var db=owner()){
                assertThat(count(db,"select count(*) from school_announcement where school_id=? and id=? and state='WITHDRAWN' and revision=2 and published_at is not null and title='Synthetic notice' and body='Synthetic notice body'",school,NOTICE)).isEqualTo(1);
                for(var action:List.of("announcements.published","announcements.withdrawn")){
                    assertThat(count(db,"select count(*) from audit_event where school_id=? and resource_id=? and actor_subject=? and action=? and target_resource_id is not distinct from cast(? as uuid)",school,NOTICE,ACTOR,action,global?null:CLASS)).isEqualTo(1);
                }
            }
        }
    }

    private ResultActions save(UUID school,boolean global,String state,long expected)throws Exception{
        String path="/api/v1/schools/"+school+"/announcements/"+NOTICE+"/publication";
        if(!global)path+="?year="+YEAR+"&schoolClass="+CLASS;
        return mvc.perform(put(path).with(jwt().jwt(j->j.subject(ACTOR)))
            .contentType(MediaType.APPLICATION_JSON).content("""
                {"state":"%s","expectedRevision":%d}
                """.formatted(state,expected)));
    }

    private static void await(Connection blocker,String marker)throws Exception{
        long pid=count(blocker,"select pg_backend_pid()"),deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+marker+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No expected blocked statement: "+marker);
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }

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
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();
        }
    }
    private static UUID id(int n){return UUID.fromString("a132f0b3-8f27-4018-8000-%012d".formatted(n));}
}
