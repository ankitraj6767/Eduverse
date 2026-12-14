import type { NextRequest } from 'next/server';
import { ApiError, memberships } from '../../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../../lib/auth';
import { schoolIdSchema } from '../../../../../lib/contracts';
import { releasedReportSummaries, reportLinkedChildren } from '../../../../../lib/family-report-card-api';
import { FAMILY_REPORT_PAGE } from '../../../../../lib/family-report-card-contracts';
import { releasedReportPdf } from '../../../../../lib/family-report-pdf-api';
import { CHILD_PAGE_SIZE } from '../../../../../lib/guardian-contracts';
import { isPrivatePdfNavigation, parseReportPdfRequest, REPORT_PDF_NAME } from '../../../../../lib/report-card-pdf-contracts';
import { ownStudent } from '../../../../../lib/student-homework-api';

export const dynamic = 'force-dynamic';

const privateHeaders = {
  'Cache-Control': 'private, no-store',
  'X-Content-Type-Options': 'nosniff',
  'X-Robots-Tag': 'noindex, nofollow',
  'Cross-Origin-Resource-Policy': 'same-origin',
};
const problem = (status: number, message: string) => Response.json({ message }, { status, headers: privateHeaders });
const unavailable = () => problem(404, 'That exact released report is no longer available.');

const reportDownloadMethodHeaders = { ...privateHeaders, Allow: 'GET, OPTIONS' };

// Next otherwise aliases HEAD to GET, which can render a private PDF even
// though the resulting HTTP response has no body.
export function HEAD() {
  return new Response(null, { status: 405, headers: reportDownloadMethodHeaders });
}

// Do not allow automatic OPTIONS to advertise the rejected HEAD method.
export function OPTIONS() {
  return new Response(null, { status: 204, headers: reportDownloadMethodHeaders });
}

export async function GET(request: NextRequest, { params }: { params: Promise<{ schoolId: string }> }) {
  try {
    if (!isPrivatePdfNavigation(request.headers, appOrigin())) return problem(403, 'Open the report in Eduverse to download it.');
    const id = schoolIdSchema.safeParse((await params).schoolId);
    const query = parseReportPdfRequest(request.nextUrl.searchParams);
    if (!id.success || !query) return unavailable();
    const token = await sessionToken();
    if (!token) return problem(401, 'Sign in again before downloading the report.');
    if (!(await memberships(token)).some((school) => school.id === id.data)) return unavailable();
    if (query.mode === 'student') await ownStudent(token, id.data);
    else {
      const links = await reportLinkedChildren(token, id.data, query.childAfter, CHILD_PAGE_SIZE + 1);
      if (!query.child || !links.slice(0, CHILD_PAGE_SIZE).some(({ studentId }) => studentId === query.child)) return unavailable();
    }
    const reports = await releasedReportSummaries(token, id.data, query.child, query.after, {forPdfReproof: true});
    const chosen = reports.slice(0, FAMILY_REPORT_PAGE)
      .find(({ cursor, version }) => cursor === query.report && version === query.version);
    if (!chosen) return unavailable();
    const body = await releasedReportPdf(token, id.data, chosen, query.child, request.signal);
    return new Response(body, {
      status: 200,
      headers: { ...privateHeaders, 'Content-Type': 'application/pdf',
        'Content-Length': String(body.byteLength), 'Content-Disposition': 'attachment; filename="' + REPORT_PDF_NAME + '"' },
    });
  } catch (cause) {
    if (cause instanceof ApiError) {
      if (cause.status === 401) return problem(401, 'Sign in again before downloading the report.');
      if (cause.status === 403 || cause.status === 404) return unavailable();
    }
    // Generator disabled, exhausted, cancellation, bad response, or timeout. Never surface a downstream body.
    return problem(503, 'The report PDF is unavailable right now. You can print the report instead.');
  }
}
