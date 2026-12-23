package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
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
@Import(ExamMarkPrivateReadAuthorityTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class ExamMarkPrivateReadAuthorityTest {
    static final UUID YEAR=id(1),CLASS=id(2),TERM=id(3),SUBJECT=id(4),EXAM=id(5),MARKED=id(6),UNMARKED=id(7),
        NEXT_YEAR=id(8),NEXT_CLASS=id(9),UNKNOWN=id(10);
    static final String MANAGER="synthetic-private-mark-manager",TEACHER="synthetic-private-mark-enter",
        REVIEWER="synthetic-private-mark-approve",PUBLISHER="synthetic-private-mark-publish",PEER="synthetic-private-mark-peer",
        MANAGE_ONLY="synthetic-private-mark-manage-only",UNASSIGNED="synthetic-private-mark-unassigned";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Use synthetic exam mark identities");};}}
    record Fixture(UUID school,UUID managerRole,UUID teacherRole,String manager){
        String root(UUID exam){return "/api/v1/schools/"+school+"/exam-sessions/"+exam;}
        String point(UUID exam,UUID student){return root(exam)+"/students/"+student+"/mark";}
        String roster(UUID exam){return root(exam)+"/mark-roster";}
    }

    @Test void exactCurrentAnyMarksRoleAndManagementOrAssignmentRetainHistoricalPointAndLegacyRoster()throws Exception{
        var f=fixture(MANAGER,71);var peer=fixture(PEER,82);
        var before=stored(f);var peerBefore=stored(peer);
        // A later independent placement does not displace recorded history.
        for(String actor:List.of(MANAGER,TEACHER,REVIEWER,PUBLISHER)){
            read(f.point(EXAM,MARKED),actor).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.version").value(1)).andExpect(jsonPath("$.revision").value(1))
                .andExpect(jsonPath("$.points").value(71)).andExpect(jsonPath("$.maximumPoints").value(100))
                .andExpect(jsonPath("$.status").value("SCORED"));
            mvc.perform(get(f.roster(EXAM)).queryParam("limit","1").with(auth(actor)))
                .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].studentId").value(MARKED.toString()));
            mvc.perform(get(f.roster(EXAM)).queryParam("after",MARKED.toString()).with(auth(actor)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].studentId").value(UNMARKED.toString()));
        }
        read(f.point(EXAM,UNMARKED),TEACHER).andExpect(status().isNotFound());
        read(f.point(UNKNOWN,MARKED),TEACHER).andExpect(status().isNotFound());
        read(f.roster(UNKNOWN),TEACHER).andExpect(status().isNotFound());
        // Management alone is not the existing exact mark/roster entitlement.
        read(f.point(EXAM,MARKED),MANAGE_ONLY).andExpect(status().isForbidden());
        read(f.roster(EXAM),MANAGE_ONLY).andExpect(status().isForbidden());
        read(f.point(EXAM,MARKED),UNASSIGNED).andExpect(status().isNotFound());
        read(f.roster(EXAM),UNASSIGNED).andExpect(status().isNotFound());
        read(peer.point(EXAM,MARKED),MANAGER).andExpect(status().isForbidden());
        read(peer.roster(EXAM),MANAGER).andExpect(status().isForbidden());
        read(peer.point(EXAM,MARKED),PEER).andExpect(status().isOk()).andExpect(jsonPath("$.points").value(82));
        assertThat(stored(f)).isEqualTo(before);assertThat(stored(peer)).isEqualTo(peerBefore);
    }

    enum Wait {MARK,ABSENT_MARK,ROSTER,ABSENT_EXAM,ASSIGNMENT}
    @Test void actualMarkRosterAndAbsenceWaitsRequireCurrentActionMemberAndExactAssignment()throws Exception{
        for(Wait wait:Wait.values()){
            var f=fixture(MANAGER,71);var before=stored(f);
            String relation=switch(wait){case ROSTER -> "student";case ABSENT_EXAM -> "exam_session";default -> "exam_mark_version";};
            String actor=wait==Wait.ASSIGNMENT?MANAGER:TEACHER;
            String path=switch(wait){
                case ROSTER -> f.roster(EXAM);
                case ABSENT_EXAM -> f.point(UNKNOWN,MARKED);
                case ABSENT_MARK -> f.point(EXAM,UNMARKED);
                default -> f.point(EXAM,MARKED);
            };
            try(var blocker=db();var observer=db();var pool=Executors.newSingleThreadExecutor()){
                blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
                exec(blocker,"lock table "+relation+" in access exclusive mode");
                var task=pool.submit(()->read(path,actor).andReturn().getResponse());
                try{
                    long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
                    while(count(observer,"select count(*) from pg_stat_activity where cast(? as integer)=any(pg_blocking_pids(pid)) and query ilike ?",pid,"%"+relation+"%")==0){
                        if(task.isDone()||System.nanoTime()>=deadline)throw new AssertionError("No expected exam mark/roster wait: "+relation);
                        Thread.sleep(50);exec(observer,"select pg_stat_clear_snapshot()");
                    }
                    try(var c=db()){
                        switch(wait){
                            case MARK,ABSENT_MARK,ABSENT_EXAM -> exec(c,"delete from role_permission where school_id=? and role_id=? and permission='exams.marks.enter'",f.school(),f.teacherRole());
                            case ROSTER -> exec(c,"update school_membership set active=false where school_id=? and subject=?",f.school(),TEACHER);
                            case ASSIGNMENT -> {
                                // Initial wide manager held no class-staff key.
                                // Remove broad scope and the exact assigned fallback
                                // under the existing exclusive class-staff gate.
                                c.setAutoCommit(false);
                                exec(c,"set local lock_timeout='5s'");
                                exec(c,"select pg_advisory_xact_lock(hashtextextended(?,0))","eduverse:class-staff:"+f.school()+":"+YEAR+":"+CLASS+":"+MANAGER);
                                exec(c,"delete from role_permission where school_id=? and role_id=? and permission='exams.manage'",f.school(),f.managerRole());
                                exec(c,"delete from class_staff where school_id=? and year_id=? and class_id=? and subject=?",f.school(),YEAR,CLASS,MANAGER);
                                c.commit();
                            }
                        }
                    }
                }finally{blocker.rollback();}
                var response=task.get(30,TimeUnit.SECONDS);
                assertThat(response.getStatus()).isEqualTo(wait==Wait.ASSIGNMENT?404:403);
                assertThat(response.getHeader("Cache-Control")).contains("no-store");
                String raw=response.getContentAsString();
                if(!raw.isBlank()){
                    var denied=json.readTree(raw);
                    assertThat(denied.isObject()).isTrue();
                    if(denied.has("instance")){
                        assertThat(denied.path("instance").asText()).isEqualTo(path);
                        ((com.fasterxml.jackson.databind.node.ObjectNode)denied).remove("instance");
                    }
                    assertThat(denied.toString()).doesNotContain("Synthetic fictional learner","maximumPoints","points","studentName",
                        "studentId","gradeLabel","SCORED",MARKED.toString(),UNMARKED.toString());
                }
            }
            assertThat(stored(f)).isEqualTo(before);
            if(wait==Wait.ASSIGNMENT)read(f.point(EXAM,MARKED),MANAGER).andExpect(status().isNotFound());
        }
    }

    private ResultActions read(String path,String actor)throws Exception{return mvc.perform(get(path).with(auth(actor)));}
    private static org.springframework.test.web.servlet.request.RequestPostProcessor auth(String actor){return jwt().jwt(j->j.subject(actor));}
    private static Fixture fixture(String manager,int points)throws Exception{
        UUID school=UUID.randomUUID();
        try(var c=db()){
            c.setAutoCommit(false);
            exec(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic private mark','#164E63','UTC','en-IN',false)",school,"synth-private-mark-"+school);
            UUID managerRole=grant(c,school,manager,"exams.manage","exams.marks.enter");
            UUID teacherRole=grant(c,school,TEACHER,"exams.marks.enter");
            grant(c,school,REVIEWER,"exams.marks.approve");
            grant(c,school,PUBLISHER,"exams.marks.publish");
            grant(c,school,MANAGE_ONLY,"exams.manage");
            grant(c,school,UNASSIGNED,"exams.marks.enter");
            exec(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,'Synthetic year',date '2032-01-01',date '2032-12-31'),(?,?,'Synthetic later year',date '2033-01-01',date '2033-12-31')",school,YEAR,school,NEXT_YEAR);
            exec(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,'Synthetic class','A'),(?,?,?,'Synthetic next class','A')",school,YEAR,CLASS,school,NEXT_YEAR,NEXT_CLASS);
            exec(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,'Synthetic term',date '2032-01-01',date '2032-12-31')",school,YEAR,TERM);
            exec(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,'SCI','Synthetic science')",school,YEAR,SUBJECT);
            for(String actor:List.of(manager,TEACHER,REVIEWER,PUBLISHER))
                exec(c,"insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values (?,?,?,?,false)",school,YEAR,CLASS,actor);
            exec(c,"insert into student(school_id,id,student_number,display_name) values (?,?,'SYNTH-MARKED','Synthetic fictional learner marked'),(?,?,'SYNTH-UNMARKED','Synthetic fictional learner unmarked')",school,MARKED,school,UNMARKED);
            exec(c,"insert into student_placement(school_id,year_id,student_id,class_id) values (?,?,?,?),(?,?,?,?),(?,?,?,?)",
                school,YEAR,MARKED,CLASS,school,YEAR,UNMARKED,CLASS,school,NEXT_YEAR,MARKED,NEXT_CLASS);
            exec(c,"insert into exam_session(school_id,year_id,term_id,class_id,subject_id,id,title,exam_on,starts_minute,ends_minute,state,revision) values (?,?,?,?,?,?,'Synthetic examination',date '2032-06-01',540,600,'PUBLISHED',1)",school,YEAR,TERM,CLASS,SUBJECT,EXAM);
            exec(c,"insert into exam_mark_policy(school_id,exam_id,maximum_points) values (?,?,100)",school,EXAM);
            exec(c,"insert into exam_mark(school_id,exam_id,year_id,class_id,student_id) values (?,?,?,?,?)",school,EXAM,YEAR,CLASS,MARKED);
            exec(c,"insert into exam_mark_version(school_id,exam_id,student_id,version,mark_status,points) values (?,?,?,1,'SCORED',?)",school,EXAM,MARKED,points);
            exec(c,"update exam_mark set current_version=1,revision=1 where school_id=? and exam_id=? and student_id=?",school,EXAM,MARKED);
            c.commit();return new Fixture(school,managerRole,teacherRole,manager);
        }
    }
    private static UUID grant(Connection c,UUID school,String actor,String...permissions)throws Exception{
        UUID role=UUID.randomUUID();
        exec(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        exec(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        exec(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        for(String permission:permissions)exec(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,permission);
        return role;
    }
    private static List<String> stored(Fixture f)throws Exception{
        try(var c=db()){
            var out=new java.util.ArrayList<String>();
            for(String table:List.of("exam_session","exam_mark_policy","exam_mark","exam_mark_version","exam_mark_delivery","student_placement","audit_event")){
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
    private static UUID id(int n){return UUID.fromString("a1620000-0000-4000-8000-%012d".formatted(n));}
}
