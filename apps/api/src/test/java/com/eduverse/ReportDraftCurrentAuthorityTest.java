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
@Import(ReportDraftCurrentAuthorityTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class ReportDraftCurrentAuthorityTest {
    private static final String ACTOR="synthetic-report-draft-author", HEADER="X-Eduverse-Report-Draft-Scope";
    private static final UUID YEAR=id(1),TERM=id(2),CLS=id(3),STUDENT=id(4),TEMPLATE=id(5),ROLE=id(6),OTHER=id(7);
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic injected principals only");};}
    }

    @Test void markerMeansExactCurrentPositiveOrKnownDefaultAbsenceOnly() throws Exception {
        UUID school=fixture(),peer=fixture();
        context(school).andExpect(status().isOk()).andExpect(header().string(HEADER,"current-v1"));
        read(school,null).andExpect(status().isNotFound()).andExpect(header().string(HEADER,"current-v1"))
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
        read(school,1L).andExpect(status().isNotFound()).andExpect(header().doesNotExist(HEADER));
        mvc.perform(get(path(school)).content("unexpected").with(jwt().jwt(j->j.subject(ACTOR))))
            .andExpect(status().isNotFound()).andExpect(header().doesNotExist(HEADER));
        mvc.perform(get(path(school)).header("Transfer-Encoding","chunked").with(jwt().jwt(j->j.subject(ACTOR))))
            .andExpect(status().isNotFound()).andExpect(header().doesNotExist(HEADER));
        mvc.perform(get(path(school)+"/context").content("unexpected").with(jwt().jwt(j->j.subject(ACTOR))))
            .andExpect(status().isOk()).andExpect(header().doesNotExist(HEADER));
        mvc.perform(get(path(school)).param("version","").with(jwt().jwt(j->j.subject(ACTOR))))
            .andExpect(status().isNotFound()).andExpect(header().doesNotExist(HEADER));
        mvc.perform(get(path(school).replace(STUDENT.toString(),OTHER.toString())).with(jwt().jwt(j->j.subject(ACTOR))))
            .andExpect(status().isNotFound()).andExpect(header().doesNotExist(HEADER));
        draft(school,0,"Principal original").andExpect(status().isOk()).andExpect(header().string(HEADER,"current-v1"))
            .andExpect(jsonPath("$.version").value(1));
        execute("delete from role_permission where school_id='%s' and role_id='%s' and permission='reports.cards.approve'".formatted(school,ROLE));
        draft(school,1,null).andExpect(status().isOk()).andExpect(jsonPath("$.version").value(2))
            .andExpect(jsonPath("$.content.principalRemarks").value("Principal original"));
        read(school,1L).andExpect(status().isOk()).andExpect(header().string(HEADER,"current-v1"))
            .andExpect(jsonPath("$.content.principalRemarks").value("Principal original"));
        read(school,3L).andExpect(status().isNotFound()).andExpect(header().doesNotExist(HEADER));
        for(String query:List.of("version=%31","version=1&")){
            mvc.perform(get(java.net.URI.create(path(school)+"?"+query)).with(jwt().jwt(j->j.subject(ACTOR))))
                .andExpect(status().isOk()).andExpect(header().doesNotExist(HEADER));
        }
        mvc.perform(get(path(school)).queryParam("version","1").content("unexpected").with(jwt().jwt(j->j.subject(ACTOR))))
            .andExpect(status().isOk()).andExpect(header().doesNotExist(HEADER));
        assertThat(count(peer,"school_report_card")).isZero();
        execute("delete from role_permission where school_id='%s' and role_id='%s' and permission='reports.cards.draft'".formatted(peer,ROLE));
        read(peer,null).andExpect(status().isForbidden()).andExpect(header().doesNotExist(HEADER));
        assertThat(count(school,"school_report_card_revision")).isEqualTo(2);
        assertThat(count(school,"school_report_attendance_evidence")).isEqualTo(2);
        assertThat(count(school,"audit_event")).isEqualTo(2);
    }

    @Test void actualRevisionReadWaitRechecksCurrentDraftAndClassScope() throws Exception {
        for(String loss:List.of("draft","membership","assignment")){
            UUID school=fixture();
            draft(school,0,"Principal original").andExpect(status().isOk());
            try(var pool=Executors.newSingleThreadExecutor();var blocker=db()){
                blocker.setAutoCommit(false);
                try(var sql=blocker.createStatement()){
                    sql.execute("lock table school_report_card_revision in access exclusive mode");
                    long pid=pid(blocker);
                    var pending=pool.submit(()->read(school,null).andReturn().getResponse());
                    try{
                        await(pid,"school_report_card_revision","AccessShareLock");
                        revoke(school,loss);
                    }finally{blocker.rollback();}
                    var response=pending.get(15,TimeUnit.SECONDS);
                    assertThat(response.getStatus()).isEqualTo(loss.equals("assignment")?404:403);
                    assertThat(response.getHeader(HEADER)).isNull();
                    assertThat(response.getContentAsString()).doesNotContain("Principal original","Synthetic learner");
                }
            }
            assertThat(count(school,"school_report_card_revision")).isOne();
            assertThat(count(school,"audit_event")).isOne();
        }
    }

    @Test void actualAuditWaitRollsBackNewVersionAndEvidenceOnCurrentLoss() throws Exception {
        for(String loss:List.of("draft","membership","assignment","approve","attendance")){
            UUID school=fixture();
            draft(school,0,"Principal original").andExpect(status().isOk());
            var original=read(school,1L).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
            try(var pool=Executors.newSingleThreadExecutor();var blocker=db()){
                blocker.setAutoCommit(false);
                try(var sql=blocker.createStatement()){
                    sql.execute("lock table audit_event in access exclusive mode");
                    long pid=pid(blocker);
                    var pending=pool.submit(()->draft(school,1,"Principal changed").andReturn().getResponse());
                    try{
                        await(pid,"audit_event","RowExclusiveLock");
                        revoke(school,loss);
                    }finally{blocker.rollback();}
                    var response=pending.get(15,TimeUnit.SECONDS);
                    assertThat(response.getStatus()).isEqualTo(loss.equals("assignment")?404:loss.equals("attendance")?409:403);
                    assertThat(response.getHeader(HEADER)).isNull();
                    assertThat(response.getContentAsString()).doesNotContain("Principal changed","Synthetic learner");
                }
            }
            assertThat(count(school,"school_report_card")).isOne();
            assertThat(count(school,"school_report_card_revision")).isOne();
            assertThat(count(school,"school_report_attendance_evidence")).isOne();
            assertThat(count(school,"audit_event")).isOne();
            assertThat(scalar("select revision from school_report_card where school_id='"+school+"'")).isOne();
            // Restore only the deliberately removed synthetic authorization to inspect the unchanged historical snapshot.
            restore(school,loss);
            var reread=read(school,1L).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
            assertThat(json.readTree(reread)).isEqualTo(json.readTree(original));
        }
    }

    private static void revoke(UUID school,String loss)throws Exception{
        String sql=switch(loss){
            case "membership"->"update school_membership set active=false where school_id='%s' and subject='%s'".formatted(school,ACTOR);
            case "assignment"->"delete from class_staff where school_id='%s' and subject='%s'".formatted(school,ACTOR);
            case "attendance"->"update school_module_setting set enabled=false where school_id='%s' and module_key='attendance'".formatted(school);
            default->"delete from role_permission where school_id='%s' and role_id='%s' and permission='reports.cards.%s'".formatted(school,ROLE,loss);
        };
        execute(sql);
    }
    private static void restore(UUID school,String loss)throws Exception{
        String sql=switch(loss){
            case "membership"->"update school_membership set active=true where school_id='%s' and subject='%s'".formatted(school,ACTOR);
            case "assignment"->assignment(school);
            case "attendance"->"update school_module_setting set enabled=true where school_id='%s' and module_key='attendance'".formatted(school);
            default->"insert into role_permission values('%s','%s','reports.cards.%s')".formatted(school,ROLE,loss);
        };
        execute(sql);
    }
    private static String assignment(UUID school){
        return "insert into class_staff(school_id,year_id,class_id,subject,can_mark_attendance) values('%s','%s','%s','%s',false)".formatted(school,YEAR,CLS,ACTOR);
    }
    private ResultActions context(UUID school)throws Exception{
        return mvc.perform(get(path(school)+"/context").with(jwt().jwt(j->j.subject(ACTOR))));
    }
    private ResultActions read(UUID school,Long version)throws Exception{
        var request=get(path(school)).with(jwt().jwt(j->j.subject(ACTOR)));
        if(version!=null)request.queryParam("version",version.toString());
        return mvc.perform(request);
    }
    private ResultActions draft(UUID school,int expected,String principal)throws Exception{
        return mvc.perform(put(path(school)).with(jwt().jwt(j->j.subject(ACTOR))).contentType(MediaType.APPLICATION_JSON)
            .content(json.writeValueAsString(new NewReportCardDraft(TEMPLATE,(long)expected,"Synthetic teacher note",principal))));
    }
    private static String path(UUID school){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/terms/"+TERM+"/students/"+STUDENT+"/report-card";}
    private static UUID fixture()throws Exception{
        UUID school=UUID.randomUUID();
        execute("""
            insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
               values('%1$s','synth-report-draft-%1$s','Synthetic school','#164E63','UTC','en-IN',false);
            insert into school_module_setting(school_id,module_key,enabled,revision) values('%1$s','attendance',true,1);
            insert into academic_year(school_id,id,label,starts_on,ends_on) values('%1$s','%2$s','Synthetic year','2025-01-01','2026-12-31');
            insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values('%1$s','%2$s','%3$s','Synthetic term','2025-01-01','2025-06-30');
            insert into academic_class(school_id,year_id,id,label,section) values('%1$s','%2$s','%4$s','Synthetic class','A');
            insert into student(school_id,id,student_number,display_name) values('%1$s','%5$s','SYN-FIRST','Synthetic learner');
            insert into student_placement(school_id,year_id,class_id,student_id) values('%1$s','%2$s','%4$s','%5$s');
            insert into report_card_template(school_id,id,template_key,label,version) values('%1$s','%6$s','authority-draft','Synthetic card',1);
            insert into report_card_template_section values('%1$s','%6$s',1,'ATTENDANCE_SUMMARY','Attendance'),
                ('%1$s','%6$s',2,'TEACHER_REMARKS','Teacher'),('%1$s','%6$s',3,'PRINCIPAL_REMARKS','Principal');
            insert into school_membership(school_id,subject) values('%1$s','%7$s');
            insert into school_role(school_id,id,label) values('%1$s','%8$s','Synthetic author');
            insert into membership_role values('%1$s','%7$s','%8$s');
            insert into role_permission values('%1$s','%8$s','reports.cards.draft'),('%1$s','%8$s','reports.cards.approve');
            insert into class_attendance(school_id,year_id,class_id,student_id,session_date,status,revision)
               values('%1$s','%2$s','%4$s','%5$s','2025-02-01','PRESENT',1);
            """.formatted(school,YEAR,TERM,CLS,STUDENT,TEMPLATE,ACTOR,ROLE));
        execute(assignment(school));
        return school;
    }
    private static void await(long blocker,String relation,String mode)throws Exception{
        long end=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(System.nanoTime()<end){
            if(scalar("""
                select count(*) from pg_stat_activity a join pg_locks l on l.pid=a.pid
                where a.datname=current_database() and a.usename='edu_app' and %d=any(pg_blocking_pids(a.pid))
                    and not l.granted and l.locktype='relation' and l.relation='public.%s'::regclass and l.mode='%s'
                """.formatted(blocker,relation,mode))>0)return;
            Thread.sleep(20);
        }
        throw new AssertionError("No expected report draft wait on "+relation);
    }
    private static long pid(Connection c)throws Exception{
        try(var q=c.createStatement();var r=q.executeQuery("select pg_backend_pid()")){r.next();return r.getLong(1);}
    }
    private static long count(UUID school,String table)throws Exception{
        return scalar("select count(*) from "+table+" where school_id='"+school+"'");
    }
    private static UUID id(int n){return UUID.fromString("a1770000-0000-4000-8000-%012x".formatted(n));}
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),
        System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static long scalar(String sql)throws Exception{try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}}
}
