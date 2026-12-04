package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.List;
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
@Import(SchoolLibraryFulfilledHoldReturnTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class SchoolLibraryFulfilledHoldReturnTest {
    private static final UUID SCHOOL=id(1),YEAR=id(2),CLASS=id(3),A=id(4),B=id(5),BOOK=id(6),COPY=id(7),ROLE=id(8);
    private static final String FIRST="synthetic-hold-return-first",SECOND="synthetic-hold-return-second",
        STAFF="synthetic-hold-return-circulation";
    private static final String ROOT="/api/v1/schools/"+SCHOOL, MINE=ROOT+"/my-library/reservations",
        OWN_LOANS=ROOT+"/my-library/loans", TITLE=ROOT+"/library/books/"+BOOK,
        QUEUE=TITLE+"/reservations", ISSUE=TITLE+"/copies/"+COPY+"/loans",
        RESERVE=ROOT+"/my-library/books/"+BOOK+"/reservations";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic injected principal only");};}
    }

    @Test
    void returnedFulfilledLoanFreesOneCopyForTheNextHoldWithoutReplacingEitherHistory()throws Exception{
        seed();
        var firstHold=reserve(FIRST);
        var secondHold=reserve(SECOND);
        hold(FIRST,firstHold,"READY",0);
        hold(SECOND,secondHold,"WAITING",0);
        var due=LocalDate.now(ZoneOffset.UTC).plusDays(7);
        var firstLoan=issue(A,due);
        var fulfilledA=hold(FIRST,firstHold,"FULFILLED",1);
        hold(SECOND,secondHold,"WAITING",0);
        emptyLoans(SECOND);
        var outstanding=loan(FIRST,firstLoan);
        assertThat(outstanding.get("returnedOn").isNull()).isTrue();
        assertThat(databaseCounts()).containsExactly(1L,1L,2L,1L,0L);

        String returnPath=ROOT+"/library/loans/"+firstLoan+"/return";
        var recorded=body(call(put(returnPath),STAFF,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.id").value(firstLoan.toString()))
            .andExpect(jsonPath("$.returnedOn").isString()));
        assertThat(body(call(put(returnPath),STAFF,null).andExpect(status().isOk()))).isEqualTo(recorded);
        var closedA=loan(FIRST,firstLoan);
        assertThat(closedA.get("returnedOn")).isEqualTo(recorded.get("returnedOn"));
        assertThat(closedA.get("issuedOn")).isEqualTo(outstanding.get("issuedOn"));
        assertThat(closedA.get("dueOn")).isEqualTo(outstanding.get("dueOn"));
        assertThat(hold(FIRST,firstHold,"FULFILLED",1)).isEqualTo(fulfilledA);
        hold(SECOND,secondHold,"READY",0);
        call(get(QUEUE),STAFF,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(secondHold.toString()))
            .andExpect(jsonPath("$[0].state").value("READY"));
        emptyLoans(SECOND);
        assertThat(databaseCounts()).containsExactly(1L,0L,2L,1L,1L);

        var secondLoan=issue(B,due);
        assertThat(secondLoan).isNotEqualTo(firstLoan);
        hold(SECOND,secondHold,"FULFILLED",1);
        var outstandingB=loan(SECOND,secondLoan);
        assertThat(outstandingB.get("returnedOn").isNull()).isTrue();
        assertThat(loan(FIRST,firstLoan)).isEqualTo(closedA);
        assertThat(hold(FIRST,firstHold,"FULFILLED",1)).isEqualTo(fulfilledA);
        call(get(QUEUE),STAFF,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        verifyLink(firstHold,firstLoan,A,true);verifyLink(secondHold,secondLoan,B,false);
        assertThat(databaseCounts()).containsExactly(2L,1L,2L,2L,1L);
    }

    private static void seed()throws Exception{
        try(var c=db();var sql=c.createStatement()){
            sql.execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values('%1$s','synthetic-fulfilled-hold-return','Synthetic single-copy circulation','#164E63','UTC','en-IN',false);
                insert into school_module_setting(school_id,module_key,enabled,revision)
                    values('%1$s','library',true,1),('%1$s','library_reservations',true,1);
                insert into school_membership(school_id,subject) values('%1$s','%9$s'),('%1$s','%10$s'),('%1$s','%11$s');
                insert into school_role(school_id,id,label) values('%1$s','%8$s','Synthetic loan and queue permissions');
                insert into membership_role(school_id,subject,role_id) values('%1$s','%11$s','%8$s');
                insert into role_permission(school_id,role_id,permission)
                    values('%1$s','%8$s','library.loans.manage'),('%1$s','%8$s','library_reservations.staff.read');
                insert into academic_year(school_id,id,label,starts_on,ends_on)
                    values('%1$s','%2$s','Synthetic current year',current_date-30,current_date+30);
                insert into academic_class(school_id,year_id,id,label,section)
                    values('%1$s','%2$s','%3$s','Synthetic class','A');
                insert into student(school_id,id,student_number,display_name)
                    values('%1$s','%4$s','SYN-FIRST','Synthetic first learner'),('%1$s','%5$s','SYN-NEXT','Synthetic next learner');
                insert into student_placement(school_id,year_id,student_id,class_id)
                    values('%1$s','%2$s','%4$s','%3$s'),('%1$s','%2$s','%5$s','%3$s');
                insert into student_account(school_id,student_id,subject)
                    values('%1$s','%4$s','%9$s'),('%1$s','%5$s','%10$s');
                insert into library_book(school_id,id,title,state)
                    values('%1$s','%6$s','Synthetic single-copy title','PUBLISHED');
                insert into library_copy(school_id,book_id,id,accession_code)
                    values('%1$s','%6$s','%7$s','SYN-SINGLE-COPY');
                """.formatted(SCHOOL,YEAR,CLASS,A,B,BOOK,COPY,ROLE,FIRST,SECOND,STAFF));
        }
    }

    private UUID reserve(String actor)throws Exception{
        return exactId(call(post(RESERVE),actor,"{\"operationId\":\""+UUID.randomUUID()+"\"}")
            .andExpect(status().isCreated()));
    }
    private UUID issue(UUID student,LocalDate due)throws Exception{
        return exactId(call(post(ISSUE),STAFF,"""
            {"operationId":"%s","studentId":"%s","dueOn":"%s"}
            """.formatted(UUID.randomUUID(),student,due)).andExpect(status().isCreated()));
    }
    private JsonNode hold(String actor,UUID id,String state,int revision)throws Exception{
        return body(call(get(MINE),actor,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(id.toString()))
            .andExpect(jsonPath("$[0].state").value(state)).andExpect(jsonPath("$[0].revision").value(revision))
            .andExpect(jsonPath("$[0].studentId").doesNotExist()).andExpect(jsonPath("$[0].fulfilledLoanId").doesNotExist())).get(0);
    }
    private JsonNode loan(String actor,UUID id)throws Exception{
        return body(call(get(OWN_LOANS),actor,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].cursor").value(id.toString()))
            .andExpect(jsonPath("$[0].accessionCode").doesNotExist()).andExpect(jsonPath("$[0].studentId").doesNotExist())).get(0);
    }
    private void emptyLoans(String actor)throws Exception{
        call(get(OWN_LOANS),actor,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
    }

    private static void verifyLink(UUID hold,UUID loan,UUID student,boolean returned)throws Exception{
        try(var c=db();var q=c.prepareStatement("""
            select r.revision,l.student_id,l.copy_id,(l.returned_at is not null) as returned
            from library_reservation r join library_loan l on l.school_id=r.school_id and l.book_id=r.book_id
                and l.student_id=r.student_id and l.id=r.fulfilled_loan_id
            where r.school_id=? and r.book_id=? and r.id=? and r.state='FULFILLED' and l.id=?
            """)){
            q.setObject(1,SCHOOL);q.setObject(2,BOOK);q.setObject(3,hold);q.setObject(4,loan);
            try(var rows=q.executeQuery()){
                assertThat(rows.next()).isTrue();assertThat(rows.getLong("revision")).isOne();
                assertThat(rows.getObject("student_id",UUID.class)).isEqualTo(student);
                assertThat(rows.getObject("copy_id",UUID.class)).isEqualTo(COPY);
                assertThat(rows.getBoolean("returned")).isEqualTo(returned);
                assertThat(rows.next()).isFalse();
            }
        }
    }
    private static List<Long> databaseCounts()throws Exception{
        try(var c=db();var q=c.prepareStatement("""
            with tenant as (select ?::uuid as id)
            select
                (select count(*) from library_loan where school_id=t.id),
                (select count(*) from library_loan where school_id=t.id and returned_at is null),
                (select count(*) from audit_event where school_id=t.id and action='library.reservation.requested'),
                (select count(*) from audit_event where school_id=t.id and action='library.loan.issued'),
                (select count(*) from audit_event where school_id=t.id and action='library.loan.returned')
            from tenant t
            """)){
            q.setObject(1,SCHOOL);
            try(var rows=q.executeQuery()){
                assertThat(rows.next()).isTrue();
                return List.of(rows.getLong(1),rows.getLong(2),rows.getLong(3),rows.getLong(4),rows.getLong(5));
            }
        }
    }
    private ResultActions call(MockHttpServletRequestBuilder request,String actor,String payload)throws Exception{
        if(payload!=null)request.contentType(MediaType.APPLICATION_JSON).content(payload);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode body(ResultActions result)throws Exception{return json.readTree(result.andReturn().getResponse().getContentAsString());}
    private UUID exactId(ResultActions result)throws Exception{return UUID.fromString(body(result).get("id").asText());}
    private static UUID id(long n){return new UUID(0xab67000000004000L,0x8000000000000000L+n);}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
}
