import 'server-only';
import { z } from 'zod';
import { ApiError } from './api';
import type { FamilyReportSummary } from './family-report-card-contracts';
import { looksLikeReportPdf, MAX_REPORT_PDF_BYTES } from './report-card-pdf-contracts';

const privatePdfCacheDirectives = new Set(['no-store', 'private', 'no-cache', 'max-age=0', 'must-revalidate']);

export function hasExactPrivatePdfCacheControl(headers: Headers) {
  const directives = headers.get('cache-control')?.split(',').map(part => part.trim().toLowerCase()) ?? [];
  const distinct = new Set(directives);
  return distinct.has('no-store') && distinct.size === directives.length &&
    directives.every(directive => privatePdfCacheDirectives.has(directive));
}

export async function releasedReportPdf(token: string, schoolId: string, selected: FamilyReportSummary, child: string | undefined, signal: AbortSignal) {
  const base = new URL(process.env.EDUVERSE_API_ORIGIN ?? 'http://localhost:8080');
  if (!['http:', 'https:'].includes(base.protocol) || base.username || base.password || base.search || base.hash)
    throw new Error('Invalid API origin');
  const upstream = new URL('/api/v1/schools/' + z.uuid().parse(schoolId) + '/academic-years/' +
    z.uuid().parse(selected.yearId) + '/terms/' + z.uuid().parse(selected.termId) + '/my-report-card' +
    (child ? '/children/' + z.uuid().parse(child) : '') + '/pdf', base.origin);
  const version = String(selected.version);
  upstream.searchParams.set('version', version);
  // The linked-child native endpoint can bind the PDF to the same report selected in the list.
  // The own-student PDF endpoint does not implement this opt-in contract.
  const selection = child ? {
    'X-Eduverse-Report-Cursor': z.uuid().parse(selected.cursor).toLowerCase(),
    'X-Eduverse-Report-Version': version,
  } : undefined;
  const upstreamSignal = AbortSignal.any([signal, AbortSignal.timeout(16_000)]);
  const result = await fetch(upstream, {
    method: 'GET', redirect: 'error', cache: 'no-store', signal: upstreamSignal,
    headers: { Accept: 'application/pdf', Authorization: 'Bearer ' + token, ...selection },
  });
  if (!result.ok) {
    await result.body?.cancel().catch(() => {});
    throw new ApiError(result.status);
  }
  // Exact linked PDFs require the native selection marker and its no-store
  // response contract. Never read, forward, or retry unverified bytes.
  if (selection && (result.headers.get('X-Eduverse-Report-Selection') !== 'exact-v1' ||
      !hasExactPrivatePdfCacheControl(result.headers))) {
    await result.body?.cancel().catch(() => {});
    throw new Error('Unverified exact report PDF envelope');
  }
  const type = result.headers.get('content-type')?.split(';', 1)[0].trim().toLowerCase();
  const length = result.headers.get('content-length');
  if (result.status !== 200 || result.headers.has('content-range') || type !== 'application/pdf' || !result.body ||
      (length !== null && (!/^\d{1,7}$/.test(length) || Number(length) < 16 || Number(length) > MAX_REPORT_PDF_BYTES))) {
    await result.body?.cancel().catch(() => {});
    throw new Error('Invalid report PDF response');
  }
  const reader = result.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  try {
    for (;;) {
      const next = await reader.read();
      if (next.done) break;
      total += next.value.byteLength;
      if (total > MAX_REPORT_PDF_BYTES) throw new Error('Report PDF exceeds limit');
      chunks.push(next.value);
    }
  } finally {
    await reader.cancel().catch(() => {});
    reader.releaseLock();
  }
  const encoding = result.headers.get('content-encoding');
  if (length !== null && (!encoding || encoding.toLowerCase() === 'identity') && total !== Number(length))
    throw new Error('Incomplete report PDF');
  const file = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) { file.set(chunk, offset); offset += chunk.byteLength; }
  if (!looksLikeReportPdf(file)) throw new Error('Invalid report PDF bytes');
  return file;
}
