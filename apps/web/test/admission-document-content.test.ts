import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  boundedDocumentBody, DOCUMENT_BYTES, DOCUMENT_CONFIRM_HEADER, documentAvailability, documentDownloadName,
  DocumentBodyError, documentIntentReceipt, isDocumentRequest, matchesDocumentSignature,
} from '../lib/admission-document-content-contracts.ts';

test('synthetic approval is state-consistent and storage keys never leave DTO', () => {
  assert.equal(documentAvailability.safeParse({ state: 'SCANNING', canUpload: false, canDownload: true }).success, false);
  assert.equal(documentAvailability.safeParse({ state: 'CLEAN', canUpload: true, canDownload: true }).success, false);
  assert.equal(documentAvailability.safeParse({ state: 'CLEAN', canUpload: false, canDownload: false }).success, true);
  const id = '1e8435c1-9da1-4969-904b-f1e021ab810f';
  assert.deepEqual(documentIntentReceipt.parse({ id, state: 'PENDING', objectKey: 'private' }), { id, state: 'PENDING' });
  assert.equal(documentDownloadName('image/jpeg'), 'Eduverse-Synthetic-Admission-Document.jpg');
});
test('claimed media type must match body signature', () => {
  const bytes = new TextEncoder().encode('%PDF-test-content');
  assert(matchesDocumentSignature('application/pdf', bytes));
  assert(!matchesDocumentSignature('image/jpeg', bytes));
  assert(!matchesDocumentSignature('image/png', new Uint8Array(4)));
});
test('only same-origin confirmed upload and user-activated same-origin download pass', () => {
  const origin = 'https://example.test';
  const upload = new Headers({ origin, 'sec-fetch-site': 'same-origin', 'sec-fetch-mode': 'same-origin', 'sec-fetch-dest': 'empty' });
  assert(!isDocumentRequest(upload, origin, true));
  upload.set(DOCUMENT_CONFIRM_HEADER, 'yes');
  assert(isDocumentRequest(upload, origin, true));
  upload.set('origin', 'https://foreign.example.test');
  assert(!isDocumentRequest(upload, origin, true));
  const download = new Headers({ 'sec-fetch-site': 'same-origin', 'sec-fetch-mode': 'navigate', 'sec-fetch-dest': 'document' });
  assert(!isDocumentRequest(download, origin, false));
  download.set('sec-fetch-user', '?1');
  assert(isDocumentRequest(download, origin, false));
  download.set('sec-fetch-site', 'same-site');
  assert(!isDocumentRequest(download, origin, false));
});
test('bounded transfer rejects length mismatch, oversized chunked body, compressed input, and abort', async () => {
  const body = new Uint8Array([1, 2, 3]);
  assert.deepEqual(await boundedDocumentBody(new Response(body)), body);
  await assert.rejects(boundedDocumentBody(new Response(body, { headers: { 'content-length': '7' } })),
    (error: DocumentBodyError) => error.status === 400);
  await assert.rejects(boundedDocumentBody(new Response(body), 2), (error: DocumentBodyError) => error.status === 413);
  await assert.rejects(boundedDocumentBody(new Response(body, { headers: { 'content-length': String(DOCUMENT_BYTES + 1) } })),
    (error: DocumentBodyError) => error.status === 413);
  await assert.rejects(boundedDocumentBody(new Response(body, { headers: { 'content-encoding': 'gzip' } })),
    (error: DocumentBodyError) => error.status === 400);
  const abort = new AbortController();
  const slow = new Response(new ReadableStream({ start: () => {} }));
  const pending = boundedDocumentBody(slow, DOCUMENT_BYTES, abort.signal);
  abort.abort();
  await assert.rejects(pending, { name: 'AbortError' });
});
