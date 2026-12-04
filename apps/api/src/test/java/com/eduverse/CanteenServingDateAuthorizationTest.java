package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolCanteenTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class CanteenServingDateAuthorizationTest {
    private static final String STAFF="canteen-date-synthetic-reader", MANAGER="canteen-date-synthetic-manager";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @Test
    void exactServingDateRechecksGrantAndLiveModuleWithoutAffectingAnotherSchool()throws Exception{
        var first=seedSchool();
        var second=seedSchool();
        var day=LocalDate.now(ZoneOffset.UTC).plusDays(2);
        var firstMenu=recordDraft(first,day);
        var secondMenu=recordDraft(second,day);
        long firstAudits=menuAudits(first,firstMenu),secondAudits=menuAudits(second,secondMenu);
        assertThat(firstAudits).isPositive();
        assertThat(secondAudits).isPositive();
        assertCurrent(first,firstMenu,day);
        assertCurrent(second,secondMenu,day);

        try(var c=db();var remove=c.prepareStatement("""
            delete from role_permission where school_id=? and role_id=? and permission='canteen.read'
            """)){
            remove.setObject(1,first.id());remove.setObject(2,first.staffRole());
            assertThat(remove.executeUpdate()).isEqualTo(1);
        }
        request(get(first.root()+"/canteen/capabilities"),STAFF,null).andExpect(status().isForbidden());
        request(lookup(first,firstMenu,day),STAFF,null).andExpect(status().isForbidden());
        assertCurrent(second,secondMenu,day);

        setModule(first,false,1);
        try(var c=db();var restore=c.prepareStatement("""
            insert into role_permission(school_id,role_id,permission) values (?,?, 'canteen.read')
            """)){
            restore.setObject(1,first.id());restore.setObject(2,first.staffRole());
            assertThat(restore.executeUpdate()).isEqualTo(1);
        }
        request(get(first.root()+"/canteen/capabilities"),STAFF,null).andExpect(status().isForbidden());
        request(lookup(first,firstMenu,day),STAFF,null).andExpect(status().isForbidden());
        assertCurrent(second,secondMenu,day);

        setModule(first,true,2);
        assertCurrent(first,firstMenu,day);
        assertCurrent(second,secondMenu,day);
        assertThat(menuAudits(first,firstMenu)).isEqualTo(firstAudits);
        assertThat(menuAudits(second,secondMenu)).isEqualTo(secondAudits);
    }

    private School seedSchool()throws Exception{
        var school=new School(UUID.randomUUID(),UUID.randomUUID());
        try(var c=db();var s=c.createStatement()){
            s.execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                values ('%1$s','synthetic-canteen-date-%1$s','Synthetic Canteen Date School','#123456','UTC','en-IN',false)
                """.formatted(school.id()));
            grant(s,school.id(),STAFF,school.staffRole(),"canteen.read");
            grant(s,school.id(),MANAGER,UUID.randomUUID(),"schools.modules.manage","canteen.categories.manage","canteen.menus.manage");
        }
        setModule(school,true,0);
        return school;
    }

    private void setModule(School school,boolean enabled,int previous)throws Exception{
        request(put(school.root()+"/modules/canteen"),MANAGER,
            "{\"enabled\":"+enabled+",\"expectedRevision\":"+previous+"}")
            .andExpect(status().isOk()).andExpect(jsonPath("$.key").value("canteen"))
            .andExpect(jsonPath("$.enabled").value(enabled)).andExpect(jsonPath("$.revision").value(previous+1));
    }

    private Menu recordDraft(School school,LocalDate day)throws Exception{
        String list=school.root()+"/canteen/categories";
        var category=returnedId(request(post(list),MANAGER,"""
            {"code":"LUNCH","label":"Synthetic Lunch"}
            """).andExpect(status().isCreated()));
        var menu=returnedId(request(post(list+"/"+category+"/menus"),MANAGER,"""
            {"servingOn":"%s","startsAt":"11:30","endsAt":"12:30","foods":["Rice"]}
            """.formatted(day)).andExpect(status().isCreated()));
        return new Menu(category,menu);
    }

    private MockHttpServletRequestBuilder lookup(School school,Menu menu,LocalDate day){
        return get(school.root()+"/canteen/categories/"+menu.category()+"/current-on-date").param("day",day.toString());
    }

    private void assertCurrent(School school,Menu menu,LocalDate day)throws Exception{
        var read=request(lookup(school,menu,day),STAFF,null).andExpect(status().isOk())
            .andExpect(header().string("Cache-Control","no-store"));
        assertThat(json.readTree(read.andReturn().getResponse().getContentAsString())).isEqualTo(json.readTree("""
            {"schoolId":"%s","categoryId":"%s","servingOn":"%s","current":{"id":"%s","state":"DRAFT","revision":0}}
            """.formatted(school.id(),menu.category(),day,menu.id())));
    }

    private String returnedId(ResultActions result)throws Exception{
        return json.readTree(result.andReturn().getResponse().getContentAsString()).get("id").asText();
    }
    private ResultActions request(MockHttpServletRequestBuilder req,String actor,String body)throws Exception{
        if(body!=null)req.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(req.with(jwt().jwt(j->j.subject(actor))));
    }

    private static java.sql.Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }

    private long menuAudits(School school,Menu menu)throws Exception{
        try(var c=db();var q=c.prepareStatement("select count(*) from audit_event where school_id=? and resource_id=?")){
            q.setObject(1,school.id());q.setObject(2,UUID.fromString(menu.id()));
            try(var r=q.executeQuery()){if(!r.next())throw new AssertionError("Count absent");return r.getLong(1);}
        }
    }

    private static void grant(java.sql.Statement s,UUID school,String actor,UUID role,String... permissions)throws Exception{
        s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
        s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+actor+"')");
        s.execute("insert into membership_role values ('"+school+"','"+actor+"','"+role+"')");
        for(String p:permissions)s.execute("insert into role_permission values ('"+school+"','"+role+"','"+p+"')");
    }

    private record School(UUID id,UUID staffRole){
        String root(){return "/api/v1/schools/"+id;}
    }
    private record Menu(String category,String id){}
}
