package com.eduverse;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.nio.charset.StandardCharsets;
import java.sql.DriverManager;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.autoconfigure.web.servlet.MockMvcPrint;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
// Avoid dumping the transient synthetic guardian invitation capability on assertion failure.
@AutoConfigureMockMvc(print=MockMvcPrint.NONE)
@Import(ReportCardAvailabilityTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
class ExactGuardianReportPostgresTest {
    private static final UUID SCHOOL=id(1), YEAR=id(2), TERM=id(3), CLASS=id(4), CHILD=id(5), SIBLING=id(6),
        TEMPLATE=id(7), ROLE=id(8), EAST=id(9), WEST=id(10), INVITATION=id(11);
    private static final String STAFF="synthetic-exact-guardian-pg-staff", GUARDIAN="synthetic-exact-guardian-pg-reader";
    private static final String INVITED="synthetic-exact-report-new-guardian", INVITED_EMAIL="exact-guardian@example.test";
    private static final String CURSOR="X-Eduverse-Report-Cursor", VERSION="X-Eduverse-Report-Version";

    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @Test
    void exactListedPointerDoesNotSubstituteAReportAcrossSiblingReplacementOrWithdrawal()throws Exception{
        seedLinkedSiblings();
        releaseFirst(CHILD,"Original first report");
        releaseFirst(SIBLING,"Separate sibling report");

        var first=listed(CHILD,1);
        var other=listed(SIBLING,1);
        assertThat(first.card()).isNotEqualTo(other.card());
        var original=delivered(CHILD,first,"Original first report");
        var sibling=delivered(SIBLING,other,"Separate sibling report");
        // No font path is enabled in ordinary CI: an eligible exact selection still reaches the render gate.
        assertPdfDelivered(SCHOOL,CHILD,first);
        // Both children are independently linked and released at the same version/term/template.
        refused(SIBLING,first);
        refused(CHILD,other);

        draft(CHILD,1,"Second first report");
        var early=new Selection(first.card(),2);
        assertThat(listed(CHILD,1)).isEqualTo(first);
        assertThat(delivered(CHILD,first,"Original first report")).isEqualTo(original);
        assertPdfDelivered(SCHOOL,CHILD,first);
        refused(CHILD,early);

        change(CHILD,"APPROVE",2,2).andExpect(jsonPath("$.review.approvedVersion").value(2))
            .andExpect(jsonPath("$.review.releasedVersion").value(1));
        assertThat(delivered(CHILD,first,"Original first report")).isEqualTo(original);
        assertPdfDelivered(SCHOOL,CHILD,first);
        refused(CHILD,early);

        change(CHILD,"RELEASE",3,2).andExpect(jsonPath("$.review.releasedVersion").value(2));
        refused(CHILD,first);
        var replacement=listed(CHILD,2);
        assertThat(replacement).isEqualTo(early);
        delivered(CHILD,replacement,"Second first report");

        change(CHILD,"WITHDRAW",4,2).andExpect(jsonPath("$.review.reviewRevision").value(5))
            .andExpect(jsonPath("$.review.releasedVersion").doesNotExist());
        var absent=reportList(CHILD);
        assertThat(absent.isArray()).isTrue();
        assertThat(absent.size()).isZero();
        refused(CHILD,replacement);
        refused(CHILD,first);
        assertThat(listed(SIBLING,1)).isEqualTo(other);
        assertThat(delivered(SIBLING,other,"Separate sibling report")).isEqualTo(sibling);
    }

    @Test
    void activeGuardianInBothSchoolsCannotExchangeIdenticalScopeReportPointers()throws Exception{
        seedLinkedSiblings(EAST,"guardian-selected-report-east");
        seedLinkedSiblings(WEST,"guardian-selected-report-west");
        // Each tenant has the same academic, learner, guardian and template identity except school.
        // The positive releases also have the same version; a wrong school is not merely absent.
        releaseFirst(EAST,CHILD,"East synthetic original");
        releaseFirst(WEST,CHILD,"West synthetic original");
        var east=listed(EAST,CHILD,1);
        var west=listed(WEST,CHILD,1);
        assertThat(east.card()).isNotEqualTo(west.card());
        delivered(EAST,CHILD,east,"East synthetic original");
        var westOriginal=delivered(WEST,CHILD,west,"West synthetic original");
        refused(EAST,CHILD,west);
        refused(WEST,CHILD,east);

        draft(EAST,CHILD,1,"East synthetic replacement");
        change(EAST,CHILD,"APPROVE",2,2).andExpect(jsonPath("$.review.releasedVersion").value(1));
        assertThat(listed(EAST,CHILD,1)).isEqualTo(east);
        change(EAST,CHILD,"RELEASE",3,2).andExpect(jsonPath("$.review.releasedVersion").value(2));
        var replacement=listed(EAST,CHILD,2);
        assertThat(replacement.card()).isEqualTo(east.card());
        delivered(EAST,CHILD,replacement,"East synthetic replacement");
        refused(EAST,CHILD,east);
        refused(EAST,CHILD,new Selection(west.card(),2));
        refused(WEST,CHILD,east);
        refused(WEST,CHILD,replacement);
        assertThat(listed(WEST,CHILD,1)).isEqualTo(west);
        assertThat(delivered(WEST,CHILD,west,"West synthetic original")).isEqualTo(westOriginal);

        assertPdfDelivered(EAST,CHILD,replacement);
        assertPdfDelivered(WEST,CHILD,west);
        // Fixture-only revocation of the one link, not a release withdrawal and
        // not a new role. Replay the exact originally authorized bytes selector.
        revokeSyntheticLink(EAST,CHILD);
        request(get(root(EAST)+"/my-report-cards/children/"+CHILD),GUARDIAN,null)
            .andExpect(status().isNotFound());
        refused(EAST,CHILD,replacement);
        request(get(report(EAST,CHILD)+"/review"),STAFF,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.review.releasedVersion").value(2));
        assertPdfDelivered(WEST,CHILD,west);
    }

    @Test
    void guardianInvitedDuringApprovedReplacementSeesOnlyThePriorReleaseUntilLinkRevocation()throws Exception{
        seedLinkedSiblings(INVITATION,"guardian-selected-report-invitation");
        grantFixtureGuardianManager();
        releaseFirst(INVITATION,CHILD,"Exact invited child report");
        releaseFirst(INVITATION,SIBLING,"Independent sibling report");
        var child=listed(INVITATION,CHILD,1);
        var sibling=listed(INVITATION,SIBLING,1);
        var existingChild=delivered(INVITATION,CHILD,child,"Exact invited child report");
        var existingSibling=delivered(INVITATION,SIBLING,sibling,"Independent sibling report");
        draft(INVITATION,CHILD,1,"Unpublished replacement for invited child");
        var replacement=new Selection(child.card(),2);
        change(INVITATION,CHILD,"APPROVE",2,2).andExpect(jsonPath("$.review.approvedVersion").value(2))
            .andExpect(jsonPath("$.review.releasedVersion").value(1));
        assertThat(listed(INVITATION,CHILD,1)).isEqualTo(child);

        // This authenticated synthetic subject has neither a membership nor a relationship in this fixture.
        request(get(root(INVITATION)+"/my-children"),INVITED,null).andExpect(status().isForbidden());
        refused(INVITATION,CHILD,child,INVITED);
        String students=root(INVITATION)+"/students/"+CHILD;
        var issued=body(request(post(students+"/guardian-invites"),STAFF,
            "{\"email\":\""+INVITED_EMAIL+"\"}").andExpect(status().isCreated())
            .andExpect(header().string("Cache-Control","no-store")));
        String token=issued.path("token").asText();
        assertThat(token.matches("[A-Za-z0-9_-]{43}")).isTrue();
        refused(INVITATION,CHILD,child,INVITED);
        mvc.perform(post(root(INVITATION)+"/member-invites/redeem").contentType(MediaType.APPLICATION_JSON)
            .content("{\"token\":\""+token+"\"}")
            .with(jwt().jwt(j->j.subject(INVITED).claim("email",INVITED_EMAIL).claim("email_verified",true))))
            .andExpect(status().isNoContent());

        request(get(root(INVITATION)+"/my-children"),INVITED,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].studentId").value(CHILD.toString()));
        var released=body(request(get(root(INVITATION)+"/my-report-cards/children/"+CHILD),INVITED,null)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")));
        assertThat(released).isEqualTo(reportList(INVITATION,CHILD));
        assertThat(released.size()).isOne();
        assertThat(released.get(0).path("version").asInt()).isEqualTo(1);
        assertThat(delivered(INVITATION,CHILD,child,"Exact invited child report",INVITED)).isEqualTo(existingChild);
        assertPdfDelivered(INVITATION,CHILD,child,INVITED);
        refused(INVITATION,CHILD,replacement,INVITED);
        request(get(root(INVITATION)+"/my-report-cards/children/"+SIBLING),INVITED,null)
            .andExpect(status().isNotFound());
        refused(INVITATION,SIBLING,sibling,INVITED);

        request(delete(students+"/guardians"),STAFF,"{\"subject\":\""+INVITED+"\"}").andExpect(status().isNoContent());
        request(get(root(INVITATION)+"/my-children"),INVITED,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.length()").value(0));
        request(get(root(INVITATION)+"/my-report-cards/children/"+CHILD),INVITED,null)
            .andExpect(status().isNotFound());
        refused(INVITATION,CHILD,child,INVITED);
        assertThat(delivered(INVITATION,CHILD,child,"Exact invited child report")).isEqualTo(existingChild);
        assertThat(delivered(INVITATION,SIBLING,sibling,"Independent sibling report")).isEqualTo(existingSibling);
        assertPdfDelivered(INVITATION,CHILD,child);
        refused(INVITATION,CHILD,replacement);
        request(get(report(INVITATION,CHILD)+"/review"),STAFF,null).andExpect(status().isOk())
            .andExpect(jsonPath("$.review.approvedVersion").value(2))
            .andExpect(jsonPath("$.review.releasedVersion").value(1))
            .andExpect(jsonPath("$.review.reviewRevision").value(3));
    }

    private static void grantFixtureGuardianManager()throws Exception{
        // Existing permission codes, only for the registrar in this isolated synthetic school.
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),
                System.getenv("EDU_MIGRATION_PASSWORD"));var sql=c.prepareStatement("""
            insert into role_permission(school_id,role_id,permission)
            values(?,?,'students.read'),(?,?,'students.guardians.manage')
            """)){
            sql.setObject(1,INVITATION);
            sql.setObject(2,ROLE);
            sql.setObject(3,INVITATION);
            sql.setObject(4,ROLE);
            assertThat(sql.executeUpdate()).isEqualTo(2);
        }
    }

    private static void revokeSyntheticLink(UUID school,UUID child)throws Exception{
        try(var connection=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),
                System.getenv("EDU_MIGRATION_PASSWORD"));var change=connection.prepareStatement("""
            update guardian_relationship set revoked_at=now()
            where school_id=? and student_id=? and subject=? and revoked_at is null
            """)){
            change.setObject(1,school);
            change.setObject(2,child);
            change.setString(3,GUARDIAN);
            assertThat(change.executeUpdate()).isOne();
        }
    }

    private void seedLinkedSiblings()throws Exception{
        seedLinkedSiblings(SCHOOL,"guardian-selected-report-pg");
    }

    private void seedLinkedSiblings(UUID school,String slug)throws Exception{
        // Same isolated schema/guardian relationship and ordinary Spring credential fixture as the existing
        // availability tests, with separate school IDs. No notification policy or provider records needed.
        try(var c=DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),
                System.getenv("EDU_MIGRATION_PASSWORD"));var s=c.createStatement()){
            s.execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                    values('%1$s','%11$s','Synthetic school','#164E63','UTC','en-IN',false);
                insert into academic_year(school_id,id,label,starts_on,ends_on)
                    values('%1$s','%2$s','Synthetic year','2025-01-01','2025-12-31');
                insert into academic_term(school_id,year_id,id,label,starts_on,ends_on)
                    values('%1$s','%2$s','%3$s','Synthetic term','2025-01-01','2025-06-30');
                insert into academic_class(school_id,year_id,id,label,section)
                    values('%1$s','%2$s','%4$s','Synthetic class','A');
                insert into student(school_id,id,student_number,display_name)
                    values('%1$s','%5$s','GUARD-SYN-1','First synthetic learner'),
                          ('%1$s','%6$s','GUARD-SYN-2','Sibling synthetic learner');
                insert into student_placement(school_id,year_id,student_id,class_id)
                    values('%1$s','%2$s','%5$s','%4$s'),('%1$s','%2$s','%6$s','%4$s');
                insert into report_card_template(school_id,id,template_key,label,version)
                    values('%1$s','%7$s','guardian-report-exact','Synthetic report',1);
                insert into report_card_template_section values('%1$s','%7$s',1,'TEACHER_REMARKS','Synthetic remarks');
                insert into school_membership(school_id,subject) values('%1$s','%9$s'),('%1$s','%10$s');
                insert into school_role(school_id,id,label) values('%1$s','%8$s','Synthetic reporter');
                insert into membership_role values('%1$s','%9$s','%8$s');
                insert into role_permission values('%1$s','%8$s','academics.manage'),('%1$s','%8$s','reports.cards.draft'),
                    ('%1$s','%8$s','reports.cards.approve'),('%1$s','%8$s','reports.cards.publish');
                insert into guardian_relationship(school_id,student_id,subject,verified_at)
                    values('%1$s','%5$s','%10$s','2025-01-01T00:00:00Z'),
                          ('%1$s','%6$s','%10$s','2025-01-01T00:00:00Z');
                """.formatted(school,YEAR,TERM,CLASS,CHILD,SIBLING,TEMPLATE,ROLE,STAFF,GUARDIAN,slug));
        }
    }

    private record Selection(UUID card,int version){}

    private Selection listed(UUID child,int version)throws Exception{
        return listed(SCHOOL,child,version);
    }

    private Selection listed(UUID school,UUID child,int version)throws Exception{
        var rows=reportList(school,child);
        assertThat(rows.isArray()).isTrue();
        assertThat(rows.size()).isEqualTo(1);
        var row=rows.get(0);
        assertThat(row.path("yearId").asText()).isEqualTo(YEAR.toString());
        assertThat(row.path("termId").asText()).isEqualTo(TERM.toString());
        assertThat(row.path("version").asInt()).isEqualTo(version);
        return new Selection(UUID.fromString(row.path("cursor").asText()),version);
    }

    private JsonNode reportList(UUID child)throws Exception{
        return reportList(SCHOOL,child);
    }

    private JsonNode reportList(UUID school,UUID child)throws Exception{
        return body(request(get(root(school)+"/my-report-cards/children/"+child),GUARDIAN,null)
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store")));
    }

    private JsonNode delivered(UUID child,Selection selection,String remarks)throws Exception{
        return delivered(SCHOOL,child,selection,remarks);
    }

    private JsonNode delivered(UUID school,UUID child,Selection selection,String remarks)throws Exception{
        return delivered(school,child,selection,remarks,GUARDIAN);
    }

    private JsonNode delivered(UUID school,UUID child,Selection selection,String remarks,String actor)throws Exception{
        return body(exact(school,child,selection,actor).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.version").value(selection.version())).andExpect(jsonPath("$.teacherRemarks").value(remarks))
            .andExpect(jsonPath("$.cardId").doesNotExist()).andExpect(jsonPath("$.studentId").doesNotExist())
            .andExpect(jsonPath("$.cursor").doesNotExist()));
    }

    private void refused(UUID child,Selection selection)throws Exception{
        refused(SCHOOL,child,selection);
    }

    private void refused(UUID school,UUID child,Selection selection)throws Exception{
        refused(school,child,selection,GUARDIAN);
    }

    private void refused(UUID school,UUID child,Selection selection,String actor)throws Exception{
        exact(school,child,selection,actor).andExpect(status().isNotFound()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.version").doesNotExist()).andExpect(jsonPath("$.teacherRemarks").doesNotExist())
            .andExpect(jsonPath("$.studentName").doesNotExist());
        var response=pdf(school,child,selection,actor).andExpect(status().isNotFound())
            .andExpect(header().doesNotExist("Content-Disposition"))
            .andExpect(header().doesNotExist("X-Eduverse-Report-Selection"))
            .andReturn().getResponse();
        assertThat(response.getContentAsString()).doesNotStartWith("%PDF-");
    }

    private void assertPdfDelivered(UUID school,UUID child,Selection selection)throws Exception{
        assertPdfDelivered(school,child,selection,GUARDIAN);
    }

    private void assertPdfDelivered(UUID school,UUID child,Selection selection,String actor)throws Exception{
        var response=pdf(school,child,selection,actor);
        String fonts=System.getenv("EDU_REPORT_PDF_FONT_DIR");
        if(fonts==null||fonts.isBlank()){
            response.andExpect(status().isServiceUnavailable())
                .andExpect(header().doesNotExist("Content-Disposition"))
                .andExpect(header().doesNotExist("X-Eduverse-Report-Selection"));
            return;
        }
        var delivered=response.andExpect(status().isOk()).andExpect(content().contentType(MediaType.APPLICATION_PDF))
            .andExpect(header().string("Cache-Control","no-store"))
            .andExpect(header().string("X-Eduverse-Report-Selection","exact-v1"))
            .andReturn().getResponse();
        assertThat(delivered.getHeader("Content-Disposition")).startsWith("attachment;");
        assertThat(new String(delivered.getContentAsByteArray(),StandardCharsets.ISO_8859_1)).startsWith("%PDF-");
    }

    private ResultActions pdf(UUID school,UUID child,Selection selection,String actor)throws Exception{
        String version=Integer.toString(selection.version());
        return request(get(termRoot(school)+"/my-report-card/children/"+child+"/pdf")
            .param("version",version).header(CURSOR,selection.card().toString()).header(VERSION,version),actor,null);
    }

    private ResultActions exact(UUID school,UUID child,Selection selection,String actor)throws Exception{
        return request(get(termRoot(school)+"/my-report-card/children/"+child+"/exact")
            .header(CURSOR,selection.card().toString()).header(VERSION,Integer.toString(selection.version())),actor,null);
    }

    private void releaseFirst(UUID child,String remarks)throws Exception{
        releaseFirst(SCHOOL,child,remarks);
    }

    private void releaseFirst(UUID school,UUID child,String remarks)throws Exception{
        draft(school,child,0,remarks);
        change(school,child,"APPROVE",0,1).andExpect(jsonPath("$.review.approvedVersion").value(1));
        change(school,child,"RELEASE",1,1).andExpect(jsonPath("$.review.releasedVersion").value(1));
    }

    private void draft(UUID child,int expected,String remarks)throws Exception{
        draft(SCHOOL,child,expected,remarks);
    }

    private void draft(UUID school,UUID child,int expected,String remarks)throws Exception{
        request(put(report(school,child)),STAFF,"{\"templateId\":\"%s\",\"expectedRevision\":%d,\"teacherRemarks\":\"%s\"}"
            .formatted(TEMPLATE,expected,remarks)).andExpect(status().isOk()).andExpect(jsonPath("$.version").value(expected+1));
    }

    private ResultActions change(UUID child,String action,int revision,int version)throws Exception{
        return change(SCHOOL,child,action,revision,version);
    }

    private ResultActions change(UUID school,UUID child,String action,int revision,int version)throws Exception{
        return request(put(report(school,child)+"/review"),STAFF,"{\"action\":\"%s\",\"expectedReviewRevision\":%d,\"version\":%d}"
            .formatted(action,revision,version)).andExpect(status().isOk());
    }

    private ResultActions request(MockHttpServletRequestBuilder request,String actor,String body)throws Exception{
        if(body!=null)request.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(request.with(jwt().jwt(j->j.subject(actor))));
    }

    private JsonNode body(ResultActions response)throws Exception{
        return json.readTree(response.andReturn().getResponse().getContentAsString());
    }

    private static String root(UUID school){return "/api/v1/schools/"+school;}
    private static String termRoot(UUID school){return root(school)+"/academic-years/"+YEAR+"/terms/"+TERM;}
    private static String report(UUID school,UUID child){return termRoot(school)+"/students/"+child+"/report-card";}
    private static UUID id(int n){return UUID.fromString("ae950000-0000-0000-0000-%012x".formatted(n));}
}
