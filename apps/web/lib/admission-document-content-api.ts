import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import {
  boundedDocumentBody, DOCUMENT_PAGE_SIZE, documentAvailability, documentGate, documentIntentReceipt,
  documentMime, documentStatus, documentUploadReceipt, matchesDocumentSignature, type DocumentMime,
} from './admission-document-content-contracts';

const casePath = (school: string, caseId: string) =>
  '/api/v1/schools/' + z.uuid().parse(school) + '/admission-cases/' + z.uuid().parse(caseId);
const contentPath = (school: string, caseId: string, docId: string) =>
  casePath(school, caseId) + '/documents/' + z.uuid().parse(docId) + '/content';

export async function hasSyntheticDocuments(token: string, school: string, caseId: string) {
  try {
    return documentGate.safeParse(await (await response(casePath(school, caseId) + '/document-content-capability', token)).json()).success;
  } catch (error) {
    if (error instanceof ApiError && (error.status === 403 || error.status === 404)) return false;
    throw error;
  }
}
export async function syntheticDocuments(token: string, school: string, caseId: string, after: string | undefined) {
  const query = new URLSearchParams({ limit: String(DOCUMENT_PAGE_SIZE + 1) });
  if (after) query.set('after', z.uuid().parse(after));
  return z.array(documentStatus).max(DOCUMENT_PAGE_SIZE + 1).parse(await (await response(
    casePath(school, caseId) + '/documents?' + query, token,
  )).json());
}
export async function newSyntheticDocument(token: string, school: string, caseId: string, label: string) {
  const res = await response(casePath(school, caseId) + '/document-intents', token, { label }, 'POST');
  if (res.status !== 201) throw new Error('Unexpected synthetic document status');
  return documentIntentReceipt.parse(await res.json());
}
export class IncompleteSyntheticDocumentAvailability extends Error {
  constructor() { super('Incomplete test document availability'); }
}
export async function syntheticDocumentAvailability(token: string, school: string, caseId: string, docId: string) {
  const result = await response(contentPath(school, caseId, docId) + '/availability', token);
  if (result.status !== 200 || result.headers.has('content-range')) {
    void result.body?.cancel().catch(() => {});
    throw new IncompleteSyntheticDocumentAvailability();
  }
  return documentAvailability.parse(await result.json());
}
async function binaryRequest(token: string, school: string, caseId: string, docId: string, signal: AbortSignal,
    upload?: { mime: DocumentMime; bytes: Uint8Array<ArrayBuffer> }) {
  const base = new URL(process.env.EDUVERSE_API_ORIGIN ?? 'http://localhost:8080');
  if (!['http:', 'https:'].includes(base.protocol) || base.username || base.password || base.search || base.hash)
    throw new Error('Invalid API origin');
  const result = await fetch(new URL(contentPath(school, caseId, docId), base.origin), {
    method: upload ? 'PUT' : 'GET', redirect: 'error', cache: 'no-store',
    signal: AbortSignal.any([signal, AbortSignal.timeout(20_000)]),
    headers: {
      Accept: upload ? 'application/json' : documentMime.options.join(', '),
      Authorization: 'Bearer ' + token,
      ...(upload ? { 'Content-Type': upload.mime } : {}),
    },
    body: upload?.bytes,
  });
  if (result.status !== (upload ? 201 : 200)) {
    await result.body?.cancel().catch(() => {});
    throw new ApiError(result.status);
  }
  return result;
}
export async function uploadSyntheticDocument(token: string, school: string, caseId: string, docId: string,
    mime: DocumentMime, bytes: Uint8Array<ArrayBuffer>, signal: AbortSignal) {
  const result = await binaryRequest(token, school, caseId, docId, signal, { mime, bytes });
  // Keep receipt bounded too; don't read an arbitrary unexpected upstream response.
  const receipt = documentUploadReceipt.parse(JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(
    await boundedDocumentBody(result, 1_024),
  )));
  if (receipt.id !== docId) throw new Error('Unexpected synthetic document receipt');
  return receipt;
}
export async function downloadSyntheticDocument(token: string, school: string, caseId: string, docId: string,
    signal: AbortSignal) {
  const result = await binaryRequest(token, school, caseId, docId, signal);
  // The native exact-success path sends bare no-store. A range or canceled request is not an attachment.
  if (signal.aborted || result.headers.has('content-range') ||
      result.headers.get('cache-control')?.trim().toLowerCase() !== 'no-store') {
    await result.body?.cancel().catch(() => {});
    throw new Error('Incomplete synthetic attachment response');
  }
  const mime = documentMime.safeParse(result.headers.get('content-type'));
  if (!mime.success) {
    await result.body?.cancel().catch(() => {});
    throw new Error('Invalid synthetic attachment type');
  }
  const bytes = await boundedDocumentBody(result, undefined, signal);
  signal.throwIfAborted();
  if (!matchesDocumentSignature(mime.data, bytes)) throw new Error('Invalid synthetic attachment bytes');
  return { mime: mime.data, bytes };
}
