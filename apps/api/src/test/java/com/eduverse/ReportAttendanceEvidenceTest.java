package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.time.LocalDate;
import java.time.OffsetDateTime;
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
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(ReportAttendanceEvidenceTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class ReportAttendanceEvidenceTest {
    private static final UUID DELTA=id(1),LONG=id(2),EMPTY=id(3),SKIP=id(4),ROLLBACK=id(5),LEGACY=id(6);
    private static final UUID YEAR=id(7),TERM=id(8),CLS=id(9),STUDENT=id(10),PEER=id(11),TEMPLATE=id(12),ROLE=id(13),LEGACY_CARD=id(14);
    private static final String OP="synthetic-attendance-evidence-author", FAMILY="synthetic-attendance-evidence-family";
    private static final String TERM_START="2025-01-01",TERM_END="2025-06-30";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic injected principals only");};}
    }

    @BeforeAll
    void seed()throws Exception{
        for(var school:List.of(DELTA,LONG,EMPTY,SKIP,ROLLBACK,LEGACY)){
            execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                   values('%1$s','attendance-evidence-%2$s','Synthetic school','#164E63','UTC','en-IN',false);
                insert into school_module_setting(school_id,module_key,enabled,revision) values('%1$s','attendance',true,1);
                insert into academic_year(school_id,id,label,starts_on,ends_on) values('%1$s','%3$s','Synthetic year','2025-01-01','2026-12-31');
                insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values('%1$s','%3$s','%4$s','Synthetic term','%5$s','%6$s');
                insert into academic_class(school_id,year_id,id,label,section) values('%1$s','%3$s','%7$s','Synthetic class','A');
                insert into student(school_id,id,student_number,display_name)
                    values('%1$s','%8$s','SYN-FIRST','Synthetic learner'),('%1$s','%9$s','SYN-PEER','Synthetic peer');
                insert into student_placement(school_id,year_id,class_id,student_id)
                    values('%1$s','%3$s','%7$s','%8$s'),('%1$s','%3$s','%7$s','%9$s');
                insert into report_card_template(school_id,id,template_key,label,version)
                    values('%1$s','%10$s','capture-evidence','Synthetic card',1);
                insert into report_card_template_section values('%1$s','%10$s',1,'%11$s','Synthetic report section');
                """.formatted(school,school.toString().substring(34),YEAR,TERM,TERM_START,school.equals(LONG)?"2026-12-31":TERM_END,
                    CLS,STUDENT,PEER,TEMPLATE,school.equals(SKIP)?"TEACHER_REMARKS":"ATTENDANCE_SUMMARY"));
            execute("""
                insert into school_membership(school_id,subject) values('%1$s','%2$s'),('%1$s','%3$s');
                insert into school_role(school_id,id,label) values('%1$s','%4$s','Synthetic evidence author');
                insert into membership_role values('%1$s','%2$s','%4$s');
                insert into role_permission values('%1$s','%4$s','academics.manage'),('%1$s','%4$s','reports.cards.draft'),
                   ('%1$s','%4$s','reports.cards.approve'),('%1$s','%4$s','reports.cards.publish');
                insert into student_account(school_id,student_id,subject) values('%1$s','%5$s','%3$s');
                """.formatted(school,OP,FAMILY,ROLE,STUDENT));
            if(!school.equals(EMPTY))execute("""
                insert into class_attendance(school_id,year_id,class_id,student_id,session_date,status,revision)
                   values('%1$s','%2$s','%3$s','%4$s','2025-02-01','PRESENT',1),
                         ('%1$s','%2$s','%3$s','%4$s','2025-02-02','ABSENT',1),
                         ('%1$s','%2$s','%3$s','%5$s','2025-02-02','EXCUSED',999),
                         ('%1$s','%2$s','%3$s','%4$s','2026-07-01','LATE',34)
                """.formatted(school,YEAR,CLS,STUDENT,PEER));
        }
        execute("""
            insert into school_report_card(school_id,id,year_id,term_id,class_id,student_id,revision)
                values('%1$s','%2$s','%3$s','%4$s','%5$s','%6$s',1);
            insert into school_report_card_revision(school_id,card_id,version,template_id,snapshot)
                values('%1$s','%2$s',1,'%7$s',
                  '{"studentName":"Synthetic learner","classLabel":"Synthetic class","section":"A","termLabel":"Synthetic term",
                    "templateLabel":"Synthetic card","sections":[{"kind":"ATTENDANCE_SUMMARY","heading":"Legacy"}],
                    "exams":[],"attendance":[{"status":"PRESENT","recordedDays":1}],"teacherRemarks":null,"principalRemarks":null}');
            insert into school_report_card_review(school_id,card_id,approved_version,released_version,review_revision)
                values('%1$s','%2$s',1,1,2);
            """.formatted(LEGACY,LEGACY_CARD,YEAR,TERM,CLS,STUDENT,TEMPLATE));
    }

    @Test
    void unchangedCountsStillBindExactRowRevisionsToOneMvccCapture()throws Exception {
        var v1=draft(DELTA,0);
        UUID card=UUID.fromString(v1.get("id").asText());
        var old=evidence(DELTA,card,1);
        var sampledOld=List.of("2025-02-01:PRESENT:1","2025-02-02:ABSENT:1");
        assertEvidence(DELTA,old,sampledOld);
        JsonNode v2;
        try(var pool=Executors.newSingleThreadExecutor();var blocker=db()){
            blocker.setAutoCommit(false);
            try(var sql=blocker.createStatement()){
                sql.execute("select id from school_report_card where school_id='%s' and id='%s' for update".formatted(DELTA,card));
            }
            var pending=pool.submit(()->draft(DELTA,1));
            try{
                var until=System.nanoTime()+TimeUnit.SECONDS.toNanos(7);
                boolean waiting=false;
                while(!waiting&&System.nanoTime()<until){
                    waiting=scalar("""
                        select count(*) from pg_stat_activity where datname=current_database() and usename='edu_app'
                         and wait_event_type='Lock' and query ilike '%from school_report_card%' and query ilike '%for update%'
                        """)>0;
                    if(!waiting)Thread.sleep(15);
                }
                assertThat(waiting).isTrue(); // report capture has completed; its entire next revision awaits this lock
                execute("""
                    update class_attendance set status=case status when 'PRESENT' then 'ABSENT' else 'PRESENT' end,
                       revision=revision+1 where school_id='%s' and student_id='%s' and session_date between '2025-02-01' and '2025-02-02'
                    """.formatted(DELTA,STUDENT));
            }finally{blocker.rollback();}
            v2=pending.get(12,TimeUnit.SECONDS);
        }
        var v3=draft(DELTA,2);
        assertThat(v1.get("content").get("attendance")).isEqualTo(v2.get("content").get("attendance"))
            .isEqualTo(v3.get("content").get("attendance"));
        var e2=evidence(DELTA,card,2);
        var e3=evidence(DELTA,card,3);
        assertEvidence(DELTA,e2,sampledOld);
        assertEvidence(DELTA,e3,List.of("2025-02-01:ABSENT:2","2025-02-02:PRESENT:2"));
        assertThat(e3.digest()).isNotEqualTo(reference(DELTA,e3.salt(),sampledOld));
        assertThat(e2.salt()).isNotEqualTo(e3.salt());
        assertThat(evidence(DELTA,card,1).digest()).isEqualTo(old.digest());
        assertThat(v3.toString()).doesNotContain(e3.salt().toString(),"evidenceDigest","capturedAt","termStart","termEnd","formatVersion");
    }

    @Test
    void exactEmptyEvidenceAndOutOfWindowOrExcludedKeepExistingCounts()throws Exception{
        var none=draft(EMPTY,0);
        var zero=evidence(EMPTY,UUID.fromString(none.get("id").asText()),1);
        assertEvidence(EMPTY,zero,List.of());
        assertThat(none.get("content").get("attendance").size()).isZero();
        var broad=draft(LONG,0);
        assertThat(broad.get("content").get("attendance").size()).isEqualTo(3);
        assertThat(evidenceCount(LONG)).isZero();
        var noAttendance=draft(SKIP,0);
        assertThat(noAttendance.get("content").get("attendance").size()).isZero();
        assertThat(evidenceCount(SKIP)).isZero();
    }

    @Test
    void failureAfterStagingRecordRollsBackEvidenceDraftAndAudit()throws Exception{
        execute("""
            create function synthetic_fail_attendance_evidence_audit() returns trigger language plpgsql as $$
            begin raise exception 'synthetic rollback' using errcode='23514'; end $$;
            create trigger synthetic_fail_attendance_evidence_audit before insert on audit_event
                for each row when(new.school_id='%s' and new.action='reports.cards.draft-version-created')
                execute function synthetic_fail_attendance_evidence_audit();
            """.formatted(ROLLBACK));
        try{
            assertThatThrownBy(()->draft(ROLLBACK,0)).hasRootCauseInstanceOf(SQLException.class);
            assertThat(evidenceCount(ROLLBACK)).isZero();
            for(String table:List.of("school_report_card","school_report_card_revision","audit_event"))
                assertThat(scalar("select count(*) from "+table+" where school_id='"+ROLLBACK+"'")).isZero();
        }finally{
            execute("drop trigger synthetic_fail_attendance_evidence_audit on audit_event; drop function synthetic_fail_attendance_evidence_audit()");
        }
        draft(ROLLBACK,0);
        assertThat(evidenceCount(ROLLBACK)).isOne();
    }

    @Test
    void noLegacyBackfillNoChangedReadDtoAndEvidenceIsPrivateAndImmutable()throws Exception{
        assertThat(evidenceCount(LEGACY)).isZero();
        req(get(report(LEGACY)+"/source-review").param("version","1"),OP,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.attendanceSources").value("NOT_VERSIONED"));
        var v2=draft(LEGACY,1);
        var id=UUID.fromString(v2.get("id").asText());
        assertThat(id).isEqualTo(LEGACY_CARD);
        assertThat(evidenceCount(LEGACY)).isOne();
        var evidence=evidence(LEGACY,id,2);
        req(put(report(LEGACY)+"/review"),OP,"{\"action\":\"APPROVE\",\"expectedReviewRevision\":2,\"version\":2}").andExpect(status().isOk());
        req(put(report(LEGACY)+"/review"),OP,"{\"action\":\"RELEASE\",\"expectedReviewRevision\":3,\"version\":2}").andExpect(status().isOk());
        req(get(report(LEGACY)+"/source-review").param("version","2"),OP,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.attendanceSources").value("NOT_VERSIONED"));
        var family=req(get("/api/v1/schools/"+LEGACY+"/academic-years/"+YEAR+"/terms/"+TERM+"/my-report-card"),FAMILY,null)
            .andExpect(status().isOk()).andExpect(jsonPath("$.version").value(2))
            .andReturn().getResponse().getContentAsString();
        assertThat(family).doesNotContain("formatVersion","evidence","capturedAt",evidence.salt().toString());
        try(var c=runtime();var s=c.createStatement()){
            c.setAutoCommit(false);
            s.execute("select set_config('eduverse.school_id','"+DELTA+"',true)");
            try(var rows=s.executeQuery("select count(*) from school_report_attendance_evidence where school_id='"+LEGACY+"'")){
                assertThat(rows.next()).isTrue();assertThat(rows.getLong(1)).isZero();
            }
            s.execute("select set_config('eduverse.school_id','"+LEGACY+"',true)");
            assertThatThrownBy(()->s.executeUpdate("update school_report_attendance_evidence set digest=digest where school_id='"+LEGACY+"'"))
                .isInstanceOfSatisfying(SQLException.class,e->assertThat(e.getSQLState()).isEqualTo("42501"));
            c.rollback();
        }
    }

    private record Evidence(UUID salt,byte[] digest,LocalDate starts,LocalDate ends,OffsetDateTime at,int formatVersion){}
    private static Evidence evidence(UUID school,UUID card,int rev)throws Exception{
        try(var c=db();var sql=c.prepareStatement("""
            select salt,digest,term_start,term_end,captured_at,format_version from school_report_attendance_evidence
            where school_id=? and card_id=? and report_version=?
            """)){
            sql.setObject(1,school);sql.setObject(2,card);sql.setInt(3,rev);
            try(var r=sql.executeQuery()){
                assertThat(r.next()).isTrue();
                return new Evidence(r.getObject(1,UUID.class),r.getBytes(2),r.getObject(3,LocalDate.class),
                    r.getObject(4,LocalDate.class),r.getObject(5,OffsetDateTime.class),r.getInt(6));
            }
        }
    }
    private static void assertEvidence(UUID school,Evidence e,List<String> rows)throws Exception{
        assertThat(e.formatVersion()).isOne();
        assertThat(e.starts()).isEqualTo(TERM_START);assertThat(e.ends()).isEqualTo(TERM_END);assertThat(e.at()).isNotNull();
        assertThat(e.digest()).isEqualTo(reference(school,e.salt(),rows));
    }
    private static byte[] reference(UUID school,UUID salt,List<String> rows)throws Exception{
        var header=String.join("|","eduverse.report-card.attendance/v1",school.toString(),YEAR.toString(),TERM.toString(),CLS.toString(),
            STUDENT.toString(),TERM_START,TERM_END,salt.toString());
        return MessageDigest.getInstance("SHA-256").digest((header+"\n"+String.join("\n",rows)).getBytes(StandardCharsets.UTF_8));
    }
    private JsonNode draft(UUID school,long expected)throws Exception{
        return json.readTree(req(put(report(school)),OP,"{\"templateId\":\"%s\",\"expectedRevision\":%d}".formatted(TEMPLATE,expected))
            .andExpect(status().isOk()).andReturn().getResponse().getContentAsString());
    }
    private ResultActions req(MockHttpServletRequestBuilder r,String who,String body)throws Exception{
        if(body!=null)r.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(r.with(jwt().jwt(j->j.subject(who))));
    }
    private static String report(UUID school){return "/api/v1/schools/"+school+"/academic-years/"+YEAR+"/terms/"+TERM+"/students/"+STUDENT+"/report-card";}
    private static UUID id(int n){return UUID.fromString("aa930000-0000-0000-0000-%012x".formatted(n));}
    private static Connection db()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),
        System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static Connection runtime()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),
        System.getenv("EDU_DB_USER"),System.getenv("EDU_DB_PASSWORD"));}
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
    private static long scalar(String sql)throws Exception{try(var c=db();var s=c.createStatement();var r=s.executeQuery(sql)){r.next();return r.getLong(1);}}
    private static long evidenceCount(UUID school)throws Exception{
        return scalar("select count(*) from school_report_attendance_evidence where school_id='%s'".formatted(school));
    }
}
