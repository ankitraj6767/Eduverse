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
    private static final UUID SCHOOL=id(1), INVOICE=id(2), PLAN=id(3), STUDENT=id(4), YEAR=id(5), CLASS=id(6);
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

    @Test void exactDraftReplayRequiresCurrentReadAndIssueButDoesNotWriteAgain() {
        var fixture=new Fixture();
        fixture.draftLock();
        fixture.require("fees.read");
        fixture.require("fees.issue");
        fixture.existing(Optional.of(INVOICE));
        var lines=List.of(new FeeLine("Synthetic tuition",123L,LocalDate.of(2026,12,1)));
        fixture.view(DRAFT,lines);
        assertEquals(new FeeDraft(DRAFT,lines,123L),fixture.draft());
        fixture.done();
    }

    @Test void draftAdvisoryBoundaryDoesNotContinueWithoutCurrentReadAndIssue() {
        for (boolean read : List.of(false,true)) {
            var fixture=new Fixture();
            fixture.draftLock();
            fixture.require("fees.read",read);
            if(read) fixture.require("fees.issue",false);
            assertEquals(HttpStatus.FORBIDDEN,assertThrows(ResponseStatusException.class,fixture::draft).getStatusCode());
            fixture.done();
        }
    }

    @Test void lockedPlanReadStillRequiresCurrentIssueBeforePlanDecisionOrWrite() {
        for (boolean planExists : List.of(false,true)) {
            var fixture=new Fixture();
            fixture.draftLock();
            fixture.require("fees.read");
            fixture.require("fees.issue");
            fixture.existing(Optional.empty());
            fixture.plan(planExists);
            fixture.require("fees.read");
            fixture.require("fees.issue",false);
            assertEquals(HttpStatus.FORBIDDEN,assertThrows(ResponseStatusException.class,fixture::draft).getStatusCode());
            fixture.done();
        }
    }

    @Test void validRetainedPlanWithDifferentRevisionStillReturnsConflict() {
        var fixture=new Fixture();
        fixture.draftLock();
        fixture.require("fees.read");
        fixture.require("fees.issue");
        fixture.existing(Optional.empty());
        fixture.plan(true);
        fixture.require("fees.read");
        fixture.require("fees.issue");
        assertEquals(HttpStatus.CONFLICT,assertThrows(ResponseStatusException.class,fixture::draft).getStatusCode());
        fixture.done();
    }

    @Test void freshCurrentPlanUsesExactOriginalPlacementAndCopiesLinesOnce() {
        var fixture=new Fixture();
        fixture.draftLock();
        fixture.require("fees.read");
        fixture.require("fees.issue");
        fixture.existing(Optional.empty());
        fixture.plan(true);
        fixture.require("fees.read");
        fixture.require("fees.issue");
        fixture.query("where school_id=:school and year_id=:year and student_id=:student and class_id=:class)",
            Map.of("school",SCHOOL,"year",YEAR,"student",STUDENT,"class",CLASS),Boolean.class,"single",true);
        var created=new java.util.concurrent.atomic.AtomicReference<UUID>();
        var reference=new java.util.concurrent.atomic.AtomicReference<String>();
        var lines=List.of(new FeeLine("Synthetic tuition",123L,LocalDate.of(2026,12,1)));
        fixture.write("insert into fee_invoice(school_id,id,plan_id,student_id,reference,currency)", bindings -> {
            var id=assertInstanceOf(UUID.class,bindings.get("id"));
            var ref=assertInstanceOf(String.class,bindings.get("ref"));
            assertEquals(Map.of("school",SCHOOL,"id",id,"plan",PLAN,"student",STUDENT,"ref",ref,"currency","INR"),bindings);
            created.set(id);
            reference.set(ref);
        });
        fixture.write("where school_id=:school and plan_id=:plan",bindings ->
            assertEquals(Map.of("school",SCHOOL,"plan",PLAN,"id",created.get()),bindings));
        fixture.write("'fees.invoice.drafted',:id,:student",bindings -> {
            var audit=assertInstanceOf(UUID.class,bindings.get("audit"));
            assertEquals(Map.of("school",SCHOOL,"id",created.get(),"actor",ACTOR,"student",STUDENT,"audit",audit),bindings);
            fixture.view(new FeeDraftSummary(created.get(),PLAN,STUDENT,reference.get(),"INR","DRAFT",CREATED,0,null),lines);
        });
        var result=fixture.service.draft(ACTOR,SCHOOL,PLAN,STUDENT,1L);
        assertEquals(created.get(),result.invoice().id());
        assertEquals(lines,result.lines());
        assertEquals(123L,result.totalMinor());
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
        FeeDraft draft() { return service.draft(ACTOR,SCHOOL,PLAN,STUDENT,0); }
        void draftLock() {
            query("as draft_lock",Map.of("key","eduverse:fee-invoice:"+SCHOOL+":"+PLAN+":"+STUDENT),
                Integer.class,"single",1);
        }
        void existing(Optional<UUID> invoice) {
            query("where school_id=:school and plan_id=:plan and student_id=:student",
                Map.of("school",SCHOOL,"plan",PLAN,"student",STUDENT),UUID.class,"optional",invoice);
        }
        void plan(boolean exists) {
            query("where school_id=:school and id=:plan for share",Map.of("school",SCHOOL,"plan",PLAN),
                BillablePlan.class,"optional",exists?Optional.of(new BillablePlan(YEAR,CLASS,"INR",true,1)):Optional.empty());
        }
        void done() { assertTrue(steps.isEmpty(),"expected exact invoice source operations not completed"); }
        void require(String permission) { require(permission,true); }
        void require(String permission,boolean allowed) {
            query("m.school_id=:school and m.subject=:subject and m.active and rp.permission=:permission",
                Map.of("school",SCHOOL,"subject",ACTOR,"permission",permission,"ignoreAvailability",false),
                Boolean.class,"single",allowed);
        }
        void view(FeeDraftSummary header,List<FeeLine> lines) {
            query("from fee_invoice where school_id=:school and id=:id",Map.of("school",SCHOOL,"id",header.id()),
                FeeDraftSummary.class,"optional",Optional.of(header));
            query("where school_id=:school and invoice_id=:id order by position",Map.of("school",SCHOOL,"id",header.id()),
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
