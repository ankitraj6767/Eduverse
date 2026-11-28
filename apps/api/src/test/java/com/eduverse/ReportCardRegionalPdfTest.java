package com.eduverse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assumptions.assumeTrue;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;

final class ReportCardRegionalPdfTest {
    private static final List<String> LANGUAGES = List.of("EduBengali","EduTamil","EduTelugu");

    @Test void rendersRegionalReportWhenTheExistingOptionalFontPairsAreInstalled() throws Exception {
        Path fonts = configuredFonts();
        var available = TrustedPrintFonts.available(fonts).stream().map(TrustedPrintFonts.Face::alias).toList();
        assumeTrue(available.containsAll(LANGUAGES), "Require supported local regular/bold pairs for this renderer test");
        byte[] pdf = new ReportCardPdf(fonts.toString()).render(regionalReport());
        var raw = new String(pdf, StandardCharsets.ISO_8859_1);
        assertTrue(raw.startsWith("%PDF-") && raw.contains("/StructTreeRoot") && raw.endsWith("%%EOF\n"));
        String export=System.getenv("EDU_TEST_SYNTHETIC_REGIONAL_REPORT_PDF");
        if(export!=null&&!export.isBlank()) Files.write(Path.of(export),pdf);
    }

    @Test void missingRegionalFontDoesNotReplacePrivateTextWithFallbackGlyphs(@TempDir Path requiredOnly) throws Exception {
        Path fonts = configuredFonts();
        for(var face : TrustedPrintFonts.available(fonts)) if(face.required())
            for(var weight : TrustedPrintFonts.WEIGHTS) {
                var name=TrustedPrintFonts.file(face,weight);
                Files.copy(fonts.resolve(name),requiredOnly.resolve(name));
            }
        var result=assertThrows(ResponseStatusException.class, () -> new ReportCardPdf(requiredOnly.toString()).render(regionalReport()));
        assertEquals(HttpStatus.SERVICE_UNAVAILABLE,result.getStatusCode());
    }

    private static Path configuredFonts() {
        var fonts=System.getenv("EDU_REPORT_PDF_FONT_DIR");
        assumeTrue(fonts!=null&&!fonts.isBlank(),"Run with verified local print fonts for file rendering");
        return Path.of(fonts);
    }

    private static FamilyReportCard regionalReport() {
        return new FamilyReportCard(5,"Synthetic learner বাংলা","Class V","A","Term 2","Regional report தமிழ்",
            List.of(new ReportTemplateSection("TEACHER_REMARKS","Comments తెలుగు"),
                new ReportTemplateSection("PRINCIPAL_REMARKS","Notes शिक्षा")),
            List.of(),List.of(),"বাংলা & <தமிழ்> తెలుగు","Review recorded.");
    }
}
