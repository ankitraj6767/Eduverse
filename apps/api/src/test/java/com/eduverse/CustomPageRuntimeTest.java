package com.eduverse;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.datasource.DataSourceTransactionManager;
import org.springframework.jdbc.datasource.SingleConnectionDataSource;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.web.server.ResponseStatusException;
import static org.assertj.core.api.Assertions.assertThat;
import static org.junit.jupiter.api.Assertions.assertThrows;

@SpringBootTest
@Import(CustomPageRuntimeTest.ClaimsOnly.class)
@EnabledIfEnvironmentVariable(named="EDU_RUN_PG_TESTS",matches="true")
class CustomPageRuntimeTest {
    private static final String AUTHOR="synthetic-page-author",REVIEWER="synthetic-page-reviewer",READER="synthetic-page-reader";
    private static final String TABLES="school_custom_page_draft,school_custom_page_publication";
    private static final UUID A=id(1),B=id(2),LATE_DRAFT=id(3),LATE_PUBLISH=id(4),AUTHOR_ROLE=id(5),REVIEWER_ROLE=id(6);
    private static final ObjectMapper JSON=new ObjectMapper();
    @TestConfiguration(proxyBeanMethods=false)
    static class ClaimsOnly{@Bean JwtDecoder decoder(){return token->{throw new JwtException("Synthetic custom-page fixture");};}}

    @Test void exactTypedTwoSchoolDraftIndependentReviewHistoricalReceiptAndWithdrawal()throws Exception{
        try(var owner=owner()){
            assertNoRuntimeAccess(owner);
            var ds=new SingleConnectionDataSource(owner,true);
            tx(ds).executeWithoutResult(status->{
                try{
                    var pages=service(ds);var a=new CustomPageScope(A,"about");var b=new CustomPageScope(B,"about");
                    seed(owner,A);seed(owner,B);
                    role(owner,true);
                    expect(owner,404,()->pages.draft(AUTHOR,a));
                    flags(pages,true,true);
                    expect(owner,403,()->pages.draft(AUTHOR,a)); // flags are not permission
                    role(owner,false);
                    temporaryAccess(owner,List.of(A,B));
                    role(owner,true);
                    assertThat(pages.draft(AUTHOR,a).revision()).isZero();
                    assertThat(pages.draft(AUTHOR,a).document()).isNull();
                    expect(owner,403,()->pages.draft(REVIEWER,a));
                    expect(owner,403,()->pages.publication(READER,a));
                    expect(owner,404,()->pages.publicPage(slug(A),"about"));
                    var first=pages.save(AUTHOR,a,input("Cedar first",0));
                    assertThat(first.revision()).isEqualTo(1);
                    assertThat(first.document().title()).isEqualTo("Cedar first");
                    expect(owner,409,()->pages.save(AUTHOR,a,input("Cedar first",1)));
                    expect(owner,409,()->pages.save(AUTHOR,a,input("Stale",0)));
                    expect(owner,403,()->pages.save(REVIEWER,a,input("Wrong author",1)));
                    assertThat(pages.publication(AUTHOR,a).canPublish()).isFalse();
                    expect(owner,409,()->pages.review(AUTHOR,a,CustomPageChange.PUBLISH));
                    expect(owner,404,()->pages.publicPage(slug(A),"about"));
                    var review=pages.review(REVIEWER,a,CustomPageChange.PUBLISH);
                    assertThat(review.expectedDraftRevision()).isEqualTo(1);
                    assertThat(review.expectedPublicationRevision()).isZero();
                    assertThat(review.document()).isEqualTo(first.document());
                    var proof=proof(review);
                    expect(owner,409,()->pages.change(AUTHOR,a,CustomPageChange.PUBLISH,proof,review.eventId()));
                    var created=pages.change(REVIEWER,a,CustomPageChange.PUBLISH,proof,review.eventId());
                    assertThat(created.created()).isTrue();assertThat(created.receipt().eventId()).isEqualTo(review.eventId());
                    assertThat(pages.receipt(REVIEWER,a,CustomPageChange.PUBLISH,proof,review.eventId())).isEqualTo(created.receipt());
                    assertThat(pages.change(REVIEWER,a,CustomPageChange.PUBLISH,proof,review.eventId()).created()).isFalse();
                    expect(owner,404,()->pages.receipt(AUTHOR,a,CustomPageChange.PUBLISH,proof,review.eventId()));
                    var publicA=pages.publicPage(slug(A),"about");
                    assertThat(publicA.title()).isEqualTo("Cedar first");
                    var json=JSON.valueToTree(publicA);
                    assertThat(json.size()).isEqualTo(5);
                    assertThat(json.has("authorSubject")).isFalse();assertThat(json.has("id")).isFalse();
                    assertThat(json.has("revision")).isFalse();assertThat(json.has("schoolId")).isFalse();
                    assertThat(CustomPageInput.linkPath(publicA.slug(),CustomPageLinkTarget.ADMISSIONS)).isEqualTo("/schools/"+slug(A)+"/admission-forms");
                    expect(owner,404,()->pages.publicPage(slug(B),"about"));
                    pages.save(AUTHOR,b,input("Willow independent",0));
                    var peer=pages.review(REVIEWER,b,CustomPageChange.PUBLISH);
                    expect(owner,409,()->pages.change(REVIEWER,b,CustomPageChange.PUBLISH,proof(peer),review.eventId()));
                    pages.change(REVIEWER,b,CustomPageChange.PUBLISH,proof(peer),peer.eventId());
                    assertThat(pages.publicPage(slug(B),"about").title()).isEqualTo("Willow independent");
                    expect(owner,404,()->pages.receipt(REVIEWER,b,CustomPageChange.PUBLISH,proof,review.eventId()));
                    assertThat(pages.publicPage(slug(A),"about").title()).isEqualTo("Cedar first");

                    var second=pages.save(AUTHOR,a,input("Cedar second",1));
                    assertThat(second.revision()).isEqualTo(2);
                    assertThat(pages.publication(REVIEWER,a).publishedDocument().title()).isEqualTo("Cedar first");
                    assertThat(pages.publicPage(slug(A),"about").title()).isEqualTo("Cedar first");
                    expect(owner,409,()->pages.change(REVIEWER,a,CustomPageChange.PUBLISH,new CustomPagePublicationInput(1,1),CustomPageService.eventId(REVIEWER,a,CustomPageChange.PUBLISH,new CustomPagePublicationInput(1,1))));
                    var review2=pages.review(REVIEWER,a,CustomPageChange.PUBLISH);
                    pages.change(REVIEWER,a,CustomPageChange.PUBLISH,proof(review2),review2.eventId());
                    assertThat(pages.publicPage(slug(A),"about").title()).isEqualTo("Cedar second");
                    assertThat(pages.receipt(REVIEWER,a,CustomPageChange.PUBLISH,proof,review.eventId())).isEqualTo(created.receipt());
                    var withdraw=pages.review(REVIEWER,a,CustomPageChange.WITHDRAW);
                    assertThat(withdraw.expectedDraftRevision()).isEqualTo(2);
                    assertThat(pages.change(REVIEWER,a,CustomPageChange.WITHDRAW,proof(withdraw),withdraw.eventId()).created()).isTrue();
                    expect(owner,404,()->pages.publicPage(slug(A),"about")); // never fall back
                    assertThat(pages.publicPage(slug(B),"about").title()).isEqualTo("Willow independent");
                    assertThat(pages.publication(REVIEWER,a).publishedDocument()).isNull();
                    assertThat(pages.receipt(REVIEWER,a,CustomPageChange.PUBLISH,proof,review.eventId())).isEqualTo(created.receipt());

                    // Structurally valid owner-only unsafe text is never
                    // rendered by the native projection; explicit withdrawal
                    // of this exact pointer remains possible without raw text.
                    role(owner,false);
                    ownerDraft(owner,A,"unsafe",id(20),AUTHOR,unsafe());
                    ownerPublication(owner,A,"unsafe",id(21),AUTHOR,REVIEWER);
                    role(owner,true);
                    expect(owner,404,()->pages.publicPage(slug(A),"unsafe"));
                    var safe=pages.publication(REVIEWER,new CustomPageScope(A,"unsafe"));
                    assertThat(safe.publishedDocument()).isNull();assertThat(safe.draftDocument()).isNull();assertThat(safe.canWithdraw()).isTrue();
                    var unsafeReview=pages.review(REVIEWER,new CustomPageScope(A,"unsafe"),CustomPageChange.WITHDRAW);
                    assertThat(unsafeReview.document()).isNull();
                    assertThat(pages.change(REVIEWER,new CustomPageScope(A,"unsafe"),CustomPageChange.WITHDRAW,proof(unsafeReview),unsafeReview.eventId()).created()).isTrue();
                    expect(owner,404,()->pages.publicPage(slug(A),"unsafe"));
                    flags(pages,true,false);
                    expect(owner,404,()->pages.publicPage(slug(B),"about"));
                    flags(pages,true,true);
                    role(owner,false);
                    execute(owner,"update school set public_enabled=false where id=?",B);
                    role(owner,true);
                    expect(owner,404,()->pages.publicPage(slug(B),"about"));
                    assertThat(pages.publication(REVIEWER,b).canWithdraw()).isTrue();
                    expect(owner,409,()->pages.review(REVIEWER,b,CustomPageChange.PUBLISH));
                    var peerWithdrawal=pages.review(REVIEWER,b,CustomPageChange.WITHDRAW);
                    pages.change(REVIEWER,b,CustomPageChange.WITHDRAW,proof(peerWithdrawal),peerWithdrawal.eventId());
                    role(owner,false);
                    assertThat(count(owner,"select count(*) from school_homepage_pointer where school_id in (?,?)",A,B)).isZero();
                    assertThat(count(owner,"select count(*) from school_academic_programs_publication where school_id in (?,?)",A,B)).isZero();
                    assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='website.custom-page.drafted'",A)).isEqualTo(2);
                    assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='website.custom-page.published' and actor_subject=?",A,REVIEWER)).isEqualTo(2);
                    assertThat(count(owner,"select count(*) from audit_event where school_id=? and action='website.custom-page.withdrawn' and actor_subject=?",A,REVIEWER)).isEqualTo(2);
                    execute(owner,"update school_membership set active=false where school_id=? and subject=?",A,REVIEWER);
                    role(owner,true);
                    expect(owner,403,()->pages.receipt(REVIEWER,a,CustomPageChange.PUBLISH,proof,review.eventId()));
                }catch(Exception failure){throw new IllegalStateException(failure);}
                finally{status.setRollbackOnly();}
            });
        }
        try(var owner=owner()){
            assertNoRuntimeAccess(owner);
            assertThat(count(owner,"select count(*) from school where id in (?,?)",A,B)).isZero();
        }
    }

    @Test void actualLateAuditWaitRevocationRollsBackDraftAndPublication()throws Exception{
        // Only synthetic school/member/role/module rows are committed for
        // real cross-connection waits. Custom ACL/catalog/data always remain
        // in an uncommitted worker transaction, even if a regression succeeds.
        try(var io=owner()){
            io.setAutoCommit(false);seed(io,LATE_DRAFT);seed(io,LATE_PUBLISH);io.commit();
        }
        try{
            race(LATE_DRAFT,false);race(LATE_PUBLISH,true);
            try(var io=owner()){
                assertNoRuntimeAccess(io);
                assertThat(count(io,"select count(*) from audit_event where school_id in (?,?)",LATE_DRAFT,LATE_PUBLISH)).isZero();
                assertThat(count(io,"select count(*) from school_custom_page_draft where school_id in (?,?)",LATE_DRAFT,LATE_PUBLISH)).isZero();
                assertThat(count(io,"select count(*) from school_custom_page_publication where school_id in (?,?)",LATE_DRAFT,LATE_PUBLISH)).isZero();
            }
        }finally{
            try(var io=owner()){
                io.setAutoCommit(false);
                for(UUID school:List.of(LATE_DRAFT,LATE_PUBLISH)){
                    for(String table:List.of("role_permission","membership_role","school_role","school_membership","school_module_setting"))
                        execute(io,"delete from "+table+" where school_id=?",school);
                    execute(io,"delete from school where id=?",school);
                }
                io.commit();
            }
        }
    }
    private static void race(UUID school,boolean publish)throws Exception{
        try(var blocker=owner();var pool=Executors.newSingleThreadExecutor()){
            blocker.setAutoCommit(false);long pid=count(blocker,"select pg_backend_pid()");
            if(publish){
                // The confirm first reads the exact prior audit. A table
                // exclusive lock would block that read, not the late write.
                // Hold only the uncommitted deterministic marker PK instead:
                // READ_COMMITTED cannot see it, but its eventual INSERT waits.
                var scope=new CustomPageScope(school,"about");
                var input=new CustomPagePublicationInput(0,1);
                execute(blocker,"insert into audit_event(id,school_id,actor_subject,action,resource_id) values(?,?,?,'website.custom-page.published',?)",
                    CustomPageService.markerId(REVIEWER,scope,CustomPageChange.PUBLISH,input),school,REVIEWER,
                    CustomPageService.eventId(REVIEWER,scope,CustomPageChange.PUBLISH,input));
            }else execute(blocker,"lock table audit_event in access exclusive mode");
            var worker=pool.submit(()->{
                try(var io=owner()){
                    var ds=new SingleConnectionDataSource(io,true);
                    return tx(ds).execute(status->{
                        try{
                            temporaryAccess(io,List.of(school));
                            if(publish)ownerDraft(io,school,"about",id(50),AUTHOR,document("Synthetic review"));
                            role(io,true);var pages=service(ds);flags(pages,true,true);
                            var scope=new CustomPageScope(school,"about");
                            if(publish){var reviewed=new CustomPagePublicationInput(0,1);pages.change(REVIEWER,scope,CustomPageChange.PUBLISH,reviewed,CustomPageService.eventId(REVIEWER,scope,CustomPageChange.PUBLISH,reviewed));}
                            else pages.save(AUTHOR,scope,input("Synthetic draft",0));
                            return 200;
                        }catch(ResponseStatusException rejected){return rejected.getStatusCode().value();}
                        catch(Exception failure){throw new IllegalStateException(failure);}
                        finally{status.setRollbackOnly();}
                    });
                }
            });
            try{
                await(blocker,pid,"insert into audit_event");
                try(var independent=owner()){execute(independent,"update school_membership set active=false where school_id=? and subject=?",school,publish?REVIEWER:AUTHOR);}
            }finally{blocker.rollback();}
            assertThat(worker.get(30,TimeUnit.SECONDS)).isEqualTo(403);
        }
    }

    private static CustomPageService service(SingleConnectionDataSource ds){
        JdbcClient db=JdbcClient.create(ds);return new CustomPageService(db,new SchoolService(db),JSON);
    }
    private static TransactionTemplate tx(SingleConnectionDataSource ds){
        var t=new TransactionTemplate(new DataSourceTransactionManager(ds));t.setIsolationLevel(TransactionDefinition.ISOLATION_READ_COMMITTED);return t;
    }
    private static void flags(CustomPageService service,boolean enabled,boolean publicEnabled){
        ReflectionTestUtils.setField(service,"enabled",enabled);ReflectionTestUtils.setField(service,"publicEnabled",publicEnabled);
    }
    private static String slug(UUID school){return "synthetic-custom-runtime-"+school.toString().substring(34);}
    private static void seed(Connection io,UUID school)throws Exception{
        execute(io,"insert into school(id,slug,display_name,brand_color,timezone,locale,public_enabled) values (?,?,'Synthetic custom page school','#164E63','UTC','en-IN',true)",school,slug(school));
        execute(io,"insert into school_membership(school_id,subject) values (?,?),(?,?),(?,?)",school,AUTHOR,school,REVIEWER,school,READER);
        execute(io,"insert into school_role(school_id,id,label) values (?,?,'Synthetic author'),(?,?,'Synthetic reviewer')",school,AUTHOR_ROLE,school,REVIEWER_ROLE);
        execute(io,"insert into membership_role(school_id,subject,role_id) values (?,?,?),(?,?,?)",school,AUTHOR,AUTHOR_ROLE,school,REVIEWER,REVIEWER_ROLE);
        execute(io,"insert into school_module_setting(school_id,module_key,enabled,revision) values (?,'website',true,1)",school);
    }
    private static void temporaryAccess(Connection io,List<UUID> schools)throws Exception{
        execute(io,"insert into permission_catalog(permission,group_name,label,delegable) values (?,'Synthetic fixture','Synthetic draft',true),(?,'Synthetic fixture','Synthetic reviewer',true)",CustomPageService.DRAFT,CustomPageService.PUBLISH);
        for(var school:schools){
            execute(io,"insert into role_permission(school_id,role_id,permission) values (?,?,?),(?,?,?),(?,?,?)",
                school,AUTHOR_ROLE,CustomPageService.DRAFT,school,AUTHOR_ROLE,CustomPageService.PUBLISH,school,REVIEWER_ROLE,CustomPageService.PUBLISH);
        }
        for(String table:TABLES.split(",")){
            execute(io,"create policy custom_runtime_fixture_owner on "+table+" to current_user using (true) with check (true)");
            execute(io,"create policy custom_runtime_fixture_read on "+table+" for select to edu_app using (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)");
            execute(io,"create policy custom_runtime_fixture_append on "+table+" for insert to edu_app with check (school_id=nullif(current_setting('eduverse.school_id',true),'')::uuid)");
        }
        execute(io,"grant select,insert on "+TABLES+" to edu_app");
        execute(io,"grant execute on function valid_school_custom_page_key(text),valid_school_custom_page_document(jsonb) to edu_app");
    }
    private static void assertNoRuntimeAccess(Connection io)throws Exception{
        for(String table:TABLES.split(",")){
            assertThat(count(io,"select count(*) from pg_policy where polrelid=cast(? as regclass)",table)).isZero();
            for(String grant:List.of("SELECT","INSERT","UPDATE","DELETE","TRUNCATE"))
                assertThat(count(io,"select count(*) where has_table_privilege('edu_app',?,?)",table,grant)).isZero();
        }
        assertThat(count(io,"select count(*) from permission_catalog where permission like 'website.custom-pages.%'")).isZero();
        assertThat(count(io,"select count(*) from role_permission where permission like 'website.custom-pages.%'")).isZero();
    }
    private static CustomPagePublicationInput proof(CustomPagePublicationReview review){
        return new CustomPagePublicationInput(review.expectedPublicationRevision(),review.expectedDraftRevision());
    }
    private static CustomPageDraftInput input(String title,long expected){
        String json=document(title).replaceFirst("\\{","{\"expectedRevision\":"+expected+",");
        return CustomPageInput.draft("about",json.getBytes(java.nio.charset.StandardCharsets.UTF_8));
    }
    private static String document(String title){
        return "{\"schemaVersion\":1,\"title\":\""+title+"\",\"blocks\":[{\"kind\":\"TEXT\",\"heading\":\"About\",\"body\":\"Synthetic learning.\"},{\"kind\":\"SCHOOL_LINK\",\"heading\":\"Admissions\",\"target\":\"ADMISSIONS\"}]}";
    }
    private static String unsafe(){
        return "{\"schemaVersion\":1,\"title\":\"Unsafe synthetic\",\"blocks\":[{\"kind\":\"TEXT\",\"heading\":\"Heading\",\"body\":\"<script>bad</script>\"}]}";
    }
    private static void ownerDraft(Connection io,UUID school,String key,UUID id,String author,String doc)throws Exception{
        execute(io,"insert into school_custom_page_draft(school_id,page_key,revision,id,author_subject,document) values(?,?,1,?,?,cast(? as jsonb))",school,key,id,author,doc);
    }
    private static void ownerPublication(Connection io,UUID school,String key,UUID id,String author,String reviewer)throws Exception{
        execute(io,"insert into school_custom_page_publication(school_id,page_key,revision,id,change_kind,reviewed_draft_revision,reviewed_author_subject,reviewer_subject) values(?,?,1,?,'PUBLISH',1,?,?)",school,key,id,author,reviewer);
    }
    private static void role(Connection io,boolean app)throws Exception{execute(io,app?"set local role edu_app":"reset role");}
    @FunctionalInterface private interface Attempt{void run()throws Exception;}
    private static void expect(Connection io,int code,Attempt action)throws Exception{
        var save=io.setSavepoint();
        try{assertThat(assertThrows(ResponseStatusException.class,action::run).getStatusCode().value()).isEqualTo(code);}
        finally{io.rollback(save);io.releaseSavepoint(save);}
    }
    private static void await(Connection blocker,long pid,String marker)throws Exception{
        long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(15);
        while(count(blocker,"select count(*) from pg_stat_activity where ?=any(pg_blocking_pids(pid)) and wait_event_type='Lock' and query ilike ?",pid,"%"+marker+"%")==0){
            if(System.nanoTime()>=deadline)throw new AssertionError("No exact custom-page audit wait");
            Thread.sleep(25);execute(blocker,"select pg_stat_clear_snapshot()");
        }
    }
    private static Connection owner()throws Exception{return DriverManager.getConnection(System.getenv("EDU_DB_URL"),System.getenv("EDU_MIGRATION_USER"),System.getenv("EDU_MIGRATION_PASSWORD"));}
    private static long count(Connection io,String sql,Object...args)throws SQLException{
        try(var p=io.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);try(var r=p.executeQuery()){r.next();return r.getLong(1);}}
    }
    private static void execute(Connection io,String sql,Object...args)throws SQLException{
        try(var p=io.prepareStatement(sql)){for(int i=0;i<args.length;i++)p.setObject(i+1,args[i]);p.execute();}
    }
    private static UUID id(int n){return UUID.fromString("a131f002-8f27-4018-8000-%012d".formatted(n));}
}
