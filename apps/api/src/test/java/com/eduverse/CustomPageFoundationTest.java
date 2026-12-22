package com.eduverse;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import static org.assertj.core.api.Assertions.assertThat;
import static org.junit.jupiter.api.Assertions.assertThrows;

@SpringBootTest
@Import(CustomPageFoundationTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class CustomPageFoundationTest {
    // School IDs are globally unique across the full integration suite.
    // Reuse only the draft/publication fixture IDs within tenant scope.
    private static final UUID A=UUID.randomUUID(),B=UUID.randomUUID();
    private static final String AUTHOR="synthetic-custom-page-author",REVIEWER="synthetic-custom-page-reviewer",
        PEER_AUTHOR="synthetic-custom-page-peer-author",PEER_REVIEWER="synthetic-custom-page-peer-reviewer";
    private static final String DRAFT="school_custom_page_draft",PUBLICATION="school_custom_page_publication";
    private static final List<String> TABLES=List.of(DRAFT,PUBLICATION);
    private static final List<String> FUNCTIONS=List.of("valid_school_custom_page_key(text)",
        "valid_school_custom_page_document(jsonb)","reject_school_custom_page_mutation()");
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic foundation fixture");};}}

    @Test void inertDefaultsAndExactTenantHistoryConstraintsAndTemporaryScopedLeastPrivilege()throws Exception{
        try(var db=connect("EDU_MIGRATION_USER","EDU_MIGRATION_PASSWORD")){
            db.setAutoCommit(false);
            try{
                assertInert(db);
                // FORCE RLS and no policies are the deployed default, even for
                // an ordinary non-bypass owner. Owner-only fixture policies
                // are created INSIDE the rollback-only test transaction.
                for(String table:TABLES)execute(db,"create policy custom_page_fixture_owner on "+table+" to current_user using (true) with check (true)");
                seed(db,A,AUTHOR,REVIEWER);seed(db,B,PEER_AUTHOR,PEER_REVIEWER);
                long audits=count(db,"select count(*) from audit_event where school_id in (?,?)",A,B);
                draft(db,A,"about",1,null,id(10),AUTHOR,document("Cedar first"));
                draft(db,A,"about",2,1L,id(11),AUTHOR,document("Cedar second"));
                draft(db,A,"vision",1,null,id(12),AUTHOR,document("Cedar vision"));
                draft(db,B,"about",1,null,id(10),PEER_AUTHOR,document("Willow first")); // exact UUID reuse across tenants
                reject(db,"23514",()->draft(db,A,"academic-programs",1,null,id(13),AUTHOR,document("Reserved")));
                reject(db,"23514",()->draft(db,A,"a--b",1,null,id(14),AUTHOR,document("Bad key")));
                reject(db,"23514",()->draft(db,A,"about",3,null,id(15),AUTHOR,document("Broken prior")));
                reject(db,"23503",()->draft(db,A,"about",4,3L,id(16),AUTHOR,document("Missing prior")));
                reject(db,"23505",()->draft(db,A,"about",2,1L,id(17),AUTHOR,document("Overwrite")));
                reject(db,"23503",()->draft(db,A,"other",1,null,id(18),PEER_AUTHOR,document("Wrong author")));
                for(String malformed:List.of(
                    "{\"schemaVersion\":2,\"title\":\"Bad\",\"blocks\":[]}",
                    "{\"schemaVersion\":1,\"title\":\"Bad\",\"blocks\":[{\"kind\":\"HTML\",\"heading\":\"Bad\",\"body\":\"X\"}]}",
                    "{\"schemaVersion\":1,\"title\":\"Bad\",\"blocks\":[{\"kind\":\"TEXT\",\"heading\":\"Bad\",\"body\":null}]}",
                    "{\"schemaVersion\":1,\"title\":\"Bad\",\"blocks\":[{\"kind\":\"TEXT\",\"heading\":\"Bad\",\"body\":\"X\",\"studentId\":\"private\"}]}",
                    "{\"schemaVersion\":1,\"title\":\"Bad\",\"blocks\":[{\"kind\":\"SCHOOL_LINK\",\"heading\":\"Go\",\"target\":\"HOME\"}]}",
                    "{\"schemaVersion\":1,\"title\":\"Bad\",\"blocks\":[{\"kind\":\"TEXT\",\"heading\":\"Bad\",\"body\":\"X\"},{\"kind\":\"SCHOOL_LINK\",\"heading\":\"Go\",\"target\":\"https://outside.example\"}]}",
                    "{\"schemaVersion\":1,\"title\":\"Bad\",\"blocks\":[{\"kind\":\"TEXT\",\"heading\":\"Bad\",\"body\":\"X\"},{\"kind\":\"SCHOOL_LINK\",\"heading\":\"Go\",\"target\":\"HOME\",\"url\":\"/schools/peer\"}]}",
                    document("X".repeat(24_577))))
                    reject(db,"23514",()->draft(db,A,"other",1,null,id(19),AUTHOR,malformed));

                reject(db,"23514",()->publish(db,A,"about",1,null,null,null,id(20),"PUBLISH",1,AUTHOR,AUTHOR));
                reject(db,"23503",()->publish(db,A,"about",1,null,null,null,id(21),"PUBLISH",1,AUTHOR,PEER_REVIEWER));
                reject(db,"23503",()->publish(db,A,"about",1,null,null,null,id(22),"PUBLISH",1,PEER_AUTHOR,REVIEWER));
                reject(db,"23503",()->publish(db,A,"vision",1,null,null,null,id(23),"PUBLISH",2,AUTHOR,REVIEWER));
                reject(db,"23514",()->publish(db,A,"about",1,null,null,null,id(24),"WITHDRAW",1,AUTHOR,REVIEWER));
                publish(db,A,"about",1,null,null,null,id(25),"PUBLISH",1,AUTHOR,REVIEWER);
                publish(db,B,"about",1,null,null,null,id(25),"PUBLISH",1,PEER_AUTHOR,PEER_REVIEWER);
                assertThat(current(db,A,"about")).isEqualTo("Cedar first"); // later draft is not published
                assertThat(current(db,B,"about")).isEqualTo("Willow first");
                reject(db,"23503",()->publish(db,A,"about",2,1L,"WITHDRAW",1L,id(26),"PUBLISH",2,AUTHOR,REVIEWER));
                reject(db,"23514",()->publish(db,A,"about",2,1L,"PUBLISH",1L,id(27),"PUBLISH",1,AUTHOR,REVIEWER));
                reject(db,"23514",()->publish(db,A,"about",2,1L,"PUBLISH",1L,id(28),"WITHDRAW",2,AUTHOR,REVIEWER));
                publish(db,A,"about",2,1L,"PUBLISH",1L,id(29),"PUBLISH",2,AUTHOR,REVIEWER);
                assertThat(current(db,A,"about")).isEqualTo("Cedar second");
                publish(db,A,"about",3,2L,"PUBLISH",2L,id(30),"WITHDRAW",2,AUTHOR,REVIEWER);
                assertThat(current(db,A,"about")).isNull(); // latest withdrawal cannot fall through
                assertThat(current(db,B,"about")).isEqualTo("Willow first");
                reject(db,"23514",()->publish(db,A,"about",4,3L,"WITHDRAW",2L,id(31),"WITHDRAW",2,AUTHOR,REVIEWER));
                reject(db,"23514",()->publish(db,A,"about",4,3L,"WITHDRAW",2L,id(32),"PUBLISH",1,AUTHOR,REVIEWER));
                publish(db,A,"about",4,3L,"WITHDRAW",2L,id(33),"PUBLISH",2,AUTHOR,REVIEWER);
                assertThat(current(db,A,"about")).isEqualTo("Cedar second");
                assertThat(count(db,"select count(*) from "+PUBLICATION+" where school_id=?",A)).isEqualTo(4);

                // Triggers also protect against accidental broader ACL even
                // for ordinary SQL by the table owner. No real rows exist.
                for(String table:TABLES){
                    reject(db,"55000",()->execute(db,"update "+table+" set recorded_at=clock_timestamp()"));
                    reject(db,"55000",()->execute(db,"delete from "+table));
                }
                reject(db,"55000",()->execute(db,"truncate "+DRAFT+","+PUBLICATION));

                // Even temporary table access does not create a runtime
                // policy. With no applicable policy, forced RLS denies all.
                execute(db,"grant select,insert on "+String.join(",",TABLES)+" to edu_app");
                execute(db,"grant execute on function valid_school_custom_page_key(text),valid_school_custom_page_document(jsonb) to edu_app");
                execute(db,"set local role edu_app");
                scope(db,A.toString());
                for(String table:TABLES)assertThat(count(db,"select count(*) from "+table)).isZero();
                reject(db,"42501",()->draft(db,A,"other",1,null,id(34),AUTHOR,document("No policy")));
                execute(db,"reset role");

                // Fixture-only exact scoped policies and grants, no role
                // catalogue entries. All are rolled back even on failure.
                for(String table:TABLES){
                    execute(db,"create policy custom_page_fixture_read on "+table+" for select to edu_app using (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)");
                    execute(db,"create policy custom_page_fixture_append on "+table+" for insert to edu_app with check (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)");
                }
                execute(db,"set local role edu_app");
                scope(db,"");for(String table:TABLES)assertThat(count(db,"select count(*) from "+table)).isZero();
                scope(db,A.toString());
                assertThat(count(db,"select count(*) from "+DRAFT)).isEqualTo(3);
                assertThat(count(db,"select count(*) from "+PUBLICATION)).isEqualTo(4);
                assertThat(count(db,"select count(*) from "+DRAFT+" where school_id=?",B)).isZero();
                reject(db,"42501",()->draft(db,B,"other",1,null,id(35),PEER_AUTHOR,document("Foreign append")));
                reject(db,"42501",()->publish(db,B,"about",2,1L,"PUBLISH",1L,id(36),"WITHDRAW",1,PEER_AUTHOR,PEER_REVIEWER));
                draft(db,A,"other",1,null,id(37),AUTHOR,document("Permitted fixture append"));
                for(String table:TABLES){
                    reject(db,"42501",()->execute(db,"update "+table+" set recorded_at=clock_timestamp()"));
                    reject(db,"42501",()->execute(db,"delete from "+table));
                }
                scope(db,B.toString());
                assertThat(count(db,"select count(*) from "+DRAFT)).isEqualTo(1);
                assertThat(count(db,"select count(*) from "+PUBLICATION)).isEqualTo(1);
                execute(db,"reset role");
                assertThat(count(db,"select count(*) from audit_event where school_id in (?,?)",A,B)).isEqualTo(audits);
            }finally{db.rollback();}
            assertInert(db);
            assertThat(count(db,"select count(*) from school where id in (?,?)",A,B)).isZero();
        }
        try(var app=connect("EDU_DB_USER","EDU_DB_PASSWORD")){
            app.setAutoCommit(false);
            try{
                scope(app,A.toString());
                for(String table:TABLES){
                    reject(app,"42501",()->count(app,"select count(*) from "+table));
                    reject(app,"42501",()->execute(app,"delete from "+table));
                }
                reject(app,"42501",()->draft(app,A,"other",1,null,id(38),AUTHOR,document("No ACL")));
            }finally{app.rollback();}
        }
    }
    private static void assertInert(Connection db)throws Exception{
        for(String table:TABLES){
            assertThat(count(db,"select count(*) from pg_class where oid=cast(? as regclass) and relrowsecurity and relforcerowsecurity",table)).isEqualTo(1);
            assertThat(count(db,"select count(*) from pg_policy where polrelid=cast(? as regclass)",table)).isZero();
            for(String grant:List.of("SELECT","INSERT","UPDATE","DELETE","TRUNCATE","REFERENCES","TRIGGER"))
                assertThat(count(db,"select count(*) where has_table_privilege('edu_app',?,?)",table,grant)).isZero();
        }
        for(String fn:FUNCTIONS)assertThat(count(db,"select count(*) where has_function_privilege('edu_app',?,'EXECUTE')",fn)).isZero();
        assertThat(count(db,"select count(*) from permission_catalog where permission like 'website.custom-pages.%'")).isZero();
        assertThat(count(db,"select count(*) from role_permission where permission like 'website.custom-pages.%'")).isZero();
    }
    private static String document(String title){
        return "{\"schemaVersion\":1,\"title\":\""+title+"\",\"blocks\":[{\"kind\":\"TEXT\",\"heading\":\"About\",\"body\":\"Synthetic learning.\"}]}";
    }
    private static void seed(Connection db,UUID school,String author,String reviewer)throws Exception{
        execute(db,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic custom page school','#164E63','UTC','en-IN',false)",
            school,"synthetic-cpf-"+school);
        execute(db,"insert into school_membership(school_id,subject) values (?,?),(?,?)",school,author,school,reviewer);
    }
    private static void draft(Connection db,UUID school,String key,long revision,Long prior,UUID id,String author,String doc)throws Exception{
        execute(db,"""
            insert into school_custom_page_draft(school_id,page_key,revision,predecessor_revision,id,author_subject,document)
            values(?,?,?,?,?,?,cast(? as jsonb))
            """,school,key,revision,prior,id,author,doc);
    }
    private static void publish(Connection db,UUID school,String key,long revision,Long prior,String priorKind,Long priorDraft,
                                UUID id,String kind,long selected,String author,String reviewer)throws Exception{
        execute(db,"""
            insert into school_custom_page_publication(school_id,page_key,revision,predecessor_revision,predecessor_kind,
                predecessor_draft_revision,id,change_kind,reviewed_draft_revision,reviewed_author_subject,reviewer_subject)
            values(?,?,?,?,?,?,?,?,?,?,?)
            """,school,key,revision,prior,priorKind,priorDraft,id,kind,selected,author,reviewer);
    }
    // Synthetic pointer semantics only. No public route or runtime projection.
    private static String current(Connection db,UUID school,String key)throws Exception{
        try(var p=db.prepareStatement("""
            select d.document->>'title' from (select * from school_custom_page_publication
                where school_id=? and page_key=? order by revision desc limit 1) e
            join school_custom_page_draft d on d.school_id=e.school_id and d.page_key=e.page_key and d.revision=e.reviewed_draft_revision
            where e.change_kind='PUBLISH'
            """)){
            p.setObject(1,school);p.setString(2,key);
            try(var r=p.executeQuery()){return r.next()?r.getString(1):null;}
        }
    }
    @FunctionalInterface private interface SqlOperation{void run()throws Exception;}
    private static void reject(Connection db,String state,SqlOperation operation)throws Exception{
        var point=db.setSavepoint();
        try{assertThat(assertThrows(SQLException.class,operation::run).getSQLState()).isEqualTo(state);}
        finally{db.rollback(point);db.releaseSavepoint(point);}
    }
    private static void scope(Connection db,String school)throws Exception{
        try(var p=db.prepareStatement("select set_config('eduverse.school_id',?,true)")){p.setString(1,school);p.executeQuery().close();}
    }
    private static Connection connect(String username,String password)throws Exception{
        return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv(username),System.getenv(password));
    }
    private static long count(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static void execute(Connection db,String sql,Object...args)throws Exception{
        try(var p=db.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a131f001-8f27-4018-8000-%012d".formatted(n));}
}
