package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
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
import static org.assertj.core.api.Assertions.*;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolLibraryReservationsTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolLibraryReservationsTest {
    private static final UUID CEDAR=id(1), WILLOW=id(2), YEAR=id(4), CLASS=id(5), A=id(11), B=id(12), C=id(13), D=id(14),
        BOOK=id(20), SECOND=id(21), DRAFT=id(22), COPY=id(30), SECOND_COPY=id(31);
    private static final String ROOT="/api/v1/schools/"+CEDAR, MY=ROOT+"/my-library/reservations", CAT=ROOT+"/library/books/";
    private static final String ALICE="hold-synthetic-alice", BOB="hold-synthetic-bob", CHEN="hold-synthetic-chen",
        DEV="hold-synthetic-dev", PARENT="hold-synthetic-guardian", LATE="hold-synthetic-late-guardian",
        READ="hold-synthetic-queue-reader", EDIT="hold-synthetic-queue-admin", ISSUE="hold-synthetic-circulation";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    private LocalDate today;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Use injected synthetic identities");};}
    }
    @BeforeAll
    void seed()throws Exception {
        try(var c=db();var s=c.createStatement()){
            try(var date=s.executeQuery("select (clock_timestamp() at time zone 'Pacific/Kiritimati')::date")){
                if(!date.next())throw new AssertionError("Clock unavailable");
                today=date.getObject(1,LocalDate.class);
            }
            for(UUID school:List.of(CEDAR,WILLOW)) {
                s.execute("insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values "+
                    "('"+school+"','synthetic-holds-"+(school.equals(CEDAR)?"cedar":"willow")+"','Synthetic school','#123456','Pacific/Kiritimati','en-IN',false)");
                for(String actor:List.of(ALICE,BOB,CHEN,DEV,PARENT,LATE,READ,EDIT,ISSUE)) {
                    s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
                }
                grant(s,school,READ,"library_reservations.staff.read");
                grant(s,school,EDIT,"library_reservations.staff.manage");
                grant(s,school,ISSUE,"library.loans.manage");
                s.execute("insert into academic_year(school_id,id,label,starts_on,ends_on) values ('"+school+"','"+YEAR+
                    "','Synthetic year','"+today.minusDays(30)+"','"+today.plusDays(60)+"')");
                s.execute("insert into academic_class(school_id,year_id,id,label,section) values ('"+school+"','"+YEAR+
                    "','"+CLASS+"','Synthetic cohort','H')");
                learner(s,school,A,ALICE,1);learner(s,school,B,BOB,2);learner(s,school,C,CHEN,3);learner(s,school,D,DEV,4);
            }
            s.execute("insert into guardian_relationship(school_id,student_id,subject,verified_at) values ('"+CEDAR+"','"+A+"','"+PARENT+"',clock_timestamp()-interval '2 days')");
            for(UUID book:List.of(BOOK,SECOND,DRAFT)){
                s.execute("insert into library_book(school_id,id,title,state) values ('"+CEDAR+"','"+book+"','Synthetic "+book+
                    "','"+(book.equals(DRAFT)?"DRAFT":"PUBLISHED")+"')");
            }
            s.execute("insert into library_copy(school_id,book_id,id,accession_code) values ('"+CEDAR+"','"+BOOK+"','"+COPY+
                "','HOLD-ONE'),('"+CEDAR+"','"+SECOND+"','"+SECOND_COPY+"','HOLD-TWO')");
        }
    }

    @Test
    void defaultOffPreservesLoansAndEnabledQueueCannotBeBypassed()throws Exception {
        var initial=issueBody(D,UUID.randomUUID());
        mvc.perform(get(MY).with(jwt().jwt(j->j.subject(ALICE)))).andExpect(status().isForbidden());
        act(get(MY+"/capabilities"),ALICE,null).andExpect(status().isOk()).andExpect(jsonPath("$.enabled").value(false))
            .andExpect(jsonPath("$.canReadLinkedChildren").value(false));
        act(get(MY+"/capabilities"),PARENT,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.enabled").value(false)).andExpect(jsonPath("$.canReadLinkedChildren").value(false));
        String oldLoan=idOf(act(post(loan(BOOK,COPY)),ISSUE,initial).andExpect(status().isCreated()));
        var oldRow=loanFingerprint(oldLoan);
        execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+CEDAR+
            "','library_reservations',true,1),('"+WILLOW+"','library_reservations',true,1)");
        act(get(MY+"/capabilities"),ALICE,null).andExpect(status().isOk()).andExpect(jsonPath("$.enabled").value(true))
            .andExpect(jsonPath("$.canReadLinkedChildren").value(false));
        act(get(MY+"/capabilities"),PARENT,null).andExpect(status().isOk()).andExpect(jsonPath("$.enabled").value(false))
            .andExpect(jsonPath("$.canReadLinkedChildren").value(true)).andExpect(jsonPath("$.length()").value(2));
        act(get(MY+"/capabilities"),LATE,null).andExpect(status().isOk()).andExpect(jsonPath("$.canReadLinkedChildren").value(false));
        act(get(ROOT+"/library/reservation-capabilities"),ISSUE,null).andExpect(status().isForbidden());
        act(get(ROOT+"/library/reservation-capabilities"),EDIT,null).andExpect(status().isOk()).andExpect(jsonPath("$.canRead").value(false));
        act(get(ROOT+"/library/reservation-capabilities"),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.canRead").value(true));
        act(post(reserve(BOOK)),DEV,operation(UUID.randomUUID())).andExpect(status().isConflict());
        act(post(reserve(DRAFT)),ALICE,operation(UUID.randomUUID())).andExpect(status().isNotFound());
        act(post(reserve(BOOK)),PARENT,operation(UUID.randomUUID())).andExpect(status().isNotFound());
        act(post(reserve(BOOK).replace(CEDAR.toString(),WILLOW.toString())),ALICE,operation(UUID.randomUUID())).andExpect(status().isNotFound());
        act(post(reserve(BOOK)),ALICE,"{\"operationId\":\""+UUID.randomUUID()+"\",\"studentId\":\""+B+"\"}").andExpect(status().isBadRequest());
        UUID operation=UUID.randomUUID();
        String first=idOf(act(post(reserve(BOOK)),ALICE,operation(operation)).andExpect(status().isCreated()));
        act(post(reserve(BOOK)),ALICE,operation(operation)).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(first));
        act(post(reserve(BOOK)),BOB,operation(operation)).andExpect(status().isConflict());
        act(post(reserve(BOOK)),ALICE,operation(UUID.randomUUID())).andExpect(status().isConflict());
        String second=idOf(act(post(reserve(BOOK)),BOB,operation(UUID.randomUUID())).andExpect(status().isCreated()));
        assertThat(loanFingerprint(oldLoan)).isEqualTo(oldRow);
        act(post(loan(BOOK,COPY)),ISSUE,initial).andExpect(status().isOk()).andExpect(jsonPath("$.id").value(oldLoan));
        act(get(MY),ALICE,null).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$[0].state").value("WAITING")).andExpect(jsonPath("$[0].position").value(1))
            .andExpect(jsonPath("$[0].expiresOn").value(today.plusDays(7).toString()))
            .andExpect(jsonPath("$[0].studentId").doesNotExist()).andExpect(jsonPath("$[0].actorSubject").doesNotExist());
        act(get(MY+"/children/"+A),PARENT,null).andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value(first));
        act(get(MY+"/children/"+B),PARENT,null).andExpect(status().isNotFound());
        execute("insert into guardian_relationship(school_id,student_id,subject,verified_at) values ('"+CEDAR+"','"+A+"','"+LATE+"',clock_timestamp())");
        act(get(MY+"/children/"+A),LATE,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        act(get(MY+"/capabilities"),LATE,null).andExpect(status().isOk()).andExpect(jsonPath("$.canReadLinkedChildren").value(true));
        execute("update guardian_relationship set revoked_at=clock_timestamp() where school_id='"+CEDAR+"' and subject='"+PARENT+"'");
        act(get(MY+"/capabilities"),PARENT,null).andExpect(status().isOk()).andExpect(jsonPath("$.canReadLinkedChildren").value(false));
        act(get(MY+"/children/"+A),PARENT,null).andExpect(status().isNotFound());
        act(get(staff(BOOK)),ISSUE,null).andExpect(status().isForbidden());
        act(put(reserve(BOOK)+"/"+first+"/cancellation"),BOB,revision()).andExpect(status().isNotFound());
        act(put(staff(BOOK)+"/"+first+"/cancellation"),READ,revision()).andExpect(status().isForbidden());

        act(put(ROOT+"/library/loans/"+oldLoan+"/return"),ISSUE,null).andExpect(status().isOk());
        act(get(staff(BOOK)),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value(first))
            .andExpect(jsonPath("$[0].state").value("READY")).andExpect(jsonPath("$[1].id").value(second))
            .andExpect(jsonPath("$[1].state").value("WAITING"));
        act(post(loan(BOOK,COPY)),ISSUE,issueBody(D,UUID.randomUUID())).andExpect(status().isConflict());
        act(post(loan(BOOK,COPY)),ISSUE,issueBody(B,UUID.randomUUID())).andExpect(status().isConflict());
        act(put(reserve(BOOK)+"/"+first+"/cancellation"),ALICE,revision()).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        act(put(reserve(BOOK)+"/"+first+"/cancellation"),ALICE,revision()).andExpect(status().isConflict());
        act(get(staff(BOOK)),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$[0].id").value(second))
            .andExpect(jsonPath("$[0].position").value(1)).andExpect(jsonPath("$[0].state").value("READY"));
        var go=new CountDownLatch(1);var ready=new CountDownLatch(2);
        String holderIssue=issueBody(B,UUID.randomUUID()), otherIssue=issueBody(D,UUID.randomUUID());
        try(var pool=Executors.newFixedThreadPool(2)){
            var x=pool.submit(()->racedIssue(holderIssue,ready,go));
            var y=pool.submit(()->racedIssue(otherIssue,ready,go));
            assertThat(ready.await(10,TimeUnit.SECONDS)).isTrue();go.countDown();
            assertThat(List.of(x.get(10,TimeUnit.SECONDS),y.get(10,TimeUnit.SECONDS))).containsExactly(201,409);
        }
        String holderLoan=idOf(act(post(loan(BOOK,COPY)),ISSUE,holderIssue).andExpect(status().isOk()));
        assertThat(count("select count(*) from library_reservation where school_id='"+CEDAR+"' and book_id='"+BOOK
            +"' and state='FULFILLED' and fulfilled_loan_id='"+holderLoan+"'")).isEqualTo(1);
        assertThat(count("select count(*) from audit_event where school_id='"+CEDAR+"' and action='library.loan.issued' and resource_id='"+holderLoan+"'"))
            .isEqualTo(1);
        assertThat(count("select count(*) from library_loan where school_id='"+CEDAR+"' and book_id='"+BOOK
            +"' and returned_at is null and student_id='"+B+"'")).isEqualTo(1);
        act(get(MY),BOB,null).andExpect(status().isOk()).andExpect(jsonPath("$[0].state").value("FULFILLED"))
            .andExpect(jsonPath("$[0].revision").value(1));
        act(post(reserve(BOOK)),BOB,operation(UUID.randomUUID())).andExpect(status().isConflict());

        String expired=idOf(act(post(reserve(SECOND)),ALICE,operation(UUID.randomUUID())).andExpect(status().isCreated()));
        String revoked=idOf(act(post(reserve(SECOND)),DEV,operation(UUID.randomUUID())).andExpect(status().isCreated()));
        String next=idOf(act(post(reserve(SECOND)),CHEN,operation(UUID.randomUUID())).andExpect(status().isCreated()));
        execute("update library_reservation set requested_at=clock_timestamp()-interval '8 days',expires_at=clock_timestamp()-interval '1 day'"+
            " where school_id='"+CEDAR+"' and book_id='"+SECOND+"' and id='"+expired+"'");
        execute("update student_account set revoked_at=clock_timestamp() where school_id='"+CEDAR+"' and student_id='"+D+"'");
        act(get(MY+"/capabilities"),DEV,null).andExpect(status().isOk()).andExpect(jsonPath("$.enabled").value(false));
        execute("update school_membership set active=false where school_id='"+CEDAR+"' and subject='"+LATE+"'");
        act(get(MY+"/capabilities"),LATE,null).andExpect(status().isOk()).andExpect(jsonPath("$.canReadLinkedChildren").value(false));
        act(get(staff(SECOND)),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(next)).andExpect(jsonPath("$[0].position").value(1));
        act(put(reserve(SECOND)+"/"+expired+"/cancellation"),ALICE,revision()).andExpect(status().isConflict());
        act(put(reserve(SECOND)+"/"+revoked+"/cancellation"),DEV,revision()).andExpect(status().isNotFound());
        act(put(staff(SECOND)+"/"+next+"/cancellation"),EDIT,revision()).andExpect(status().isOk());
        String unreserved=idOf(act(post(loan(SECOND,SECOND_COPY)),ISSUE,issueBody(A,UUID.randomUUID())).andExpect(status().isCreated()));
        act(put(ROOT+"/library/loans/"+unreserved+"/return"),ISSUE,null).andExpect(status().isOk());
        act(get(staff(SECOND)),READ,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        execute("update school_module_setting set enabled=false where school_id='"+CEDAR+"' and module_key='library_reservations'");
        act(get(staff(BOOK)),READ,null).andExpect(status().isForbidden());
    }

    private int racedIssue(String input,CountDownLatch ready,CountDownLatch go)throws Exception {
        ready.countDown();if(!go.await(10,TimeUnit.SECONDS))throw new AssertionError("Race timed out");
        return act(post(loan(BOOK,COPY)),ISSUE,input).andReturn().getResponse().getStatus();
    }
    private static String loan(UUID book,UUID copy){return CAT+book+"/copies/"+copy+"/loans";}
    private static String reserve(UUID book){return ROOT+"/my-library/books/"+book+"/reservations";}
    private static String staff(UUID book){return CAT+book+"/reservations";}
    private static String operation(UUID id){return "{\"operationId\":\""+id+"\"}";}
    private static String revision(){return "{\"expectedRevision\":0}";}
    private String issueBody(UUID student,UUID id){return "{\"studentId\":\""+student+"\",\"operationId\":\""+id+"\",\"dueOn\":\""+today.plusDays(10)+"\"}";}
    private String idOf(ResultActions result)throws Exception{
        JsonNode node=json.readTree(result.andReturn().getResponse().getContentAsString());
        return node.get("id").asText();
    }
    private ResultActions act(MockHttpServletRequestBuilder request,String actor,String body)throws Exception{
        if(body!=null)request.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }
    private static UUID id(long n){return new UUID(0xa670000000004000L,0x8000000000000000L+n);}
    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(String sql)throws Exception{try(var c=db();var s=c.createStatement()){s.executeUpdate(sql);}}
    private static long count(String query)throws Exception {
        try(var c=db();var s=c.createStatement();var r=s.executeQuery(query)){
            if(!r.next())throw new AssertionError("Synthetic count unavailable");return r.getLong(1);
        }
    }
    private static String loanFingerprint(String loan)throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery("select to_jsonb(l)::text from library_loan l where school_id='"+CEDAR+"' and id='"+loan+"'")){
            if(!r.next())throw new AssertionError("Synthetic loan missing");return r.getString(1);
        }
    }
    private static void learner(java.sql.Statement s,UUID school,UUID student,String actor,int number)throws Exception{
        s.execute("insert into student(school_id,id,student_number,display_name) values ('"+school+"','"+student+"','HOLD-SYNTH-"+number+"','Synthetic learner')");
        s.execute("insert into student_placement(school_id,year_id,student_id,class_id) values ('"+school+"','"+YEAR+"','"+student+"','"+CLASS+"')");
        s.execute("insert into student_account(school_id,student_id,subject,linked_at) values ('"+school+"','"+student+"','"+actor+"',clock_timestamp()-interval '2 days')");
    }
    private static void grant(java.sql.Statement s,UUID school,String actor,String permission)throws Exception{
        UUID role=UUID.randomUUID();
        s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+actor+"')");
        s.execute("insert into membership_role values ('"+school+"','"+actor+"','"+role+"')");
        s.execute("insert into role_permission values ('"+school+"','"+role+"','"+permission+"')");
    }
}
