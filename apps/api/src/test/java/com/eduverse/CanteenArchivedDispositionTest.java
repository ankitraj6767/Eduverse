package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.LocalDate;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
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
@Import(CanteenArchivedDispositionTest.FixtureJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class CanteenArchivedDispositionTest {
    private static final String READER="canteen-archive-fixture-reader", AUTHOR="canteen-archive-fixture-author",
        PUBLISHER="canteen-archive-fixture-publisher", MEMBER="canteen-archive-fixture-member";
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @TestConfiguration(proxyBeanMethods=false)
    static class FixtureJwt {
        @Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic test JWT only");};}
    }

    @Test
    void exactArchivedServingDayDistinguishesCommittedPublicationFromDraftAbandonment()throws Exception{
        var school=seed();
        var other=seed();
        var day=futureDay();
        UUID category=category(school,"LUNCH"), neighbor=category(school,"SNACK"), otherCategory=category(other,"LUNCH");
        UUID abandonedMenu=draft(school,category,day);
        var abandoned=new Menu(school,category,abandonedMenu,day);
        read(abandoned,READER).andExpect(status().isNotFound());
        state(abandoned,AUTHOR,"WITHDRAWN",0);

        UUID publishedMenu=draft(school,category,day);
        var withdrawn=new Menu(school,category,publishedMenu,day);
        state(withdrawn,PUBLISHER,"PUBLISHED",0);
        read(withdrawn,READER).andExpect(status().isNotFound());
        state(withdrawn,PUBLISHER,"WITHDRAWN",1);

        UUID replacement=draft(school,category,day);
        var current=new Menu(school,category,replacement,day);
        var peer=new Menu(other,otherCategory,draft(other,otherCategory,day),day);
        state(peer,AUTHOR,"WITHDRAWN",0);

        try(var c=db();var q=c.prepareStatement("""
            select action from audit_event where school_id=? and resource_id=? order by action
            """)){
            assertThat(audit(q,abandoned)).containsExactly("canteen.menu.drafted","canteen.menu.withdrawn");
            assertThat(audit(q,withdrawn)).containsExactly("canteen.menu.drafted","canteen.menu.published","canteen.menu.withdrawn");
            var archivedAudit=audit(q,withdrawn);
            var abandonedAudit=audit(q,abandoned);
            var replacementAudit=audit(q,current);
            var before=recordedState(withdrawn)+recordedState(abandoned)+recordedState(current);
            exact(abandoned,"ABANDONED_DRAFT",1);
            exact(withdrawn,"PUBLISHED_THEN_WITHDRAWN",2);
            exact(peer,"ABANDONED_DRAFT",1);

            read(new Menu(school,category,UUID.randomUUID(),day),READER).andExpect(status().isNotFound());
            read(new Menu(school,neighbor,publishedMenu,day),READER).andExpect(status().isNotFound());
            read(new Menu(school,category,publishedMenu,day.plusDays(1)),READER).andExpect(status().isNotFound());
            read(new Menu(other,otherCategory,publishedMenu,day),READER).andExpect(status().isNotFound());
            read(current,READER).andExpect(status().isNotFound());
            request(get(school.root()+"/my-canteen/menus/"+publishedMenu),MEMBER,null).andExpect(status().isNotFound());
            request(get(school.categories()+"/"+category+"/current-on-date").param("day",day.toString()),READER,null)
                .andExpect(status().isOk()).andExpect(jsonPath("$.current.id").value(replacement.toString()));

            mvc.perform(get(withdrawn.path()).param("day",day.toString())).andExpect(status().isUnauthorized());
            for(String actor:List.of(MEMBER,AUTHOR,PUBLISHER))
                read(withdrawn,actor).andExpect(status().isForbidden());
            request(get(withdrawn.path()),READER,null).andExpect(status().isBadRequest());
            request(get(withdrawn.path()).param("day",day.toString(),day.toString()),READER,null)
                .andExpect(status().isBadRequest());
            for(String malformed:List.of(day+"+05:30",day+"Z","2026-02-30","1899-12-31"))
                request(get(withdrawn.path()).param("day",malformed),READER,null).andExpect(status().isBadRequest());

            setReader(school,false);
            read(withdrawn,READER).andExpect(status().isForbidden());
            exact(peer,"ABANDONED_DRAFT",1);
            changeModule(school,false,1);
            setReader(school,true);
            read(withdrawn,READER).andExpect(status().isForbidden());
            exact(peer,"ABANDONED_DRAFT",1);
            changeModule(school,true,2);
            exact(withdrawn,"PUBLISHED_THEN_WITHDRAWN",2);

            assertThat(audit(q,withdrawn)).isEqualTo(archivedAudit);
            assertThat(audit(q,abandoned)).isEqualTo(abandonedAudit);
            assertThat(audit(q,current)).isEqualTo(replacementAudit);
            assertThat(recordedState(withdrawn)+recordedState(abandoned)+recordedState(current)).isEqualTo(before);
        }
    }

    @Test
    void exactArchivedDetailRechecksGrantAfterWaitingOnItsSelectedMenuRow()throws Exception{
        var school=seed();
        var day=futureDay();
        var category=category(school,"LUNCH");
        var archived=new Menu(school,category,draft(school,category,day),day);
        state(archived,PUBLISHER,"PUBLISHED",0);
        state(archived,PUBLISHER,"WITHDRAWN",1);
        exact(archived,"PUBLISHED_THEN_WITHDRAWN",2);
        var before=recordedState(archived);
        long auditsBefore=schoolAudits(school);

        var worker=Executors.newSingleThreadExecutor();
        boolean grantRemoved=false;
        try(var blocker=db();var observer=db()){
            blocker.setAutoCommit(false);
            int blockerPid;
            try(var hold=blocker.prepareStatement("""
                select pg_backend_pid() from school_canteen_menu
                where school_id=? and category_id=? and id=? and serving_on=? and state='WITHDRAWN'
                for update
                """)){
                hold.setObject(1,school.id());hold.setObject(2,category);
                hold.setObject(3,archived.id());hold.setObject(4,day);
                try(var row=hold.executeQuery()){
                    assertThat(row.next()).isTrue();
                    blockerPid=row.getInt(1);
                    assertThat(row.next()).isFalse();
                }
            }
            var pending=worker.submit(()->read(archived,READER).andReturn().getResponse());
            try{
                awaitExactArchiveRowWait(observer,blockerPid,pending);
                // The reader has passed its first permission check. Commit the
                // fixture-only role change while the exact menu row is still held.
                revokeReaderWhileMenuHeld(school);
                grantRemoved=true;
                assertThat(pending.isDone()).isFalse();
            }finally{
                blocker.rollback();
            }
            var denied=pending.get(10,TimeUnit.SECONDS);
            assertThat(denied.getStatus()).isEqualTo(403);
            assertThat(denied.getContentAsString()).doesNotContain(
                "PUBLISHED_THEN_WITHDRAWN","ABANDONED_DRAFT","\"disposition\"",
                "\"revision\"","\"menuId\"","\"servingOn\"","\"foods\"",PUBLISHER,AUTHOR);
            read(archived,READER).andExpect(status().isForbidden());
            assertThat(recordedState(archived)).isEqualTo(before);
            assertThat(schoolAudits(school)).isEqualTo(auditsBefore);
        }finally{
            worker.shutdownNow();
            if(grantRemoved)setReader(school,true);
        }
        exact(archived,"PUBLISHED_THEN_WITHDRAWN",2);
        assertThat(recordedState(archived)).isEqualTo(before);
        assertThat(schoolAudits(school)).isEqualTo(auditsBefore);
    }

    private static void awaitExactArchiveRowWait(Connection observer,int blockerPid,Future<?> pending)throws Exception{
        try(var q=observer.prepareStatement("""
            select exists(select 1 from pg_stat_activity
                where datname=current_database() and usename='edu_app' and wait_event_type='Lock'
                  and query ilike '%school_canteen_menu%' and query ilike '%as disposition%'
                  and query ilike '%for share%' and ?=any(pg_blocking_pids(pid)))
            """)){
            q.setInt(1,blockerPid);
            long started=System.nanoTime();
            while(System.nanoTime()-started<TimeUnit.SECONDS.toNanos(7)&&!pending.isDone()){
                try(var row=q.executeQuery()){
                    if(row.next()&&row.getBoolean(1))return;
                }
                Thread.onSpinWait();
            }
            throw new AssertionError("The exact archived menu reader did not wait on the selected fixture row");
        }
    }

    private static void revokeReaderWhileMenuHeld(School school)throws Exception{
        try(var writer=db()){
            writer.setAutoCommit(false);
            try(var bounds=writer.createStatement();
                var revoke=writer.prepareStatement("""
                    delete from role_permission where school_id=? and role_id=? and permission='canteen.read'
                    """)){
                bounds.execute("set local lock_timeout = '2s'");
                revoke.setObject(1,school.id());revoke.setObject(2,school.readerRole());
                assertThat(revoke.executeUpdate()).isEqualTo(1);
                writer.commit();
            }
        }
    }

    private static long schoolAudits(School school)throws Exception{
        try(var c=db();var q=c.prepareStatement("select count(*) from audit_event where school_id=?")){
            q.setObject(1,school.id());
            try(var r=q.executeQuery()){
                if(!r.next())throw new AssertionError("Expected exact school audit count");
                return r.getLong(1);
            }
        }
    }

    private void exact(Menu item,String disposition,long revision)throws Exception{
        var body=read(item,READER).andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andReturn().getResponse().getContentAsString();
        assertThat(json.readTree(body)).isEqualTo(json.readTree("""
            {"schoolId":"%s","categoryId":"%s","menuId":"%s","servingOn":"%s","revision":%d,"disposition":"%s"}
            """.formatted(item.school().id(),item.category(),item.id(),item.day(),revision,disposition)));
    }

    private ResultActions read(Menu item,String actor)throws Exception{
        return request(get(item.path()).param("day",item.day().toString()),actor,null);
    }
    private void state(Menu item,String actor,String value,long revision)throws Exception{
        request(put(item.base()+"/state"),actor,"""
            {"state":"%s","expectedRevision":%d}
            """.formatted(value,revision))
            .andExpect(status().isOk()).andExpect(jsonPath("$.id").value(item.id().toString()))
            .andExpect(jsonPath("$.state").value(value)).andExpect(jsonPath("$.revision").value((int)revision+1));
    }

    private UUID category(School school,String code)throws Exception{
        return returnedId(request(post(school.categories()),AUTHOR,"""
            {"code":"%s","label":"Fixture %s"}
            """.formatted(code,code)).andExpect(status().isCreated()));
    }
    private UUID draft(School school,UUID category,LocalDate day)throws Exception{
        return returnedId(request(post(school.categories()+"/"+category+"/menus"),AUTHOR,"""
            {"servingOn":"%s","startsAt":"11:30","endsAt":"12:30","foods":["Rice"]}
            """.formatted(day)).andExpect(status().isCreated()));
    }
    private UUID returnedId(ResultActions accepted)throws Exception{
        return UUID.fromString(json.readTree(accepted.andReturn().getResponse().getContentAsString()).get("id").asText());
    }
    private ResultActions request(MockHttpServletRequestBuilder req,String actor,String body)throws Exception{
        if(body!=null)req.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(req.with(jwt().jwt(j->j.subject(actor))));
    }
    private School seed()throws Exception{
        var school=new School(UUID.randomUUID(),UUID.randomUUID());
        try(var c=db();var s=c.createStatement()){
            s.execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                values ('%1$s','synthetic-canteen-archive-%1$s','Synthetic Canteen Archive','#123456','UTC','en-IN',false)
                """.formatted(school.id()));
            grant(s,school.id(),READER,school.readerRole(),"canteen.read");
            grant(s,school.id(),AUTHOR,UUID.randomUUID(),"schools.modules.manage","canteen.categories.manage","canteen.menus.manage");
            grant(s,school.id(),PUBLISHER,UUID.randomUUID(),"canteen.menus.publish");
            s.execute("insert into school_membership(school_id,subject) values ('"+school.id()+"','"+MEMBER+"')");
        }
        changeModule(school,true,0);
        return school;
    }
    private void changeModule(School school,boolean enabled,int expected)throws Exception{
        request(put(school.root()+"/modules/canteen"),AUTHOR,"""
            {"enabled":%s,"expectedRevision":%d}
            """.formatted(enabled,expected)).andExpect(status().isOk()).andExpect(jsonPath("$.enabled").value(enabled));
    }
    private void setReader(School school,boolean on)throws Exception{
        try(var c=db();var q=c.prepareStatement(on
            ?"insert into role_permission(school_id,role_id,permission) values (?,?,'canteen.read')"
            :"delete from role_permission where school_id=? and role_id=? and permission='canteen.read'")){
            q.setObject(1,school.id()); q.setObject(2,school.readerRole());
            assertThat(q.executeUpdate()).isEqualTo(1);
        }
    }
    private static void grant(java.sql.Statement s,UUID school,String actor,UUID role,String... privileges)throws Exception{
        s.execute("insert into school_membership(school_id,subject) values ('"+school+"','"+actor+"')");
        s.execute("insert into school_role(school_id,id,label) values ('"+school+"','"+role+"','"+actor+"')");
        s.execute("insert into membership_role values ('"+school+"','"+actor+"','"+role+"')");
        for(String privilege:privileges)s.execute("insert into role_permission values ('"+school+"','"+role+"','"+privilege+"')");
    }
    private static LocalDate futureDay()throws Exception{
        try(var c=db();var s=c.createStatement();var r=s.executeQuery("select (clock_timestamp() at time zone 'UTC')::date + 2")){
            if(!r.next())throw new AssertionError("Expected exact database clock");
            return r.getObject(1,LocalDate.class);
        }
    }
    private static List<String> audit(java.sql.PreparedStatement q,Menu at)throws Exception{
        q.setObject(1,at.school().id());q.setObject(2,at.id());
        var result=new java.util.ArrayList<String>();
        try(var rows=q.executeQuery()){while(rows.next())result.add(rows.getString(1));}
        return List.copyOf(result);
    }
    private static String recordedState(Menu at)throws Exception{
        try(var c=db();var q=c.prepareStatement("""
            select state||':'||revision||':'||(publisher_subject is not null)::text
            from school_canteen_menu where school_id=? and category_id=? and id=? and serving_on=?
            """)){
            q.setObject(1,at.school().id());q.setObject(2,at.category());q.setObject(3,at.id());q.setObject(4,at.day());
            try(var r=q.executeQuery()){
                if(!r.next())throw new AssertionError("Expected one exact original row");
                return r.getString(1);
            }
        }
    }
    private static Connection db()throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }
    private record School(UUID id,UUID readerRole){
        String root(){return "/api/v1/schools/"+id;}
        String categories(){return root()+"/canteen/categories";}
    }
    private record Menu(School school,UUID category,UUID id,LocalDate day){
        String base(){return school.categories()+"/"+category+"/menus/"+id;}
        String path(){return base()+"/archived-disposition";}
    }
}
