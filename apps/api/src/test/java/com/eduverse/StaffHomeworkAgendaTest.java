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
@Import(StaffHomeworkAgendaTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class StaffHomeworkAgendaTest{
    private static final UUID YEAR=id(1),CLASS=id(2),SIBLING=id(3),TERM=id(4),SUBJECT=id(5);
    private static final LocalDate FROM=LocalDate.of(2091,2,1),TO=FROM.plusDays(2);
    private static final String READER="synthetic-hw-agenda-reader",PEER="synthetic-hw-agenda-peer",
        MANAGER="synthetic-hw-agenda-manager",ACADEMIC_ONLY="synthetic-hw-agenda-ademic-only",
        ASSIGNED_ONLY="synthetic-hw-agenda-assigned-only",MANAGE_ONLY="synthetic-hw-agenda-manage-only";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic homework agenda");};}}
    record Fixture(UUID school,UUID role,String reader){
        String root(UUID cls){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+cls+"/agenda";}
        String path(){return root(CLASS)+"/homework";}
    }
    @Test void exactPublishedBoundedSourceDoesNotChangeLegacyAgendaOrExposeDraftsAndInstructions()throws Exception{
        var f=fixture(READER,true);var peer=fixture(PEER,false);
        var result=json.readTree(read(f.path(),READER,FROM,TO).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.schoolId").value(f.school().toString())).andExpect(jsonPath("$.yearId").value(YEAR.toString()))
            .andExpect(jsonPath("$.classId").value(CLASS.toString())).andExpect(jsonPath("$.from").value(FROM.toString()))
            .andExpect(jsonPath("$.to").value(TO.toString())).andExpect(jsonPath("$.timezone").value("UTC"))
            .andExpect(jsonPath("$.truncated").value(true)).andExpect(jsonPath("$.items.length()").value(50))
            .andExpect(jsonPath("$.items[0].id").value(id(100).toString())).andExpect(jsonPath("$.items[0].dueOn").value(FROM.toString()))
            .andExpect(jsonPath("$.items[49].id").value(id(149).toString())).andReturn().getResponse().getContentAsString());
        assertThat(result.size()).isEqualTo(8);
        for(var item:result.path("items"))assertThat(item.size()).isEqualTo(3);
        assertThat(result.toString()).doesNotContain("Private draft","Private instructions","studentId","instructions","Sibling task","Peer task");
        assertThat(json.readTree(read(f.path(),MANAGER,FROM,TO).andExpect(status().isOk()).andReturn().getResponse().getContentAsString())).isEqualTo(result);
        read(peer.path(),READER,FROM,TO).andExpect(status().isForbidden());
        read(peer.path(),PEER,FROM,TO).andExpect(status().isOk()).andExpect(jsonPath("$.items.length()").value(1))
            .andExpect(jsonPath("$.items[0].id").value(id(100).toString())).andExpect(jsonPath("$.items[0].title").value("Peer task"))
            .andExpect(jsonPath("$.truncated").value(false));
        read(f.root(SIBLING)+"/homework",READER,FROM,TO).andExpect(status().isOk()).andExpect(jsonPath("$.items.length()").value(1))
            .andExpect(jsonPath("$.items[0].title").value("Sibling task"));
        read(f.path(),ACADEMIC_ONLY,FROM,TO).andExpect(status().isForbidden());
        read(f.path(),ASSIGNED_ONLY,FROM,TO).andExpect(status().isForbidden()); // no new agenda fallback
        read(f.path(),MANAGE_ONLY,FROM,TO).andExpect(status().isForbidden()); // agenda requires academics.read
        read(f.path(),READER,TO,TO).andExpect(status().isOk()).andExpect(jsonPath("$.items.length()").value(0))
            .andExpect(jsonPath("$.truncated").value(false));
        read(f.root(CLASS),READER,FROM,TO).andExpect(status().isOk()).andExpect(jsonPath("$.homework").doesNotExist());
        assertUnchanged(f,true);assertUnchanged(peer,false);
    }
    @Test void exactDateWindowAndUnknownDuplicateOrAdditionalQueryDenied()throws Exception{
        var f=fixture(READER,false);
        mvc.perform(get(f.path()).param("from",FROM.toString()).param("to",TO.toString())).andExpect(status().isUnauthorized());
        read(f.path(),READER,FROM,FROM.plusDays(31)).andExpect(status().isBadRequest());
        read(f.path(),READER,FROM,FROM.plusDays(30)).andExpect(status().isOk());
        read(f.path(),READER,TO,FROM).andExpect(status().isBadRequest());
        read(f.path(),READER,LocalDate.of(2090,12,31),LocalDate.of(2091,1,1)).andExpect(status().isBadRequest());
        read(f.root(UUID.randomUUID())+"/homework",READER,FROM,TO).andExpect(status().isNotFound());
        mvc.perform(get(f.path()).param("from",FROM.toString(),FROM.toString()).param("to",TO.toString()).with(jwt().jwt(j->j.subject(READER))))
            .andExpect(status().isBadRequest());
        mvc.perform(get(f.path()).param("from",FROM.toString()).param("to",TO.toString()).param("student","unknown").with(jwt().jwt(j->j.subject(READER))))
            .andExpect(status().isBadRequest());
        mvc.perform(get(f.path()).param("from","2091-2-01").param("to",TO.toString()).with(jwt().jwt(j->j.subject(READER))))
            .andExpect(status().isBadRequest());
        assertUnchanged(f,false);
    }
    @Test void actualPublishedSourceReadWaitThenLossOfEitherCurrentGrantDeniesPrivateProjection()throws Exception{
        for(String revoke:List.of("academics.read","academics.assignments.read")){
            var f=fixture(READER,false);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);exec(blocker,"lock table class_homework in access exclusive mode");
                var pending=pool.submit(()->read(f.path(),READER,FROM,TO).andReturn().getResponse());
                try{
                    await(blocker,"from class_homework");
                    try(var c=db()){exec(c,"delete from role_permission where school_id=? and role_id=? and permission=?",f.school(),f.role(),revoke);}
                }finally{blocker.rollback();}
                var response=pending.get(30,TimeUnit.SECONDS);
                assertThat(response.getStatus()).isEqualTo(403);
                assertThat(response.getContentAsString()).doesNotContain("Peer task","Private instructions","dueOn",id(100).toString());
            }
            assertUnchanged(f,false);
        }
    }
    private ResultActions read(String path,String actor,LocalDate from,LocalDate to)throws Exception{
        return mvc.perform(get(path).param("from",from.toString()).param("to",to.toString()).with(jwt().jwt(j->j.subject(actor))));
    }
    private static Fixture fixture(String reader,boolean wide)throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic homework agenda','#164E63','UTC','en-IN',false)",school,"synthetic-hw-agenda-"+school);
            UUID role=grant(c,school,reader,"academics.read","academics.assignments.read");
            grant(c,school,MANAGER,"academics.read","academics.assignments.manage");
            grant(c,school,ACADEMIC_ONLY,"academics.read");
            grant(c,school,ASSIGNED_ONLY,"academics.assignments.read");
            grant(c,school,MANAGE_ONLY,"academics.manage","academics.assignments.manage");
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2091-01-01',date '2091-12-31')",school,YEAR);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic class','B')",school,YEAR,CLASS,school,YEAR,SIBLING);
            exec(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',date '2091-01-01',date '2091-12-31')",school,YEAR,TERM);
            exec(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SYN','Synthetic subject')",school,YEAR,SUBJECT);
            exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",school,YEAR,CLASS,ASSIGNED_ONLY);
            for(int n=0;n<(wide?52:1);n++)task(c,school,CLASS,id(100+n),wide?"Published task "+n:"Peer task",n<26?FROM:FROM.plusDays(1),true);
            task(c,school,CLASS,id(90),"Private draft",FROM,false);
            task(c,school,CLASS,id(91),"Outside window",FROM.minusDays(1),true);
            task(c,school,SIBLING,id(92),"Sibling task",FROM,true);
            c.commit();return new Fixture(school,role,reader);
        }
    }
    private static UUID grant(Connection c,UUID school,String actor,String...permissions)throws Exception{
        UUID role=UUID.randomUUID();
        exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        for(String p:permissions)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,p);
        return role;
    }
    private static void task(Connection c,UUID school,UUID cls,UUID id,String title,LocalDate due,boolean published)throws Exception{
        exec(c,"insert into class_homework(school_id,year_id,class_id,term_id,subject_id,id,title,instructions,due_on,published,revision) values (?,?,?,?,?,?,?,'Private instructions',?,?,?)",
            school,YEAR,cls,TERM,SUBJECT,id,title,due,published,published?1:0);
    }
    private static void assertUnchanged(Fixture f,boolean wide)throws Exception{
        try(var c=db()){
            assertThat(count(c,"select count(*) from class_homework where school_id=?",f.school())).isEqualTo(wide?55:4);
            assertThat(count(c,"select count(*) from class_homework where school_id=? and not published and revision=0",f.school())).isEqualTo(1);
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
    private static UUID id(int n){return UUID.fromString("a1430000-0000-4000-8000-%012d".formatted(n));}
}
