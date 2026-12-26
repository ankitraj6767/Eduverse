package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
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
@Import(AttendanceCorrectionRequestCurrentAuthorityTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class AttendanceCorrectionRequestCurrentAuthorityTest {
    private static final UUID YEAR=id(100),CLASS=id(101),STUDENT=id(102),REQUEST_ROLE=id(103),DECIDE_ROLE=id(104);
    private static final String REQUESTER="synthetic-correction-request-proof-requester",REVIEWER="synthetic-correction-request-proof-reviewer";
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic test claims only");};}
    }

    @Test void exactCurrentRequestCreatesOnlyPendingReceiptAndOneAudit()throws Exception{
        var school=id(1);var peer=id(2);
        var date=LocalDate.now(ZoneId.of("Asia/Kolkata")).minusDays(1);
        seed(school,"Asia/Kolkata",date);seed(peer,"Asia/Kolkata",date);
        var before=snapshot(school);var peerBefore=snapshot(peer);
        request(school,date,REVIEWER,1,"ABSENT","Synthetic denied").andExpect(status().isForbidden());
        request(school,date,REQUESTER,2,"ABSENT","Synthetic stale").andExpect(status().isConflict());
        request(school,date,REQUESTER,1,"PRESENT","Synthetic no-op").andExpect(status().isConflict());
        assertThat(snapshot(school)).isEqualTo(before);
        var created=request(school,date,"  Synthetic exact request  ").andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.studentId").value(STUDENT.toString()))
            .andExpect(jsonPath("$.originalStatus").value("PRESENT"))
            .andExpect(jsonPath("$.requestedStatus").value("ABSENT"))
            .andExpect(jsonPath("$.originalRevision").value(1))
            .andExpect(jsonPath("$.state").value("PENDING"))
            .andExpect(jsonPath("$.revision").value(0))
            .andExpect(jsonPath("$.reason").value("Synthetic exact request"))
            .andExpect(jsonPath("$.decisionReason").doesNotExist())
            .andExpect(jsonPath("$.canDecide").value(false)).andReturn();
        UUID exact=correction(school,date);
        assertThat((String)com.jayway.jsonpath.JsonPath.read(created.getResponse().getContentAsString(),"$.id")).isEqualTo(exact.toString());
        assertThat(scalar(school,"select count(*)::text from attendance_correction where school_id=?")).isEqualTo("1");
        assertThat(scalar(school,"select count(*)::text from audit_event where school_id=? and action='academic.attendance.correction-requested' and resource_id='"+exact+"' and target_resource_id='"+STUDENT+"' and actor_subject='"+REQUESTER+"'")).isEqualTo("1");
        assertThat(scalar(school,"select count(*)::text from audit_event where school_id=?")).isEqualTo("1");
        assertThat(snapshot(school).getFirst()).isEqualTo(before.getFirst());
        var after=snapshot(school);
        request(school,date,"Synthetic duplicate").andExpect(status().isConflict());
        assertThat(snapshot(school)).isEqualTo(after);
        assertThat(snapshot(peer)).isEqualTo(peerBefore);
    }

    @Test void currentRoleProofAfterRoleWriterWait()throws Exception{
        var school=id(3);
        var date=LocalDate.now(ZoneId.of("Asia/Kolkata")).minusDays(1);
        seed(school,"Asia/Kolkata",date);
        var before=snapshot(school);
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            execute(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","roles:"+school);
            var future=worker.submit(()->request(school,date,"Synthetic denied request").andReturn().getResponse().getStatus());
            try{
                awaitBlocked(blocker,"correction_role_lock");
                execute(blocker,"delete from membership_role where school_id=? and subject=? and role_id=?",school,REQUESTER,REQUEST_ROLE);
                blocker.commit();
                assertThat(future.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            }finally{blocker.rollback();}
        }
        assertThat(snapshot(school)).isEqualTo(before);
    }

    @Test void currentMembershipProofAfterExactMarkWait()throws Exception{
        var school=id(4);
        var date=LocalDate.now(ZoneId.of("Asia/Kolkata")).minusDays(1);
        seed(school,"Asia/Kolkata",date);
        var before=snapshot(school);
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            execute(blocker,"select 1 from class_attendance where school_id=? and student_id=? for update",school,STUDENT);
            var future=worker.submit(()->request(school,date,"Synthetic denied request").andReturn().getResponse().getStatus());
            try{
                awaitBlocked(blocker,"from class_attendance");
                execute(blocker,"update school_membership set active=false where school_id=? and subject=?",school,REQUESTER);
                blocker.commit();
                assertThat(future.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            }finally{blocker.rollback();}
        }
        assertThat(snapshot(school)).isEqualTo(before);
    }

    @Test void currentMembershipProofAfterAuditWaitRollsBackExactRequest()throws Exception{
        var school=id(5);var peer=id(6);
        var date=LocalDate.now(ZoneId.of("Asia/Kolkata")).minusDays(1);
        seed(school,"Asia/Kolkata",date);seed(peer,"Asia/Kolkata",date);
        var before=snapshot(school);var peerBefore=snapshot(peer);
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            // Disposable PG only: a SHARE table lock blocks the application's
            // audit write after the correction insert, with no trigger changes.
            execute(blocker,"lock table audit_event in share mode");
            var future=worker.submit(()->request(school,date,"Synthetic denied request").andReturn().getResponse().getStatus());
            try{
                awaitBlocked(blocker,"insert into audit_event");
                execute(blocker,"update school_membership set active=false where school_id=? and subject=?",school,REQUESTER);
                blocker.commit();
                assertThat(future.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            }finally{blocker.rollback();}
        }
        assertThat(snapshot(school)).isEqualTo(before);
        assertThat(snapshot(peer)).isEqualTo(peerBefore);
    }

    @Test void currentSchoolDayProofAfterMarkWait()throws Exception{
        var school=id(7);
        String oldZone="Pacific/Kiritimati",newZone="Etc/GMT+12";
        var date=LocalDate.now(ZoneId.of(oldZone));
        assertThat(date).isAfter(LocalDate.now(ZoneId.of(newZone)));
        seed(school,oldZone,date);
        var before=snapshot(school);
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            execute(blocker,"select 1 from class_attendance where school_id=? and student_id=? for update",school,STUDENT);
            var future=worker.submit(()->request(school,date,"Synthetic denied request").andReturn().getResponse().getStatus());
            try{
                awaitBlocked(blocker,"from class_attendance");
                execute(blocker,"update school set timezone=?,brand_revision=brand_revision+1 where id=?",newZone,school);
                blocker.commit();
                assertThat(future.get(15,TimeUnit.SECONDS)).isEqualTo(400);
            }finally{blocker.rollback();}
        }
        assertThat(snapshot(school)).isEqualTo(before);
    }

    private ResultActions request(UUID school,LocalDate date,String wireReason)throws Exception{
        return request(school,date,REQUESTER,1,"ABSENT",wireReason);
    }
    private ResultActions request(UUID school,LocalDate date,String actor,long revision,String wanted,String wireReason)throws Exception{
        return mvc.perform(post(path(school,date)).with(jwt().jwt(j->j.subject(actor)))
            .contentType(MediaType.APPLICATION_JSON)
            .content("{\"studentId\":\""+STUDENT+"\",\"expectedMarkRevision\":"+revision+",\"requestedStatus\":\""+wanted+"\",\"reason\":\""+wireReason+"\"}"));
    }
    private static String path(UUID school,LocalDate date){
        return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+CLASS+"/attendance/"+date+"/corrections";
    }

    private static void seed(UUID school,String zone,LocalDate date)throws Exception{
        try(var c=db()){
            execute(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic school','#123456',?,'en-IN',false)",
                school,"synthetic-correction-request-proof-"+school.toString().substring(34),zone);
            execute(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,date.minusDays(60),date.plusDays(60));
            execute(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
            execute(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYNTH','Synthetic learner')",school,STUDENT);
            execute(c,"insert into student_placement(school_id,year_id,class_id,student_id) values (?,?,?,?)",school,YEAR,CLASS,STUDENT);
            execute(c,"insert into class_attendance(school_id,year_id,class_id,student_id,session_date,status,revision) values (?,?,?,?,?,'PRESENT',1)",
                school,YEAR,CLASS,STUDENT,date);
            grant(c,school,REQUESTER,REQUEST_ROLE,"attendance.manage","attendance.corrections.request");
            grant(c,school,REVIEWER,DECIDE_ROLE,"attendance.manage","attendance.corrections.decide");
        }
    }
    private static void grant(Connection c,UUID school,String actor,UUID role,String... permissions)throws Exception{
        execute(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        execute(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        execute(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        for(String grant:permissions)execute(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,grant);
    }
    private static UUID correction(UUID school,LocalDate date)throws Exception{
        try(var c=db();var p=c.prepareStatement("select id from attendance_correction where school_id=? and session_date=?")){
            p.setObject(1,school);p.setObject(2,date);
            try(var r=p.executeQuery()){if(!r.next())throw new AssertionError("Missing correction");return r.getObject(1,UUID.class);}
        }
    }
    private static List<String> snapshot(UUID school)throws Exception{
        var result=new ArrayList<String>();
        for(String table:List.of("class_attendance","attendance_correction","audit_event"))
            result.add(scalar(school,"select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?"));
        return List.copyOf(result);
    }
    private static String scalar(UUID school,String sql)throws Exception{
        try(var c=db();var p=c.prepareStatement(sql)){
            p.setObject(1,school);
            try(var r=p.executeQuery()){if(!r.next())throw new AssertionError("Missing state");return r.getString(1);}
        }
    }
    private static void awaitBlocked(Connection blocker,String queryPart)throws Exception{
        try(var own=blocker.createStatement();var current=own.executeQuery("select pg_backend_pid()");var observer=db()){
            current.next();
            int pid=current.getInt(1);
            long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
            try(var p=observer.prepareStatement("select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and lower(query) like ?")){
                p.setInt(1,pid);p.setString(2,"%"+queryPart+"%");
                do{
                    try(var rows=p.executeQuery()){rows.next();if(rows.getInt(1)==1)return;}
                    Thread.sleep(35);
                }while(System.nanoTime()<deadline);
            }
        }
        throw new AssertionError("Expected exact correction transaction wait not observed");
    }
    private static Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(Connection c,String sql,Object... args)throws Exception{
        try(var p=c.prepareStatement(sql)){
            for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);
            p.execute();
        }
    }
    private static UUID id(int n){return new UUID(0xa137000000004000L,0x8000000000000000L+n);}
}
