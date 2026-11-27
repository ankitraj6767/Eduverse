package com.eduverse;

import java.nio.charset.StandardCharsets;
import java.time.LocalDate;
import java.util.UUID;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.CacheControl;
import org.springframework.http.ContentDisposition;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/v1/schools/{school}/operations")
class SchoolOperationsExport {
    private static final String CSV="text/csv";
    private final SchoolOperationsService operations;
    SchoolOperationsExport(SchoolOperationsService operations) { this.operations=operations; }

    @GetMapping(value="/overview.csv",produces=CSV)
    ResponseEntity<byte[]> download(@AuthenticationPrincipal Jwt jwt,@PathVariable UUID school,
        @RequestParam(required=false) @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate day) {
        var snapshot=operations.overview(SchoolDirectory.subject(jwt),school,day);
        return ResponseEntity.ok().contentType(new MediaType("text","csv",StandardCharsets.UTF_8))
            .cacheControl(CacheControl.noStore())
            .header(HttpHeaders.CONTENT_DISPOSITION,ContentDisposition.attachment().filename("eduverse-operations-summary.csv").build().toString())
            .header("X-Content-Type-Options","nosniff")
            .body(csv(snapshot).getBytes(StandardCharsets.UTF_8));
    }

    static String csv(SchoolOperationsOverview o) {
        StringBuilder out=new StringBuilder("date_basis,school_local_date,section,indicator,count\r\n");
        LocalDate current=o.schoolToday(), attendance=o.attendanceDay();
        if(o.learners()!=null) {
            current(out,current,"learners","rostered",o.learners().rostered());
            current(out,current,"learners","placed_today",o.learners().placedToday());
        }
        if(o.attendance()!=null) {
            row(out,"attendance_day",attendance,"attendance","marked",o.attendance().marked());
            row(out,"attendance_day",attendance,"attendance","present",o.attendance().present());
            row(out,"attendance_day",attendance,"attendance","late",o.attendance().late());
            row(out,"attendance_day",attendance,"attendance","absent",o.attendance().absent());
            row(out,"attendance_day",attendance,"attendance","excused",o.attendance().excused());
        }
        if(o.admissions()!=null) current(out,current,"admissions","cases",o.admissions().cases());
        if(o.libraryInventory()!=null) {
            current(out,current,"library_inventory","published_titles",o.libraryInventory().publishedTitles());
            current(out,current,"library_inventory","physical_copies",o.libraryInventory().physicalCopies());
        }
        if(o.circulation()!=null) {
            current(out,current,"circulation","open_loans",o.circulation().openLoans());
            current(out,current,"circulation","overdue_today",o.circulation().overdueToday());
        }
        if(o.transport()!=null) current(out,current,"transport","published_routes",o.transport().publishedRoutes());
        if(o.hostel()!=null) current(out,current,"hostel","active_beds",o.hostel().activeBeds());
        return out.toString();
    }
    private static void current(StringBuilder out,LocalDate day,String section,String indicator,long value) {
        row(out,"current_school_day",day,section,indicator,value);
    }
    // Section, basis and indicator are compile-time literals; no spreadsheet cells contain user strings.
    private static void row(StringBuilder out,String basis,LocalDate date,String section,String indicator,long value) {
        out.append(basis).append(',').append(date).append(',').append(section).append(',').append(indicator).append(',')
            .append(value).append("\r\n");
    }
}
