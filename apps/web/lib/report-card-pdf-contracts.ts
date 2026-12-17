import { familyReportQuery } from './family-report-card-contracts.ts';

export const MAX_REPORT_PDF_BYTES = 3_000_000;
export const REPORT_PDF_NAME = 'Eduverse-Report-Card.pdf';
const knownParams = new Set(['mode', 'child', 'childAfter', 'report', 'version', 'after']);

export function parseReportPdfRequest(search: URLSearchParams) {
  const fields: Record<string, string> = Object.create(null);
  for (const [key, value] of search) {
    if (!knownParams.has(key) || Object.hasOwn(fields, key)) return null;
    fields[key] = value;
  }
  const value = familyReportQuery.safeParse(fields);
  if (!value.success || !value.data.report || value.data.version === undefined || !value.data.mode) return null;
  return value.data;
}

export function isPrivatePdfNavigation(headers: Headers, origin: string) {
  const site = headers.get('sec-fetch-site');
  const suppliedOrigin = headers.get('origin');
  const referer = headers.get('referer');
  if (site && site !== 'same-origin') return false;
  if (suppliedOrigin && suppliedOrigin !== origin) return false;
  if (referer) {
    try { if (new URL(referer).origin !== origin) return false; }
    catch { return false; }
  }
  return site === 'same-origin' || suppliedOrigin === origin || !!referer;
}

const privatePdfCacheDirectives = new Set(['no-store', 'private', 'no-cache', 'max-age=0', 'must-revalidate']);

export function hasExactPrivatePdfCacheControl(headers: Headers) {
  const directives = headers.get('cache-control')?.split(',').map(part => part.trim().toLowerCase()) ?? [];
  const distinct = new Set(directives);
  return distinct.has('no-store') && distinct.size === directives.length &&
    directives.every(directive => privatePdfCacheDirectives.has(directive));
}

export function isWholePrivateReportPdf(response: Pick<Response, 'status' | 'headers'>) {
  return response.status === 200 && response.headers.get('content-type') === 'application/pdf' &&
    !response.headers.has('content-range') && hasExactPrivatePdfCacheControl(response.headers);
}

export function looksLikeReportPdf(bytes: Uint8Array) {
  if (bytes.byteLength < 16 || bytes.byteLength > MAX_REPORT_PDF_BYTES) return false;
  const prefix = String.fromCharCode(...bytes.subarray(0, 9));
  if (!/^%PDF-[0-9]\.[0-9][\r\n]/.test(prefix)) return false;
  const suffix = String.fromCharCode(...bytes.subarray(Math.max(0, bytes.length - 32)));
  return /%%EOF[\t\r\n ]*$/.test(suffix);
}
