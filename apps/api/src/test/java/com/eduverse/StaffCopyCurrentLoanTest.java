package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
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
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.web.servlet.MockMvc;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(StaffCopyCurrentLoanTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class StaffCopyCurrentLoanTest {
    private static final UUID EAST=id(1),WEST=id(2),BOOK=id(3),EDITION=id(4),COPY=id(5),SIBLING=id(6),EMPTY=id(7),
        LEARNER=id(8),CAT_ROLE=id(9),CIRC_ROLE=id(10),MANAGE_ROLE=id(11),EAST_LOAN=id(12),WEST_LOAN=id(13),
        SIBLING_LOAN=id(14),HISTORICAL=id(15);
    private static final String DUAL="synthetic-copy-point-dual",CATALOGUE="synthetic-copy-point-catalogue",
        CIRCULATION="synthetic-copy-point-circulation",MANAGER="synthetic-copy-point-manager";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic injected principal only");};}
    }

    @Test
    void exactCopyNavigationReturnsOnlyCurrentLoanPointerFromTheSameAuthorizedSchool()throws Exception{
        seed(EAST,"east",EAST_LOAN);seed(WEST,"west",WEST_LOAN);
        insertLoan(EAST,EDITION,SIBLING,SIBLING_LOAN,false);
        insertLoan(EAST,BOOK,COPY,HISTORICAL,true);
        long before=audits(EAST)+audits(WEST);
        pointer(EAST,BOOK,COPY,DUAL,EAST_LOAN);pointer(WEST,BOOK,COPY,DUAL,WEST_LOAN);
        pointer(EAST,EDITION,SIBLING,DUAL,SIBLING_LOAN);
        pointer(EAST,BOOK,COPY,MANAGER,EAST_LOAN);
        denied(EAST,BOOK,SIBLING,DUAL);denied(EAST,EDITION,COPY,DUAL);
        denied(EAST,BOOK,EMPTY,DUAL);denied(EAST,BOOK,id(99),DUAL);denied(id(98),BOOK,COPY,DUAL);
        denied(EAST,BOOK,COPY,CATALOGUE);denied(EAST,BOOK,COPY,CIRCULATION);
        mvc.perform(get(root(EAST)+"/library/loans/"+EAST_LOAN).with(jwt().jwt(j->j.subject(CIRCULATION))))
            .andExpect(status().isOk()).andExpect(jsonPath("$.id").value(EAST_LOAN.toString()))
            .andExpect(jsonPath("$.bookId").value(BOOK.toString())).andExpect(jsonPath("$.copyId").value(COPY.toString()));
        mvc.perform(get(root(EAST)+"/library/loans/"+EAST_LOAN).with(jwt().jwt(j->j.subject(CATALOGUE))))
            .andExpect(status().isForbidden());

        execute("delete from role_permission where school_id='"+EAST+"' and role_id='"+CIRC_ROLE+"' and permission='library.loans.read'");
        denied(EAST,BOOK,COPY,DUAL);pointer(WEST,BOOK,COPY,DUAL,WEST_LOAN);
        execute("insert into role_permission(school_id,role_id,permission) values ('"+EAST+"','"+CIRC_ROLE+"','library.loans.read')");
        execute("update school_module_setting set enabled=false,revision=revision+1 where school_id='"+EAST+"' and module_key='library'");
        denied(EAST,BOOK,COPY,DUAL);pointer(WEST,BOOK,COPY,DUAL,WEST_LOAN);
        execute("update school_module_setting set enabled=true,revision=revision+1 where school_id='"+EAST+"' and module_key='library'");
        pointer(EAST,BOOK,COPY,DUAL,EAST_LOAN);
        execute("update school_membership set active=false where school_id='"+EAST+"' and subject='"+DUAL+"'");
        denied(EAST,BOOK,COPY,DUAL);pointer(WEST,BOOK,COPY,DUAL,WEST_LOAN);

        // Commit a synthetic return; the earlier loan history must not substitute for an unreturned loan.
        execute("update library_loan set returned_at=clock_timestamp(),returned_on=current_date where school_id='"+EAST+"' and id='"+EAST_LOAN+"'");
        denied(EAST,BOOK,COPY,MANAGER);
        pointer(EAST,EDITION,SIBLING,MANAGER,SIBLING_LOAN);
        assertThat(audits(EAST)+audits(WEST)).isEqualTo(before);
    }

    private void pointer(UUID school,UUID book,UUID copy,String actor,UUID loan)throws Exception{
        var response=mvc.perform(get(path(school,book,copy)).with(jwt().jwt(j->j.subject(actor))))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_JSON))
            .andReturn().getResponse();
        assertThat(json.readTree(response.getContentAsString()))
            .isEqualTo(json.createObjectNode().put("loanId",loan.toString()));
    }

    private void denied(UUID school,UUID book,UUID copy,String actor)throws Exception{
        mvc.perform(get(path(school,book,copy)).with(jwt().jwt(j->j.subject(actor))))
            .andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().string(""));
    }

    private static String root(UUID school){return "/api/v1/schools/"+school;}

    private static String path(UUID school,UUID book,UUID copy){
        return root(school)+"/library/books/"+book+"/copies/"+copy+"/current-loan";
    }

    private static void seed(UUID school,String suffix,UUID loan)throws Exception{
        execute("""
            insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
              values('%1$s','synthetic-copy-loan-%2$s','Synthetic circulation campus','#164E63','UTC','en-IN',false);
            insert into school_module_setting(school_id,module_key,enabled,revision) values('%1$s','library',true,1);
            insert into student(school_id,id,student_number,display_name) values('%1$s','%3$s','SYN-LOAN','Synthetic learner');
            insert into library_book(school_id,id,title,author,state)
              values('%1$s','%4$s','Synthetic title','Synthetic author','PUBLISHED'),
                    ('%1$s','%5$s','Synthetic other edition','Synthetic author','PUBLISHED');
            insert into library_copy(school_id,book_id,id,accession_code)
              values('%1$s','%4$s','%6$s','SYN-CURRENT'),('%1$s','%5$s','%7$s','SYN-OTHER-EDITION'),
                    ('%1$s','%4$s','%8$s','SYN-EMPTY');
            insert into school_role(school_id,id,label)
              values('%1$s','%9$s','Synthetic catalogue role'),('%1$s','%10$s','Synthetic circulation role'),
                    ('%1$s','%11$s','Synthetic library manager');
            insert into school_membership(school_id,subject)
              values('%1$s','%12$s'),('%1$s','%13$s'),('%1$s','%14$s'),('%1$s','%15$s');
            insert into membership_role(school_id,subject,role_id)
              values('%1$s','%12$s','%9$s'),('%1$s','%12$s','%10$s'),('%1$s','%13$s','%9$s'),
                    ('%1$s','%14$s','%10$s'),('%1$s','%15$s','%11$s');
            insert into role_permission(school_id,role_id,permission)
              values('%1$s','%9$s','library.read'),('%1$s','%10$s','library.loans.read'),
                    ('%1$s','%11$s','library.manage'),('%1$s','%11$s','library.loans.manage');
            """.formatted(school,suffix,LEARNER,BOOK,EDITION,COPY,SIBLING,EMPTY,CAT_ROLE,CIRC_ROLE,MANAGE_ROLE,
                DUAL,CATALOGUE,CIRCULATION,MANAGER));
        insertLoan(school,BOOK,COPY,loan,false);
    }

    private static void insertLoan(UUID school,UUID book,UUID copy,UUID loan,boolean returned)throws Exception{
        execute("""
            insert into library_loan(school_id,id,book_id,copy_id,student_id,operation_id,issued_on,due_on,returned_on,returned_at)
              values('%1$s','%2$s','%3$s','%4$s','%5$s','%2$s',current_date-7,current_date+7,%6$s,%7$s)
            """.formatted(school,loan,book,copy,LEARNER,returned?"current_date-1":"null",returned?"clock_timestamp()-interval '1 day'":"null"));
    }

    private static long audits(UUID school)throws Exception{
        try(var db=db();var s=db.createStatement();var rows=s.executeQuery("select count(*) from audit_event where school_id='"+school+"'")){
            assertThat(rows.next()).isTrue();return rows.getLong(1);
        }
    }

    private static UUID id(long n){return new UUID(0xa942000000004000L,0x8000000000000000L+n);}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(String sql)throws Exception{try(var db=db();var s=db.createStatement()){s.execute(sql);}}
}
