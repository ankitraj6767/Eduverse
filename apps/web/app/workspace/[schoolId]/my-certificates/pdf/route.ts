import type { NextRequest } from 'next/server';
import { ApiError, memberships } from '../../../../../lib/api';
import { appOrigin, key, sessionToken } from '../../../../../lib/auth';
import { memberCertificateCapability, proveCertificateOwner, readMemberCertificate } from '../../../../../lib/member-certificate-api';
import { CERTIFICATE_PDF_NAME, parseCertificateDownload } from '../../../../../lib/member-certificate-contracts';
import { memberCertificatePdf } from '../../../../../lib/member-certificate-pdf-api';
import { openCertificateSelection } from '../../../../../lib/member-certificate-ticket';
import { schoolIdSchema } from '../../../../../lib/contracts';
import { isPrivatePdfNavigation } from '../../../../../lib/report-card-pdf-contracts';

export const dynamic = 'force-dynamic';
const protection = {
  'Cache-Control': 'private, no-store', 'X-Content-Type-Options': 'nosniff', 'X-Robots-Tag': 'noindex, nofollow',
  'Cross-Origin-Resource-Policy': 'same-origin', 'Referrer-Policy': 'no-referrer',
};
const problem = (status: number, message: string) => Response.json({ message }, { status, headers: protection });
const missing = () => problem(404, 'That released certificate is no longer available.');
const unavailable = () => problem(503, 'The certificate PDF is unavailable right now.');

export async function GET(request: NextRequest, { params }: { params: Promise<{ schoolId: string }> }) {
  try {
    if (!isPrivatePdfNavigation(request.headers, appOrigin()) ||
      request.headers.get('x-eduverse-certificate-download') !== '1' ||
      request.headers.get('accept') !== 'application/pdf' ||
      [request.headers.get('purpose'), request.headers.get('sec-purpose')].some((value) => /prefetch|prerender/i.test(value ?? '')))
      return problem(403, 'Open the certificate in Eduverse and choose Download PDF.');
    const school = schoolIdSchema.safeParse((await params).schoolId);
    const selector = parseCertificateDownload(request.nextUrl.searchParams);
    if (!school.success || !selector) return missing();
    const token = await sessionToken();
    if (!token) return problem(401, 'Sign in again before downloading the certificate.');
    if (!(await memberships(token)).some(({ id }) => id === school.data)) return missing();
    const selected = await openCertificateSelection(key(), selector, token, school.data);
    if (selected?.kind !== 'detail') return missing();
    const capability = await memberCertificateCapability(token, school.data);
    if (!capability.enabled) return missing();
    if (!capability.pdfAvailable) return unavailable();
    await proveCertificateOwner(token, school.data, selected.owner, true);
    const before = await readMemberCertificate(token, school.data, selected.owner, selected.certificate);
    const bytes = await memberCertificatePdf(token, school.data, selected.owner, selected.certificate, request.signal);
    // Do not send bytes if access or the released exact snapshot changed during the upstream render/stream.
    await proveCertificateOwner(token, school.data, selected.owner, true);
    const after = await readMemberCertificate(token, school.data, selected.owner, selected.certificate);
    if (JSON.stringify(before) !== JSON.stringify(after)) return missing();
    return new Response(bytes, { headers: { ...protection, 'Content-Type': 'application/pdf', 'Content-Length': String(bytes.byteLength),
      'Content-Disposition': 'attachment; filename="' + CERTIFICATE_PDF_NAME + '"' } });
  } catch (cause) {
    if (cause instanceof ApiError && cause.status === 401) return problem(401, 'Sign in again before downloading the certificate.');
    if (cause instanceof ApiError && [403, 404].includes(cause.status)) return missing();
    return unavailable();
  }
}
