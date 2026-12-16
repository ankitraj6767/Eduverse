import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { compileFunction } from 'node:vm';
import ts from 'typescript';
import * as zod from 'zod';
import * as reportContracts from '../lib/family-report-card-contracts.ts';
import * as guardianContracts from '../lib/guardian-contracts.ts';
import * as pdfContracts from '../lib/report-card-pdf-contracts.ts';
import * as ownStudentContracts from '../lib/student-homework-contracts.ts';

const bridge = new URL('../app/workspace/[schoolId]/my-report-cards/pdf/route.ts', import.meta.url);
const transport = new URL('../lib/family-report-pdf-api.ts', import.meta.url);
const selection = new URL('../lib/family-report-card-api.ts', import.meta.url);
const compile = (file: URL) => {
  const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
    fileName: file.pathname, reportDiagnostics: true,
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  });
  assert.deepEqual(diagnostics, []);
  return compileFunction(outputText, ['require', 'exports', 'fetch', 'process']);
};
const runBridge = compile(bridge);
const runTransport = compile(transport);
const runSelection = compile(selection);
const id = (n: number) => 'fd080000-0000-4000-8000-' + String(n).padStart(12, '0');
const [school, child, cursor, year, term] = [1, 2, 3, 4, 5].map(id);
const origin = 'https://family.example.test';
const upstream = 'https://backend.example.test';
const report = { cursor, yearId: year, termId: term, termLabel: 'Term', templateLabel: 'Template', version: 2 };
const pdf = new TextEncoder().encode('%PDF-1.7\nSynthetic test bytes\n%%EOF\n');

class ApiError extends Error {
  readonly status: number;
  constructor(status: number) { super('Test API error'); this.status = status; }
}

type Bridge = { GET(request: Request & { nextUrl: URL }, context: { params: Promise<{ schoolId: string }> }): Promise<Response> };
type Input = {
  summaries?: typeof report[];
  children?: string[];
  upstreamHeaders?: Record<string, string>;
  response?: (options: RequestInit) => Promise<Response>;
  listReply?: Response;
  own?: boolean;
};

// Test the exact Web route and its actual PDF adapter with controlled authorization data.
// No authenticated browser, real student records or provider is involved.
function fixture(input: Input = {}) {
  const reads: [string, RequestInit][] = [];
  const outbound: typeof fetch = async (resource, init = {}) => {
    reads.push([String(resource), init]);
    if (input.response) return input.response(init);
    return new Response(pdf, { headers: {
      'Content-Type': 'application/pdf',
      'X-Eduverse-Report-Selection': 'exact-v1',
      'Cache-Control': 'no-store',
      ...input.upstreamHeaders,
    } });
  };
  const adapter = {};
  runTransport((name: string) => {
    if (name === 'server-only') return {};
    if (name === 'zod') return zod;
    if (name === './api') return { ApiError };
    if (name === './report-card-pdf-contracts') return pdfContracts;
    throw new Error('Unexpected PDF transport dependency: ' + name);
  }, adapter, outbound, { env: { EDUVERSE_API_ORIGIN: upstream } });

  const listReads: [string, string][] = [], ownProofReads: [string, string][] = [];
  const ownPath = '/api/v1/schools/' + school + '/my-student';
  const summaries = {} as Pick<typeof import('../lib/family-report-card-api.ts'), 'releasedReportSummaries' | 'reportOwnStudent'>;
  if (input.listReply || input.own) runSelection((name: string) => {
    if (name === 'server-only' || name === './guardian-api') return {};
    if (name === 'zod') return zod;
    if (name === './family-report-card-contracts') return reportContracts;
    if (name === './family-report-pdf-api') return adapter;
    if (name === './student-homework-contracts') return ownStudentContracts;
    if (name === './api') return { response: async (path: string, token: string) => {
      if (path === ownPath) {
        assert.equal(input.own, true, 'guardian request became an own-student request');
        ownProofReads.push([path, token]);
        return Response.json({ displayName: 'Synthetic learner' });
      }
      if (input.own) assert.deepEqual(ownProofReads, [[ownPath, 'synthetic-report-token']]);
      listReads.push([path, token]);
      assert.ok(input.listReply);
      if (!input.listReply.ok) throw new ApiError(input.listReply.status);
      return input.listReply;
    } };
    throw new Error('Unexpected report list dependency: ' + name);
  }, summaries, outbound, { env: {} });

  const route = {} as Bridge;
  runBridge((name: string) => {
    if (name.endsWith('/lib/api')) return { ApiError, memberships: async () => [{ id: school }] };
    if (name.endsWith('/auth')) return { appOrigin: () => origin, sessionToken: async () => 'synthetic-report-token' };
    if (name.endsWith('/contracts')) return { schoolIdSchema: zod.z.uuid() };
    if (name.endsWith('/family-report-card-api')) return {
      reportOwnStudent: summaries.reportOwnStudent,
      reportLinkedChildren: async () => (input.children ?? [child]).map(studentId => ({ studentId })),
      releasedReportSummaries: input.listReply ? summaries.releasedReportSummaries : async () => input.summaries ?? [report],
    };
    if (name.endsWith('/family-report-card-contracts')) return reportContracts;
    if (name.endsWith('/family-report-pdf-api')) return adapter;
    if (name.endsWith('/guardian-contracts')) return guardianContracts;
    if (name.endsWith('/report-card-pdf-contracts')) return pdfContracts;
    throw new Error('Unexpected PDF route dependency: ' + name);
  }, route, outbound, { env: {} });
  const get = (signal?: AbortSignal) => {
    const nextUrl = new URL('/workspace/' + school + '/my-report-cards/pdf', origin);
    nextUrl.search = new URLSearchParams({
      ...(input.own ? {mode: 'student'} : {mode: 'children', child}), report: cursor, version: '2',
    }).toString();
    const req = new Request(nextUrl, { signal, headers: { 'Sec-Fetch-Site': 'same-origin' } });
    return route.GET(Object.assign(req, { nextUrl }), { params: Promise.resolve({ schoolId: school }) });
  };
  return { get, reads, listReads, ownProofReads };
}

async function assertNeutral(res: Response, code: number) {
  assert.equal(res.status, code);
  assert.equal(res.headers.get('Cache-Control'), 'private, no-store');
  assert.equal(res.headers.get('Content-Disposition'), null);
  assert.match(res.headers.get('Content-Type') ?? '', /^application\/json/);
  const body = await res.text();
  assert.doesNotMatch(body, /%PDF|Synthetic test bytes|backend\.example\.test|synthetic-report-token/);
  return body;
}

test('version mismatch and look-ahead-only rows do not reach the report PDF transport', async () => {
  const otherChildren = Array.from({ length: guardianContracts.CHILD_PAGE_SIZE }, (_, n) => id(100 + n));
  const otherReports = Array.from({ length: reportContracts.FAMILY_REPORT_PAGE }, (_, n) => ({ ...report, cursor: id(200 + n) }));
  const states: Input[] = [
    { summaries: [{ ...report, version: 1 }] },
    { children: [...otherChildren, child] },
    { summaries: [...otherReports, report] },
  ];
  const problems = [];
  for (const state of states) {
    const { get, reads } = fixture(state);
    problems.push(await assertNeutral(await get(), 404));
    assert.deepEqual(reads, []);
  }
  assert.equal(new Set(problems).size, 1);
});

test('guardian download forwards only the exact current report and returns its unchanged bytes', async () => {
  const { get, reads } = fixture();
  const res = await get();
  assert.equal(res.status, 200);
  assert.equal(res.headers.get('Cache-Control'), 'private, no-store');
  assert.equal(res.headers.get('Content-Type'), 'application/pdf');
  assert.equal(res.headers.get('Content-Disposition'), 'attachment; filename="Eduverse-Report-Card.pdf"');
  assert.equal(res.headers.get('Content-Length'), String(pdf.length));
  assert.deepEqual(new Uint8Array(await res.arrayBuffer()), pdf);
  assert.equal(reads.length, 1);
  const [[url, options]] = reads;
  assert.equal(url, upstream + '/api/v1/schools/' + school + '/academic-years/' + year + '/terms/' + term + '/my-report-card/children/' + child + '/pdf?version=2');
  assert.equal(options.method, 'GET');
  assert.equal(options.redirect, 'error');
  assert.equal(options.cache, 'no-store');
  const headers = new Headers(options.headers);
  assert.equal(headers.get('X-Eduverse-Report-Cursor'), cursor);
  assert.equal(headers.get('X-Eduverse-Report-Version'), '2');
  assert.equal(headers.get('Accept'), 'application/pdf');
});

test('a PDF click requires the exact current native list envelope before asking to generate bytes', async () => {
  const listPath = '/api/v1/schools/' + school + '/my-report-cards/children/' + child +
    '?limit=' + String(reportContracts.FAMILY_REPORT_PAGE + 1);
  for (const [status, cacheControl, expected, rows] of [
    [200, null, 503, [report]],
    [200, 'public, no-store', 503, [report]],
    [200, 's-maxage=600, no-store', 503, [report]],
    [200, 'ext="stale, no-store"', 503, [report]],
    [200, 'no-store', 200, [report]],
    [200, 'private, NO-STORE', 200, [report]],
    [200, 'no-store', 404, []],
    [401, null, 401, []],
    [403, null, 404, []],
    [404, null, 404, []],
  ] as const) {
    const headers = new Headers();
    if (cacheControl !== null) headers.set('Cache-Control', cacheControl);
    const { get, reads, listReads } = fixture({listReply: Response.json(rows, {status, headers})});
    const result = await get();
    if (expected === 200) {
      assert.equal(result.status, 200);
      assert.deepEqual(new Uint8Array(await result.arrayBuffer()), pdf);
      assert.equal(reads.length, 1);
    } else {
      await assertNeutral(result, expected);
      assert.deepEqual(reads, []);
    }
    assert.deepEqual(listReads, [[listPath, 'synthetic-report-token']]);
  }
});

test('the own-student PDF uses a fresh list without adding the linked-child PDF marker requirement', async () => {
  const ownList = '/api/v1/schools/' + school + '/my-report-cards?limit=' + String(reportContracts.FAMILY_REPORT_PAGE + 1);
  const {get, reads, listReads, ownProofReads} = fixture({own:true, listReply: Response.json([report], {headers:{'Cache-Control':'no-store'}}),
    response: async () => new Response(pdf,{headers:{'Content-Type':'application/pdf','Cache-Control':'no-store'}})});
  const result = await get();
  assert.equal(result.status,200);
  assert.deepEqual(new Uint8Array(await result.arrayBuffer()),pdf);
  assert.deepEqual(ownProofReads,[['/api/v1/schools/' + school + '/my-student','synthetic-report-token']]);
  assert.deepEqual(listReads,[[ownList,'synthetic-report-token']]);
  assert.equal(reads.length,1);
  const [[url, options]] = reads;
  assert.equal(url,upstream+'/api/v1/schools/'+school+'/academic-years/'+year+'/terms/'+term+'/my-report-card/pdf?version=2');
  assert.equal(new Headers(options.headers).has('X-Eduverse-Report-Cursor'),false);
});

test('a version-only upstream acknowledgment never returns PDF bytes or triggers another request', async () => {
  const { get, reads } = fixture({ upstreamHeaders: { 'X-Eduverse-Report-Selection': 'version-only' } });
  await assertNeutral(await get(), 503);
  assert.equal(reads.length, 1);
});

test('exact guardian PDF refuses upstream that cannot prove private no-store before reading any bytes', async () => {
  for (const cacheControl of [
    undefined, '', 'private', 'public, no-store', 's-maxage=600, no-store',
    'no-store, max-age=600', 'no-store=true', 'no-store, NO-STORE',
  ]) {
    let readsFromBody = 0, cancelled = 0;
    const { get, reads } = fixture({
      response: async () => new Response(new ReadableStream<Uint8Array>({
        pull(controller) { readsFromBody++; controller.enqueue(pdf); controller.close(); },
        cancel() { cancelled++; },
      }, { highWaterMark: 0 }), { headers: {
        'Content-Type': 'application/pdf',
        'X-Eduverse-Report-Selection': 'exact-v1',
        ...(cacheControl === undefined ? {} : { 'Cache-Control': cacheControl }),
      } }),
    });
    await assertNeutral(await get(), 503);
    assert.equal(reads.length, 1);
    assert.equal(readsFromBody, 0);
    assert.equal(cancelled, 1);
  }
});

test('native exact guardian no-store matching is case-insensitive and permits private restrictive directives', async () => {
  for (const cacheControl of ['nO-sToRe', 'Private, NO-STORE, max-age=0']) {
    const { get, reads } = fixture({ upstreamHeaders: { 'Cache-Control': cacheControl } });
    const reply = await get();
    assert.equal(reply.status, 200);
    assert.deepEqual(new Uint8Array(await reply.arrayBuffer()), pdf);
    assert.equal(reply.headers.get('Cache-Control'), 'private, no-store');
    assert.equal(reply.headers.get('X-Eduverse-Report-Selection'), null);
    assert.equal(reads.length, 1);
  }
});

test('request cancellation propagates to the exact fetch without a repeat', { timeout: 3_000 }, async () => {
  let started!: () => void;
  const waiting = new Promise<void>(resolve => { started = resolve; });
  const { get, reads } = fixture({ response: async options => {
    const signal = options.signal;
    assert.ok(signal);
    return new Promise((_, reject) => {
      signal.addEventListener('abort', () => reject(signal.reason), { once: true });
      started();
    });
  } });
  const controller = new AbortController();
  const pending = get(controller.signal);
  await waiting;
  controller.abort();
  await assertNeutral(await pending, 503);
  assert.equal(reads.length, 1);
  assert.equal(reads[0][1].signal?.aborted, true);
});


type ReportMethod = (request: Request & { nextUrl: URL }, context: { params: Promise<{ schoolId: string }> }) => Response;
function methodOnlyFixture() {
  const methods = {} as { HEAD: ReportMethod; OPTIONS: ReportMethod };
  // Transfer requires no request fields, permissions, settings or upstream
  // operations. A touched dependency fails even if the status looks correct.
  runBridge((name: string) => new Proxy({}, {
    get() { return assert.fail('Unexpected report dependency for unsupported method: ' + name); },
  }), methods, () => assert.fail('Unsupported method attempted a PDF request'), {});
  return methods;
}

async function assertMethodEnvelope(res: Response, status: number) {
  assert.equal(res.status, status);
  assert.equal(res.body, null);
  assert.equal((await res.arrayBuffer()).byteLength, 0);
  assert.deepEqual(res.headers.get('Allow')?.split(',').map((v) => v.trim()).sort(), ['GET', 'OPTIONS']);
  assert.equal(res.headers.get('Cache-Control'), 'private, no-store');
  assert.equal(res.headers.get('X-Content-Type-Options'), 'nosniff');
  assert.equal(res.headers.get('X-Robots-Tag'), 'noindex, nofollow');
  assert.equal(res.headers.get('Cross-Origin-Resource-Policy'), 'same-origin');
  for (const header of ['Content-Type', 'Content-Length', 'Content-Disposition', 'Content-Range',
    'Location', 'X-Eduverse-Report-Selection', 'Set-Cookie', 'Access-Control-Allow-Origin']) {
    assert.equal(res.headers.has(header), false);
  }
}

test('report PDF HEAD rejects without consuming request data or initializing any report/auth dependency', async () => {
  const { HEAD } = methodOnlyFixture();
  const poison = new Proxy({}, { get() { return assert.fail('Unsupported method inspected input'); } });
  await assertMethodEnvelope(HEAD(poison as Parameters<ReportMethod>[0], poison as Parameters<ReportMethod>[1]), 405);
});

test('report PDF HEAD is uniformly private for exact, absent and mismatched query contexts', async () => {
  const { HEAD } = methodOnlyFixture();
  const base = '/workspace/' + school + '/my-report-cards/pdf';
  const exact = '?' + new URLSearchParams({ mode: 'children', child, report: cursor, version: '2' });
  for (const [query, scope, headers] of [
    [exact, school, { 'Sec-Fetch-Site': 'same-origin' }],
    ['', school, {}],
    ['?mode=children&version=invalid', id(999), { Origin: 'https://unrelated.example.test' }],
  ] as const) {
    const nextUrl = new URL(base + query, origin);
    const req = Object.assign(new Request(nextUrl, { method: 'HEAD', headers }), { nextUrl });
    await assertMethodEnvelope(HEAD(req, { params: Promise.resolve({ schoolId: scope }) }), 405);
  }
});

test('report PDF OPTIONS stays bodyless and advertises only methods actually supported', async () => {
  const { OPTIONS } = methodOnlyFixture();
  const poison = new Proxy({}, { get() { return assert.fail('OPTIONS inspected input'); } });
  await assertMethodEnvelope(OPTIONS(poison as Parameters<ReportMethod>[0], poison as Parameters<ReportMethod>[1]), 204);
});
