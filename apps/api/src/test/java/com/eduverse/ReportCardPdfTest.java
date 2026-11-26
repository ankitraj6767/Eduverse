package com.eduverse;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.junit.jupiter.api.Assumptions.assumeTrue;
import java.math.BigDecimal;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.stream.IntStream;
import org.junit.jupiter.api.Test;
import org.springframework.web.server.ResponseStatusException;

class ReportCardPdfTest {
    @Test
    void rendererDoesNotPretendToBeAvailableWithoutConfiguredFonts() {
        assertThatThrownBy(()->new ReportCardPdf("").render(syntheticCard(1)))
            .isInstanceOfSatisfying(ResponseStatusException.class,e->assertThat(e.getStatusCode().value()).isEqualTo(503));
    }

    @Test
    void rendersMultipageTaggedReportWithApprovedFontConfiguration() throws Exception {
        String fonts=System.getenv("EDU_REPORT_PDF_FONT_DIR");
        assumeTrue(fonts!=null&&!fonts.isBlank(),"Run with the approved local report font directory to test PDF rendering");
        byte[] pdf=new ReportCardPdf(fonts).render(syntheticCard(40));
        assertThat(pdf.length).isBetween(12_000,1_000_000);
        String container=new String(pdf,StandardCharsets.ISO_8859_1);
        assertThat(container).startsWith("%PDF-").contains("/StructTreeRoot", "/Type /Pages").endsWith("%%EOF\n");
        String export=System.getenv("EDU_TEST_SYNTHETIC_REPORT_PDF");
        if(export!=null&&!export.isBlank()) Files.write(Path.of(export),pdf);
    }

    @Test
    void unsupportedGlyphDoesNotSilentlyReplaceStudentText() {
        String fonts=System.getenv("EDU_REPORT_PDF_FONT_DIR");
        assumeTrue(fonts!=null&&!fonts.isBlank());
        var ordinary=syntheticCard(1);
        var unsupported=new FamilyReportCard(ordinary.version(),"合格",ordinary.classLabel(),ordinary.section(),ordinary.termLabel(),
            ordinary.templateLabel(),ordinary.sections(),ordinary.exams(),ordinary.attendance(),ordinary.teacherRemarks(),null);
        assertThatThrownBy(()->new ReportCardPdf(fonts).render(unsupported))
            .isInstanceOfSatisfying(ResponseStatusException.class,e->assertThat(e.getStatusCode().value()).isEqualTo(503));
    }

    private static FamilyReportCard syntheticCard(int count) {
        return new FamilyReportCard(2,"Asha & <Lab>","Grade six","B","Term 1","Progress report शिक्षा",
            List.of(new ReportTemplateSection("EXAM_RESULTS","Examinations परीक्षा"),
                new ReportTemplateSection("ATTENDANCE_SUMMARY","Attendance"),
                new ReportTemplateSection("TEACHER_REMARKS","Class teacher comments")),
            IntStream.rangeClosed(1,count).mapToObj(i->new FamilyExamMark("Assessment "+i,"Mathematics",
                "SCORED",new BigDecimal("77.50"),new BigDecimal("100"),"Strong")).toList(),
            List.of(new DraftAttendance("PRESENT",18),new DraftAttendance("ABSENT",2)),
            "Synthetic layout fixture, not a learner record.\nSecond line.",null);
    }
}
