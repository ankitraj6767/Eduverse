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
@Import(AttendanceCorrectionSafetyTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class AttendanceCorrectionSafetyTest {
    private static final UUID YEAR=id(100),CLASS=id(101),STUDENT=id(102),REQUEST_ROLE=id(103),DECIDE_ROLE=id(104),CORRECTION=id(105);
    private static final String REQUESTER="synthetic-correction-safety-requester",REVIEWER="synthetic-correction-safety-reviewer";
    @Autowired MockMvc mvc;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic test claims only");};}
    }

    @Test void malformedReasonsCannotMutateAndValidPairedUnicodeIsPreserved()throws Exception{
        var school=id(1);
        var date=LocalDate.now(ZoneId.of("Asia/Kolkata")).minusDays(1);
        seed(school,"Asia/Kolkata",date,false);
        var before=snapshot(school);
        for(String bad:List.of("\\ud800","\\udc00","\\u0000")){
            request(school,date,"Synthetic "+bad).andExpect(status().isBadRequest());
            assertThat(snapshot(school)).isEqualTo(before);
        }
        request(school,date,"Synthetic \\ud840\\udc00").andExpect(status().isCreated())
            .andExpect(jsonPath("$.reason").value("Synthetic "+Character.toString(0x20000)));
        UUID correction=correction(school,date);
        var pending=snapshot(school);
        decide(school,date,id(999),"Synthetic reviewed reason").andExpect(status().isNotFound());
        decide(school,date.minusDays(1),correction,"Synthetic reviewed reason").andExpect(status().isNotFound());
        assertThat(snapshot(school)).isEqualTo(pending);
        for(String bad:List.of("\\ud800","\\udc00","\\u0000")){
            decide(school,date,correction,"Synthetic "+bad).andExpect(status().isBadRequest());
            assertThat(snapshot(school)).isEqualTo(pending);
        }
        decide(school,date,correction,"Synthetic \\ud840\\udc01").andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.state").value("APPROVED"))
            .andExpect(jsonPath("$.revision").value(1))
            .andExpect(jsonPath("$.decisionReason").value("Synthetic "+Character.toString(0x20001)))
            .andExpect(jsonPath("$.canDecide").value(false));
        assertThat(scalar(school,"select status||':'||revision from class_attendance where school_id=?")).isEqualTo("ABSENT:2");
        assertThat(scalar(school,"select count(*)::text from audit_event where school_id=?")).isEqualTo("3");
    }

    @Test void roleWriterAheadOfDecisionDeniesAfterActualLockWait()throws Exception{
        var school=id(2);
        var date=LocalDate.now(ZoneId.of("Asia/Kolkata")).minusDays(1);
        seed(school,"Asia/Kolkata",date,true);
        var before=snapshot(school);
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            execute(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","roles:"+school);
            var future=worker.submit(()->decide(school,date,CORRECTION,"Synthetic reviewed reason").andReturn().getResponse().getStatus());
            try{
                awaitBlocked(blocker,"correction_role_lock");
                execute(blocker,"delete from membership_role where school_id=? and subject=? and role_id=?",school,REVIEWER,DECIDE_ROLE);
                blocker.commit();
                assertThat(future.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            }finally{blocker.rollback();}
        }
        assertThat(snapshot(school)).isEqualTo(before);
    }

    @Test void withdrawnMembershipWhileWaitingOnExactCorrectionRollsBackDecision()throws Exception{
        var school=id(3);
        var date=LocalDate.now(ZoneId.of("Asia/Kolkata")).minusDays(1);
        seed(school,"Asia/Kolkata",date,true);
        var before=snapshot(school);
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            execute(blocker,"select 1 from attendance_correction where school_id=? and id=? for update",school,CORRECTION);
            var future=worker.submit(()->decide(school,date,CORRECTION,"Synthetic reviewed reason").andReturn().getResponse().getStatus());
            try{
                awaitBlocked(blocker,"from attendance_correction");
                // Owner fixture models an active-state change outside the role
                // editor. No application membership mutation is introduced.
                execute(blocker,"update school_membership set active=false where school_id=? and subject=?",school,REVIEWER);
                blocker.commit();
                assertThat(future.get(15,TimeUnit.SECONDS)).isEqualTo(403);
            }finally{blocker.rollback();}
        }
        assertThat(snapshot(school)).isEqualTo(before);
    }

    @Test void changedSchoolClockDuringMarkWaitRollsBackMarkAndDecision()throws Exception{
        var school=id(4);
        String oldZone="Pacific/Kiritimati",newZone="Etc/GMT+12";
        var date=LocalDate.now(ZoneId.of(oldZone));
        assertThat(date).isAfter(LocalDate.now(ZoneId.of(newZone)));
        seed(school,oldZone,date,true);
        var before=snapshot(school);
        try(var worker=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            execute(blocker,"select 1 from class_attendance where school_id=? and student_id=? for update",school,STUDENT);
            var future=worker.submit(()->decide(school,date,CORRECTION,"Synthetic reviewed reason").andReturn().getResponse().getStatus());
            try{
                awaitBlocked(blocker,"update class_attendance");
                // School branding's real update conflicts with the later share
                // lock. The new civil day is now before the selected date.
                execute(blocker,"update school set timezone=?,brand_revision=brand_revision+1 where id=?",newZone,school);
                blocker.commit();
                assertThat(future.get(15,TimeUnit.SECONDS)).isEqualTo(400);
            }finally{blocker.rollback();}
        }
        assertThat(snapshot(school)).isEqualTo(before);
    }

    private ResultActions request(UUID school,LocalDate date,String wireReason)throws Exception{
        return mvc.perform(post(path(school,date)).with(jwt().jwt(j->j.subject(REQUESTER)))
            .contentType(MediaType.APPLICATION_JSON)
            .content("{\"studentId\":\""+STUDENT+"\",\"expectedMarkRevision\":1,\"requestedStatus\":\"ABSENT\",\"reason\":\""+wireReason+"\"}"));
    }
    private ResultActions decide(UUID school,LocalDate date,UUID correction,String wireReason)throws Exception{
        return mvc.perform(put(path(school,date)+"/"+correction+"/decision").with(jwt().jwt(j->j.subject(REVIEWER)))
            .contentType(MediaType.APPLICATION_JSON)
            .content("{\"expectedRevision\":0,\"decision\":\"APPROVE\",\"reason\":\""+wireReason+"\"}"));
    }
    private static String path(UUID school,LocalDate date){
        return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+CLASS+"/attendance/"+date+"/corrections";
    }

    private static void seed(UUID school,String zone,LocalDate date,boolean pending)throws Exception{
        try(var c=db()){
            execute(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic school','#123456',?,'en-IN',false)",
                school,"synthetic-correction-safety-"+school.toString().substring(34),zone);
            execute(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,date.minusDays(60),date.plusDays(60));
            execute(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A')",school,YEAR,CLASS);
            execute(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYNTH','Synthetic learner')",school,STUDENT);
            execute(c,"insert into student_placement(school_id,year_id,class_id,student_id) values (?,?,?,?)",school,YEAR,CLASS,STUDENT);
            execute(c,"insert into class_attendance(school_id,year_id,class_id,student_id,session_date,status,revision) values (?,?,?,?,?,'PRESENT',1)",
                school,YEAR,CLASS,STUDENT,date);
            grant(c,school,REQUESTER,REQUEST_ROLE,"attendance.manage","attendance.corrections.request");
            grant(c,school,REVIEWER,DECIDE_ROLE,"attendance.manage","attendance.corrections.decide");
            if(pending)execute(c,"""
                insert into attendance_correction(school_id,year_id,class_id,session_date,student_id,id,original_status,requested_status,original_revision,reason,request_subject)
                values (?,?,?,?,?,?,'PRESENT','ABSENT',1,'Synthetic original request',?)
                """,school,YEAR,CLASS,date,STUDENT,CORRECTION,REQUESTER);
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
    private static UUID id(int n){return new UUID(0xa130000000004000L,0x8000000000000000L+n);}
}
