package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.lang.reflect.Proxy;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.ArrayDeque;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import java.util.function.Consumer;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.web.server.ResponseStatusException;

/** Synthetic stored-draft commands only; the statement fixture never writes to a database. */
final class FeeInvoiceIssueLineContractTest {
    private static UUID id(int value) { return new UUID(0,value); }
    private static final UUID SCHOOL=id(1), INVOICE=id(2), PLAN=id(3), STUDENT=id(4);
    private static final String ACTOR="synthetic-fee-issuer";
    private static final OffsetDateTime CREATED=OffsetDateTime.parse("2026-11-21T11:30:00Z");
    private static final FeeDraftSummary DRAFT=new FeeDraftSummary(INVOICE,PLAN,STUDENT,"FEE-SYNTH","INR","DRAFT",CREATED,0,null);
    private static final FeeDraftSummary ISSUED=new FeeDraftSummary(INVOICE,PLAN,STUDENT,"FEE-SYNTH","INR","ISSUED",CREATED,1,CREATED.plusDays(1));

    @Test void storedDraftWithoutAnyLinesCannotBeIssuedOrAudited() {
        var fixture=new Fixture();
        fixture.view(DRAFT,List.of());
        var response=assertThrows(ResponseStatusException.class,fixture::issue);
        assertEquals(HttpStatus.CONFLICT,response.getStatusCode());
        assertEquals("A fee invoice needs at least one line before issue",response.getReason());
        fixture.done();
    }

    @Test void ordinaryNonemptyDraftStillIssuesTheSameInvoiceAndLine() {
        var fixture=new Fixture();
        var lines=List.of(new FeeLine("Synthetic tuition",123L,LocalDate.of(2026,12,1)));
        fixture.view(DRAFT,lines);
        fixture.write("where school_id=:school and id=:id and state='DRAFT' and revision=:expected",
            bindings -> assertEquals(Map.of("school",SCHOOL,"id",INVOICE,"expected",0L),bindings));
        fixture.write("'fees.invoice.issued',:invoice,:student",bindings -> {
            assertInstanceOf(UUID.class,bindings.get("audit"));
            assertEquals(Map.of("audit",bindings.get("audit"),"school",SCHOOL,"actor",ACTOR,
                "invoice",INVOICE,"student",STUDENT),bindings);
        });
        fixture.view(ISSUED,lines);
        assertEquals(new FeeDraft(ISSUED,lines,123L),fixture.issue());
        fixture.done();
    }

    private record Step(String sql, Consumer<Map<String,Object>> verify, Class<?> projection, String mode, Object result) {}
    private static final class Fixture {
        final ArrayDeque<Step> steps=new ArrayDeque<>();
        final JdbcClient db=this::statement;
        final FeeInvoiceService service=new FeeInvoiceService(db,new SchoolService(db));

        Fixture() {
            require("fees.read");
            query("select set_config('eduverse.school_id', :school, true)",Map.of("school",SCHOOL.toString()),
                String.class,"single",SCHOOL.toString());
            require("fees.issue");
        }

        FeeDraft issue() { return service.issue(ACTOR,SCHOOL,INVOICE,0); }
        void done() { assertTrue(steps.isEmpty(),"expected exact invoice source operations not completed"); }
        void require(String permission) {
            query("m.school_id=:school and m.subject=:subject and m.active and rp.permission=:permission",
                Map.of("school",SCHOOL,"subject",ACTOR,"permission",permission,"ignoreAvailability",false),
                Boolean.class,"single",true);
        }
        void view(FeeDraftSummary header,List<FeeLine> lines) {
            query("from fee_invoice where school_id=:school and id=:id",Map.of("school",SCHOOL,"id",INVOICE),
                FeeDraftSummary.class,"optional",Optional.of(header));
            query("where school_id=:school and invoice_id=:id order by position",Map.of("school",SCHOOL,"id",INVOICE),
                FeeLine.class,"list",lines);
        }
        void query(String sql,Map<String,Object> binds,Class<?> projection,String mode,Object result) {
            steps.add(new Step(sql,bindings -> assertEquals(binds,bindings),projection,mode,result));
        }
        void write(String sql,Consumer<Map<String,Object>> verify) { steps.add(new Step(sql,verify,null,"update",1)); }

        JdbcClient.StatementSpec statement(String source) {
            var step=steps.pollFirst();
            assertNotNull(step,"unexpected query, financial mutation or audit");
            assertTrue(source.strip().replaceAll("\\s+"," ").contains(step.sql()),"unexpected operation or order");
            var bindings=new HashMap<String,Object>();
            var shape=JdbcClient.StatementSpec.class;
            return shape.cast(Proxy.newProxyInstance(shape.getClassLoader(),new Class<?>[]{shape},(self,method,args) ->
                switch(method.getName()) {
                    case "param" -> {
                        assertEquals(2,args.length);
                        assertTrue(!bindings.containsKey(args[0]));
                        bindings.put((String)args[0],args[1]);
                        yield self;
                    }
                    case "query" -> {
                        step.verify().accept(bindings);
                        assertEquals(step.projection(),args[0]);
                        var resultType=JdbcClient.MappedQuerySpec.class;
                        yield Proxy.newProxyInstance(resultType.getClassLoader(),new Class<?>[]{resultType},(r,terminal,unused) -> {
                            assertEquals(step.mode(),terminal.getName());
                            return step.result();
                        });
                    }
                    case "update" -> {
                        step.verify().accept(bindings);
                        assertEquals("update",step.mode());
                        yield step.result();
                    }
                    default -> throw new AssertionError("Unexpected JDBC method");
                }));
        }
    }
}
