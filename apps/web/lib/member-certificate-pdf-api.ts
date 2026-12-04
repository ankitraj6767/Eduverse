import 'server-only';

import { ApiError } from './api';
import { exactMemberCertificatePath } from './member-certificate-api';
import type { CertificateIdentity } from './member-certificate-contracts';
import { looksLikeReportPdf, MAX_REPORT_PDF_BYTES } from './report-card-pdf-contracts';

export async function memberCertificatePdf(token: string, school: string, owner: CertificateIdentity, certificate: string, signal: AbortSignal) {
  const base = new URL(process.env.EDUVERSE_API_ORIGIN ?? 'http://localhost:8080');
  if (!['https:', 'http:'].includes(base.protocol) || base.username || base.password || base.search || base.hash)
    throw new Error('Invalid API origin');
  const endpoint = new URL(exactMemberCertificatePath(school, owner, certificate) + '/pdf', base.origin);
  const result = await fetch(endpoint, {
    method: 'GET', redirect: 'error', cache: 'no-store', signal: AbortSignal.any([signal, AbortSignal.timeout(16_000)]),
    headers: { Accept: 'application/pdf', Authorization: 'Bearer ' + token },
  });
  if (!result.ok) {
    await result.body?.cancel().catch(() => {});
    throw new ApiError(result.status);
  }
  const contentType = result.headers.get('content-type')?.split(';', 1)[0].trim().toLowerCase();
  const length = result.headers.get('content-length');
  if (result.status !== 200 || result.headers.has('content-range') || contentType !== 'application/pdf' || !result.body ||
      (length !== null && (!/^\d{1,7}$/.test(length) || Number(length) < 16 || Number(length) > MAX_REPORT_PDF_BYTES))) {
    await result.body?.cancel().catch(() => {});
    throw new Error('Invalid private certificate response');
  }
  const reader = result.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  try {
    for (;;) {
      const next = await reader.read();
      if (next.done) break;
      total += next.value.byteLength;
      if (total > MAX_REPORT_PDF_BYTES) throw new Error('Private certificate exceeds file limit');
      chunks.push(next.value);
    }
  } finally { await reader.cancel().catch(() => {}); reader.releaseLock(); }
  const encoding = result.headers.get('content-encoding');
  if (length !== null && (!encoding || encoding.toLowerCase() === 'identity') && total !== Number(length))
    throw new Error('Incomplete certificate response');
  const file = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) { file.set(chunk, offset); offset += chunk.byteLength; }
  if (!looksLikeReportPdf(file)) throw new Error('Invalid certificate file');
  return file;
}
