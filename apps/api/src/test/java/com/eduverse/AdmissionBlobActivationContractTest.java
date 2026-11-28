package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.Base64;
import java.util.Map;
import java.util.Set;
import java.util.stream.Collectors;
import org.junit.jupiter.api.Test;
import org.springframework.boot.env.YamlPropertySourceLoader;
import org.springframework.boot.test.context.runner.WebApplicationContextRunner;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.env.StandardEnvironment;
import org.springframework.core.io.ClassPathResource;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.web.context.WebApplicationContext;
import org.springframework.web.servlet.config.annotation.EnableWebMvc;
import org.springframework.web.servlet.mvc.method.annotation.RequestMappingHandlerMapping;

/** In-memory component and route registration only, never starts a listener or configured application. */
final class AdmissionBlobActivationContractTest {
    private static final String FLAG="eduverse.admissions-test-blob-store";
    private static final String KEY="EDU_ADMISSIONS_TEST_BLOB_KEY";
    private static final JdbcClient NO_DB=sql -> { throw new AssertionError("Registration cannot use document storage"); };

    private static final Map<String,Set<String>> CONTENT_ROUTES=Map.of(
        "capability",Set.of("/api/v1/schools/{school}/admission-cases/{caseId}/document-content-capability"),
        "availability",Set.of("/api/v1/schools/{school}/admission-cases/{caseId}/documents/{doc}/content/availability"),
        "upload",Set.of("/api/v1/schools/{school}/admission-cases/{caseId}/documents/{doc}/content"),
        "download",Set.of("/api/v1/schools/{school}/admission-cases/{caseId}/documents/{doc}/content"),
        "scanQueue",Set.of("/api/v1/internal/schools/{school}/admission-document-scan-queue"),
        "scan",Set.of("/api/v1/internal/schools/{school}/admission-documents/{doc}/scan-source"));

    @Test void missingFlagDoesNotInstantiateContentEvenWithAStaleKey() {
        runner().withPropertyValues(KEY+"=not-a-key").run(AdmissionBlobActivationContractTest::assertOff);
    }

    @Test void explicitFalseOverridesAStaleKey() {
        runner().withPropertyValues(FLAG+"=false",KEY+"=not-a-key").run(AdmissionBlobActivationContractTest::assertOff);
    }

    @Test void packagedApplicationDefaultKeepsContentOff() throws Exception {
        var sources=new YamlPropertySourceLoader().load("synthetic-default-config",new ClassPathResource("application.yml"));
        assertTrue(sources.stream().anyMatch(source -> source.containsProperty(FLAG)));
        runner().withInitializer(context -> sources.forEach(source -> context.getEnvironment().getPropertySources().addLast(source)))
            .run(context -> {
                assertEquals("false",context.getEnvironment().getProperty(FLAG));
                assertOff(context);
            });
    }

    @Test void deliberateOptInRequiresAValidSyntheticKey() {
        runner().withPropertyValues(FLAG+"=true",KEY+"=not-a-key").run(context -> {
            var failure=context.getStartupFailure();
            assertNotNull(failure);
            Throwable meaningful=failure;
            while (!(meaningful instanceof IllegalStateException) && meaningful.getCause()!=null)
                meaningful=meaningful.getCause();
            assertInstanceOf(IllegalStateException.class,meaningful);
            assertEquals("Synthetic admissions blob key is invalid",meaningful.getMessage());
        });
    }

    @Test void deliberateOptInOnlyRegistersExistingContentRoutes() {
        // Public fixture bytes only, not a configured secret.
        var fixtureKey=Base64.getEncoder().encodeToString(new byte[32]);
        runner().withPropertyValues(FLAG+"=true",KEY+"="+fixtureKey).run(context -> {
            assertNull(context.getStartupFailure());
            assertEquals(1,context.getBeansOfType(AdmissionContent.class).size());
            assertEquals(1,context.getBeansOfType(AdmissionContentService.class).size());
            assertEquals(CONTENT_ROUTES,paths(context,AdmissionContent.class));
        });
    }

    private static void assertOff(WebApplicationContext context) {
        assertTrue(context.getBeansOfType(AdmissionContent.class).isEmpty());
        assertTrue(context.getBeansOfType(AdmissionContentService.class).isEmpty());
        assertEquals(Map.of(),paths(context,AdmissionContent.class));
        assertTrue(paths(context,AdmissionDocuments.class).values().stream().flatMap(Set::stream)
            .anyMatch(path -> path.endsWith("/document-intents")));
    }

    private static Map<String,Set<String>> paths(WebApplicationContext context,Class<?> controller) {
        return context.getBean(RequestMappingHandlerMapping.class).getHandlerMethods().entrySet().stream()
            .filter(entry -> entry.getValue().getBeanType().equals(controller))
            .collect(Collectors.toUnmodifiableMap(entry -> entry.getValue().getMethod().getName(),
                entry -> entry.getKey().getPatternValues()));
    }

    private static WebApplicationContextRunner runner() {
        var school=new SchoolService(NO_DB);
        return new WebApplicationContextRunner()
            .withInitializer(context -> {
                var sources=context.getEnvironment().getPropertySources();
                sources.remove(StandardEnvironment.SYSTEM_PROPERTIES_PROPERTY_SOURCE_NAME);
                sources.remove(StandardEnvironment.SYSTEM_ENVIRONMENT_PROPERTY_SOURCE_NAME);
            })
            .withUserConfiguration(MappingOnly.class,AdmissionContent.class,AdmissionContentService.class,AdmissionDocuments.class)
            .withBean(JdbcClient.class,() -> NO_DB)
            .withBean(SchoolService.class,() -> school)
            .withBean(AdmissionDocumentService.class,() -> new AdmissionDocumentService(NO_DB,school,"",""));
    }

    @Configuration(proxyBeanMethods=false)
    @EnableWebMvc
    static class MappingOnly {}
}
