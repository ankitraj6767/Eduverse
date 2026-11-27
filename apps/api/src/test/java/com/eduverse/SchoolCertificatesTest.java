package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.time.LocalDate;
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
@Import(SchoolCertificatesTest.SyntheticJwt.class)
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class SchoolCertificatesTest {
    private static final UUID SCHOOL=id(1), OTHER_SCHOOL=id(2), STUDENT=id(3), OTHER=id(4), YEAR=id(5), EXPIRED=id(6);
    private static final UUID CURRENT_CLASS=id(7), EXPIRED_CLASS=id(8);
    private static final String ROOT="/api/v1/schools/"+SCHOOL;
    private static final String STAFF=ROOT+"/students/"+STUDENT+"/certificates";
    private static final String FAMILY=ROOT+"/my-certificates/children/"+STUDENT;
    private static final String OWN=ROOT+"/my-certificates";
    private static final String WRITER="certificate-test-drafter", REVIEWER="certificate-test-reviewer", PUBLISHER="certificate-test-publisher";
    private static final String GUARDIAN="certificate-test-guardian", LATE="certificate-test-late", LEARNER="certificate-test-learner";
    private static final String SCHOOL_LABEL="Synthetic school "+ "X".repeat(133);
    private static final String TZ="Pacific/Kiritimati";
    private LocalDate today;
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class SyntheticJwt {
        @Bean JwtDecoder decoder() { return token->{throw new JwtException("Use injected synthetic principals");}; }
    }

    @BeforeAll
    void seed() throws Exception {
        try(var c=db();var s=c.createStatement()) {
            try(var rows=s.executeQuery("select (clock_timestamp() at time zone '"+TZ+"')::date")) {
                assertThat(rows.next()).isTrue();
                today=rows.getObject(1,LocalDate.class);
            }
            s.execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values
                ('%1$s','synthetic-certificate-school','%2$s','#164E63','%3$s','en-IN',false),
                ('%4$s','synthetic-certificate-other','Synthetic other school','#164E63','%3$s','en-IN',false);
                insert into student(school_id,id,student_number,display_name) values
                ('%1$s','%5$s','CERT-1','Synthetic original learner'),('%1$s','%6$s','CERT-2','Synthetic other learner'),
                ('%4$s','%5$s','CERT-1','Synthetic other school learner');
                insert into academic_year(school_id,id,label,starts_on,ends_on) values
                ('%1$s','%7$s','Synthetic current year','%8$s','%9$s'),('%1$s','%10$s','Synthetic expired year','%11$s','%12$s');
                insert into academic_class(school_id,year_id,id,label,section) values
                ('%1$s','%7$s','%13$s','Synthetic class','A'),('%1$s','%10$s','%14$s','Earlier class','A');
                insert into student_placement(school_id,year_id,student_id,class_id) values
                ('%1$s','%7$s','%5$s','%13$s'),('%1$s','%10$s','%5$s','%14$s');
                """.formatted(SCHOOL,SCHOOL_LABEL,TZ,OTHER_SCHOOL,STUDENT,OTHER,YEAR,today.minusDays(3),today.plusDays(3),
                    EXPIRED,today.minusDays(60),today.minusDays(40),CURRENT_CLASS,EXPIRED_CLASS));
            for(String actor:List.of(WRITER,REVIEWER,PUBLISHER,GUARDIAN,LATE,LEARNER,"certificate-test-outsider"))
                s.execute("insert into school_membership(school_id,subject) values ('"+SCHOOL+"','"+actor+"')");
            grant(s,WRITER,List.of("certificates.draft","certificates.review","certificates.publish"));
            grant(s,REVIEWER,List.of("certificates.review","certificates.publish"));
            grant(s,PUBLISHER,List.of("certificates.publish"));
            s.execute("""
                insert into guardian_relationship(school_id,student_id,subject,verified_at)
                values ('%s','%s','%s',clock_timestamp()-interval '1 minute');
                """.formatted(SCHOOL,STUDENT,GUARDIAN));
        }
    }

    @Test
    void threeActorsFrozenSnapshotVerifiedLinksAndTerminalWithdrawal() throws Exception {
        mvc.perform(get(STAFF)).andExpect(status().isUnauthorized());
        request(get(STAFF),WRITER,null).andExpect(status().isForbidden());
        request(get(OWN+"/capabilities"),GUARDIAN,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.enabled").value(false)).andExpect(jsonPath("$.pdfAvailable").value(false));
        execute("insert into school_module_setting(school_id,module_key,enabled,revision) values ('"+SCHOOL+"','certificates',true,1)");
        request(get(STAFF),"certificate-test-outsider",null).andExpect(status().isForbidden());
        request(post(STAFF),PUBLISHER,create(YEAR,"BON-000")).andExpect(status().isForbidden());
        request(get(STAFF+"/capabilities"),WRITER,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.canDraft").value(true)).andExpect(jsonPath("$.eligibleYears[0].academicYearId").value(YEAR.toString()))
            .andExpect(jsonPath("$.studentId").doesNotExist());
        request(post(STAFF),WRITER,create(EXPIRED,"BON-000")).andExpect(status().isNotFound());
        request(post(STAFF.replace(STUDENT.toString(),OTHER.toString())),WRITER,create(YEAR,"BON-000")).andExpect(status().isNotFound());
        request(post(STAFF),WRITER,create(YEAR,"BON!000")).andExpect(status().isBadRequest());

        var drafted=parse(request(post(STAFF),WRITER,create(YEAR,"  bon/0001  ")).andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")).andExpect(jsonPath("$.reference").value("BON/0001"))
            .andExpect(jsonPath("$.schoolLabel").value(SCHOOL_LABEL)).andExpect(jsonPath("$.capturedOn").value(today.toString()))
            .andExpect(jsonPath("$.state").value("DRAFT")).andExpect(jsonPath("$.revision").value(0)));
        String cert=drafted.get("id").asText();
        String item=STAFF+"/"+cert;
        request(get(item+"/actions"),WRITER,null).andExpect(status().isOk()).andExpect(jsonPath("$.canApprove").value(false));
        request(get(item+"/actions"),REVIEWER,null).andExpect(status().isOk()).andExpect(jsonPath("$.canApprove").value(true))
            .andExpect(jsonPath("$.creatorSubject").doesNotExist());
        request(get(FAMILY+"/"+cert+"/pdf"),GUARDIAN,null).andExpect(status().isNotFound());
        request(post(STAFF),WRITER,create(YEAR,"BON/0001")).andExpect(status().isConflict());
        request(get(FAMILY),GUARDIAN,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        request(get(FAMILY+"/"+cert),GUARDIAN,null).andExpect(status().isNotFound());
        request(put(item+"/release"),PUBLISHER,revision(0)).andExpect(status().isConflict());
        request(put(item+"/approval"),PUBLISHER,revision(0)).andExpect(status().isForbidden());
        request(put(item+"/approval"),WRITER,revision(0)).andExpect(status().isForbidden());
        request(put(item+"/approval"),REVIEWER,revision(0)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(1));
        request(put(item+"/release"),PUBLISHER,revision(0)).andExpect(status().isConflict());
        request(put(item+"/release"),REVIEWER,revision(1)).andExpect(status().isForbidden());
        request(put(item+"/release"),WRITER,revision(1)).andExpect(status().isForbidden());

        // Fixtures simulate a source-label edit and an academic-window change.
        execute("update student set display_name='Synthetic updated learner' where school_id='"+SCHOOL+"' and id='"+STUDENT+"'");
        execute("update school set display_name='Synthetic updated school' where id='"+SCHOOL+"'");
        execute("update academic_year set ends_on='"+today.minusDays(1)+"' where school_id='"+SCHOOL+"' and id='"+YEAR+"'");
        request(put(item+"/release"),PUBLISHER,revision(1)).andExpect(status().isConflict());
        execute("update academic_year set ends_on='"+today.plusDays(3)+"' where school_id='"+SCHOOL+"' and id='"+YEAR+"'");
        execute("update academic_year set label='Synthetic renamed academic year' where school_id='"+SCHOOL+"' and id='"+YEAR+"'");
        request(get(item+"/actions"),PUBLISHER,null).andExpect(status().isOk()).andExpect(jsonPath("$.canRelease").value(true));
        request(put(item+"/release"),PUBLISHER,revision(1)).andExpect(status().isOk()).andExpect(jsonPath("$.revision").value(2))
            .andExpect(jsonPath("$.issuedOn").value(today.toString())).andExpect(jsonPath("$.studentLabel").value("Synthetic original learner"));
        var privateItem=parse(request(get(FAMILY+"/"+cert),GUARDIAN,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.schoolLabel").value(SCHOOL_LABEL)).andExpect(jsonPath("$.kind").value("BONAFIDE")));
        assertThat(privateItem.size()).isEqualTo(10);
        assertThat(privateItem.get("academicYearLabel")).isEqualTo(drafted.get("academicYearLabel"));
        boolean fonts=System.getenv("EDU_REPORT_PDF_FONT_DIR")!=null&&!System.getenv("EDU_REPORT_PDF_FONT_DIR").isBlank();
        request(get(OWN+"/capabilities"),GUARDIAN,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.enabled").value(true)).andExpect(jsonPath("$.pdfAvailable").value(fonts));
        var attachment=request(get(FAMILY+"/"+cert+"/pdf"),GUARDIAN,null);
        if(fonts) {
            byte[] bytes=attachment.andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
                .andExpect(header().string("X-Content-Type-Options","nosniff")).andReturn().getResponse().getContentAsByteArray();
            assertThat(new String(bytes,java.nio.charset.StandardCharsets.ISO_8859_1)).startsWith("%PDF-");
        } else attachment.andExpect(status().isServiceUnavailable());
        assertThat(privateItem.toString()).doesNotContain(WRITER,REVIEWER,PUBLISHER,STUDENT.toString(),"creatorSubject","approvedBy","releasedBy");
        request(get(FAMILY.replace(STUDENT.toString(),OTHER.toString())+"/"+cert),GUARDIAN,null).andExpect(status().isNotFound());
        request(get(item.replace(SCHOOL.toString(),OTHER_SCHOOL.toString())),PUBLISHER,null).andExpect(status().isForbidden());

        execute("insert into guardian_relationship(school_id,student_id,subject) values ('"+SCHOOL+"','"+STUDENT+"','"+LATE+"')");
        execute("insert into student_account(school_id,student_id,subject) values ('"+SCHOOL+"','"+STUDENT+"','"+LEARNER+"')");
        request(get(FAMILY+"/"+cert),LATE,null).andExpect(status().isNotFound());
        request(get(OWN+"/"+cert),LEARNER,null).andExpect(status().isNotFound());
        String second=parse(request(post(STAFF),WRITER,create(YEAR,"BON/0002")).andExpect(status().isCreated())).get("id").asText();
        String secondStaff=STAFF+"/"+second;
        request(put(secondStaff+"/approval"),REVIEWER,revision(0)).andExpect(status().isOk());
        request(put(secondStaff+"/release"),PUBLISHER,revision(1)).andExpect(status().isOk());
        request(get(OWN+"/"+second),LEARNER,null).andExpect(status().isOk());
        request(get(OWN),LEARNER,null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(second));

        execute("update guardian_relationship set revoked_at=clock_timestamp() where school_id='"+SCHOOL+"' and subject='"+GUARDIAN+"'");
        request(get(FAMILY+"/"+second),GUARDIAN,null).andExpect(status().isNotFound());
        request(get(FAMILY+"/"+second),LATE,null).andExpect(status().isOk());
        request(put(secondStaff+"/withdrawal"),PUBLISHER,revision(1)).andExpect(status().isConflict());
        request(put(secondStaff+"/withdrawal"),PUBLISHER,revision(2)).andExpect(status().isOk())
            .andExpect(jsonPath("$.state").value("WITHDRAWN")).andExpect(jsonPath("$.revision").value(3));
        request(put(secondStaff+"/release"),PUBLISHER,revision(3)).andExpect(status().isConflict());
        request(get(OWN+"/"+second),LEARNER,null).andExpect(status().isNotFound());
        request(get(FAMILY+"/"+second),LATE,null).andExpect(status().isNotFound());
        request(get(FAMILY+"/"+second+"/pdf"),LATE,null).andExpect(status().isNotFound());
        try(var c=db();var s=c.createStatement();var rows=s.executeQuery("select count(*) from audit_event where school_id='"+SCHOOL
            +"' and resource_id='"+second+"' and action like 'certificates.%'")) {
            assertThat(rows.next()).isTrue();
            assertThat(rows.getLong(1)).isEqualTo(4);
        }
    }

    private ResultActions request(MockHttpServletRequestBuilder method,String actor,String body) throws Exception {
        if(body!=null) method.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(method.with(jwt().jwt(j->j.subject(actor))));
    }
    private JsonNode parse(ResultActions result) throws Exception { return json.readTree(result.andReturn().getResponse().getContentAsString()); }
    private static String revision(long value) {return "{\"expectedRevision\":"+value+"}";}
    private static String create(UUID year,String reference) {return "{\"academicYearId\":\""+year+"\",\"reference\":\""+reference+"\"}";}
    private static UUID id(long suffix) {return new UUID(0xa580000000004000L,0x8000000000000000L+suffix);}
    private static java.sql.Connection db() throws Exception {
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private static void execute(String sql) throws Exception {try(var c=db();var s=c.createStatement()) {s.executeUpdate(sql);}}
    private static void grant(java.sql.Statement s,String actor,List<String> permissions) throws Exception {
        UUID role=UUID.randomUUID();
        s.execute("insert into school_role(school_id,id,label) values ('"+SCHOOL+"','"+role+"','"+actor+"')");
        s.execute("insert into membership_role values ('"+SCHOOL+"','"+actor+"','"+role+"')");
        for(String permission:permissions)
            s.execute("insert into role_permission values ('"+SCHOOL+"','"+role+"','"+permission+"')");
    }
}
