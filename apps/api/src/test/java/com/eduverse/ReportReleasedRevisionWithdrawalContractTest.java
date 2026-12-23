package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.lang.reflect.Proxy;
import java.math.BigDecimal;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.web.server.ResponseStatusException;

/** Service/selection ordering and exact bound values, not a database or authorization simulation. */
final class ReportReleasedRevisionWithdrawalContractTest {
    private static UUID id(int n) { return new UUID(0, n); }
    private static final UUID SCHOOL = id(1), YEAR = id(2), TERM = id(3), STUDENT = id(4), CARD = id(5);
    private static final UUID FIRST_TEMPLATE = id(6), SECOND_TEMPLATE = id(7), EXAM = id(8), CLASS = id(9);
    private static final String PUBLISHER = "synthetic-report-publisher", GUARDIAN = "synthetic-exact-guardian";
    private static final String PUBLISH = "reports.cards.publish";
    private static final List<ReportTemplateSection> SECTIONS = List.of(
            new ReportTemplateSection("EXAM_RESULTS", "Exam results"),
            new ReportTemplateSection("ATTENDANCE_SUMMARY", "Attendance"));
    private static final BigDecimal MAXIMUM = new BigDecimal("100");
    private static final BigDecimal FIRST_POINTS = new BigDecimal("77.5");
    private static final List<DraftAttendance> FIRST_ATTENDANCE = List.of(new DraftAttendance("PRESENT", 1));
    private static final ReportCardDraft RELEASED = new ReportCardDraft(CARD, FIRST_TEMPLATE, 2, 1,
            new CardContent("Synthetic learner", "Retained class", "A", "Historical term", "Original capture",
                    SECTIONS, List.of(new DraftExamMark(EXAM, 4, "Original exam", "Subject", "SCORED",
                    FIRST_POINTS, MAXIMUM, null)), FIRST_ATTENDANCE, null, null));
    private static final ReportCardDraft REPLACEMENT = new ReportCardDraft(CARD, SECOND_TEMPLATE, 2, 2,
            new CardContent("Synthetic learner", "Retained class", "A", "Historical term", "New unreleased capture",
                    SECTIONS, List.of(new DraftExamMark(EXAM, 5, "Original exam", "Subject", "SCORED",
                    new BigDecimal("90"), MAXIMUM, null)), List.of(new DraftAttendance("PRESENT", 2)), null, null));
    private static final ReportReviewStatus PRIOR = new ReportReviewStatus(7, 2L, 1L);

    @Test void withdrawingAnUnreleasedRevisionLeavesTheOriginalCapturedFamilyProjection() {
        var fixture = new Fixture();
        fixture.beforeChange();
        var wrong = assertThrows(ResponseStatusException.class, () -> fixture.withdraw(2));
        assertEquals(HttpStatus.CONFLICT, wrong.getStatusCode());
        fixture.done(false);

        fixture.familyLookup(Optional.of(new CardReleaseIdentity(STUDENT, CARD, 2, 1)));
        fixture.snapshot(RELEASED);
        fixture.authorizedSources();
        // A newer draft revision is allowed when the same immutable release is still current.
        fixture.exactFamilyLookup(Optional.of(new CardReleaseIdentity(STUDENT, CARD, 3, 1)));
        var response = fixture.familyResponse();
        assertEquals(HttpStatus.OK, response.getStatusCode());
        assertEquals("no-store", response.getHeaders().getCacheControl());
        var family = response.getBody();
        assertEquals(new FamilyReportCard(1, "Synthetic learner", "Retained class", "A", "Historical term",
                "Original capture", SECTIONS, List.of(new FamilyExamMark("Original exam", "Subject", "SCORED",
                FIRST_POINTS, MAXIMUM, null)), FIRST_ATTENDANCE, null, null), family);
        fixture.done(true);
    }

    @Test void exactWithdrawalClearsOnlyReleasePointersAndKeepsTheNewerDraft() {
        var fixture = new Fixture();
        fixture.beforeChange();
        fixture.sql(List.of("insert into school_report_card_review", "on conflict do nothing"),
                Map.of("school", SCHOOL, "card", CARD), null, "update", 0);
        fixture.sql(List.of("set released_version=null,signal_version=null,review_revision=review_revision+1",
                        "where school_id=:school and card_id=:card"),
                Map.of("school", SCHOOL, "card", CARD), null, "update", 1);
        fixture.sql(List.of("insert into audit_event", "values(:audit,:school,:actor,:action,:card,:student)"),
                Map.of("school", SCHOOL, "actor", PUBLISHER, "action", "reports.cards.withdraw",
                        "card", CARD, "student", STUDENT), null, "audit", 1);
        var withdrawn = new ReportReviewStatus(8, 2L, null);
        fixture.review(withdrawn);
        fixture.sql(List.of("with active_member as materialized","effective_grants as materialized",
                        "exact_placement as materialized","rp.permission in (:permission,'academics.manage')",
                        "p.student_id=:student and p.class_id=:class","join active_member m",
                        "where a.subject=:actor"),
                Map.of("actor",PUBLISHER,"school",SCHOOL,"year",YEAR,"term",TERM,"student",STUDENT,"class",CLASS,"permission",PUBLISH),
                ReportChangeAuthority.class,"single",new ReportChangeAuthority(true,true,true));

        assertEquals(new ReviewedReportCard(withdrawn, REPLACEMENT), fixture.withdraw(1));
        fixture.done(false);

        // A no-longer-published projection resolves no pointer and reads neither snapshot nor source.
        fixture.familyLookup(Optional.empty());
        var absent = assertThrows(ResponseStatusException.class, fixture::family);
        assertEquals(HttpStatus.NOT_FOUND, absent.getStatusCode());
        fixture.done(true);
    }

    @Test void internalDeliveryKeepsExactIdentityAlongsideTheExistingPublicOriginalClassView() {
        var fixture=new Fixture();
        fixture.familyLookup(Optional.of(new CardReleaseIdentity(STUDENT,CARD,2,1)));
        fixture.snapshot(RELEASED);
        fixture.authorizedSources();
        var selected=fixture.service.releasedForDelivery(GUARDIAN,SCHOOL,YEAR,TERM,STUDENT);
        assertEquals(STUDENT,selected.studentId());
        assertEquals(CARD,selected.cardId());
        assertEquals(1,selected.card().version());
        assertEquals("Retained class",selected.card().classLabel());
        var visible=fixture.json.valueToTree(selected.card());
        assertFalse(visible.has("studentId"));
        assertFalse(visible.has("cardId"));
        assertTrue(fixture.steps.isEmpty());
        assertEquals(List.of("scope"),fixture.calls);
    }

    @Test void guardianDetailDiscardsThePreparedReportWhenFinalExactReadCannotResolveIt() {
        var later=List.of(Optional.<CardReleaseIdentity>empty(),
                Optional.of(new CardReleaseIdentity(STUDENT,CARD,2,2)),
                Optional.of(new CardReleaseIdentity(STUDENT,id(90),2,1)),
                Optional.of(new CardReleaseIdentity(id(91),CARD,2,1)));
        for(var result:later) {
            var fixture=new Fixture();
            fixture.familyLookup(Optional.of(new CardReleaseIdentity(STUDENT,CARD,2,1)));
            fixture.snapshot(RELEASED);
            fixture.authorizedSources();
            // Prescribed no-row, changed release, wrong card, and wrong child values exercise
            // the exact final bound predicate; there are no real records or concurrent writes.
            fixture.exactFamilyLookup(result);
            var refused=assertThrows(ResponseStatusException.class,fixture::familyResponse);
            assertEquals(HttpStatus.NOT_FOUND,refused.getStatusCode());
            assertTrue(refused.getReason()==null || refused.getReason().isBlank());
            assertEquals("no-store",fixture.http.getHeader(HttpHeaders.CACHE_CONTROL));
            assertTrue(fixture.steps.isEmpty());
            assertEquals(List.of("scope"),fixture.calls);
        }
    }

    @Test void originalCardWithoutAnExactMatchingExamSourceIsNotDelivered() {
        var fixture=new Fixture();
        fixture.familyLookup(Optional.of(new CardReleaseIdentity(STUDENT,CARD,2,1)));
        fixture.snapshot(RELEASED);
        fixture.authorizedSources(0);
        // The fixture supplies no same-year/term/class row from the exact predicate, not a DB case.
        assertEquals(HttpStatus.NOT_FOUND,assertThrows(ResponseStatusException.class,fixture::family).getStatusCode());
        assertTrue(fixture.steps.isEmpty());
        assertEquals(List.of("scope"),fixture.calls);
    }

    private static final class Fixture {
        record Step(List<String> pins, Map<String, Object> binds, Class<?> type, String mode, Object answer) {}
        final ArrayDeque<Step> steps = new ArrayDeque<>();
        final List<String> calls = new ArrayList<>();
        final ObjectMapper json = new ObjectMapper();
        final MockHttpServletResponse http = new MockHttpServletResponse();
        final JdbcClient db = this::statement;
        final ReportCardReleaseService service;

        Fixture() {
            var schools = new SchoolService(db) {
                @Override void scope(UUID school) {
                    assertEquals(SCHOOL, school);
                    calls.add("scope");
                }
                @Override void require(String subject, UUID school, String permission) {
                    assertEquals(List.of(PUBLISHER, SCHOOL, PUBLISH), List.of(subject, school, permission));
                    calls.add("publisher");
                }
            };
            var drafts = new ReportCardDraftService(db, schools, null, null, json) {
                @Override ReportCardScope scope(String actor, UUID school, UUID year, UUID term, UUID student, String permission) {
                    assertEquals(List.of(PUBLISHER, SCHOOL, YEAR, TERM, STUDENT, PUBLISH),
                            List.of(actor, school, year, term, student, permission));
                    calls.add("authorized exact staff projection");
                    return new ReportCardScope(CLASS,"Retained class","A","Synthetic learner","Historical term",
                            java.time.LocalDate.parse("2025-01-01"),java.time.LocalDate.parse("2025-12-31"));
                }
            };
            service = new ReportCardReleaseService(db, schools, drafts, new ReportCardAvailabilityService(db, schools) {
                @Override Long captureFirstRelease(UUID school, UUID card, UUID student, long version) {
                    throw new AssertionError("No first-release reservation on withdrawal or a read");
                }
            });
        }

        ReviewedReportCard withdraw(long version) {
            return service.change(PUBLISHER, SCHOOL, YEAR, TERM, STUDENT, new ReviewReportCard("WITHDRAW", 7L, version));
        }
        FamilyReportCard family() { return service.released(GUARDIAN, SCHOOL, YEAR, TERM, STUDENT); }
        ResponseEntity<FamilyReportCard> familyResponse() {
            var jwt=Jwt.withTokenValue("synthetic-not-a-credential").header("alg","none").subject(GUARDIAN).build();
            return new ReportCardReleases(service).child(jwt,SCHOOL,YEAR,TERM,STUDENT,http);
        }

        void beforeChange() {
            sql(List.of("select id,revision from school_report_card", "and year_id=:year and term_id=:term and student_id=:student",
                            "for update"), Map.of("school", SCHOOL, "year", YEAR, "term", TERM, "student", STUDENT),
                    ReportCardIdentity.class, "optional", Optional.of(new ReportCardIdentity(CARD, 2)));
            review(PRIOR);
            snapshot(REPLACEMENT);
        }

        void review(ReportReviewStatus state) {
            sql(List.of("from school_report_card_review where school_id=:school and card_id=:card"),
                    Map.of("school", SCHOOL, "card", CARD), ReportReviewStatus.class, "optional", Optional.of(state));
        }

        void snapshot(ReportCardDraft snapshot) {
            sql(List.of("snapshot::text as content from school_report_card_revision",
                            "where school_id=:school and card_id=:card and version=:version"),
                    Map.of("school", SCHOOL, "card", CARD, "version", snapshot.version()), null, "map", snapshot);
        }

        void familyLookup(Optional<CardReleaseIdentity> selected) {
            sql(List.of("r.released_version is not null", "c.school_id=:school and c.year_id=:year and c.term_id=:term",
                            "c.student_id=:child", "guardian_relationship a", "a.subject=:actor and a.revoked_at is null"),
                    Map.of("school", SCHOOL, "year", YEAR, "term", TERM, "child", STUDENT, "actor", GUARDIAN),
                    CardReleaseIdentity.class, "optional", selected);
        }

        void exactFamilyLookup(Optional<CardReleaseIdentity> candidate) {
            var selected=candidate.filter(row->STUDENT.equals(row.studentId()) && CARD.equals(row.id())
                    && row.releasedVersion()==1);
            sql(List.of("join school s on s.id=c.school_id and s.active",
                            "m.school_id=c.school_id and m.subject=:actor and m.active",
                            "r.school_id=c.school_id and r.card_id=c.id and r.released_version is not null",
                            "c.school_id=:school and c.year_id=:year and c.term_id=:term",
                            "c.student_id=:child and exists(select 1 from guardian_relationship a",
                            "a.school_id=c.school_id and a.student_id=c.student_id and a.subject=:actor and a.revoked_at is null",
                            "c.id=:expectedCard and r.released_version=:expectedVersion"),
                    Map.of("school", SCHOOL, "year", YEAR, "term", TERM, "child", STUDENT, "actor", GUARDIAN,
                            "expectedCard", CARD, "expectedVersion", 1L), CardReleaseIdentity.class, "optional", selected);
        }

        void authorizedSources() { authorizedSources(1); }

        void authorizedSources(long expectedMatches) {
            for (String module : List.of("attendance", "exams")) {
                sql(List.of("as module_lock"), Map.of("key", "eduverse:school-module:" + SCHOOL + ":" + module),
                        Integer.class, "single", 1);
                sql(List.of("from school_module_catalog"), Map.of("school", SCHOOL, "module", module),
                        Boolean.class, "single", true);
            }
            sql(List.of("delivery.mark_version=selected.\"markVersion\"", "delivery.withdrawn_at is null",
                            "revision.version=:version", "e.state='PUBLISHED'",
                            "card.school_id=revision.school_id and card.id=revision.card_id",
                            "m.student_id=card.student_id", "card.student_id=:student",
                            "e.year_id=card.year_id and e.term_id=card.term_id and e.class_id=card.class_id"),
                    Map.of("school", SCHOOL, "card", CARD, "student", STUDENT, "version", 1L, "requireLatest", false),
                    Long.class, "single", expectedMatches);
        }

        void sql(List<String> pins, Map<String, Object> binds, Class<?> type, String mode, Object answer) {
            steps.add(new Step(pins, binds, type, mode, answer));
        }

        JdbcClient.StatementSpec statement(String source) {
            var step = steps.pollFirst();
            assertNotNull(step, "unexpected source query, write or audit");
            var sql = source.strip().replaceAll("\\s+", " ");
            assertTrue(step.pins().stream().allMatch(sql::contains), "unexpected report JDBC statement for " + step.mode());
            if (step.pins().contains("delivery.withdrawn_at is null")) assertFalse(sql.contains("for share of"));
            if (step.pins().stream().anyMatch(pin -> pin.startsWith("set released_version=null")))
                assertFalse(sql.contains("approved_version="));

            var bound = new HashMap<String, Object>();
            Class<JdbcClient.StatementSpec> type = JdbcClient.StatementSpec.class;
            return type.cast(Proxy.newProxyInstance(type.getClassLoader(), new Class<?>[]{type},
                    (proxy, method, args) -> switch (method.getName()) {
                        case "param" -> {
                            assertEquals(2, args.length);
                            assertFalse(bound.containsKey((String) args[0]));
                            bound.put((String) args[0], args[1]);
                            yield proxy;
                        }
                        case "query" -> {
                            assertEquals(step.binds(), bound);
                            yield result(step, args[0]);
                        }
                        case "update" -> {
                            if (step.mode().equals("audit")) assertTrue(bound.remove("audit") instanceof UUID);
                            else assertEquals("update", step.mode());
                            assertEquals(step.binds(), bound);
                            yield step.answer();
                        }
                        default -> throw new AssertionError("Unexpected statement method");
                    }));
        }

        private Object result(Step step, Object projection) throws JsonProcessingException, SQLException {
            final boolean map = "map".equals(step.mode());
            final Object answer;
            if (map) {
                assertTrue(projection instanceof RowMapper<?>);
                var snap = (ReportCardDraft) step.answer();
                var jsonContent = json.writeValueAsString(snap.content());
                var row = (ResultSet) Proxy.newProxyInstance(ResultSet.class.getClassLoader(), new Class<?>[]{ResultSet.class},
                        (proxy, method, args) -> {
                            return switch (method.getName() + ":" + args[0]) {
                                case "getObject:template_id" -> snap.templateId();
                                case "getLong:version" -> snap.version();
                                case "getString:content" -> jsonContent;
                                default -> throw new AssertionError("Unexpected immutable snapshot column");
                            };
                        });
                answer = Optional.of(((RowMapper<?>) projection).mapRow(row, 0));
            } else {
                assertEquals(step.type(), projection);
                answer = step.answer();
            }
            Class<JdbcClient.MappedQuerySpec> type = JdbcClient.MappedQuerySpec.class;
            return Proxy.newProxyInstance(type.getClassLoader(), new Class<?>[]{type}, (proxy, method, args) -> {
                assertEquals(map ? "optional" : step.mode(), method.getName());
                return answer;
            });
        }

        void done(boolean includesFamilyRead) {
            assertTrue(steps.isEmpty(), "missing expected report steps");
            assertEquals(includesFamilyRead ? List.of("authorized exact staff projection", "publisher", "scope")
                    : List.of("authorized exact staff projection", "publisher"), calls);
        }
    }
}
