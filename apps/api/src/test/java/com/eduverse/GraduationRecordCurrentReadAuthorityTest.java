package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.ArrayList;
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
@Import(GraduationRecordCurrentReadAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class GraduationRecordCurrentReadAuthorityTest {
    private static final UUID YEAR=id(1),CLASS=id(2),STUDENT=id(3),SIBLING=id(4),ABSENT=id(5),CURRENT=id(6),HISTORY=id(7);
    private static final String READER="synthetic-grad-current-reader",PEER="synthetic-grad-current-peer",
        ONLY_STUDENTS="synthetic-grad-only-students",ONLY_GRAD="synthetic-grad-only-graduation",
        AUTHOR="synthetic-grad-historical-author",SETTLER="synthetic-grad-historical-settler";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic fixture only");};}}
    record Fixture(UUID school,UUID studentRole,UUID graduationRole,String actor){
        String route(UUID student){return "/api/v1/schools/"+school+"/students/"+student+"/graduation";}
        String item(UUID student,UUID record){return route(student)+"/"+record;}
    }

    @Test void exactCurrentAndCancelledHistoricalRecordsNeedBothExistingGrantsWithoutCurrentEnrollment()throws Exception{
        var f=fixture(READER,true);var peer=fixture(PEER,true);var before=stored(f);var peerBefore=stored(peer);
        // Existing union across roles is allowed, and academics.read is not
        // required for a private historical read.
        for(String path:List.of(f.route(STUDENT),f.item(STUDENT,CURRENT))){
            read(path,READER).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.length()").value(10)).andExpect(jsonPath("$.id").value(CURRENT.toString()))
                .andExpect(jsonPath("$.academicYearId").value(YEAR.toString())).andExpect(jsonPath("$.classId").value(CLASS.toString()))
                .andExpect(jsonPath("$.academicYearLabel").value("Synthetic frozen year"))
                .andExpect(jsonPath("$.classLabel").value("Synthetic frozen class")).andExpect(jsonPath("$.section").value("A"))
                .andExpect(jsonPath("$.draftedOn").value("2020-05-01")).andExpect(jsonPath("$.releasedOn").value("2020-05-02"))
                .andExpect(jsonPath("$.state").value("RELEASED")).andExpect(jsonPath("$.revision").value(2));
            read(path,ONLY_STUDENTS).andExpect(status().isForbidden());
            read(path,ONLY_GRAD).andExpect(status().isForbidden());
        }
        read(f.item(STUDENT,HISTORY),READER).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.length()").value(10))
            .andExpect(jsonPath("$.id").value(HISTORY.toString())).andExpect(jsonPath("$.state").value("CANCELLED"))
            .andExpect(jsonPath("$.revision").value(2)).andExpect(jsonPath("$.releasedOn").value(org.hamcrest.Matchers.nullValue()));
        read(f.item(STUDENT,ABSENT),READER).andExpect(status().isNotFound());
        read(f.route(SIBLING),READER).andExpect(status().isNotFound());
        read(f.item(SIBLING,CURRENT),READER).andExpect(status().isNotFound());
        read(peer.item(STUDENT,CURRENT),READER).andExpect(status().isForbidden());
        read(peer.route(STUDENT),READER).andExpect(status().isForbidden());
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void actualRecordRelationWaitDeniesBothCurrentAndExactEvenWhenTupleAbsent()throws Exception{
        for(String route:List.of("current","detail","absent-detail","absent-current"))
            for(String loss:List.of("students","graduation","module","member")){
                var f=fixture(READER,false);var peer=fixture(PEER,true);var before=stored(f);var peerBefore=stored(peer);
                String path=switch(route){
                    case "current"->f.route(STUDENT);
                    case "detail"->f.item(STUDENT,CURRENT);
                    case "absent-detail"->f.item(STUDENT,ABSENT);
                    default->f.route(SIBLING);
                };
                try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                    blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                    exec(blocker,"lock table school_graduation_record in access exclusive mode");
                    var pending=pool.submit(()->read(path,READER).andReturn().getResponse());
                    try{await(observer,pid,"%from school_graduation_record%",pending);lose(blocker,f,loss);blocker.commit();}
                    finally{blocker.rollback();}
                    var response=pending.get(30,TimeUnit.SECONDS);
                    assertThat(response.getStatus()).as(route+" "+loss).isEqualTo(403);
                    assertThat(json.readTree(response.getContentAsString())).isEqualTo(json.createObjectNode()
                        .put("type","about:blank").put("title","Forbidden").put("status",403).put("instance",path));
                }
                assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
            }
    }

    @Test void freshExactObservationAfterRelationWaitDoesNotReturnPreCancellationCurrentState()throws Exception{
        for(boolean exact:List.of(false,true)){
            var f=fixture(READER,false);var peer=fixture(PEER,true);
            var protectedBefore=protectedRows(f);var peerBefore=stored(peer);
            var path=exact?f.item(STUDENT,CURRENT):f.route(STUDENT);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table school_graduation_record in access exclusive mode");
                var pending=pool.submit(()->read(path,READER).andReturn().getResponse());
                try{await(observer,pid,"%from school_graduation_record%",pending);
                    settle(blocker,f.school(),CURRENT,false);blocker.commit();
                }finally{blocker.rollback();}
                var response=pending.get(30,TimeUnit.SECONDS);
                if(exact){
                    assertThat(response.getStatus()).isEqualTo(200);
                    assertThat(response.getHeader("Cache-Control")).isEqualTo("no-store");
                    var row=json.readTree(response.getContentAsString());
                    assertThat(row.size()).isEqualTo(10);assertThat(row.path("id").asText()).isEqualTo(CURRENT.toString());
                    assertThat(row.path("state").asText()).isEqualTo("CANCELLED");assertThat(row.path("revision").asInt()).isEqualTo(2);
                    assertThat(row.path("releasedOn").isNull()).isTrue();
                }else assertThat(response.getStatus()).isEqualTo(404);
            }
            try(var c=db()){
                assertThat(count(c,"select count(*) from school_graduation_record where school_id=? and student_id=?",f.school(),STUDENT)).isEqualTo(2);
                assertThat(count(c,"select count(*) from school_graduation_record where school_id=? and student_id=? and state='CANCELLED' and revision=2",f.school(),STUDENT)).isEqualTo(2);
            }
            assertThat(protectedRows(f)).isEqualTo(protectedBefore);assertThat(stored(peer)).isEqualTo(peerBefore);
        }
    }

    private ResultActions read(String path,String actor)throws Exception{
        return mvc.perform(get(path).with(jwt().jwt(j->j.subject(actor))));
    }
    private static void lose(Connection c,Fixture f,String loss)throws Exception{
        switch(loss){
            case "students"->exec(c,"delete from role_permission where school_id=? and role_id=? and permission='students.read'",f.school(),f.studentRole());
            case "graduation"->exec(c,"delete from role_permission where school_id=? and role_id=? and permission='graduation.read'",f.school(),f.graduationRole());
            case "member"->exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),f.actor());
            case "module"->exec(c,"update school_module_setting set enabled=false,revision=revision+1 where school_id=? and module_key='graduation'",f.school());
            default->throw new AssertionError(loss);
        }
    }
    private static Fixture fixture(String actor,boolean release)throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic graduation school','#164E63','UTC','en-IN',false)",school,"synth-grad-current-"+school);
            exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'graduation',true,1)",school);
            for(String subject:List.of(actor,ONLY_STUDENTS,ONLY_GRAD))
                exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,subject);
            UUID studentRole=addRole(c,school,actor,"students.read"),graduationRole=addRole(c,school,actor,"graduation.read");
            addRole(c,school,ONLY_STUDENTS,"students.read");addRole(c,school,ONLY_GRAD,"graduation.read");
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic expired year',date '2020-01-01',date '2020-12-31')",school,YEAR);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic historical class','B')",school,YEAR,CLASS);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'GRAD-1','Synthetic learner'),(?,?,'GRAD-2','Synthetic sibling')",school,STUDENT,school,SIBLING);
            exec(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,STUDENT,CLASS);
            insertDraft(c,school,HISTORY);settle(c,school,HISTORY,false);
            insertDraft(c,school,CURRENT);if(release)settle(c,school,CURRENT,true);
            c.commit();return new Fixture(school,studentRole,graduationRole,actor);
        }
    }
    private static void insertDraft(Connection c,UUID school,UUID record)throws Exception{
        exec(c,"""
            insert into school_graduation_record(school_id,student_id,id,academic_year_id,class_id,
                academic_year_label,class_label,section,drafted_on,drafted_at,drafted_timezone,author_subject)
            values (?,?,?,?,?,'Synthetic frozen year','Synthetic frozen class','A',date '2020-05-01',
                timestamptz '2020-05-01 00:00:00+00','UTC',?)
            """,school,STUDENT,record,YEAR,CLASS,AUTHOR);
    }
    private static void settle(Connection c,UUID school,UUID record,boolean release)throws Exception{
        exec(c,"""
            update school_graduation_record set state=?,revision=2,settled_at=timestamptz '2020-05-02 00:00:00+00',
                settled_timezone='UTC',settled_by=?,released_on=?
            where school_id=? and student_id=? and id=?
            """,release?"RELEASED":"CANCELLED",SETTLER,release?LocalDate.parse("2020-05-02"):null,school,STUDENT,record);
    }
    private static UUID addRole(Connection c,UUID school,String actor,String permission)throws Exception{
        UUID role=UUID.randomUUID();
        exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,"Synthetic "+role);
        exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
        return role;
    }
    private static List<String> stored(Fixture f)throws Exception{return digest(f,List.of("school_graduation_record","student","student_placement","academic_class","academic_year","audit_event"));}
    private static List<String> protectedRows(Fixture f)throws Exception{return digest(f,List.of("student","student_placement","academic_class","academic_year","audit_event"));}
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
            if(pending.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected graduation read wait: "+marker);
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
    private static UUID id(int n){return UUID.fromString("a2760000-0000-4000-8000-%012d".formatted(n));}
}
