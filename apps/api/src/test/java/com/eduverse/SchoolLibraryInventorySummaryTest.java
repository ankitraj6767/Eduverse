package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.junit.jupiter.api.parallel.Isolated;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.test.web.servlet.MockMvc;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@Import(SchoolLibraryOwnLoanTest.SyntheticJwt.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
@EnabledIfEnvironmentVariable(named="EDU_DB_URL",matches="jdbc:postgresql://(?:localhost|127\\.0\\.0\\.1):5432/eduverse_test")
@EnabledIfEnvironmentVariable(named="EDU_DB_USER",matches="edu_app")
@EnabledIfEnvironmentVariable(named="EDU_MIGRATION_USER",matches="edu_migrate")
@Isolated("Inventory grant reproof holds a bounded relation lock in the ordinary disposable integration database")
class SchoolLibraryInventorySummaryTest {
    private static final String STAFF="synthetic-library-summary-staff", MEMBER="synthetic-library-summary-member",
        CIRCULATION="synthetic-library-summary-circulation";
    private static final UUID BOOK=UUID.fromString("47bdd6d7-8c0f-4ada-afd2-f0ec54ac1001"),
        COPY=UUID.fromString("47bdd6d7-8c0f-4ada-afd2-f0ec54ac1002");
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @Test
    void countsOnlyAuthorizedWholeSchoolInventoryAndDropsAnInFlightReadAfterRevocation()throws Exception {
        var east=seed("library.read");
        var west=seed("library.manage");
        var empty=seed("library.read");
        // Shared UUIDs and accession codes deliberately represent different states in different schools.
        change("insert into library_book(school_id,id,title,state) values (?,?,'Synthetic publication','PUBLISHED')",east.id(),BOOK);
        change("insert into library_book(school_id,id,title,state) values (?,?,'Synthetic archive','ARCHIVED')",west.id(),BOOK);
        change("""
            insert into library_book(school_id,id,title,state)
            select ?,gen_random_uuid(),'Synthetic draft '||n,'DRAFT' from generate_series(1,105) n
            """,east.id());
        change("""
            insert into library_copy(school_id,book_id,id,accession_code,status) values
              (?,?,?,'SYN-SHARED','ACTIVE'),(?,?,gen_random_uuid(),'SYN-SECOND','ACTIVE'),
              (?,?,gen_random_uuid(),'SYN-HISTORICAL','RETIRED'),(?,?,?,'SYN-SHARED','RETIRED')
            """,east.id(),BOOK,COPY,east.id(),BOOK,east.id(),BOOK,west.id(),BOOK,COPY);
        long before=audits(east,west,empty);
        exact(east,105,1,0,2,1);
        exact(west,0,0,1,0,1);
        exact(empty,0,0,0,0,0);
        denied(east,MEMBER);
        denied(east,CIRCULATION);
        denied(new School(UUID.randomUUID(),UUID.randomUUID()),STAFF);
        mvc.perform(get(east.path())).andExpect(status().isUnauthorized());

        revokeWhileAggregateWaits(east);
        denied(east,STAFF);
        exact(west,0,0,1,0,1);
        setEnabled(east,false);
        change("insert into role_permission(school_id,role_id,permission) values (?,?, 'library.read')",east.id(),east.staffRole());
        denied(east,STAFF);
        exact(west,0,0,1,0,1);
        setEnabled(east,true);
        exact(east,105,1,0,2,1);
        change("update school_membership set active=false where school_id=? and subject=?",east.id(),STAFF);
        denied(east,STAFF);
        exact(west,0,0,1,0,1);
        assertThat(audits(east,west,empty)).isEqualTo(before);
    }

    @Test
    void inventoryTitleStateCombinesWithSearchAndKeysetWithoutChangingMemberVisibility()throws Exception {
        var east=seed("library.read");
        var west=seed("library.manage");
        var one=UUID.fromString("47bdd6d7-8c0f-4ada-afd2-f0ec54ac2001");
        var two=UUID.fromString("47bdd6d7-8c0f-4ada-afd2-f0ec54ac2002");
        var three=UUID.fromString("47bdd6d7-8c0f-4ada-afd2-f0ec54ac2003");
        var four=UUID.fromString("47bdd6d7-8c0f-4ada-afd2-f0ec54ac2004");
        change("""
            insert into library_book(school_id,id,title,state) values
              (?,?,'Synthetic Indexed Draft A','DRAFT'),(?,?,'Synthetic Indexed Published','PUBLISHED'),
              (?,?,'Synthetic Indexed Draft B','DRAFT'),(?,?,'Unrelated Draft','DRAFT'),
              (?,?,'Synthetic Indexed Foreign','DRAFT')
            """,east.id(),one,east.id(),two,east.id(),three,east.id(),four,west.id(),one);
        String base="/api/v1/schools/"+east.id();
        var staff=jwt().jwt(j->j.subject(STAFF));
        var member=jwt().jwt(j->j.subject(MEMBER));
        mvc.perform(get(base+"/library/books").with(staff))
            .andExpect(status().isOk()).andExpect(jsonPath("$").isArray())
            .andExpect(jsonPath("$.length()").value(4))
            .andExpect(jsonPath("$[0].id").value(one.toString()))
            .andExpect(jsonPath("$[1].id").value(two.toString())).andExpect(jsonPath("$[1].state").value("PUBLISHED"));
        mvc.perform(get(base+"/library/books").param("state","DRAFT").param("search","Synthetic Indexed")
                .param("limit","1").with(staff))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].id").value(one.toString()))
            .andExpect(jsonPath("$[0].title").value("Synthetic Indexed Draft A"));
        mvc.perform(get(base+"/library/books").param("state","DRAFT").param("search","Synthetic Indexed")
                .param("after",one.toString()).param("limit","2").with(staff))
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(three.toString())).andExpect(jsonPath("$[0].state").value("DRAFT"));
        mvc.perform(get(base+"/library/books").param("state","PUBLISHED").with(staff))
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].id").value(two.toString()));
        mvc.perform(get(base+"/library/books").param("state","ARCHIVED").with(staff))
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));
        mvc.perform(get(base+"/library/books").param("state","UNKNOWN").with(staff))
            .andExpect(status().isBadRequest());
        mvc.perform(get(base+"/library/books").param("state","DRAFT").with(member)).andExpect(status().isForbidden());
        mvc.perform(get(base+"/my-library").param("state","DRAFT").with(member))
            .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].cursor").value(two.toString()));
    }

    private void exact(School school,long draft,long published,long archived,long active,long retired)throws Exception {
        String body=mvc.perform(get(school.path()).with(jwt().jwt(j->j.subject(STAFF))))
            .andExpect(status().isOk()).andExpect(header().string("Cache-Control","no-store"))
            .andExpect(content().contentTypeCompatibleWith("application/json")).andReturn().getResponse().getContentAsString();
        assertThat(json.readTree(body)).isEqualTo(json.readTree("""
            {"draftTitles":%d,"publishedTitles":%d,"archivedTitles":%d,"activeCopies":%d,"retiredCopies":%d}
            """.formatted(draft,published,archived,active,retired)));
    }

    private void denied(School school,String subject)throws Exception {
        var response=mvc.perform(get(school.path()).with(jwt().jwt(j->j.subject(subject))))
            .andExpect(status().isForbidden()).andReturn().getResponse();
        assertThat(response.getContentAsString()).doesNotContain("draftTitles","publishedTitles","archivedTitles","activeCopies","retiredCopies");
    }

    private void revokeWhileAggregateWaits(School school)throws Exception {
        var worker=Executors.newSingleThreadExecutor();
        try(var holder=db();var observer=db()){
            holder.setAutoCommit(false);
            int lockOwner;
            try(var sql=holder.createStatement()){
                sql.execute("set local lock_timeout='2s'");
                sql.execute("lock table only library_copy in access exclusive mode");
                try(var r=sql.executeQuery("select pg_backend_pid()")){
                    assertThat(r.next()).isTrue();
                    lockOwner=r.getInt(1);
                }
            }
            var pending=worker.submit(()->mvc.perform(get(school.path()).with(jwt().jwt(j->j.subject(STAFF))))
                .andReturn().getResponse());
            try{
                awaitAggregate(observer,lockOwner,pending);
                change("delete from role_permission where school_id=? and role_id=? and permission='library.read'",school.id(),school.staffRole());
                assertThat(pending.isDone()).isFalse();
            }finally{
                holder.rollback();
            }
            var denied=pending.get(10,TimeUnit.SECONDS);
            assertThat(denied.getStatus()).isEqualTo(403);
            assertThat(denied.getContentAsString()).doesNotContain("draftTitles","publishedTitles","archivedTitles","activeCopies","retiredCopies");
        }finally{
            worker.shutdownNow();
        }
    }

    private static void awaitAggregate(Connection observer,int lockOwner,Future<?> pending)throws Exception {
        try(var q=observer.prepareStatement("""
            select exists(select 1 from pg_stat_activity
                where datname=current_database() and usename='edu_app' and wait_event_type='Lock' and wait_event='relation'
                  and query ilike '%select titles.draft_titles%' and ?=any(pg_blocking_pids(pid)))
            """)){
            q.setInt(1,lockOwner);
            long started=System.nanoTime();
            while(System.nanoTime()-started<TimeUnit.SECONDS.toNanos(7)&&!pending.isDone()){
                try(var r=q.executeQuery()){
                    if(r.next()&&r.getBoolean(1))return;
                }
                Thread.sleep(10);
            }
            throw new AssertionError("Expected the previously authorized aggregate to wait on the isolated fixture relation lock");
        }
    }

    private static School seed(String grant)throws Exception {
        var school=new School(UUID.randomUUID(),UUID.randomUUID());
        var circulationRole=UUID.randomUUID();
        try(var c=db();var sql=c.createStatement()){
            sql.execute("""
                insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled)
                  values('%1$s','synthetic-library-count-%1$s','Synthetic library','#164E63','UTC','en-IN',false);
                insert into school_module_setting(school_id,module_key,enabled,revision) values('%1$s','library',true,1);
                insert into school_membership(school_id,subject) values('%1$s','%4$s'),('%1$s','%5$s'),('%1$s','%6$s');
                insert into school_role(school_id,id,label)
                  values('%1$s','%2$s','Synthetic inventory'),('%1$s','%3$s','Synthetic circulation');
                insert into membership_role(school_id,subject,role_id)
                  values('%1$s','%4$s','%2$s'),('%1$s','%6$s','%3$s');
                insert into role_permission(school_id,role_id,permission)
                  values('%1$s','%2$s','%7$s'),('%1$s','%3$s','library.loans.read');
                """.formatted(school.id(),school.staffRole(),circulationRole,STAFF,MEMBER,CIRCULATION,grant));
        }
        return school;
    }

    private static void setEnabled(School school,boolean enabled)throws Exception {
        change("update school_module_setting set enabled=?,revision=revision+1 where school_id=? and module_key='library'",enabled,school.id());
    }

    private static long audits(School one,School two,School three)throws Exception {
        try(var c=db();var q=c.prepareStatement("select count(*) from audit_event where school_id in (?,?,?)")){
            q.setObject(1,one.id());q.setObject(2,two.id());q.setObject(3,three.id());
            try(var r=q.executeQuery()){assertThat(r.next()).isTrue();return r.getLong(1);}
        }
    }

    private static void change(String statement,Object... values)throws Exception {
        try(var c=db();var q=c.prepareStatement(statement)){
            for(int i=0;i<values.length;i++)q.setObject(i+1,values[i]);
            assertThat(q.executeUpdate()).isPositive();
        }
    }

    private static Connection db()throws Exception {
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));
    }

    private record School(UUID id,UUID staffRole) {
        String path(){return "/api/v1/schools/"+id+"/library/inventory-summary";}
    }
}
