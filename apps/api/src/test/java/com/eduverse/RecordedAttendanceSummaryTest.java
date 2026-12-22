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
@Import(RecordedAttendanceSummaryTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class RecordedAttendanceSummaryTest {
    private static final UUID YEAR=id(1),CLASS=id(2),SIBLING=id(3),CURRENT_YEAR=id(4),CURRENT_CLASS=id(5);
    private static final LocalDate FIRST=LocalDate.of(2001,1,2),LAST=FIRST.plusDays(2);
    private static final String READER="synthetic-summary-reader",PEER="synthetic-summary-peer",ASSIGNED="synthetic-summary-assigned",
        UNASSIGNED="synthetic-summary-unassigned",MANAGE_ONLY="synthetic-summary-manager";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic recorded marks only");};}}
    record Fixture(UUID school,UUID role,String reader,LocalDate today){
        String path(UUID year,UUID cls){return "/api/v1/schools/"+school+"/academic-years/"+year+"/classes/"+cls+"/attendance-summary";}
        String path(){return path(YEAR,CLASS);}
    }

    @Test void exactRecordedStatusesAndCorrectedMarkWithoutRosterDenominatorOrPeerLeak()throws Exception{
        var f=fixture(READER);var peer=fixture(PEER);
        var result=json.readTree(read(f.path(),READER,FIRST,LAST).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.schoolId").value(f.school().toString())).andExpect(jsonPath("$.yearId").value(YEAR.toString()))
            .andExpect(jsonPath("$.classId").value(CLASS.toString())).andExpect(jsonPath("$.days.length()").value(2))
            .andExpect(jsonPath("$.days[0].day").value(FIRST.toString())).andExpect(jsonPath("$.days[0].recordedCount").value(4))
            .andExpect(jsonPath("$.days[0].presentCount").value(1)).andExpect(jsonPath("$.days[0].absentCount").value(1))
            .andExpect(jsonPath("$.days[0].lateCount").value(1)).andExpect(jsonPath("$.days[0].excusedCount").value(1))
            .andExpect(jsonPath("$.days[1].day").value(LAST.toString())).andExpect(jsonPath("$.days[1].recordedCount").value(1))
            .andExpect(jsonPath("$.days[1].absentCount").value(1)).andReturn().getResponse().getContentAsString());
        assertThat(result.size()).isEqualTo(6);assertThat(result.path("days").get(0).size()).isEqualTo(6);
        assertThat(result.toString()).doesNotContain("Synthetic Learner","studentId","studentNumber","roster","percentage","eligible",id(10).toString());
        var assigned=json.readTree(read(f.path(),ASSIGNED,FIRST,LAST).andExpect(status().isOk()).andReturn().getResponse().getContentAsString());
        assertThat(assigned).isEqualTo(result); // current assignment, no named directory grant needed
        read(f.path(),UNASSIGNED,FIRST,LAST).andExpect(status().isForbidden());
        read(f.path(),MANAGE_ONLY,FIRST,LAST).andExpect(status().isForbidden());
        read(f.path(YEAR,SIBLING),ASSIGNED,FIRST,LAST).andExpect(status().isForbidden());
        read(f.path(YEAR,SIBLING),READER,FIRST,LAST).andExpect(status().isOk())
            .andExpect(jsonPath("$.days[0].recordedCount").value(1)).andExpect(jsonPath("$.days[0].excusedCount").value(1));
        read(peer.path(),READER,FIRST,LAST).andExpect(status().isForbidden());
        read(peer.path(),PEER,FIRST,LAST).andExpect(status().isOk()).andExpect(jsonPath("$.days.length()").value(1))
            .andExpect(jsonPath("$.days[0].recordedCount").value(1)); // several placed students, one recorded mark
        read(f.path(),READER,FIRST.plusDays(1),FIRST.plusDays(1)).andExpect(status().isOk()).andExpect(jsonPath("$.days.length()").value(0));
        // Synthetic stored correction, not a new attendance writer or
        // correction-history inference. Report the latest recorded value.
        try(var c=db()){exec(c,"update class_attendance set status='PRESENT',revision=4 where school_id=? and year_id=? and class_id=? and session_date=? and student_id=?",f.school(),YEAR,CLASS,FIRST,id(11));}
        read(f.path(),READER,FIRST,LAST).andExpect(status().isOk()).andExpect(jsonPath("$.days[0].recordedCount").value(4))
            .andExpect(jsonPath("$.days[0].presentCount").value(2)).andExpect(jsonPath("$.days[0].absentCount").value(0));
        read(peer.path(),PEER,FIRST,LAST).andExpect(status().isOk()).andExpect(jsonPath("$.days[0].recordedCount").value(1));
        try(var c=db()){
            assertThat(count(c,"select count(*) from class_attendance where school_id=?",f.school())).isEqualTo(6);
            assertThat(count(c,"select count(*) from audit_event where school_id in (?,?)",f.school(),peer.school())).isZero();
        }
    }
    @Test void exactStrictHistoricalRangeAndModuleDenials()throws Exception{
        var f=fixture(READER);
        mvc.perform(get(f.path()).param("from",FIRST.toString()).param("to",FIRST.toString())).andExpect(status().isUnauthorized());
        read(f.path(),READER,FIRST,LAST.minusDays(3)).andExpect(status().isBadRequest());
        read(f.path(),READER,FIRST,FIRST.plusDays(31)).andExpect(status().isBadRequest());
        read(f.path(),READER,FIRST,FIRST.plusDays(30)).andExpect(status().isOk()); // max 31 inclusive
        read(f.path(),READER,LocalDate.of(2000,12,31),FIRST).andExpect(status().isBadRequest());
        read(f.path(YEAR,UUID.randomUUID()),READER,FIRST,LAST).andExpect(status().isNotFound());
        read(f.path(YEAR,UUID.randomUUID()),ASSIGNED,FIRST,LAST).andExpect(status().isForbidden());
        read(f.path(CURRENT_YEAR,CURRENT_CLASS),READER,f.today().minusDays(1),f.today().minusDays(1)).andExpect(status().isOk()).andExpect(jsonPath("$.days.length()").value(0));
        read(f.path(CURRENT_YEAR,CURRENT_CLASS),READER,f.today(),f.today()).andExpect(status().isBadRequest());
        read(f.path(CURRENT_YEAR,CURRENT_CLASS),READER,f.today().plusDays(1),f.today().plusDays(1)).andExpect(status().isBadRequest());
        mvc.perform(get(f.path()).param("from",FIRST.toString()).param("to",LAST.toString()).param("studentId",id(10).toString())
            .with(jwt().jwt(j->j.subject(READER)))).andExpect(status().isBadRequest());
        mvc.perform(get(f.path()).param("from",FIRST.toString(),FIRST.toString()).param("to",LAST.toString())
            .with(jwt().jwt(j->j.subject(READER)))).andExpect(status().isBadRequest());
        mvc.perform(get(f.path()).param("from","2001-1-02").param("to",LAST.toString()).with(jwt().jwt(j->j.subject(READER)))).andExpect(status().isBadRequest());
        try(var c=db()){exec(c,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'attendance',false,1)",f.school());}
        read(f.path(),READER,FIRST,LAST).andExpect(status().isForbidden());
        read(f.path(),ASSIGNED,FIRST,LAST).andExpect(status().isForbidden());
    }
    @Test void actualClassLockAndAggregateReadWaitThenCurrentAuthorityLossDeniedWithoutCounts()throws Exception{
        for(boolean readWait:List.of(false,true)){
            var f=fixture(READER);
            try(var blocker=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);
                if(readWait)exec(blocker,"lock table class_attendance in access exclusive mode");
                else exec(blocker,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:class-staff:"+f.school()+":"+YEAR+":"+CLASS+":"+READER);
                var pending=pool.submit(()->read(f.path(),READER,FIRST,LAST).andReturn().getResponse());
                try{
                    await(blocker,readWait?"from class_attendance":"classroom_lock");
                    try(var c=db()){
                        if(readWait)exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),READER);
                        else exec(c,"delete from role_permission where school_id=? and role_id=? and permission='attendance.read'",f.school(),f.role());
                    }
                }finally{blocker.rollback();}
                var result=pending.get(30,TimeUnit.SECONDS);
                assertThat(result.getStatus()).isEqualTo(403);assertThat(result.getContentAsString()).doesNotContain("recordedCount","presentCount");
            }
            try(var c=db()){
                assertThat(count(c,"select count(*) from class_attendance where school_id=?",f.school())).isEqualTo(6);
                assertThat(count(c,"select count(*) from audit_event where school_id=?",f.school())).isZero();
            }
        }
    }
    private ResultActions read(String path,String actor,LocalDate from,LocalDate to)throws Exception{
        return mvc.perform(get(path).param("from",from.toString()).param("to",to.toString()).with(jwt().jwt(j->j.subject(actor))));
    }
    private static Fixture fixture(String reader)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            LocalDate today;String zone;
            // Keep the current-day negative case away from midnight, even
            // when CI starts close to the UTC date boundary.
            try(var p=c.prepareStatement("""
                with tick as materialized(select clock_timestamp() observed), z as (
                    select observed,case when extract(hour from observed at time zone 'UTC') in (0,23)
                        then 'Pacific/Kiritimati' else 'UTC' end as tz_name from tick
                ) select tz_name,(observed at time zone tz_name)::date from z
                """);var rows=p.executeQuery()){
                rows.next();zone=rows.getString(1);today=rows.getObject(2,LocalDate.class);
            }
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic attendance summary','#164E63',?,'en-IN',false)",school,"synthetic-att-summary-"+school,zone);
            for(String actor:List.of(reader,ASSIGNED,UNASSIGNED,MANAGE_ONLY))exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
            UUID manage=UUID.randomUUID();
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic reader'),(?,?,'Synthetic write-only')",school,role,school,manage);
            exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,reader,role,school,MANAGE_ONLY,manage);
            exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,'attendance.read'),(?,?,'attendance.manage')",school,role,school,manage);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Historical year',date '2001-01-01',date '2001-12-31'),(?,?,'Current year',?,?)",school,YEAR,school,CURRENT_YEAR,today.minusDays(1),today.plusDays(31));
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic class','B'),(?,?,?,'Current class','A')",
                school,YEAR,CLASS,school,YEAR,SIBLING,school,CURRENT_YEAR,CURRENT_CLASS);
            exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",school,YEAR,CLASS,ASSIGNED);
            List<String> statuses=List.of("PRESENT","ABSENT","LATE","EXCUSED");
            for(int n=0;n<5;n++){
                UUID student=id(10+n),cls=n==4?SIBLING:CLASS;
                exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,?,'Synthetic Learner')",school,student,"SUMMARY-"+n);
                exec(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?)",school,YEAR,student,cls);
                if(reader.equals(PEER)&&n!=0)continue;
                mark(c,school,cls,student,FIRST,n==4?"EXCUSED":statuses.get(n),n==0?3:1);
            }
            if(!reader.equals(PEER))mark(c,school,CLASS,id(10),LAST,"ABSENT",2);
            c.commit();return new Fixture(school,role,reader,today);
        }
    }
    private static void mark(Connection c,UUID school,UUID cls,UUID student,LocalDate date,String status,long revision)throws Exception{
        exec(c,"insert into class_attendance(school_id,year_id,class_id,student_id,session_date,status,revision) values (?,?,?,?,?,?,?)",school,YEAR,cls,student,date,status,revision);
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
    private static UUID id(int n){return UUID.fromString("a1420000-0000-4000-8000-%012d".formatted(n));}
}
