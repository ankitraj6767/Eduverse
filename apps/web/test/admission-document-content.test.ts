import assert from 'node:assert/strict';
import { test } from 'node:test';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import ts from 'typescript';
import {
  boundedDocumentBody, DOCUMENT_BYTES, DOCUMENT_CONFIRM_HEADER, documentAvailability, documentDownloadName,
  DocumentBodyError, documentIntentReceipt, isDocumentRequest, matchesDocumentSignature,
} from '../lib/admission-document-content-contracts.ts';

test('synthetic approval is state-consistent and storage keys never leave DTO', () => {
  assert.equal(documentAvailability.safeParse({ state: 'SCANNING', canUpload: false, canDownload: true }).success, false);
  assert.equal(documentAvailability.safeParse({ state: 'CLEAN', canUpload: true, canDownload: true }).success, false);
  assert.equal(documentAvailability.safeParse({ state: 'PENDING', canUpload: true, canDownload: false }).success, true);
  assert.equal(documentAvailability.safeParse({ state: 'PENDING', canUpload: false, canDownload: false }).success, false);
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

test('exact authorized attachment buffers complete bytes and rejects a truncated 200 without a receipt', async () => {
  const web = fileURLToPath(new URL('../', import.meta.url));
  const external = createRequire(import.meta.url);
  const origin = 'https://eduverse.example.test';
  const upstream = 'http://127.0.0.1:8080';
  const token = 'synthetic-staff-only';
  const schoolId = 'e8f43c41-8efe-48b0-ac88-000000000001';
  const caseId = 'e8f43c41-8efe-48b0-ac88-000000000002';
  const docId = 'e8f43c41-8efe-48b0-ac88-000000000003';
  const idParams = { schoolId, caseId, docId };
  const portal = `${origin}/workspace/${schoolId}/admissions/${caseId}/test-documents/${docId}/content`;
  const admission = `/api/v1/schools/${schoolId}/admission-cases/${caseId}`;
  const binary = `${admission}/documents/${docId}/content`;
  const exactPaths = ['/api/v1/me/schools', admission + '/document-content-capability', binary + '/availability', binary];
  const bytes = Uint8Array.from(Buffer.from(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGMwTpv5HwAENAIyWy0K4AAAAABJRU5ErkJggg==', 'base64',
  ));
  for (const truncated of [false, true]) {
    const calls: string[] = [];
    const fetchFixture: typeof fetch = async (url, options) => {
      assert.ok(url instanceof URL && url.origin === upstream && !url.search);
      assert.equal(options?.method, 'GET');
      assert.equal(options?.body, undefined);
      assert.equal(options?.cache, 'no-store');
      assert.equal(new Headers(options?.headers).get('Authorization'), 'Bearer ' + token);
      calls.push(url.pathname);
      if (url.pathname === exactPaths[0]) return Response.json([{
        id: schoolId, slug: 'synthetic-school', displayName: 'Synthetic school',
        permissions: ['admissions.read', 'admissions.documents.manage'],
      }]);
      if (url.pathname === exactPaths[1]) return Response.json({ enabled: true });
      if (url.pathname === exactPaths[2]) return Response.json({ state: 'CLEAN', canUpload: false, canDownload: true });
      assert.equal(url.pathname, binary);
      return new Response(new ReadableStream({
        start(controller) {
          controller.enqueue(bytes.slice(0, 9)); // PNG signature is intact in both arms.
          if (!truncated) controller.enqueue(bytes.slice(9));
          controller.close();
        },
      }), { headers: { 'Content-Type': 'image/png', 'Content-Length': String(bytes.byteLength), 'Cache-Control': 'no-store' } });
    };
    const cache = new Map<string, Record<string, unknown>>();
    function load(file: string): Record<string, unknown> {
      const existing = cache.get(file);
      if (existing) return existing;
      const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
        fileName: file, reportDiagnostics: true,
        compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, ignoreDeprecations: '6.0' },
      });
      assert.deepEqual(diagnostics, []);
      const module = { exports: {} };
      cache.set(file, module.exports);
      const requireFixture = (name: string): unknown => {
        if (name === 'server-only') return {};
        if (!name.startsWith('.')) return external(name);
        const path = resolve(dirname(file), name);
        if (path === resolve(web, 'lib/auth')) return { sessionToken: async () => token, appOrigin: () => origin };
        return load(path + '.ts');
      };
      compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
        requireFixture, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: upstream } },
      );
      return module.exports;
    }
    const { GET } = load(resolve(web, 'app/workspace/[schoolId]/admissions/[caseId]/test-documents/[docId]/content/route.ts')) as
      typeof import('../app/workspace/[schoolId]/admissions/[caseId]/test-documents/[docId]/content/route.ts');
    const request = Object.assign(new Request(portal, { headers: {
      'sec-fetch-site': 'same-origin', 'sec-fetch-mode': 'navigate', 'sec-fetch-dest': 'document', 'sec-fetch-user': '?1',
    } }), { nextUrl: new URL(portal) }) as Parameters<typeof GET>[0];
    const reply = await GET(request, { params: Promise.resolve(idParams) });
    assert.deepEqual(calls, exactPaths);
    assert.equal(reply.headers.get('cache-control'), 'private, no-store');
    assert.equal(reply.headers.get('x-content-type-options'), 'nosniff');
    if (truncated) {
      assert.equal(reply.status, 503);
      assert.equal(reply.headers.get('content-disposition'), null);
      assert.deepEqual(await reply.json(), { message: 'Test document storage is temporarily unavailable.' });
    } else {
      assert.equal(reply.status, 200);
      assert.equal(reply.headers.get('content-type'), 'image/png');
      assert.equal(reply.headers.get('content-length'), String(bytes.byteLength));
      assert.equal(reply.headers.get('content-disposition'), 'attachment; filename="Eduverse-Synthetic-Admission-Document.png"');
      assert.deepEqual(new Uint8Array(await reply.arrayBuffer()), bytes);
    }
    assert.deepEqual([...reply.headers.keys()].sort(), [
      'cache-control', ...(!truncated ? ['content-disposition', 'content-length'] : []),
      'content-security-policy', 'content-type', 'cross-origin-resource-policy', 'x-content-type-options', 'x-robots-tag',
    ]);
  }
});
