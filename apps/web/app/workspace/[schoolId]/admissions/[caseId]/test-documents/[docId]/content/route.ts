import type { NextRequest } from 'next/server';
import { downloadSyntheticDocument, hasSyntheticDocuments, syntheticDocumentAvailability, uploadSyntheticDocument } from '../../../../../../../../lib/admission-document-content-api';
import {
  boundedDocumentBody, DocumentBodyError, documentDownloadName, documentMime, isDocumentRequest, matchesDocumentSignature,
} from '../../../../../../../../lib/admission-document-content-contracts';
import { ApiError, memberships } from '../../../../../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../../../../../lib/auth';
import { schoolIdSchema } from '../../../../../../../../lib/contracts';

export const dynamic = 'force-dynamic';
const privateHeaders = {
  'Cache-Control': 'private, no-store',
  'X-Content-Type-Options': 'nosniff',
  'X-Robots-Tag': 'noindex, nofollow',
  'Cross-Origin-Resource-Policy': 'same-origin',
  'Content-Security-Policy': "default-src 'none'; sandbox",
};
const problem = (status: number, message: string) => Response.json({ message }, { status, headers: privateHeaders });
const unavailable = () => problem(404, 'The exact test document content is unavailable.');
const signIn = () => problem(401, 'Sign in again to continue.');
const busy = () => problem(503, 'Test document storage is temporarily unavailable.');
const alreadyBound = () => problem(409, 'This test slot is no longer pending.');
const unsupported = () => problem(415, 'Choose a supported synthetic PDF, PNG, or JPEG.');

let transfers = 0;
async function transfer(request: NextRequest, params: Promise<{schoolId: string; caseId: string; docId: string}>, upload: boolean) {
  try {
    // The handler is same-origin only. No Next prefetch, embed, or unactivated download may retrieve it.
    if (!isDocumentRequest(request.headers, appOrigin(), upload))
      return problem(403, 'Open this exact test slot in Eduverse to continue.');
    if (request.nextUrl.search || request.headers.has('range')) return unavailable();
    const raw = await params;
    const [school, admission, doc] = [raw.schoolId, raw.caseId, raw.docId].map((value) => schoolIdSchema.safeParse(value));
    if (!school.success || !admission.success || !doc.success) return unavailable();
    const token = await sessionToken();
    if (!token) return signIn();
    const tenant = (await memberships(token)).find((item) => item.id === school.data);
    if (!tenant?.permissions.includes('admissions.read') || !tenant.permissions.includes('admissions.documents.manage') ||
        !await hasSyntheticDocuments(token, school.data, admission.data)) return unavailable();
    const exact = await syntheticDocumentAvailability(token, school.data, admission.data, doc.data);
    if ((!upload && !exact.canDownload) || (upload && !exact.canUpload && exact.state === 'PENDING')) return unavailable();
    if (upload && !exact.canUpload) return alreadyBound();
    if (transfers >= 4) return busy();
    transfers++;
    try {
      if (!upload) {
        const { mime, bytes } = await downloadSyntheticDocument(token, school.data, admission.data, doc.data, request.signal);
        request.signal.throwIfAborted();
        return new Response(bytes, {
          headers: { ...privateHeaders, 'Content-Type': mime, 'Content-Length': String(bytes.byteLength),
            'Content-Disposition': 'attachment; filename="' + documentDownloadName(mime) + '"' },
        });
      }
      const mime = documentMime.safeParse(request.headers.get('content-type'));
      if (!mime.success) return unsupported();
      let bytes: Uint8Array<ArrayBuffer>;
      try {
        bytes = await boundedDocumentBody(request, undefined, AbortSignal.any([request.signal, AbortSignal.timeout(15_000)]));
      } catch (error) {
        if (error instanceof DocumentBodyError)
          return error.status === 413 ? problem(413, 'Test file exceeds 10 MiB.') : problem(400, 'Test file body is invalid or incomplete.');
        throw error;
      }
      if (!matchesDocumentSignature(mime.data, bytes)) return unsupported();
      const receipt = await uploadSyntheticDocument(token, school.data, admission.data, doc.data, mime.data, bytes, request.signal);
      return Response.json(receipt, { status: 201, headers: privateHeaders });
    } finally { transfers--; }
  } catch (error) {
    if (error instanceof ApiError) {
      if (error.status === 401) return signIn();
      if (error.status === 403 || error.status === 404) return unavailable();
      if (upload && error.status === 409) return alreadyBound();
      if (upload && error.status === 413) return problem(413, 'Test file exceeds 10 MiB.');
      if (upload && error.status === 415) return unsupported();
    }
    return busy();
  }
}
type Context = { params: Promise<{ schoolId: string; caseId: string; docId: string }> };
export const PUT = (request: NextRequest, context: Context) => transfer(request, context.params, true);
export const GET = (request: NextRequest, context: Context) => transfer(request, context.params, false);
