package com.eduverse;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.junit.jupiter.api.Assumptions.assumeTrue;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Instant;
import java.time.LocalDate;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.server.ResponseStatusException;

class SchoolCertificatePdfTest {
    private static final UUID SCHOOL=UUID.fromString("bd821aa3-55db-4a3a-acd1-3a94130682e1");
    private static final UUID CHILD=UUID.fromString("49d0949e-34b6-4ce8-9fe1-5f7b058fbfa6");
    private static final UUID DOCUMENT=UUID.fromString("162ffda7-f3b0-4914-98da-2430e07ba1e2");
    private static final String MEMBER="synthetic-certificate-pdf-guardian";

    @Test
    void exactAttachmentRendersLiterallyUsingLocalFontsAndRechecksAfterRendering() throws Exception {
        var certificates=new FixtureService(CHILD,2);
        var download=new SchoolCertificatePdf(certificates,new ReportCardPdf(fonts())).child(jwt(),SCHOOL,CHILD,DOCUMENT);
        assertThat(download.getHeaders().getCacheControl()).isEqualTo("no-store");
        assertThat(download.getHeaders().getContentDisposition().getFilename()).isEqualTo("eduverse-bonafide-certificate.pdf");
        assertThat(download.getHeaders().getContentType().toString()).isEqualTo("application/pdf");
        assertThat(download.getBody()).isNotNull();
        assertThat(download.getBody().length).isBetween(10_000,500_000);
        assertThat(new String(download.getBody(),StandardCharsets.ISO_8859_1)).startsWith("%PDF-").contains("/StructTreeRoot");
        assertThat(certificates.reads).isEqualTo(2);
        String export=System.getenv("EDU_TEST_SYNTHETIC_CERTIFICATE_PDF");
        if(export!=null&&!export.isBlank()) Files.write(Path.of(export),download.getBody());
    }

    @Test
    void revocationDuringTheRendererNeverEmitsBytes() {
        var certificates=new FixtureService(null,1);
        assertThatThrownBy(()->new SchoolCertificatePdf(certificates,new ReportCardPdf(fonts())).own(jwt(),SCHOOL,DOCUMENT))
            .isInstanceOfSatisfying(ResponseStatusException.class,e->assertThat(e.getStatusCode().value()).isEqualTo(404));
        assertThat(certificates.reads).isEqualTo(2);
    }

    @Test
    void aForbiddenExactChildCannotReachAnUnconfiguredRenderer() {
        var certificates=new FixtureService(CHILD,0);
        assertThatThrownBy(()->new SchoolCertificatePdf(certificates,new ReportCardPdf("")).child(jwt(),SCHOOL,CHILD,DOCUMENT))
            .isInstanceOfSatisfying(ResponseStatusException.class,e->assertThat(e.getStatusCode().value()).isEqualTo(404));
        assertThat(certificates.reads).isEqualTo(1);
    }

    private static final class FixtureService extends SchoolCertificateService {
        final UUID expectedChild;
        final int permittedReads;
        int reads;
        FixtureService(UUID expectedChild,int permittedReads) {
            super(null,null);
            this.expectedChild=expectedChild;
            this.permittedReads=permittedReads;
        }
        @Override PrivateCertificate memberDetail(String actor,UUID school,UUID child,UUID id) {
            assertThat(actor).isEqualTo(MEMBER);
            assertThat(school).isEqualTo(SCHOOL);
            assertThat(child).isEqualTo(expectedChild);
            assertThat(id).isEqualTo(DOCUMENT);
            if(++reads>permittedReads) throw new ResponseStatusException(HttpStatus.NOT_FOUND);
            return fixture();
        }
    }
    private static String fonts() {
        String path=System.getenv("EDU_REPORT_PDF_FONT_DIR");
        assumeTrue(path!=null&&!path.isBlank(),"Run with trusted local Noto fonts for the certificate rendering test");
        return path;
    }

    private static PrivateCertificate fixture() {
        return new PrivateCertificate(DOCUMENT,"SYN/2026/011","BONAFIDE","River & <Field> Academy",
            "Asha शिक्षा","2026–27","Grade six","B",LocalDate.of(2026,11,20),LocalDate.of(2026,11,27));
    }

    private static Jwt jwt() {
        return Jwt.withTokenValue("synthetic").header("alg","RS256").subject(MEMBER)
            .issuedAt(Instant.now()).expiresAt(Instant.now().plusSeconds(300)).build();
    }
}
