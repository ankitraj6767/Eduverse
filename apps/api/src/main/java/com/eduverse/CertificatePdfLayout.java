package com.eduverse;

import java.time.LocalDate;

final class CertificatePdfLayout {
    private CertificatePdfLayout() {}

    static String bonafide(String school,String learner,String year,String clazz,String section,
        String reference,LocalDate capturedOn,LocalDate issuedOn) {
        StringBuilder fo=new StringBuilder("""
            <fo:root xmlns:fo="http://www.w3.org/1999/XSL/Format" xml:lang="en">
              <fo:layout-master-set>
                <fo:simple-page-master master-name="certificate" page-width="210mm" page-height="297mm"
                    margin-left="20mm" margin-right="20mm" margin-top="20mm" margin-bottom="16mm">
                  <fo:region-body margin-bottom="13mm"/>
                  <fo:region-after extent="8mm"/>
                </fo:simple-page-master>
              </fo:layout-master-set>
              <fo:page-sequence master-reference="certificate" font-family="EduSans,EduDevanagari" color="#172B39">
                <fo:static-content flow-name="xsl-region-after">
                  <fo:block border-top="0.5pt solid #C7D1D9" padding-top="4pt" font-size="8pt" color="#455866">
                    Eduverse private school record • This copy contains no digital signature.
                  </fo:block>
                </fo:static-content>
                <fo:flow flow-name="xsl-region-body" font-size="11pt" line-height="15pt">
                  <fo:block border-top="5pt solid #21516D" padding-top="20pt" font-size="11pt" font-weight="bold" color="#21516D">SCHOOL RECORD</fo:block>
            """);
        block(fo,school,"font-size=\"20pt\" line-height=\"25pt\" font-weight=\"bold\" space-before=\"7pt\"");
        block(fo,"Bonafide certificate","font-size=\"27pt\" line-height=\"33pt\" font-weight=\"bold\" space-before=\"32pt\"");
        block(fo,"This certificate confirms that the student below was enrolled at the issuing school for the academic placement recorded on the capture date.",
            "font-size=\"11pt\" line-height=\"16pt\" space-before=\"13pt\" space-after=\"22pt\"");
        fo.append("""
                  <fo:table table-layout="fixed" width="100%" border-collapse="collapse">
                    <fo:table-column column-width="proportional-column-width(32)"/>
                    <fo:table-column column-width="proportional-column-width(68)"/>
                    <fo:table-body>
            """);
        row(fo,"Student",learner);
        row(fo,"Academic year",year);
        row(fo,"Class and section",clazz+" / "+section);
        row(fo,"Certificate reference",reference);
        row(fo,"Record captured",capturedOn.toString());
        row(fo,"Issued on",issuedOn.toString());
        fo.append("""
                    </fo:table-body>
                  </fo:table>
            """);
        block(fo,"Released through the school’s reviewed certificate workflow.",
            "font-size=\"9pt\" color=\"#455866\" space-before=\"22pt\"");
        return fo.append("</fo:flow></fo:page-sequence></fo:root>").toString();
    }

    private static void row(StringBuilder fo,String label,String value) {
        fo.append("<fo:table-row keep-together.within-page=\"always\"><fo:table-cell background-color=\"#F1F6F9\" border-bottom=\"0.5pt solid #C7D1D9\" padding=\"9pt\">");
        block(fo,label,"font-weight=\"bold\"");
        fo.append("</fo:table-cell><fo:table-cell border-bottom=\"0.5pt solid #C7D1D9\" padding=\"9pt\">");
        block(fo,value,"wrap-option=\"wrap\"");
        fo.append("</fo:table-cell></fo:table-row>");
    }

    private static void block(StringBuilder fo,String text,String trustedFormatting) {
        fo.append("<fo:block ").append(trustedFormatting).append(">");
        for(int start=0;start<text.length();) {
            int cp=text.codePointAt(start),end=start+Character.charCount(cp);
            String font=TrustedPrintFonts.alias(cp);
            while(end<text.length()) {
                int next=text.codePointAt(end);
                if(!java.util.Objects.equals(font,TrustedPrintFonts.alias(next))&&next!=0x200c&&next!=0x200d) break;
                end+=Character.charCount(next);
            }
            String escaped=xml(text.substring(start,end));
            if(font==null) fo.append(escaped);
            else fo.append("<fo:inline font-family=\"").append(font)
                .append("\" dominant-baseline=\"alphabetic\" alignment-baseline=\"baseline\">")
                .append(escaped).append("</fo:inline>");
            start=end;
        }
        fo.append("</fo:block>");
    }

    private static String xml(String text) {
        return text.replaceAll("[\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F\\uFFFE\\uFFFF]"," ")
            .replace("&","&amp;").replace("<","&lt;").replace(">","&gt;")
            .replace("\"","&quot;").replace("'","&apos;");
    }
}
