package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.UUID;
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
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolLibraryOwnLoanTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class SchoolLibraryOwnLoanTest {
    private static final UUID EAST=id(1), WEST=id(2), YEAR=id(3), CLASS=id(4), LEARNER=id(5), PEER=id(6),
        BOOK=id(7), COPY=id(8), PEER_COPY=id(9), ROLE=id(10);
    private static final String MEMBER="synthetic-exact-loan-member", GUARDIAN="synthetic-exact-loan-guardian",
        STAFF="synthetic-exact-loan-staff";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic injected principal only");};}
    }

    @Test
    void ownExactLoanReproofNeverSubstitutesPeerSchoolOrRevokedLink()throws Exception{
        seed(EAST,"east","Synthetic East Title");seed(WEST,"west","Synthetic West Title");
        execute("""
            insert into school_membership(school_id,subject) values('%1$s','%2$s');
            insert into guardian_relationship(school_id,student_id,subject,verified_at)
                values('%1$s','%3$s','%2$s',clock_timestamp()-interval '1 day');
            """.formatted(EAST,GUARDIAN,LEARNER));
        LocalDate due=LocalDate.now(ZoneOffset.UTC).plusDays(7);
        String own=issue(EAST,COPY,LEARNER,due), peer=issue(EAST,PEER_COPY,PEER,due), foreign=issue(WEST,COPY,LEARNER,due);
        assertThat(auditCount(EAST)).isEqualTo(2);
        assertThat(auditCount(WEST)).isOne();
        String east=mine(EAST), west=mine(WEST);
        call(get(east),MEMBER,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].cursor").value(own));
        var before=exact(east,own,"Synthetic East Title",due);
        assertThat(before.get("returnedOn").isNull()).isTrue();
        exact(west,foreign,"Synthetic West Title",due);
        denied(east,foreign,MEMBER);denied(west,own,MEMBER);denied(east,peer,MEMBER);
        denied(east,id(99).toString(),MEMBER);
        // Ordinary guardian-linked history is still authorized, but does not become an own learner identity.
        call(get(east+"/children/"+LEARNER),GUARDIAN,null).andExpect(status().isOk())
            .andExpect(jsonPath("$[0].cursor").value(own));
        denied(east,own,GUARDIAN);
        call(get(root(EAST)+"/library/loans/"+own),MEMBER,null).andExpect(status().isForbidden());
        assertThat(auditCount(EAST)).isEqualTo(2);

        var staffReceipt=body(call(put(root(EAST)+"/library/loans/"+own+"/return"),STAFF,null)
            .andExpect(status().isOk()).andExpect(jsonPath("$.returnedOn").isString()));
        var after=exact(east,own,"Synthetic East Title",due);
        assertThat(after.get("returnedOn")).isEqualTo(staffReceipt.get("returnedOn"));
        assertThat(after.get("issuedOn")).isEqualTo(before.get("issuedOn"));
        assertThat(auditCount(EAST)).isEqualTo(3);
        assertThat(auditCount(WEST)).isOne();

        setLibrary(EAST,false);
        denied(east,own,MEMBER);
        exact(west,foreign,"Synthetic West Title",due);
        setLibrary(EAST,true);
        assertThat(exact(east,own,"Synthetic East Title",due)).isEqualTo(after);
        execute("""
            update student_account set revoked_at=clock_timestamp()
            where school_id='%1$s' and student_id='%2$s' and subject='%3$s' and revoked_at is null
            """.formatted(EAST,LEARNER,MEMBER));
        denied(east,own,MEMBER);
        exact(west,foreign,"Synthetic West Title",due);
        assertThat(auditCount(EAST)).isEqualTo(3);
        assertThat(auditCount(WEST)).isOne();
    }

    private JsonNode exact(String namespace,String loan,String title,LocalDate due)throws Exception{
        var result=body(call(get(namespace+"/"+loan),MEMBER,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.cursor").value(loan))
            .andExpect(jsonPath("$.title").value(title)).andExpect(jsonPath("$.dueOn").value(due.toString())));
        var fields=new ArrayList<String>(); result.fieldNames().forEachRemaining(fields::add);
        assertThat(fields).containsExactlyInAnyOrder("cursor","title","author","issuedOn","dueOn","returnedOn");
        return result;
    }
    private void denied(String namespace,String loan,String actor)throws Exception{
        call(get(namespace+"/"+loan),actor,null).andExpect(status().isNotFound())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(content().string(""));
    }
    private String issue(UUID school,UUID copy,UUID student,LocalDate date)throws Exception{
        var response=body(call(post(root(school)+"/library/books/"+BOOK+"/copies/"+copy+"/loans"),STAFF,"""
            {"operationId":"%s","studentId":"%s","dueOn":"%s"}
            """.formatted(UUID.randomUUID(),student,date)).andExpect(status().isCreated()));
        return UUID.fromString(response.get("id").asText()).toString();
    }

    private static void seed(UUID school,String slug,String title)throws Exception{
        execute("""
            insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
              values('%1$s','synthetic-loan-point-%2$s','Synthetic library school','#164E63','UTC','en-IN',false);
            insert into school_module_setting(school_id,module_key,enabled,revision)
              values('%1$s','library',true,1);
            insert into academic_year(school_id,id,label,starts_on,ends_on)
              values('%1$s','%3$s','Synthetic library year',
                  (clock_timestamp() at time zone 'UTC')::date-30,(clock_timestamp() at time zone 'UTC')::date+30);
            insert into academic_class(school_id,year_id,id,label,section) values('%1$s','%3$s','%4$s','Synthetic library class','A');
            insert into student(school_id,id,student_number,display_name)
              values('%1$s','%5$s','SYN-OWN','Synthetic own learner'),('%1$s','%6$s','SYN-PEER','Synthetic peer learner');
            insert into student_placement(school_id,year_id,student_id,class_id)
              values('%1$s','%3$s','%5$s','%4$s'),('%1$s','%3$s','%6$s','%4$s');
            insert into library_book(school_id,id,title,author,state)
              values('%1$s','%7$s','%13$s','Synthetic author','PUBLISHED');
            insert into library_copy(school_id,book_id,id,accession_code)
              values('%1$s','%7$s','%8$s','SYN-OWN-COPY'),('%1$s','%7$s','%9$s','SYN-PEER-COPY');
            insert into school_membership(school_id,subject) values('%1$s','%10$s'),('%1$s','%11$s');
            insert into school_role(school_id,id,label) values('%1$s','%12$s','Synthetic library writer');
            insert into membership_role(school_id,subject,role_id) values('%1$s','%11$s','%12$s');
            insert into role_permission(school_id,role_id,permission) values('%1$s','%12$s','library.loans.manage');
            insert into student_account(school_id,student_id,subject) values('%1$s','%5$s','%10$s');
            """.formatted(school,slug,YEAR,CLASS,LEARNER,PEER,BOOK,COPY,PEER_COPY,MEMBER,STAFF,ROLE,title));
    }
    private static void setLibrary(UUID school,boolean enabled)throws Exception{
        execute("update school_module_setting set enabled="+enabled+",revision=revision+1 where school_id='"+school+"' and module_key='library'");
    }
    private static long auditCount(UUID school)throws Exception{
        try(var c=db();var s=c.createStatement();var rows=s.executeQuery(
            "select count(*) from audit_event where school_id='"+school+"'")){
            assertThat(rows.next()).isTrue();return rows.getLong(1);
        }
    }
    private JsonNode body(ResultActions response)throws Exception{return json.readTree(response.andReturn().getResponse().getContentAsString());}
    private ResultActions call(MockHttpServletRequestBuilder request,String actor,String payload)throws Exception{
        if(payload!=null)request.contentType(MediaType.APPLICATION_JSON).content(payload);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private static String root(UUID school){return "/api/v1/schools/"+school;}
    private static String mine(UUID school){return root(school)+"/my-library/loans";}
    private static UUID id(long n){return new UUID(0xa945000000004000L,0x8000000000000000L+n);}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.execute(sql);}}
}
