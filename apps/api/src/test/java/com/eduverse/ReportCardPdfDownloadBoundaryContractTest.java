package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;

import java.nio.charset.StandardCharsets;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.core.MethodParameter;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;
import org.springframework.web.bind.support.WebDataBinderFactory;
import org.springframework.web.context.request.NativeWebRequest;
import org.springframework.web.method.support.HandlerMethodArgumentResolver;
import org.springframework.web.method.support.ModelAndViewContainer;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.server.ResponseStatusException;

/** Pure download-controller contract; the principal and report authorization lookup are synthetic fixtures. */
final class ReportCardPdfDownloadBoundaryContractTest {
    private static final UUID SCHOOL = new UUID(0, 1), YEAR = new UUID(0, 2), TERM = new UUID(0, 3), CHILD = new UUID(0, 4);
    private static final UUID STUDENT_ID=new UUID(0,5), CARD=new UUID(0,6);
    private static final String LEARNER = "synthetic-learner", GUARDIAN = "synthetic-guardian";
    private static final String PRIVATE_LABEL = "Synthetic private report label";
    private static final FamilyReportCard REPORT = syntheticReport(1);

    @Test void differentRequestedVersionIsNotRendered() {
        var events = new ArrayList<String>();
        var renderer = new ReportCardPdf("") {
            @Override byte[] render(FamilyReportCard card) {
                throw new AssertionError("An unavailable requested version cannot reach the renderer");
            }
        };
        var route = new ReportCardPdfDownloads(reports(events, new Read(GUARDIAN, SCHOOL, YEAR, TERM, CHILD), REPORT), renderer);

        var refusal = assertThrows(ResponseStatusException.class,
                () -> route.child(principal(GUARDIAN), SCHOOL, YEAR, TERM, CHILD, 2, new MockHttpServletRequest()));
        assertEquals(HttpStatus.NOT_FOUND, refusal.getStatusCode());
        assertFalse(refusal.getHeaders().containsKey(HttpHeaders.CONTENT_DISPOSITION));
        assertEquals(List.of("resolved exact report"), events);
    }

    @Test void rendererUnavailableForExactRequestReturnsNoAttachmentOrPostrenderLookup() {
        var events = new ArrayList<String>();
        // The real renderer fails closed when it has not been configured.
        var route = new ReportCardPdfDownloads(reports(events, new Read(LEARNER, SCHOOL, YEAR, TERM, null), REPORT),
                new ReportCardPdf(""));

        var unavailable = assertThrows(ResponseStatusException.class,
                () -> route.own(principal(LEARNER), SCHOOL, YEAR, TERM, 1));
        assertEquals(HttpStatus.SERVICE_UNAVAILABLE, unavailable.getStatusCode());
        assertFalse(unavailable.getHeaders().containsKey(HttpHeaders.CONTENT_DISPOSITION));
        assertFalse(unavailable.getMessage().contains(PRIVATE_LABEL));
        assertEquals(List.of("resolved exact report"), events);
    }

    @Test void exactRenderedResultIsReturnedAsPrivateAttachmentOnlyAfterSameScopeIsCheckedAgain() {
        var events = new ArrayList<String>();
        // A byte sentinel tests composition at the renderer boundary, not PDF conformance.
        byte[] rendered = "synthetic-render-result".getBytes(StandardCharsets.UTF_8);
        var renderer = new ReportCardPdf("") {
            @Override byte[] render(FamilyReportCard card) {
                assertSame(REPORT, card);
                events.add("rendered exact report");
                return rendered;
            }
        };
        var route = new ReportCardPdfDownloads(reports(events, new Read(GUARDIAN, SCHOOL, YEAR, TERM, CHILD), REPORT, syntheticReport(1)), renderer);

        var result = route.child(principal(GUARDIAN), SCHOOL, YEAR, TERM, CHILD, 1, new MockHttpServletRequest());
        assertEquals(List.of("resolved exact report", "rendered exact report", "resolved exact report"), events);
        assertEquals(HttpStatus.OK, result.getStatusCode());
        assertEquals(MediaType.APPLICATION_PDF, result.getHeaders().getContentType());
        assertEquals("no-store", result.getHeaders().getCacheControl());
        assertEquals("attachment", result.getHeaders().getContentDisposition().getType());
        assertEquals("Eduverse-Report-Card.pdf", result.getHeaders().getContentDisposition().getFilename());
        assertEquals("nosniff", result.getHeaders().getFirst("X-Content-Type-Options"));
        assertArrayEquals(rendered, result.getBody());
        assertFalse(result.getHeaders().containsKey("X-Eduverse-Report-Selection"));
    }

    @Test void postrenderLookupThatDoesNotMatchDiscardsTheHeldResult() {
        var events = new ArrayList<String>();
        var renderer = new ReportCardPdf("") {
            @Override byte[] render(FamilyReportCard card) {
                assertSame(REPORT, card);
                events.add("rendered exact report");
                return "synthetic-render-result".getBytes(StandardCharsets.UTF_8);
            }
        };
        // Two prescribed authorization projections, not a release mutation or a concurrent scenario.
        var route = new ReportCardPdfDownloads(reports(events, new Read(GUARDIAN, SCHOOL, YEAR, TERM, CHILD),
                REPORT, syntheticReport(2)), renderer);

        var refusal = assertThrows(ResponseStatusException.class,
                () -> route.child(principal(GUARDIAN), SCHOOL, YEAR, TERM, CHILD, 1, new MockHttpServletRequest()));
        assertEquals(HttpStatus.NOT_FOUND, refusal.getStatusCode());
        assertFalse(refusal.getHeaders().containsKey(HttpHeaders.CONTENT_DISPOSITION));
        assertEquals(List.of("resolved exact report", "rendered exact report", "resolved exact report"), events);
    }

    @Test void equalRevisionNumberWithDifferentAuthorizedProjectionDoesNotApproveHeldRendering() {
        var events = new ArrayList<String>();
        var renderer = new ReportCardPdf("") {
            @Override byte[] render(FamilyReportCard card) {
                assertSame(REPORT, card);
                events.add("rendered exact report");
                return "synthetic-render-result".getBytes(StandardCharsets.UTF_8);
            }
        };
        // Prescribed immutable comparison values only; there is no relinking, service or concurrency.
        var scope = new Read(LEARNER, SCHOOL, YEAR, TERM, null);
        var route = new ReportCardPdfDownloads(reports(events, scope, REPORT,
            syntheticReport(1, "Another synthetic template label")), renderer);

        var refusal = assertThrows(ResponseStatusException.class,
                () -> route.own(principal(LEARNER), SCHOOL, YEAR, TERM, 1));
        assertEquals(HttpStatus.NOT_FOUND, refusal.getStatusCode());
        assertFalse(refusal.getHeaders().containsKey(HttpHeaders.CONTENT_DISPOSITION));
        assertEquals(List.of("resolved exact report", "rendered exact report", "resolved exact report"), events);
    }

    @Test void aDifferentExactIdentityCannotApproveThePdfEvenWithIdenticalVisibleContent() {
        var scope=new Read(LEARNER,SCHOOL,YEAR,TERM,null);
        var original=new ReportCardReleaseService.DeliveryProjection(STUDENT_ID,CARD,REPORT);
        // Pure held-result comparison; neither identity nor report is written or changed during the test.
        var independentValues=List.of(new ReportCardReleaseService.DeliveryProjection(new UUID(0,7),CARD,REPORT),
            new ReportCardReleaseService.DeliveryProjection(STUDENT_ID,new UUID(0,8),REPORT));
        for(var later:independentValues) {
            var events=new ArrayList<String>();
            var renderer=new ReportCardPdf("") {
                @Override byte[] render(FamilyReportCard card) {
                    assertSame(REPORT,card);
                    events.add("rendered exact report");
                    return "synthetic-render-result".getBytes(StandardCharsets.UTF_8);
                }
            };
            var route=new ReportCardPdfDownloads(delivery(events,scope,original,later),renderer);

            var denied=assertThrows(ResponseStatusException.class,
                () -> route.own(principal(LEARNER),SCHOOL,YEAR,TERM,1));
            assertEquals(HttpStatus.NOT_FOUND,denied.getStatusCode());
            assertFalse(denied.getHeaders().containsKey(HttpHeaders.CONTENT_DISPOSITION));
            assertEquals(List.of("resolved exact report","rendered exact report","resolved exact report"),events);
        }
    }

    @Test void matchingExactGuardianHeadersReturnAFixedMarkerAfterTwoSameScopeReads() {
        var events=new ArrayList<String>();
        var scope=new Read(GUARDIAN,SCHOOL,YEAR,TERM,CHILD);
        var route=new ReportCardPdfDownloads(reports(events,scope,REPORT,syntheticReport(1)),sentinel(events));
        var result=route.child(principal(GUARDIAN),SCHOOL,YEAR,TERM,CHILD,1,exact(CARD,"1","1"));
        assertEquals(HttpStatus.OK,result.getStatusCode());
        assertEquals("exact-v1",result.getHeaders().getFirst("X-Eduverse-Report-Selection"));
        assertEquals("no-store",result.getHeaders().getCacheControl());
        assertEquals(List.of("resolved exact report","rendered exact report","resolved exact report"),events);
    }

    @Test void partialDuplicateOrNoncanonicalOptInIsRefusedBeforeAnyProtectedLookup() {
        var events=new ArrayList<String>();
        var scope=new Read(GUARDIAN,SCHOOL,YEAR,TERM,CHILD);
        var route=new ReportCardPdfDownloads(reports(events,scope),sentinel(events));
        var missingCursor=new MockHttpServletRequest();
        missingCursor.addHeader("X-Eduverse-Report-Version","1");
        var missingVersion=new MockHttpServletRequest();
        missingVersion.addHeader("X-Eduverse-Report-Cursor",CARD.toString());
        var emptyCursor=new MockHttpServletRequest();
        emptyCursor.addHeader("X-Eduverse-Report-Cursor","");
        var duplicateHeader=exact(CARD,"1","1");
        duplicateHeader.addHeader("X-Eduverse-Report-Cursor",CARD.toString());
        var joinedHeader=exact(CARD,"1,1","1");
        for(var request:List.of(missingCursor,missingVersion,emptyCursor,duplicateHeader,joinedHeader,
                exact(CARD,"01","1"),exact(CARD,"2","1"),exact(CARD,"1","01"),
                exact(CARD,"1","+1"),exact(CARD,"1","1","1"),exact(CARD,"1"),exact(CARD,"9007199254740992","1"))) {
            var denied=assertThrows(ResponseStatusException.class,
                () -> route.child(principal(GUARDIAN),SCHOOL,YEAR,TERM,CHILD,1,request));
            assertNoResponseAttachment(HttpStatus.BAD_REQUEST,denied);
        }
        assertEquals(List.of(),events);
    }

    @Test void exactChildOrRequestedCardMismatchIsNotRenderedEvenWithTheSameRevision() {
        var scope=new Read(GUARDIAN,SCHOOL,YEAR,TERM,CHILD);
        for(var first:List.of(new ReportCardReleaseService.DeliveryProjection(CHILD,new UUID(0,8),REPORT),
                new ReportCardReleaseService.DeliveryProjection(new UUID(0,7),CARD,REPORT),
                new ReportCardReleaseService.DeliveryProjection(CHILD,CARD,syntheticReport(2)))) {
            var events=new ArrayList<String>();
            var route=new ReportCardPdfDownloads(delivery(events,scope,first),sentinel(events));
            var denied=assertThrows(ResponseStatusException.class,
                () -> route.child(principal(GUARDIAN),SCHOOL,YEAR,TERM,CHILD,1,exact(CARD,"1","1")));
            assertNoResponseAttachment(HttpStatus.NOT_FOUND,denied);
            assertEquals(List.of("resolved exact report"),events);
        }
    }

    @Test void exactGuardianCardReplacementOrRevocationAfterRendererCannotEmitHeldBytes() {
        var scope=new Read(GUARDIAN,SCHOOL,YEAR,TERM,CHILD);
        var original=new ReportCardReleaseService.DeliveryProjection(CHILD,CARD,REPORT);
        for(boolean revoked:List.of(false,true)) {
            var events=new ArrayList<String>();
            var service=revoked ? new ReportCardReleaseService(null,null,null,null) {
                @Override DeliveryProjection releasedForDelivery(String actor,UUID school,UUID year,UUID term,UUID child) {
                    assertEquals(scope,new Read(actor,school,year,term,child));
                    events.add("resolved exact report");
                    if(events.size()>1) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
                    return original;
                }
            } : delivery(events,scope,original,
                new ReportCardReleaseService.DeliveryProjection(CHILD,new UUID(0,8),REPORT));
            var route=new ReportCardPdfDownloads(service,sentinel(events));
            var denied=assertThrows(ResponseStatusException.class,
                () -> route.child(principal(GUARDIAN),SCHOOL,YEAR,TERM,CHILD,1,exact(CARD,"1","1")));
            assertNoResponseAttachment(HttpStatus.NOT_FOUND,denied);
            assertEquals(List.of("resolved exact report","rendered exact report","resolved exact report"),events);
        }
    }

    @Test void servletRouteUsesTheOptInAndReturnsNoPdfOnMalformedOrNonMatchingSelection() throws Exception {
        var scope=new Read(GUARDIAN,SCHOOL,YEAR,TERM,CHILD);
        var events=new ArrayList<String>();
        var route=new ReportCardPdfDownloads(reports(events,scope,REPORT,syntheticReport(1),REPORT),sentinel(events));
        // Standalone in-memory MVC exercises the real handler/advice and servlet binding;
        // the authentication principal is supplied synthetically, not through a signed session.
        var mvc=MockMvcBuilders.standaloneSetup(route).setControllerAdvice(new ApiErrors())
            .setCustomArgumentResolvers(new HandlerMethodArgumentResolver() {
                @Override public boolean supportsParameter(MethodParameter parameter) {
                    return parameter.getParameterType()==Jwt.class;
                }
                @Override public Object resolveArgument(MethodParameter parameter,ModelAndViewContainer view,
                        NativeWebRequest request,WebDataBinderFactory binder) {
                    return principal(GUARDIAN);
                }
            }).build();
        var path="/api/v1/schools/"+SCHOOL+"/academic-years/"+YEAR+"/terms/"+TERM+"/my-report-card/children/"+CHILD+"/pdf";
        var good=mvc.perform(get(path).queryParam("version","1").accept(MediaType.APPLICATION_PDF)
                .header("X-Eduverse-Report-Cursor",CARD.toString()).header("X-Eduverse-Report-Version","1"))
            .andReturn().getResponse();
        assertEquals(200,good.getStatus());
        assertEquals("exact-v1",good.getHeader("X-Eduverse-Report-Selection"));
        assertEquals("application/pdf",good.getContentType());
        var malformed=mvc.perform(get(path).queryParam("version","1").accept(MediaType.APPLICATION_PDF)
                .header("X-Eduverse-Report-Cursor",CARD.toString()))
            .andReturn().getResponse();
        assertEquals(400,malformed.getStatus());
        assertFalse(malformed.containsHeader("X-Eduverse-Report-Selection"));
        assertFalse(malformed.containsHeader(HttpHeaders.CONTENT_DISPOSITION));
        var mismatch=mvc.perform(get(path).queryParam("version","1").accept(MediaType.APPLICATION_PDF)
                .header("X-Eduverse-Report-Cursor",new UUID(0,8).toString()).header("X-Eduverse-Report-Version","1"))
            .andReturn().getResponse();
        assertEquals(404,mismatch.getStatus());
        assertFalse(mismatch.containsHeader("X-Eduverse-Report-Selection"));
        assertFalse(mismatch.containsHeader(HttpHeaders.CONTENT_DISPOSITION));
        assertFalse(mismatch.getContentAsString().contains(PRIVATE_LABEL));
        assertFalse(mismatch.getContentAsString().contains("synthetic-render-result"));
        assertEquals(List.of("resolved exact report","rendered exact report","resolved exact report",
            "resolved exact report"),events);
    }

    private static MockHttpServletRequest exact(UUID card,String version,String... queryVersion) {
        var request=new MockHttpServletRequest();
        request.addHeader("X-Eduverse-Report-Cursor",card.toString());
        request.addHeader("X-Eduverse-Report-Version",version);
        request.addParameter("version",queryVersion);
        return request;
    }

    private static ReportCardPdf sentinel(List<String> events) {
        return new ReportCardPdf("") {
            @Override byte[] render(FamilyReportCard card) {
                events.add("rendered exact report");
                return "synthetic-render-result".getBytes(StandardCharsets.UTF_8);
            }
        };
    }

    private static void assertNoResponseAttachment(HttpStatus status,ResponseStatusException denied) {
        assertEquals(status,denied.getStatusCode());
        assertFalse(denied.getHeaders().containsKey(HttpHeaders.CONTENT_DISPOSITION));
        assertFalse(denied.getHeaders().containsKey("X-Eduverse-Report-Selection"));
        assertFalse(denied.getMessage().contains(PRIVATE_LABEL));
        assertFalse(denied.getMessage().contains(CARD.toString()));
    }

    private record Read(String actor, UUID school, UUID year, UUID term, UUID child) {}

    private static ReportCardReleaseService reports(List<String> events, Read expected, FamilyReportCard... answers) {
        var projections=java.util.Arrays.stream(answers)
            .map(card -> new ReportCardReleaseService.DeliveryProjection(expected.child()==null?STUDENT_ID:expected.child(),CARD,card))
            .toArray(ReportCardReleaseService.DeliveryProjection[]::new);
        return delivery(events,expected,projections);
    }

    private static ReportCardReleaseService delivery(List<String> events, Read expected,
            ReportCardReleaseService.DeliveryProjection... answers) {
        var pending = new ArrayDeque<>(List.of(answers));
        return new ReportCardReleaseService(null, null, null, null) {
            @Override DeliveryProjection releasedForDelivery(String actor, UUID school, UUID year, UUID term, UUID child) {
                assertEquals(expected, new Read(actor, school, year, term, child));
                events.add("resolved exact report");
                return pending.removeFirst();
            }
        };
    }

    private static Jwt principal(String subject) {
        return Jwt.withTokenValue("synthetic-principal-fixture").header("alg", "none").subject(subject).build();
    }

    private static FamilyReportCard syntheticReport(long version) {
        return syntheticReport(version, PRIVATE_LABEL);
    }

    private static FamilyReportCard syntheticReport(long version, String template) {
        return new FamilyReportCard(version, "Synthetic learner label", "Retained class", "A", "Historical term",
                template, List.of(new ReportTemplateSection("TEACHER_REMARKS", "Teacher comments")),
                List.of(), List.of(), "Synthetic remarks.", null);
    }
}
