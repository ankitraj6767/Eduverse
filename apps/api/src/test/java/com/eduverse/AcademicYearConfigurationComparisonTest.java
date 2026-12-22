package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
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
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(AcademicYearConfigurationComparisonTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class AcademicYearConfigurationComparisonTest {
    private static final UUID A=id(1),B=id(2),SOURCE=id(3),TARGET=id(4),PEER_ONLY=id(5);
    private static final String MANAGER="synthetic-year-comparison-manager",READ="synthetic-year-comparison-reader",
        WRITE="synthetic-year-comparison-writer";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic test claims only");};}
    }

    @BeforeAll void seed()throws Exception{
        try(var c=db()){
            for(var school:List.of(A,B)){
                execute(c,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic school','#123456','Asia/Kolkata','en-IN',false)",
                    school,school.equals(A)?"synthetic-config-comparison-a":"synthetic-config-comparison-b");
                grant(c,school,MANAGER,"academics.read","academics.manage");
                grant(c,school,READ,"academics.read");
                grant(c,school,WRITE,"academics.manage");
                year(c,school,SOURCE,"Source year","2030-01-01","2030-12-31");
                year(c,school,TARGET,"Target year","2031-01-01","2031-12-31");
            }
            year(c,B,PEER_ONLY,"Synthetic peer-only year","2032-01-01","2032-12-31");
            clazz(c,A,SOURCE,id(11),"Class 1","A");clazz(c,A,SOURCE,id(12),"Class 1","B");
            clazz(c,A,TARGET,id(13),"Class 1","A");clazz(c,A,TARGET,id(14),"Class 2","A");
            subject(c,A,SOURCE,id(15),"MATH","Mathematics");subject(c,A,SOURCE,id(16),"SCI","Science");
            subject(c,A,TARGET,id(17),"MATH","Advanced mathematics");subject(c,A,TARGET,id(18),"ART","Art");
            term(c,A,SOURCE,id(19),"Term 1","2030-01-01","2030-06-30");
            term(c,A,TARGET,id(20),"Term 1","2031-02-01","2031-07-15");
            term(c,A,TARGET,id(21),"Term 2","2031-07-16","2031-12-31");
            clazz(c,B,SOURCE,id(11),"Peer private class","A");
            subject(c,B,SOURCE,id(15),"MATH","Peer private subject");
            term(c,B,TARGET,id(20),"Peer private term","2031-02-01","2031-07-15");
        }
    }

    @Test void comparesExactBoundedConfigurationWithoutCopyingOrSchoolLeakage()throws Exception{
        var before=snapshot();
        mvc.perform(request(A,SOURCE,TARGET)).andExpect(status().isUnauthorized());
        act(request(A,SOURCE,TARGET),READ).andExpect(status().isForbidden());
        act(request(A,SOURCE,TARGET),WRITE).andExpect(status().isForbidden());
        act(request(A,SOURCE,PEER_ONLY),MANAGER).andExpect(status().isNotFound())
            .andExpect(result->assertThat(result.getResponse().getHeader("Cache-Control")).contains("no-store"));
        act(request(A,SOURCE,SOURCE),MANAGER).andExpect(status().isBadRequest());
        act(request(A,SOURCE,TARGET).param("targetYearId",TARGET.toString()),MANAGER).andExpect(status().isBadRequest());
        act(request(A,SOURCE,TARGET).param("after","cursor"),MANAGER).andExpect(status().isBadRequest());
        var body=act(request(A,SOURCE,TARGET),MANAGER).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.schoolId").value(A.toString()))
            .andExpect(jsonPath("$.source.id").value(SOURCE.toString()))
            .andExpect(jsonPath("$.target.id").value(TARGET.toString()))
            .andExpect(jsonPath("$.classes.length()").value(3))
            .andExpect(jsonPath("$.classes[0].label").value("Class 1"))
            .andExpect(jsonPath("$.classes[0].section").value("A"))
            .andExpect(jsonPath("$.classes[0].status").value("MATCHED"))
            .andExpect(jsonPath("$.classes[1].section").value("B"))
            .andExpect(jsonPath("$.classes[1].status").value("SOURCE_ONLY"))
            .andExpect(jsonPath("$.classes[2].status").value("TARGET_ONLY"))
            .andExpect(jsonPath("$.subjects.length()").value(3))
            .andExpect(jsonPath("$.subjects[0].code").value("ART"))
            .andExpect(jsonPath("$.subjects[0].status").value("TARGET_ONLY"))
            .andExpect(jsonPath("$.subjects[1].code").value("MATH"))
            .andExpect(jsonPath("$.subjects[1].sourceLabel").value("Mathematics"))
            .andExpect(jsonPath("$.subjects[1].targetLabel").value("Advanced mathematics"))
            .andExpect(jsonPath("$.subjects[1].status").value("DIFFERENT"))
            .andExpect(jsonPath("$.subjects[2].status").value("SOURCE_ONLY"))
            .andExpect(jsonPath("$.terms.length()").value(2))
            .andExpect(jsonPath("$.terms[0].label").value("Term 1"))
            .andExpect(jsonPath("$.terms[0].sourceStartsOn").value("2030-01-01"))
            .andExpect(jsonPath("$.terms[0].targetStartsOn").value("2031-02-01"))
            .andExpect(jsonPath("$.terms[0].targetEndsOn").value("2031-07-15"))
            .andExpect(jsonPath("$.terms[0].status").value("DIFFERENT"))
            .andExpect(jsonPath("$.terms[1].status").value("TARGET_ONLY"))
            .andReturn().getResponse().getContentAsString();
        assertThat(body).doesNotContain("Peer private","studentId","teacherSubject");
        assertThat(json.readTree(act(request(A,SOURCE,TARGET),MANAGER).andExpect(status().isOk())
            .andReturn().getResponse().getContentAsString())).isEqualTo(json.readTree(body));
        act(request(B,SOURCE,TARGET),MANAGER).andExpect(status().isOk())
            .andExpect(jsonPath("$.schoolId").value(B.toString()))
            .andExpect(jsonPath("$.classes[0].label").value("Peer private class"))
            .andExpect(jsonPath("$.subjects[0].sourceLabel").value("Peer private subject"))
            .andExpect(jsonPath("$.terms[0].label").value("Peer private term"));
        assertThat(snapshot()).isEqualTo(before);

        // Each limit is per year/kind; cap+1 is rejected instead of truncating.
        for(String kind:List.of("academic_class","academic_subject","academic_term")){
            int cap=kind.equals("academic_term")?100:400;
            try(var c=db()){
                switch(kind){
                    case "academic_class" -> execute(c,"""
                        insert into academic_class(school_id,year_id,id,label,section)
                        select ?,?,md5('config extra class '||n)::uuid,'EXTRA-'||n,'A'
                        from generate_series(1,?) n
                        """,A,TARGET,cap-2);
                    case "academic_subject" -> execute(c,"""
                        insert into academic_subject(school_id,year_id,id,code,label)
                        select ?,?,md5('config extra subject '||n)::uuid,'EXTRA-'||n,'Extra subject'
                        from generate_series(1,?) n
                        """,A,TARGET,cap-2);
                    case "academic_term" -> execute(c,"""
                        insert into academic_term(school_id,year_id,id,label,starts_on,ends_on)
                        select ?,?,md5('config extra term '||n)::uuid,'EXTRA-'||n,date '2031-01-01',date '2031-12-31'
                        from generate_series(1,?) n
                        """,A,TARGET,cap-2);
                    default -> throw new AssertionError();
                }
            }
            try{
                var boundary=snapshot();
                String array=kind.equals("academic_class")?"classes":kind.equals("academic_subject")?"subjects":"terms";
                int completeCount=kind.equals("academic_term")?cap:cap+1;
                act(request(A,SOURCE,TARGET),MANAGER).andExpect(status().isOk())
                    .andExpect(jsonPath("$."+array+".length()").value(completeCount));
                assertThat(snapshot()).isEqualTo(boundary);
                try(var c=db()){
                    switch(kind){
                        case "academic_class" -> clazz(c,A,TARGET,id(30),"EXTRA-OVER","A");
                        case "academic_subject" -> subject(c,A,TARGET,id(31),"EXTRA-OVER","Extra subject");
                        case "academic_term" -> term(c,A,TARGET,id(32),"EXTRA-OVER","2031-01-01","2031-12-31");
                        default -> throw new AssertionError();
                    }
                }
                var over=snapshot();
                act(request(A,SOURCE,TARGET),MANAGER).andExpect(status().isUnprocessableEntity())
                    .andExpect(jsonPath("$.classes").doesNotExist())
                    .andExpect(jsonPath("$.subjects").doesNotExist())
                    .andExpect(jsonPath("$.terms").doesNotExist())
                    .andExpect(result->assertThat(result.getResponse().getHeader("Cache-Control")).contains("no-store"));
                act(request(B,SOURCE,TARGET),MANAGER).andExpect(status().isOk());
                assertThat(snapshot()).isEqualTo(over);
            }finally{
                try(var c=db()){
                    execute(c,"delete from "+kind+" where school_id=? and year_id=? and "+
                        (kind.equals("academic_subject")?"code":"label")+" like 'EXTRA-%'",A,TARGET);
                }
            }
        }
        assertThat(snapshot()).isEqualTo(before);
        try(var c=db()){
            execute(c,"update school_membership set active=false where school_id=? and subject=?",A,MANAGER);
        }
        act(request(A,SOURCE,TARGET),MANAGER).andExpect(status().isForbidden());
        act(request(B,SOURCE,TARGET),MANAGER).andExpect(status().isOk());
    }

    private static MockHttpServletRequestBuilder request(UUID school,UUID source,UUID target){
        return get("/api/v1/schools/"+school+"/academic-years/"+source+"/configuration-comparison")
            .param("targetYearId",target.toString());
    }
    private ResultActions act(MockHttpServletRequestBuilder request,String actor)throws Exception{
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private static List<String> snapshot()throws Exception{
        var states=new ArrayList<String>();
        try(var c=db();var s=c.createStatement()){
            for(String table:List.of("academic_year","academic_class","academic_subject","academic_term",
                "student_placement","student_promotion","audit_event")){
                try(var r=s.executeQuery("select count(*)::text||':'||coalesce(md5(string_agg(to_jsonb(x)::text,'|' order by to_jsonb(x)::text)),'-') from "+
                    table+" x where school_id in ('"+A+"','"+B+"')")){
                    if(!r.next())throw new AssertionError("Missing snapshot");
                    states.add(r.getString(1));
                }
            }
        }
        return List.copyOf(states);
    }
    private static void grant(Connection c,UUID school,String actor,String... permissions)throws Exception{
        UUID role=UUID.randomUUID();
        execute(c,"insert into school_membership(school_id,subject) values (?,?)",school,actor);
        execute(c,"insert into school_role(school_id,id,label) values (?,?,?)",school,role,actor);
        execute(c,"insert into membership_role(school_id,subject,role_id) values (?,?,?)",school,actor,role);
        for(String grant:permissions)execute(c,"insert into role_permission(school_id,role_id,permission) values (?,?,?)",school,role,grant);
    }
    private static void year(Connection c,UUID school,UUID id,String label,String start,String end)throws Exception{
        execute(c,"insert into academic_year(school_id,id,label,starts_on,ends_on) values (?,?,?,cast(? as date),cast(? as date))",school,id,label,start,end);
    }
    private static void clazz(Connection c,UUID school,UUID year,UUID id,String label,String section)throws Exception{
        execute(c,"insert into academic_class(school_id,year_id,id,label,section) values (?,?,?,?,?)",school,year,id,label,section);
    }
    private static void subject(Connection c,UUID school,UUID year,UUID id,String code,String label)throws Exception{
        execute(c,"insert into academic_subject(school_id,year_id,id,code,label) values (?,?,?,?,?)",school,year,id,code,label);
    }
    private static void term(Connection c,UUID school,UUID year,UUID id,String label,String start,String end)throws Exception{
        execute(c,"insert into academic_term(school_id,year_id,id,label,starts_on,ends_on) values (?,?,?,?,cast(? as date),cast(? as date))",school,year,id,label,start,end);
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
    private static UUID id(int value){return new UUID(0xa129000000004000L,0x8000000000000000L+value);}
}
