package com.eduverse;

import java.sql.DriverManager;
import java.util.UUID;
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
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolLibraryOwnReservationLinkScopeTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class SchoolLibraryOwnReservationLinkScopeTest {
    private static final UUID SCHOOL=id(1), STUDENT=id(2), BOOK=id(3), PRIOR=id(4), CURRENT=id(5),
        PRIOR_OPERATION=id(6), CURRENT_OPERATION=id(7), PRIOR_EPOCH=id(8), PRIOR_EPOCH_OPERATION=id(9);
    private static final String OWNER="synthetic-exact-hold-scope-owner", PRIOR_OWNER="synthetic-exact-hold-scope-prior",
        GUARDIAN="synthetic-exact-hold-scope-guardian", PATH="/api/v1/schools/"+SCHOOL+"/my-library/reservations";
    @Autowired MockMvc mvc;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic injected principal only");};}
    }

    @Test
    void exactOwnLinkAndGuardianDateWindowRemainDifferentScopes()throws Exception{
        seed();
        mvc.perform(get(PATH).param("limit","1").with(jwt().jwt(j->j.subject(OWNER))))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(CURRENT.toString()))
            .andExpect(jsonPath("$[0].state").value("CANCELLED")).andExpect(jsonPath("$[0].actorSubject").doesNotExist());
        mvc.perform(get(PATH).param("after",CURRENT.toString()).with(jwt().jwt(j->j.subject(OWNER))))
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));

        // Family visibility still follows its distinct existing verified-at window.
        mvc.perform(get(PATH+"/children/"+STUDENT).with(jwt().jwt(j->j.subject(GUARDIAN))))
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(3))
            .andExpect(jsonPath("$[0].id").value(PRIOR.toString()))
            .andExpect(jsonPath("$[1].id").value(CURRENT.toString()))
            .andExpect(jsonPath("$[2].id").value(PRIOR_EPOCH.toString()))
            .andExpect(jsonPath("$[0].actorSubject").doesNotExist());
        mvc.perform(get(PATH).with(jwt().jwt(j->j.subject(PRIOR_OWNER))))
            .andExpect(status().isNotFound());
    }

    private static void seed()throws Exception{
        try(var c=db();var sql=c.createStatement()){
            sql.execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values('%1$s','synthetic-exact-hold-account-scope','Synthetic school','#164E63','UTC','en-IN',false);
                insert into school_module_setting(school_id,module_key,enabled,revision)
                    values('%1$s','library',true,1),('%1$s','library_reservations',true,1);
                insert into school_membership(school_id,subject) values('%1$s','%8$s'),('%1$s','%9$s'),('%1$s','%10$s');
                insert into student(school_id,id,student_number,display_name)
                    values('%1$s','%2$s','SYN-EXACT-HOLD','Synthetic student');
                insert into student_account(school_id,student_id,subject,linked_at)
                    values('%1$s','%2$s','%8$s',transaction_timestamp()-interval '2 hours');
                insert into guardian_relationship(school_id,student_id,subject,verified_at)
                    values('%1$s','%2$s','%10$s',transaction_timestamp()-interval '3 days');
                insert into library_book(school_id,id,title,state)
                    values('%1$s','%3$s','Synthetic archived reservation history','PUBLISHED');
                insert into library_reservation(school_id,book_id,id,student_id,actor_subject,linked_at,operation_id,
                    ordinal,requested_at,expires_at,expires_on,state,revision)
                    values
                      ('%1$s','%3$s','%4$s','%2$s','%9$s',transaction_timestamp()-interval '2 hours','%6$s',
                        2,transaction_timestamp()-interval '2 hours',transaction_timestamp()+interval '1 day',current_date+1,'CANCELLED',1),
                      ('%1$s','%3$s','%5$s','%2$s','%8$s',transaction_timestamp()-interval '2 hours','%7$s',
                        3,transaction_timestamp()-interval '1 hour',transaction_timestamp()+interval '1 day',current_date+1,'CANCELLED',1),
                      ('%1$s','%3$s','%11$s','%2$s','%8$s',transaction_timestamp()-interval '3 days','%12$s',
                        1,transaction_timestamp()-interval '2 hours',transaction_timestamp()+interval '1 day',current_date+1,'CANCELLED',1);
                """.formatted(SCHOOL,STUDENT,BOOK,PRIOR,CURRENT,PRIOR_OPERATION,CURRENT_OPERATION,OWNER,PRIOR_OWNER,
                    GUARDIAN,PRIOR_EPOCH,PRIOR_EPOCH_OPERATION));
        }
    }

    private static UUID id(long n){return new UUID(0xa84a000000004000L,0x8000000000000000L+n);}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
}
