package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.io.IOException;
import java.lang.reflect.InvocationHandler;
import java.lang.reflect.Proxy;
import java.sql.ResultSet;
import java.time.LocalDate;
import java.util.ArrayDeque;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.postgresql.core.Encoding;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.web.server.ResponseStatusException;

/** Synthetic snapshots and sequenced JDBC; never publishes or uses a database. */
final class ReportDraftNoteLineageContractTest {
    private static UUID id(int value) { return new UUID(0, value); }
    private static final UUID SCHOOL=id(1), YEAR=id(2), TERM=id(3), STUDENT=id(4), CLASS=id(5),
        CARD=id(6), PRIOR_TEMPLATE=id(7), NEXT_TEMPLATE=id(8);
    private static final String ACTOR="synthetic-class-teacher", PRINCIPAL="Prior principal note\nKeep this exact.";
    private static final LocalDate START=LocalDate.of(2026, 9, 1), END=LocalDate.of(2026, 11, 27);
    private static final ReportTemplateSection TEACHER=new ReportTemplateSection("TEACHER_REMARKS", "Teacher"),
        PRINCIPAL_SECTION=new ReportTemplateSection("PRINCIPAL_REMARKS", "Principal");
    private static final ObjectMapper JSON=new ObjectMapper();
    private static final String TEACHER_NOTE="Reviewed / अच्छा काम \uD83D\uDE42\nKeep practising.";

    @Test void teacherOnlyRevisionPreservesTheExactPriorPrincipalNoteInTheNewSnapshot() {
        var fixture=new Fixture(List.of(TEACHER, PRINCIPAL_SECTION));
        var expected=new CardContent("Learner", "Class", "A", "Term", "Next template", fixture.sections,
            List.of(), List.of(), TEACHER_NOTE, PRINCIPAL);
        fixture.write("insert into school_report_card_revision", bindings -> {
            var json=(String) bindings.get("snapshot");
            assertEquals(json, storedUtf8(json), "the bound JSON stays exact through JDBC UTF-8");
            assertEquals(JSON.valueToTree(expected), JSON.readTree(json));
            assertEquals(Map.of("school", SCHOOL, "card", CARD, "version", 2L, "template", NEXT_TEMPLATE, "snapshot", json),
                bindings);
        });
        fixture.write("update school_report_card set revision=:version", bindings ->
            assertEquals(Map.of("school", SCHOOL, "card", CARD, "version", 2L), bindings));
        fixture.write("'reports.cards.draft-version-created'", bindings -> {
            assertInstanceOf(UUID.class, bindings.get("audit"));
            assertEquals(Map.of("audit", bindings.get("audit"), "school", SCHOOL, "actor", ACTOR,
                "card", CARD, "student", STUDENT), bindings);
        });
        fixture.steps.add(new Step("and year_id=:year and term_id=:term and student_id=:student",
            bindings -> assertEquals(Map.of("school", SCHOOL, "year", YEAR, "term", TERM, "student", STUDENT), bindings),
            ReportCardIdentity.class, "optional", Optional.of(new ReportCardIdentity(CARD, 2))));
        fixture.steps.add(new Step("where school_id=:school and card_id=:card and version=:version",
            bindings -> assertEquals(Map.of("school", SCHOOL, "card", CARD, "version", 2L), bindings),
            RowMapper.class, "optional", expected));
        assertEquals(new ReportCardDraft(CARD, NEXT_TEMPLATE, 2, 2, expected), fixture.draft());
        fixture.done();
    }

    @Test void teacherCannotOmitAnExistingPrincipalNoteBySelectingAnotherTemplate() {
        var fixture=new Fixture(List.of(TEACHER));
        assertEquals(HttpStatus.FORBIDDEN, assertThrows(ResponseStatusException.class, fixture::draft).getStatusCode());
        fixture.done();
    }

    @Test void malformedTeacherOrPrincipalRemarkIsRejectedBeforeSourceOrRevisionWrites() throws IOException {
        for (char orphan : new char[]{(char)0xd83d, (char)0xde42}) {
            String note="Ordinary note " + orphan + " with a damaged character";
            assertNotEquals(note, JSON.readValue(storedUtf8(JSON.writeValueAsString(note)),String.class),
                "the original note does not survive the exact snapshot encoding path");
            for (boolean principal : List.of(false, true)) {
                var fixture=new Fixture(List.of(TEACHER, PRINCIPAL_SECTION), false);
                var malformed=new NewReportCardDraft(NEXT_TEMPLATE, 1L, principal?TEACHER_NOTE:note, principal?note:null);
                assertEquals(HttpStatus.BAD_REQUEST,
                    assertThrows(ResponseStatusException.class, ()->fixture.draft(malformed)).getStatusCode());
                assertEquals(0,fixture.approveDecisions);
                assertTrue(fixture.steps.isEmpty());
            }
        }
    }

    private static String storedUtf8(String json) throws IOException {
        var encoding=Encoding.getDatabaseEncoding("UTF8");
        return encoding.decode(encoding.encode(json));
    }

    @FunctionalInterface
    private interface CheckedBindings { void check(Map<String,Object> values) throws Exception; }
    private record Step(String sql, CheckedBindings verify, Object projection, String mode, Object value) {}

    private static final class Fixture {
        final List<ReportTemplateSection> sections;
        final ArrayDeque<Step> steps=new ArrayDeque<>();
        final JdbcClient db=this::statement;
        final ReportCardDraftService service;
        int approveDecisions;

        Fixture(List<ReportTemplateSection> sections) { this(sections, true); }

        Fixture(List<ReportTemplateSection> sections, boolean expectCapturedRevision) {
            this.sections=sections;
            var schools=new SchoolService(db) {
                @Override boolean hasPermission(String actor, UUID school, String permission) {
                    assertEquals(List.of(ACTOR, SCHOOL, "reports.cards.approve"), List.of(actor, school, permission));
                    approveDecisions++;
                    return false;
                }
            };
            var templates=new ReportCardTemplateService(db, schools) {
                @Override ReportTemplate get(String actor, UUID school, UUID template) {
                    assertEquals(List.of(ACTOR, SCHOOL, NEXT_TEMPLATE), List.of(actor, school, template));
                    return new ReportTemplate(template, "report", "Next template", 2, sections);
                }
            };
            service=new ReportCardDraftService(db, schools, null, templates, JSON) {
                @Override ReportDraftBasis draftScope(String actor,UUID school,UUID year,UUID term,UUID student) {
                    assertEquals(List.of(ACTOR,SCHOOL,YEAR,TERM,STUDENT),List.of(actor,school,year,term,student));
                    return new ReportDraftBasis(new ReportCardScope(CLASS,"Class","A","Learner","Term",START,END),false);
                }
                @Override ReportDraftAuthority reproveDraft(String actor,UUID school,UUID year,UUID term,UUID student,
                        ReportDraftBasis basis,boolean needsApprove) {
                    assertEquals(List.of(ACTOR,SCHOOL,YEAR,TERM,STUDENT),List.of(actor,school,year,term,student));
                    assertFalse(needsApprove);
                    assertFalse(basis.approve());
                    return new ReportDraftAuthority(true,false,false,true,false,false);
                }
            };
            if (!expectCapturedRevision) return;
            steps.add(new Step("statement_timestamp() as source_captured_at", bindings -> {
                assertInstanceOf(UUID.class, bindings.get("salt"));
                assertEquals(Map.ofEntries(Map.entry("school",SCHOOL), Map.entry("year",YEAR), Map.entry("term",TERM),
                    Map.entry("student",STUDENT), Map.entry("class",CLASS), Map.entry("start",START), Map.entry("end",END),
                    Map.entry("salt", bindings.get("salt")), Map.entry("exams",false), Map.entry("attendance",false),
                    Map.entry("evidence",false)), bindings);
            }, StoredReportInput.class, "single", new StoredReportInput("{\"exams\":[],\"attendance\":[]}", null, null)));
            steps.add(new Step("and year_id=:year and term_id=:term and student_id=:student for update",
                bindings -> assertEquals(Map.of("school", SCHOOL, "year", YEAR, "term", TERM, "student", STUDENT), bindings),
                ReportCardIdentity.class, "optional", Optional.of(new ReportCardIdentity(CARD, 1))));
            steps.add(new Step("where school_id=:school and card_id=:card and version=:version",
                bindings -> assertEquals(Map.of("school", SCHOOL, "card", CARD, "version", 1L), bindings), RowMapper.class,
                "optional", new CardContent("Learner","Class","A","Term","Prior template",List.of(TEACHER, PRINCIPAL_SECTION),
                    List.of(),List.of(),"Prior teacher note",PRINCIPAL)));
        }

        ReportCardDraft draft() {
            return draft(new NewReportCardDraft(NEXT_TEMPLATE, 1L, TEACHER_NOTE, null));
        }
        ReportCardDraft draft(NewReportCardDraft input) { return service.draft(ACTOR, SCHOOL, YEAR, TERM, STUDENT, input); }
        void write(String sql, CheckedBindings verify) { steps.add(new Step(sql, verify, null, "update", 1)); }
        void done() {
            assertEquals(0, approveDecisions);
            assertTrue(steps.isEmpty(), "expected report operations not completed");
        }

        JdbcClient.StatementSpec statement(String sql) {
            var step=steps.pollFirst();
            assertNotNull(step, "unexpected report query or write");
            var normalized=sql.strip().replaceAll("\\s+", " ");
            assertTrue(normalized.contains(step.sql()), step.sql());
            if (step.projection()==StoredReportInput.class) {
                assertTrue(normalized.contains("order by e.exam_on,e.starts_minute,e.id limit 101"),
                    "exam selection cap must retain the same deterministic tie-breaker");
                assertTrue(normalized.contains("jsonb_agg(to_jsonb(released)-array['sort_exam_on','sort_start_minute'] "
                    + "order by sort_exam_on,sort_start_minute,\"examId\")"),
                    "ordered exam snapshot must not serialize internal sort keys");
                assertTrue(normalized.contains("jsonb_agg(to_jsonb(counted) order by status)"),
                    "attendance snapshot must aggregate in explicit status order");
            }
            var values=new HashMap<String,Object>();
            return proxy(JdbcClient.StatementSpec.class, (self, method, args) -> switch (method.getName()) {
                case "param" -> {
                    assertEquals(2,args.length);
                    assertFalse(values.containsKey((String)args[0]));
                    values.put((String)args[0], args[1]);
                    yield self;
                }
                case "query" -> {
                    assertFalse(step.mode().equals("update"));
                    step.verify().check(values);
                    var requested=args[0];
                    Object answer=step.value();
                    if (requested instanceof RowMapper<?> mapper) {
                        assertEquals(RowMapper.class, step.projection());
                        String content=JSON.writeValueAsString(step.value());
                        var row=proxy(ResultSet.class, (r, col, arg) -> switch (col.getName()) {
                            case "getObject" -> { assertEquals(List.of("template_id", UUID.class), List.of(arg)); yield values.get("version").equals(2L)?NEXT_TEMPLATE:PRIOR_TEMPLATE; }
                            case "getLong" -> { assertEquals("version",arg[0]); yield values.get("version"); }
                            case "getString" -> { assertEquals("content",arg[0]); yield content; }
                            default -> throw new AssertionError("Unexpected snapshot row method");
                        });
                        answer=Optional.of(mapper.mapRow(row, 0));
                    } else assertEquals(step.projection(), requested);
                    var result=answer;
                    yield proxy(JdbcClient.MappedQuerySpec.class, (r, terminal, unused) -> {
                        assertEquals(step.mode(), terminal.getName());
                        return result;
                    });
                }
                case "update" -> {
                    assertEquals("update", step.mode());
                    step.verify().check(values);
                    yield step.value();
                }
                default -> throw new AssertionError("Unexpected statement method");
            });
        }
    }

    private static <T> T proxy(Class<T> type, InvocationHandler methods) {
        return type.cast(Proxy.newProxyInstance(type.getClassLoader(), new Class<?>[]{type}, methods));
    }
}
