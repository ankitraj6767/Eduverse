import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';

const web = fileURLToPath(new URL('../', import.meta.url));
const external = createRequire(import.meta.url);
const id = (n: number) => '1b853d80-cb19-4821-9cca-' + String(n).padStart(12, '0');
const [schoolId, caseId, docId, siblingCase] = [1, 2, 3, 4].map(id) as [string, string, string, string];
const scope = 'app/workspace/[schoolId]/admissions/[caseId]/test-documents/[docId]';
const origin = 'http://127.0.0.1:8080';
const member = '/api/v1/me/schools';
const base = (admission: string) => '/api/v1/schools/' + schoolId + '/admission-cases/' + admission;
const gate = (admission: string) => base(admission) + '/document-content-capability';
const list = base(caseId) + '/documents';
const content = list + '/' + docId + '/content';
const availability = content + '/availability';
const slotUrl = (admission: string) => '/workspace/' + schoolId + '/admissions/' + admission + '/test-documents/' + docId;
const clean = { state: 'CLEAN', canUpload: false, canDownload: true };
const denied = new Error('Unexpected page denial');

function fixture() {
  const calls: string[] = [];
  const state = { grant: true, enabled: true, availability: clean, finalStatus: 404,
    attachment: undefined as Response | undefined };
  const cached = new Map<string, Record<string, unknown>>();
  const fetchFixture: typeof fetch = async (url, options) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, origin);
    assert.equal(options?.method, 'GET');
    assert.equal(options?.cache, 'no-store');
    assert.equal(options?.body, undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'), 'Bearer synthetic-staff');
    calls.push(url.pathname);
    switch (url.pathname) {
      case member:
        return Response.json([{ id: schoolId, slug: 'synthetic', displayName: 'Synthetic', permissions:
          ['admissions.read', ...(state.grant ? ['admissions.documents.manage'] : [])] }]);
      case gate(caseId):
        return state.enabled ? Response.json({ enabled: true }) : new Response(null, { status: 404 });
      case gate(siblingCase):
        return new Response(null, { status: 404 });
      case list:
        assert.equal(url.searchParams.get('limit'), '17');
        return Response.json([{ id: docId, label: 'Fictional intake slot', state: 'CLEAN' }]);
      case availability:
        return Response.json(state.availability);
      case content:
        // Deny at the last hop unless a test explicitly supplies a binary response.
        return state.attachment ?? Response.json({ detail: 'Private upstream marker' }, { status: state.finalStatus });
      default:
        return assert.fail('Unexpected request: ' + url.pathname);
    }
  };
  function load(file: string): Record<string, unknown> {
    const prior = cached.get(file);
    if (prior) return prior;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), { fileName: file, reportDiagnostics: true,
      compilerOptions: { module: ts.ModuleKind.CommonJS, jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022,
        esModuleInterop: true, ignoreDeprecations: '6.0' } });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    cached.set(file, module.exports);
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })((name: string) => {
      if (name === 'server-only') return {};
      if (name === 'next/navigation') return { notFound: () => { throw denied; }, redirect: () => { throw denied; } };
      if (name === 'next/link') return ({ children, href }: { children?: ReactNode; href: string }) => createElement('a', { href }, children);
      if (!name.startsWith('.')) return external(name);
      const path = resolve(dirname(file), name);
      if (path === resolve(web, 'lib/auth')) return { appOrigin: () => origin, sessionToken: async () => 'synthetic-staff' };
      if (path === resolve(web, scope, 'upload-form')) return { SyntheticUploadForm: () => assert.fail('No upload in read-only proof') };
      return load([path, path + '.ts', path + '.tsx'].find(existsSync) ?? path);
    }, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: origin } });
    return module.exports;
  }
  return { calls, state, async render() {
    const { default: page } = load(resolve(web, scope, 'page.tsx')) as typeof import(
      '../app/workspace/[schoolId]/admissions/[caseId]/test-documents/[docId]/page');
    return renderToStaticMarkup(await page({
      params: Promise.resolve({ schoolId, caseId, docId }), searchParams: Promise.resolve({}),
    }));
  }, async follow(admission = caseId, signal = new AbortController().signal) {
    const { GET } = load(resolve(web, scope, 'content/route.ts')) as typeof import(
      '../app/workspace/[schoolId]/admissions/[caseId]/test-documents/[docId]/content/route');
    const url = new URL(slotUrl(admission) + '/content', origin);
    // Browser-shaped headers enable only ordinary GET entry. No real session or navigation here.
    return GET({
      nextUrl: url, signal, headers: new Headers({
        'sec-fetch-site': 'same-origin', 'sec-fetch-mode': 'navigate', 'sec-fetch-dest': 'document', 'sec-fetch-user': '?1',
      }),
    } as Parameters<typeof GET>[0], { params: Promise.resolve({ schoolId, caseId: admission, docId }) });
  } };
}

async function unavailable(response: Response) {
  assert.equal(response.status, 404);
  assert.equal(response.headers.get('cache-control'), 'private, no-store');
  assert.equal(response.headers.get('content-disposition'), null);
  assert.match(response.headers.get('content-type') ?? '', /^application\/json\b/);
  assert.deepEqual(await response.json(), { message: 'The exact test document content is unavailable.' });
}

async function openedClean(f: ReturnType<typeof fixture>) {
  const html = await f.render();
  assert.ok(html.includes('href="' + slotUrl(caseId) + '/content">Download exact clean test file</a>'));
  assert.match(html, /A clean scan is not a staff review or an admissions decision/);
  assert.deepEqual(f.calls.splice(0), [member, gate(caseId), availability, list]);
}

test('a stale clean-slot link cannot fetch bytes after fresh exact availability reports quarantine', async () => {
  const f = fixture();
  await openedClean(f);
  f.state.availability = { state: 'QUARANTINED', canUpload: false, canDownload: false };
  await unavailable(await f.follow());
  assert.deepEqual(f.calls, [member, gate(caseId), availability]);
  const updated = await f.render();
  assert.match(updated, /Quarantined/);
  assert.doesNotMatch(updated, /Download exact clean test file/);
});

test('a stale clean-slot link also closes when a clean verdict no longer has available content', async () => {
  const f = fixture();
  await openedClean(f);
  f.state.availability = { ...clean, canDownload: false };
  await unavailable(await f.follow());
  assert.deepEqual(f.calls, [member, gate(caseId), availability]);
  const updated = await f.render();
  assert.match(updated, /has a clean scan verdict, but no test file is currently available/);
  assert.doesNotMatch(updated, /Download exact clean test file/);
});

test('a clean read followed by final exact content denial produces no attachment or automatic retry', async () => {
  for (const finalStatus of [403, 404]) {
    const f = fixture();
    await openedClean(f);
    f.state.finalStatus = finalStatus;
    await unavailable(await f.follow());
    assert.deepEqual(f.calls, [member, gate(caseId), availability, content]);
  }
});

test('stale link stays closed after current permission or exact case capability disappears', async () => {
  const revoked = fixture();
  await openedClean(revoked);
  revoked.state.grant = false;
  await unavailable(await revoked.follow());
  assert.deepEqual(revoked.calls, [member]);

  const disabled = fixture();
  await openedClean(disabled);
  disabled.state.enabled = false;
  await unavailable(await disabled.follow());
  assert.deepEqual(disabled.calls, [member, gate(caseId)]);

  const wrong = fixture();
  await openedClean(wrong);
  await unavailable(await wrong.follow(siblingCase));
  assert.deepEqual(wrong.calls, [member, gate(siblingCase)]);
});

const png = Buffer.from(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGMwTpv5HwAENAIyWy0K4AAAAABJRU5ErkJggg==',
  'base64',
);

for (const [label, status, range, bytes] of [
  ['partial 206', 206, 'bytes 0-7/' + png.length, png.subarray(0, 8)],
  ['short ranged 200', 200, 'bytes 0-7/' + png.length, png.subarray(0, 8)],
  ['full-size ranged 200', 200, 'bytes 0-' + (png.length - 1) + '/' + png.length, png],
  ['empty range header on 200', 200, '', png],
] as const) {
  test('the exact route does not serve or read an upstream ' + label, async () => {
    const f = fixture();
    await openedClean(f);
    let pulls = 0;
    let cancellations = 0;
    f.state.attachment = new Response(new ReadableStream<Uint8Array>({
      pull(controller) {
        pulls++;
        controller.enqueue(Uint8Array.from(bytes));
        controller.close();
      },
      cancel() { cancellations++; },
    }, { highWaterMark: 0 }), {
      status, headers: { 'content-type': 'image/png', 'content-length': String(bytes.length), 'cache-control': 'no-store', 'content-range': range },
    });

    const received = await f.follow();
    assert.equal(received.status, 503, 'upstream ' + status + ' with range ' + range);
    assert.equal(received.headers.get('cache-control'), 'private, no-store');
    assert.equal(received.headers.get('content-disposition'), null);
    assert.equal(received.headers.get('content-range'), null);
    assert.deepEqual(await received.json(), { message: 'Test document storage is temporarily unavailable.' });
    assert.equal(pulls, 0);
    assert.equal(cancellations, 1);
    assert.deepEqual(f.calls, [member, gate(caseId), availability, content]);
  });
}

test('the same authorized route still returns a complete private attachment after one exact GET', async () => {
  const f = fixture();
  await openedClean(f);
  f.state.attachment = new Response(Uint8Array.from(png), {
    headers: { 'content-type': 'image/png', 'content-length': String(png.length), 'cache-control': 'no-store' },
  });

  const received = await f.follow();
  assert.equal(received.status, 200);
  assert.equal(received.headers.get('cache-control'), 'private, no-store');
  assert.equal(received.headers.get('content-type'), 'image/png');
  assert.equal(received.headers.get('content-length'), String(png.length));
  assert.equal(received.headers.get('content-disposition'), 'attachment; filename="Eduverse-Synthetic-Admission-Document.png"');
  assert.equal(received.headers.get('content-range'), null);
  assert.deepEqual(Buffer.from(await received.arrayBuffer()), png);
  assert.deepEqual(f.calls, [member, gate(caseId), availability, content]);
});

for (const policy of [null, 'public, max-age=120', 'no-cache', 'no-store, public']) {
  test('an exact body with cache policy ' + String(policy) + ' is neither read nor served', async () => {
    const f = fixture();
    let pulls = 0;
    let cancellations = 0;
    f.state.attachment = new Response(new ReadableStream<Uint8Array>({
      pull(controller) {
        pulls++;
        controller.enqueue(Uint8Array.from(png));
        controller.close();
      },
      cancel() { cancellations++; },
    }, { highWaterMark: 0 }), {
      headers: { 'content-type': 'image/png', 'content-length': String(png.length),
        ...(policy === null ? {} : { 'cache-control': policy }) },
    });

    await unavailableAttachment(await f.follow());
    assert.equal(pulls, 0);
    assert.equal(cancellations, 1);
    assert.deepEqual(f.calls, [member, gate(caseId), availability, content]);
  });
}

async function unavailableAttachment(received: Response) {
  assert.equal(received.status, 503);
  assert.equal(received.headers.get('cache-control'), 'private, no-store');
  assert.equal(received.headers.get('content-disposition'), null);
  assert.deepEqual(await received.json(), { message: 'Test document storage is temporarily unavailable.' });
}

test('aborting an active request cancels the buffered native body without forwarding it or retrying', async () => {
  const f = fixture();
  const abort = new AbortController();
  let pulls = 0;
  let cancellations = 0;
  const headers = { 'content-type': 'image/png', 'content-length': String(png.length), 'cache-control': 'no-store' };
  // This mocked fetch intentionally does not couple the stream to its fetch signal. The actual bounded reader
  // must enforce the downstream cancellation itself rather than relying only on its transport adapter.
  f.state.attachment = new Response(new ReadableStream<Uint8Array>({
    pull(controller) {
      if (++pulls === 1) {
        controller.enqueue(Uint8Array.from(png.subarray(0, 8)));
        abort.abort();
      } else {
        controller.enqueue(Uint8Array.from(png.subarray(8)));
        controller.close();
      }
    },
    cancel() { cancellations++; },
  }, { highWaterMark: 0 }), { headers });

  await unavailableAttachment(await f.follow(caseId, abort.signal));
  assert.equal(pulls, 1);
  assert.equal(cancellations, 1);
  assert.deepEqual(f.calls.splice(0), [member, gate(caseId), availability, content]);

  f.state.attachment = new Response(Uint8Array.from(png), { headers });
  const retry = await f.follow();
  assert.equal(retry.status, 200);
  assert.deepEqual(Buffer.from(await retry.arrayBuffer()), png);
  assert.deepEqual(f.calls, [member, gate(caseId), availability, content]);
});
