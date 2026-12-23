package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.DayOfWeek;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.time.temporal.TemporalAdjusters;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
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
@AutoConfigureMockMvc(print=MockMvcPrint.NONE,printOnlyOnFailure=false)
@Import(ManualTimetablePlacementPreviewTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class ManualTimetablePlacementPreviewTest {
    static final UUID YEAR=id(1),TERM=id(2),LATER=id(3),A=id(4),B=id(5),SUBJECT=id(6),PERIOD=id(7),COVER_PERIOD=id(8),PROFILE=id(9),COVER=id(10),OTHER_YEAR=id(11),OTHER_CLASS=id(12),OVERLAP=id(13),ADJACENT=id(14),OTHER_SUBJECT=id(15);
    static final String ADMIN="synthetic-placement-preview-manager", PEER="synthetic-placement-preview-peer",
        TEACHER="synthetic-placement-preview-teacher", READER="synthetic-placement-preview-reader";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic scheduling identities");};}}
    record Fixture(UUID school,UUID role,LocalDate first,String manager) {
        String path(UUID cls,UUID term){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/classes/"+cls+"/terms/"+term+"/timetable";}
    }

    @Test void exactExistingClassTeacherRoomCoverAndHalfOpenRulesMatchOrdinaryCreateWithoutWriting()throws Exception{
        var f=fixture(ADMIN);var peer=fixture(PEER);
        var before=stored(f);var peerBefore=stored(peer);
        // Existing regular Monday A 08:00-09:00, exact teacher and room.
        expect(f,A,TERM,body(1,"08:30","09:30",null,null),"CLASH");
        expect(f,B,TERM,body(1,"08:30","09:30",TEACHER,null),"CLASH");
        expect(f,B,TERM,body(1,"08:30","09:30",null," room a "),"CLASH");
        expect(f,B,TERM,body(1,"08:30","09:30",null,"Room B"),"NO_RECORDED_CLASH");
        expect(f,A,TERM,body(1,"09:00","10:00",TEACHER,"Room A"),"NO_RECORDED_CLASH");
        expect(f,B,LATER,body(1,"08:30","09:30",TEACHER,"Room A"),"NO_RECORDED_CLASH");
        // Cross-year date overlap is only a clash when the common dates
        // actually contain the proposed recurring weekday.
        for(UUID target:List.of(OVERLAP,ADJACENT)){
            mvc.perform(post(f.path(OTHER_CLASS,target).replace(YEAR.toString(),OTHER_YEAR.toString())+"/placement-preview")
                .with(auth(ADMIN)).contentType(MediaType.APPLICATION_JSON).content(body(1,"08:30","09:30",null,"Room A").replace(SUBJECT.toString(),OTHER_SUBJECT.toString())))
                .andExpect(status().isOk()).andExpect(jsonPath("$.yearId").value(OTHER_YEAR.toString()))
                .andExpect(jsonPath("$.observation").value(target.equals(OVERLAP)?"CLASH":"NO_RECORDED_CLASH"));
        }
        // A real future assigned cover is still held even with its module
        // default-off. The other class and no room eliminate regular clashes.
        expect(f,B,TERM,body(2,"11:15","11:45",TEACHER,null),"CLASH");
        expect(f,B,TERM,body(2,"12:00","13:00",TEACHER,null),"NO_RECORDED_CLASH");
        preview(f,A,TERM,body(1,"09:00","09:00",null,null),ADMIN).andExpect(status().isBadRequest());
        preview(f,A,TERM,body(1,"08:30","09:30","synthetic-not-assigned",null),ADMIN).andExpect(status().isNotFound());
        preview(f,A,id(99),body(1,"08:30","09:30",null,null),ADMIN).andExpect(status().isNotFound());
        preview(f,A,TERM,body(1,"08:30","09:30",null,null).replace(SUBJECT.toString(),id(99).toString()),ADMIN).andExpect(status().isNotFound());
        preview(f,A,TERM,body(1,"08:30","09:30",null,null),READER).andExpect(status().isForbidden());
        preview(peer,A,TERM,body(1,"08:30","09:30",null,null),ADMIN).andExpect(status().isForbidden());
        mvc.perform(post(f.path(A,TERM)+"/placement-preview").queryParam("unexpected","1").with(auth(ADMIN))
            .contentType(MediaType.APPLICATION_JSON).content(body(1,"08:30","09:30",null,null))).andExpect(status().isBadRequest());
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
        // Existing mutation behavior is preserved; preview is no write token.
        create(f,B,TERM,body(1,"08:30","09:30",TEACHER,null)).andExpect(status().isConflict());
        create(f,B,TERM,body(2,"11:15","11:45",TEACHER,null)).andExpect(status().isConflict());
        create(f,A,TERM,body(1,"09:00","10:00",TEACHER,"Room A")).andExpect(status().isCreated());
        expect(f,A,TERM,body(1,"09:00","10:00",TEACHER,"Room A"),"CLASH");
        try(var c=db()){
            assertThat(count(c,"select count(*) from class_timetable_period where school_id=?",f.school())).isEqualTo(3);
            assertThat(count(c,"select count(*) from audit_event where school_id=? and action='academic.timetable.period-created'",f.school())).isEqualTo(1);
        }
        assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    @Test void actualClashRelationWaitRequiresCurrentManagerAndAssignedTeacherBeforeObservation()throws Exception{
        for(boolean loseManager:List.of(true,false)){
            var f=fixture(ADMIN);var before=stored(f);
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table class_timetable_period in access exclusive mode");
                var task=pool.submit(()->preview(f,B,TERM,body(1,"08:30","09:30",TEACHER,null),ADMIN).andReturn().getResponse());
                try{
                    long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
                    while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query like '%class_timetable_period%'",pid)==0){
                        if(task.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected timetable query wait");
                        Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
                    }
                    try(var c=db()){
                        if(loseManager)exec(c,"delete from role_permission where school_id=? and role_id=? and permission='academics.manage'",f.school(),f.role());
                        else exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),TEACHER);
                    }
                }finally{blocker.rollback();}
                var result=task.get(30,TimeUnit.SECONDS);
                assertThat(result.getStatus()).isEqualTo(loseManager?403:404);
                assertThat(result.getHeader("Cache-Control")).contains("no-store");
                assertThat(result.getContentAsString()).doesNotContain("observation","CLASH",TEACHER,"Room A",PERIOD.toString());
            }
            assertThat(stored(f)).isEqualTo(before);
        }
    }

    private void expect(Fixture f,UUID cls,UUID term,String body,String outcome)throws Exception{
        var result=preview(f,cls,term,body,f.manager()).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.schoolId").value(f.school().toString())).andExpect(jsonPath("$.yearId").value(YEAR.toString()))
            .andExpect(jsonPath("$.classId").value(cls.toString())).andExpect(jsonPath("$.termId").value(term.toString()))
            .andExpect(jsonPath("$.observation").value(outcome)).andReturn().getResponse().getContentAsString();
        assertThat(json.readTree(result).size()).isEqualTo(5);
        assertThat(result).doesNotContain(TEACHER,"Room A",PERIOD.toString(),COVER.toString(),PROFILE.toString());
    }
    private ResultActions preview(Fixture f,UUID cls,UUID term,String body,String actor)throws Exception{
        return mvc.perform(post(f.path(cls,term)+"/placement-preview").with(auth(actor)).contentType(MediaType.APPLICATION_JSON).content(body));
    }
    private ResultActions create(Fixture f,UUID cls,UUID term,String body)throws Exception{
        return mvc.perform(post(f.path(cls,term)).with(auth(f.manager())).contentType(MediaType.APPLICATION_JSON).content(body));
    }
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private String body(int weekday,String start,String end,String teacher,String room)throws Exception{
        var jsonBody=json.createObjectNode().put("subjectId",SUBJECT.toString()).put("weekday",weekday).put("startsAt",start).put("endsAt",end);
        if(teacher!=null)jsonBody.put("teacherSubject",teacher);if(room!=null)jsonBody.put("room",room);
        return json.writeValueAsString(jsonBody);
    }
    private static Fixture fixture(String manager)throws Exception{
        UUID school=UUID.randomUUID(),role=UUID.randomUUID();
        LocalDate first=LocalDate.now(ZoneOffset.UTC).plusDays(7).with(TemporalAdjusters.nextOrSame(DayOfWeek.MONDAY));
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic timetable preview','#164E63','UTC','en-IN',false)",school,"synth-manual-preview-"+school);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',?,?)",school,YEAR,first,first.plusDays(100));
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic A','A'),(?,?,?,'Synthetic B','B')",school,YEAR,A,school,YEAR,B);
            exec(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic first',?,?),(?,?,?,'Synthetic later',?,?)",school,YEAR,TERM,first,first.plusDays(30),school,YEAR,LATER,first.plusDays(40),first.plusDays(70));
            exec(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SUB','Synthetic subject')",school,YEAR,SUBJECT);
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic second year',?,?)",school,OTHER_YEAR,first.plusDays(7),first.plusDays(100));
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic other year class','C')",school,OTHER_YEAR,OTHER_CLASS);
            exec(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SUB','Synthetic second year subject')",school,OTHER_YEAR,OTHER_SUBJECT);
            exec(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic overlap',?,?),(?,?,?,'Synthetic weekday outside overlap',?,?)",school,OTHER_YEAR,OVERLAP,first.plusDays(7),first.plusDays(7),school,OTHER_YEAR,ADJACENT,first.plusDays(30),first.plusDays(35));
            for(String member:List.of(manager,READER,TEACHER))exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,member);
            UUID readerRole=UUID.randomUUID();
            exec(c,"insert into school_role(school_id,id,label) values (?,?,'Synthetic manager'),(?,?,'Synthetic reader')",school,role,school,readerRole);
            exec(c,"insert into role_permission values (?,?,'academics.manage'),(?,?,'academics.read')",school,role,school,readerRole);
            exec(c,"insert into membership_role values (?,?,?),(?,?,?)",school,manager,role,school,READER,readerRole);
            exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false),(?,?,?,?,false),(?,?,?,?,false)",school,YEAR,A,TEACHER,school,YEAR,B,TEACHER,school,YEAR,A,READER);
            exec(c,"insert into class_timetable_period(school_id,year_id,class_id,term_id,id,subject_id,teacher_subject,room,room_key,weekday,starts_minute,ends_minute) values (?,?,?,?,?,?,?,'Room A','room a',1,480,540),(?,?,?,?,?,?,?,null,null,2,660,720)",school,YEAR,A,TERM,PERIOD,SUBJECT,TEACHER,school,YEAR,A,TERM,COVER_PERIOD,SUBJECT,READER);
            exec(c,"insert into school_timetable_cover_profile(school_id,id,teacher_subject,label,enabled) values (?,?,?,'Synthetic cover',true)",school,PROFILE,TEACHER);
            var date=first.plusDays(1);
            exec(c,"insert into school_teacher_substitution(school_id,year_id,class_id,term_id,period_id,id,cover_on,timezone,starts_at,ends_at,profile_id,cover_label,author_subject,publisher_subject,state,revision) values (?,?,?,?,?,?,?,'UTC',?,?,?,'Synthetic cover',?,?,'ASSIGNED',1)",school,YEAR,A,TERM,COVER_PERIOD,COVER,date,OffsetDateTime.of(date,java.time.LocalTime.of(11,0),ZoneOffset.UTC),OffsetDateTime.of(date,java.time.LocalTime.of(12,0),ZoneOffset.UTC),PROFILE,manager,READER);
            c.commit();return new Fixture(school,role,first,manager);
        }
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("class_timetable_period","school_teacher_substitution","school_timetable_cover_profile","audit_event")){
                try(var p=c.prepareStatement("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+table+" x where school_id=?")){
                    p.setObject(1,f.school());try(var r=p.executeQuery()){r.next();out.add(r.getString(1));}
                }
            }return List.copyOf(out);
        }
    }
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void exec(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static long count(Connection c,String sql,Object...args)throws Exception{
        try(var p=c.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static UUID id(int n){return UUID.fromString("a1560000-0000-4000-8000-%012d".formatted(n));}
}
