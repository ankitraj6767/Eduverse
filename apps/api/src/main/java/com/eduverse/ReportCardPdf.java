package com.eduverse;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.Semaphore;
import javax.xml.XMLConstants;
import javax.xml.transform.TransformerFactory;
import javax.xml.transform.sax.SAXResult;
import javax.xml.transform.stream.StreamSource;
import org.apache.fop.apps.FopFactory;
import org.apache.fop.apps.FopConfParser;
import org.apache.xmlgraphics.io.Resource;
import org.apache.xmlgraphics.io.ResourceResolver;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.CacheControl;
import org.springframework.http.ContentDisposition;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Component;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/v1/schools/{school}/academic-years/{year}/terms/{term}/my-report-card")
class ReportCardPdfDownloads {
    private final ReportCardReleaseService reports;
    private final ReportCardPdf pdf;
    ReportCardPdfDownloads(ReportCardReleaseService reports,ReportCardPdf pdf) { this.reports=reports; this.pdf=pdf; }

    @GetMapping(value="/pdf",produces=MediaType.APPLICATION_PDF_VALUE)
    ResponseEntity<byte[]> own(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,@PathVariable UUID term,
            @RequestParam @Min(1) @Max(9007199254740991L) long version) {
        return download(SchoolDirectory.subject(jwt),school,year,term,null,version,null);
    }

    @GetMapping(value="/children/{child}/pdf",produces=MediaType.APPLICATION_PDF_VALUE)
    ResponseEntity<byte[]> child(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,@PathVariable UUID year,@PathVariable UUID term,
            @PathVariable UUID child,@RequestParam @Min(1) @Max(9007199254740991L) long version,
            HttpServletRequest request) {
        return download(SchoolDirectory.subject(jwt),school,year,term,child,version,expectedChildReport(request,version));
    }

    private static ExactOwnReportSelection expectedChildReport(HttpServletRequest request,long version) {
        if(request.getHeader("X-Eduverse-Report-Cursor")==null && request.getHeader("X-Eduverse-Report-Version")==null) return null;
        var expected=ExactOwnReportSelection.from(request);
        var query=request.getParameterValues("version");
        if(query==null || query.length!=1 || !Long.toString(expected.version()).equals(query[0]) || expected.version()!=version)
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        return expected;
    }

    private ResponseEntity<byte[]> download(String actor,UUID school,UUID year,UUID term,UUID child,long requested,
            ExactOwnReportSelection expected) {
        var selected=reports.releasedForDelivery(actor,school,year,term,child);
        if(selected.card().version()!=requested || !matchesExactChild(selected,child,expected))
            throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        byte[] data=pdf.render(selected.card());
        // Release numbers and visible values alone do not identify the exact learner/card.
        var current=reports.releasedForDelivery(actor,school,year,term,child);
        if(!selected.equals(current) || !matchesExactChild(current,child,expected))
            throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        var response=ResponseEntity.ok().contentType(MediaType.APPLICATION_PDF).cacheControl(CacheControl.noStore())
            .header("Content-Disposition",ContentDisposition.attachment().filename("Eduverse-Report-Card.pdf").build().toString())
            .header("X-Content-Type-Options","nosniff");
        // Exact clients require this fixed marker; a legacy server might ignore their opt-in headers.
        if(expected!=null) response.header("X-Eduverse-Report-Selection","exact-v1");
        return response.body(data);
    }

    private static boolean matchesExactChild(ReportCardReleaseService.DeliveryProjection result,UUID child,
            ExactOwnReportSelection expected) {
        return expected==null || (result.studentId().equals(child) && result.cardId().equals(expected.cursor())
            && result.card().version()==expected.version());
    }
}

@Component
class ReportCardPdf {
    private static final URI FONT_BASE=URI.create("file:/eduverse-print-fonts/");
    private static final String FONT="EduSans,EduDevanagari";
    private final FopFactory factory;
    private final Semaphore slots=new Semaphore(2);

    ReportCardPdf(@Value("${EDU_REPORT_PDF_FONT_DIR:}") String directory) {
        factory=directory.isBlank()?null:factory(Path.of(directory));
    }

    private static FopFactory factory(Path directory) {
        var roots=new java.util.HashMap<URI,Path>();
        var configText=new StringBuilder("<fop version=\"1.0\"><use-cache>false</use-cache><renderers><renderer mime=\"application/pdf\"><fonts>");
        for(var face:TrustedPrintFonts.available(directory)) for(String weight:TrustedPrintFonts.WEIGHTS) {
            String filename=TrustedPrintFonts.file(face,weight);
            roots.put(FONT_BASE.resolve(filename),directory.resolve(filename));
            configText.append("<font embed-url=\"").append(filename).append("\"><font-triplet name=\"").append(face.alias())
                .append("\" style=\"normal\" weight=\"").append(weight.equals("Bold")?"bold":"normal").append("\"/></font>");
        }
        configText.append("</fonts></renderer></renderers></fop>");
        ResourceResolver allowedFontsOnly=new ResourceResolver() {
            @Override public Resource getResource(URI uri) throws IOException {
                Path path=roots.get(uri.normalize());
                if(path==null) throw new IOException("External report renderer input is disabled");
                return new Resource(Files.newInputStream(path));
            }
            @Override public OutputStream getOutputStream(URI uri) throws IOException {
                throw new IOException("External report renderer output is disabled");
            }
        };
        try(var config=new ByteArrayInputStream(configText.toString().getBytes(StandardCharsets.UTF_8))) {
            return new FopConfParser(config,FONT_BASE,allowedFontsOnly).getFopFactoryBuilder()
                .setAccessibility(true).build();
        } catch(Exception invalid) { throw new IllegalStateException("Report PDF renderer configuration is invalid",invalid); }
    }

    boolean configured() { return factory!=null; }

    byte[] render(FamilyReportCard card) {
        return renderLocal("Eduverse report card",layout(card));
    }

    // Callers must use a trusted, server-authored layout with all user data escaped.
    byte[] renderLocal(String staticTitle,String foDocument) {
        if(factory==null||!slots.tryAcquire()) throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
        try(var output=new ByteArrayOutputStream(96*1024)) {
            var agent=factory.newFOUserAgent();
            agent.setTitle(staticTitle);
            agent.setProducer("Eduverse");
            var missingGlyph=new java.util.concurrent.atomic.AtomicBoolean();
            agent.getEventBroadcaster().addEventListener(event->{
                if(event.getEventID().endsWith(".glyphNotAvailable")) missingGlyph.set(true);
            });
            var fop=factory.newFop(MediaType.APPLICATION_PDF_VALUE,agent,output);
            var tf=TransformerFactory.newDefaultInstance();
            tf.setFeature(XMLConstants.FEATURE_SECURE_PROCESSING,true);
            tf.setAttribute(XMLConstants.ACCESS_EXTERNAL_DTD,"");
            tf.setAttribute(XMLConstants.ACCESS_EXTERNAL_STYLESHEET,"");
            tf.newTransformer().transform(new StreamSource(new java.io.StringReader(foDocument)),
                new SAXResult(fop.getDefaultHandler()));
            if(missingGlyph.get()||output.size()>3_000_000) throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
            return output.toByteArray();
        } catch(ResponseStatusException response) { throw response; }
        catch(Exception rendering) {
            // Do not put school or learner contents into an exception response or log.
            throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE);
        } finally { slots.release(); }
    }

    private static String layout(FamilyReportCard card) {
        var fo=new StringBuilder("""
            <fo:root xmlns:fo="http://www.w3.org/1999/XSL/Format" xml:lang="en">
              <fo:layout-master-set><fo:simple-page-master master-name="card" page-width="210mm" page-height="297mm"
                  margin-left="18mm" margin-right="18mm" margin-top="18mm" margin-bottom="14mm">
                <fo:region-body margin-bottom="12mm"/><fo:region-after extent="8mm"/>
              </fo:simple-page-master></fo:layout-master-set>
              <fo:page-sequence master-reference="card" language="en">
                <fo:title>Eduverse report card</fo:title>
                <fo:static-content flow-name="xsl-region-after"><fo:block font-family="EduSans" font-size="8pt" color="#526779"
                    border-top="0.5pt solid #ccd4db" padding-top="3mm" text-align-last="justify">PRIVATE STUDENT RECORD
                    <fo:leader leader-pattern="space" leader-length.optimum="100%%"/>Page <fo:page-number/></fo:block></fo:static-content>
                <fo:flow flow-name="xsl-region-body" font-family="%s" font-size="10pt" color="#132c43" line-height="1.45">
            """.formatted(FONT));
        block(fo,"EDUVERSE  /  REPORT CARD","font-size=\"9pt\" font-weight=\"bold\" color=\"#235e71\" letter-spacing=\"0.09em\"");
        block(fo,card.templateLabel(),"font-size=\"26pt\" font-weight=\"bold\" space-before=\"5mm\"");
        block(fo,card.studentName(),"font-size=\"16pt\" font-weight=\"bold\" space-before=\"3mm\"");
        block(fo,card.termLabel()+"   |   "+card.classLabel()+" / "+card.section()+"   |   Revision "+card.version(),
            "font-size=\"9pt\" color=\"#526779\" space-after=\"6mm\"");
        for(var section:card.sections()) {
            block(fo,section.heading(),"font-size=\"14pt\" font-weight=\"bold\" space-before=\"5mm\" space-after=\"2mm\" keep-with-next.within-page=\"always\"");
            switch(section.kind()) {
                case "EXAM_RESULTS" -> {
                    if(card.exams().isEmpty()) muted(fo,"No released examinations recorded for this term.");
                    for(var mark:card.exams()) {
                        String achievement=switch(mark.status()) {
                            case "SCORED" -> mark.points().stripTrailingZeros().toPlainString()+" / "+mark.maximumPoints().stripTrailingZeros().toPlainString()
                                +(mark.gradeLabel()==null?"":"  |  "+mark.gradeLabel());
                            case "ABSENT" -> "Absent";
                            case "EXEMPT" -> "Exempt";
                            default -> throw new IllegalArgumentException();
                        };
                        block(fo,mark.subjectLabel()+" — "+mark.examTitle(),
                            "background-color=\"#eff5f7\" padding-left=\"3mm\" padding-top=\"1.5mm\" font-weight=\"bold\" keep-with-next.within-page=\"always\"");
                        block(fo,achievement,"background-color=\"#eff5f7\" padding-left=\"3mm\" padding-bottom=\"1.5mm\" space-after=\"1mm\"");
                    }
                }
                case "ATTENDANCE_SUMMARY" -> {
                    if(card.attendance().isEmpty()) muted(fo,"No attendance was recorded for this term.");
                    for(var row:card.attendance()) block(fo,attendanceLabel(row.status())+"   "+row.recordedDays(),
                        "background-color=\"#eff5f7\" padding-left=\"3mm\" space-after=\"1mm\"");
                }
                case "TEACHER_REMARKS" -> remark(fo,card.teacherRemarks());
                case "PRINCIPAL_REMARKS" -> remark(fo,card.principalRemarks());
                default -> throw new IllegalArgumentException();
            }
        }
        return fo.append("</fo:flow></fo:page-sequence></fo:root>").toString();
    }

    private static String attendanceLabel(String status) {
        return switch(status) {
            case "PRESENT" -> "Present";
            case "ABSENT" -> "Absent";
            case "LATE" -> "Late";
            case "EXCUSED" -> "Excused";
            default -> throw new IllegalArgumentException();
        };
    }
    private static void muted(StringBuilder fo,String text) { block(fo,text,"color=\"#526779\""); }
    private static void remark(StringBuilder fo,String text) {
        if(text==null) muted(fo,"No remarks recorded.");
        else block(fo,text,"linefeed-treatment=\"preserve\" white-space-collapse=\"false\"");
    }
    private static void block(StringBuilder out,String text,String properties) {
        out.append("<fo:block ").append(properties).append('>');
        String activeFont=null;
        for(int ch:text.codePoints().toArray()) {
            if(!(ch==9||ch==10||ch==13||ch>=32&&ch!=0xfffe&&ch!=0xffff&&!(ch>=0xd800&&ch<=0xdfff))) continue;
            String font=TrustedPrintFonts.alias(ch);
            int type=Character.getType(ch);
            // Keep inherited marks and join controls with their preceding script run.
            if(font==null&&activeFont!=null&&(ch==0x200c||ch==0x200d||
                type==Character.NON_SPACING_MARK||type==Character.COMBINING_SPACING_MARK||type==Character.ENCLOSING_MARK))
                font=activeFont;
            if(!java.util.Objects.equals(font,activeFont)) {
                if(activeFont!=null) out.append("</fo:inline>");
                if(font!=null) {
                    out.append("<fo:inline font-family=\"").append(font).append("\"");
                    if(font.equals("EduDevanagari")) out.append(" language=\"hi\" baseline-shift=\"-0.19em\"");
                    else out.append(" dominant-baseline=\"alphabetic\" alignment-baseline=\"baseline\"");
                    out.append('>');
                }
                activeFont=font;
            }
            if(ch=='&') out.append("&amp;");
            else if(ch=='<') out.append("&lt;");
            else if(ch=='>') out.append("&gt;");
            else out.appendCodePoint(ch);
        }
        if(activeFont!=null) out.append("</fo:inline>");
        out.append("</fo:block>");
    }
}
