import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import test from 'node:test';
import { compileFunction } from 'node:vm';
import ts from 'typescript';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import * as reportContract from '../lib/family-report-card-contracts.ts';
import * as pdfContract from '../lib/report-card-pdf-contracts.ts';
import * as ownContract from '../lib/student-homework-contracts.ts';

const school = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
const token = 'synthetic-report-student';
const external = createRequire(import.meta.url);

function load(reply: () => Promise<Response>) {
  const file = new URL('../lib/family-report-card-api.ts', import.meta.url);
  const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
    fileName: file.pathname, reportDiagnostics: true,
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  });
  assert.deepEqual(diagnostics, []);
  const calls: Array<{ path: string; bearer: string }> = [];
  const exports = {} as typeof import('../lib/family-report-card-api.ts');
  compileFunction(outputText, ['require', 'exports'])((name: string) => {
    if (name === './api') return {
      async response(path: string, bearer: string) {
        calls.push({ path, bearer });
        return reply();
      },
    };
    if (name === './student-homework-contracts') return ownContract;
    if (name === './guardian-api' || name === './family-report-pdf-api' || name === './family-report-card-contracts' ||
        name === 'server-only') return {};
    assert.equal(name, 'zod');
    return external(name);
  }, exports);
  return { ...exports, calls };
}

const exact = { path: '/api/v1/schools/' + school + '/my-student', bearer: token };
for (const media of ['application/json', 'Application/JSON; charset=utf-8']) {
  test('own report student proof accepts complete ' + media, async () => {
    const f = load(async () => new Response(JSON.stringify({ displayName: ' Synthetic learner ', unused: 'not projected' }),
      { headers: { 'Content-Type': media } }));
    assert.deepEqual(await f.reportOwnStudent(token, school), { displayName: 'Synthetic learner' });
    assert.deepEqual(f.calls, [exact]);
  });
}

for (const [label, reply] of [
  ['partial', () => Response.json({ displayName: 'Synthetic learner' }, { status: 206 })],
  ['ranged 200', () => Response.json({ displayName: 'Synthetic learner' }, { headers: { 'Content-Range': 'items 0-0/2' } })],
  ['accepted', () => Response.json({ displayName: 'Synthetic learner' }, { status: 202 })],
  ['empty', () => new Response(null, { status: 204 })],
  ['non-JSON media', () => new Response(JSON.stringify({ displayName: 'Synthetic learner' }), { headers: { 'Content-Type': 'text/plain' } })],
  ['incomplete JSON', () => new Response('{', { headers: { 'Content-Type': 'application/json' } })],
  ['missing identity display', () => Response.json({})],
  ['wrong envelope', () => Response.json([{ displayName: 'Synthetic learner' }])],
] as const) {
  test('own report student proof does not accept ' + label, async () => {
    const f = load(async () => reply());
    await assert.rejects(f.reportOwnStudent(token, school), f.InvalidReportStudentProof);
    assert.deepEqual(f.calls, [exact]);
  });
}

test('an authorization error retains its original identity in own report proof', async () => {
  const forbidden = new Error('synthetic denial before response decoding');
  const f = load(async () => { throw forbidden; });
  await assert.rejects(f.reportOwnStudent(token, school), error => error === forbidden);
  assert.deepEqual(f.calls, [exact]);
});

const portal = 'https://school.example.test';
const cursor = 'c5ede0a8-ec24-4c05-8504-013c0a16f87a';
const year = '18ad7040-b929-469d-92a2-022890e1c0bd';
const term = 'bdebcd21-c12f-4cd7-8887-045aa10540cc';
const after = 'a40eb7f7-d089-4b92-a775-aa820fcd9466';
const query = { mode: 'student', after, report: cursor, version: '1' };
const summary = { cursor, yearId: year, termId: term, termLabel: 'Synthetic term', templateLabel: 'Synthetic report', version: 1 };
const reportUrl = reportContract.familyReportUrl(school, { ...query, mode: 'student', version: 1 });
const pdfBytes = new TextEncoder().encode('%PDF-1.4\n1 0 obj\n<< >>\nendobj\n%%EOF\n');

function consumer(valid: boolean) {
  const f = load(async () => Response.json({ displayName: 'Synthetic learner' }, { status: valid ? 200 : 206 }));
  const steps: string[] = [];
  const verifyCall = () => assert.deepEqual(f.calls, [exact]);
  const forbidden = () => assert.fail('unexpected unrelated report operation');
  const identity = { id: school, displayName: 'Synthetic school' };
  let expectedPdfSignal: AbortSignal | undefined;
  const upstream = {
    reportOwnStudent: f.reportOwnStudent, InvalidReportStudentProof: f.InvalidReportStudentProof,
    InvalidReleasedReportDetail: class extends Error {},
    reportLinkedChildren: forbidden,
    async releasedReportSummaries(bearer: string, id: string, child: unknown, from: string, proof?: { forPdfReproof: boolean }) {
      verifyCall();
      assert.deepEqual([bearer, id, child, from], [token, school, undefined, after]);
      steps.push(proof?.forPdfReproof ? 'pdf-list' : 'html-list');
      return [summary];
    },
    async releasedReport(bearer: string, id: string, selected: unknown, child: unknown) {
      verifyCall();
      assert.deepEqual([bearer, id, selected, child], [token, school, summary, undefined]);
      steps.push('html-detail');
      return { version: 1, termLabel: summary.termLabel, templateLabel: summary.templateLabel, studentName: 'Synthetic learner' };
    },
  };
  function compile(path: string) {
    const file = new URL('../app/workspace/[schoolId]/my-report-cards/' + path, import.meta.url);
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file.pathname, reportDiagnostics: true, compilerOptions: {
        module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, jsx: ts.JsxEmit.ReactJSX, esModuleInterop: true,
      },
    });
    assert.deepEqual(diagnostics, []);
    const exports: Record<string, unknown> = {};
    compileFunction(outputText, ['require', 'exports'])((name: string) => {
      if (name === 'react/jsx-runtime') return external(name);
      if (name === 'next/navigation') return { notFound: forbidden };
      if (name.endsWith('/academic-view')) return { signedSchool: async (id: string) => {
        assert.equal(id, school); return { school: identity, token };
      }, academicView: <T,>(value: Promise<T>) => value };
      if (name.endsWith('/api')) return { ApiError: class extends Error {},
        memberships: async (bearer: string) => { assert.equal(bearer, token); return [identity]; } };
      if (name.endsWith('/family-report-card-api')) return upstream;
      if (name.endsWith('/auth')) return { key: forbidden, sessionToken: async () => token, appOrigin: () => portal };
      if (name.endsWith('/family-report-availability-session')) return { reportAvailabilitySession: forbidden };
      if (name.endsWith('/family-report-availability-ticket')) return { sealReportAvailability: forbidden };
      if (name.endsWith('/family-report-card-contracts')) return reportContract;
      if (name.endsWith('/guardian-contracts')) return { CHILD_PAGE_SIZE: 24 };
      if (name.endsWith('/contracts')) return { schoolIdSchema: external('zod').uuid() };
      if (name.endsWith('/report-card-pdf-contracts')) return pdfContract;
      if (name.endsWith('/family-report-pdf-api')) return {
        async releasedReportPdf(bearer: string, id: string, selected: unknown, child: unknown, signal: AbortSignal) {
          verifyCall();
          assert.deepEqual([bearer, id, selected, child, signal], [token, school, summary, undefined, expectedPdfSignal]);
          steps.push('pdf-generation');
          return pdfBytes;
        },
      };
      if (name.endsWith('/mark')) return { EduverseMark: () => null };
      if (name === './print-controls') return { PrintReport: () => null, RetainedReportGuard: () => null };
      if (name === './availability-check') return { ReportAvailabilityCheck: forbidden };
      if (name === './report-sheet') return { ReportSheet: ({ report }: { report: { studentName: string } }) =>
        createElement('article', null, report.studentName) };
      if (name === './pdf-button') return { ReportPdfButton: ({ url, children }: { url: string; children: ReactNode }) =>
        createElement('div', { 'data-pdf': url }, children) };
      if (name.endsWith('.module.css')) return {};
      return assert.fail('unexpected fixture import: ' + name);
    }, exports);
    return exports;
  }

  return { steps, verifyCall,
    async html() {
      const page = compile('page.tsx').default as (input: {
        params: Promise<{ schoolId: string }>; searchParams: Promise<typeof query>;
      }) => Promise<ReactNode>;
      return renderToStaticMarkup(await page({ params: Promise.resolve({ schoolId: school }), searchParams: Promise.resolve(query) }));
    },
    async pdf() {
      const route = compile('pdf/route.ts').GET as (request: Request & { nextUrl: URL },
        input: { params: Promise<{ schoolId: string }> }) => Promise<Response>;
      const request = new Request(portal + '/workspace/' + school + '/my-report-cards/pdf?' + new URLSearchParams(query),
        { headers: { 'Sec-Fetch-Site': 'same-origin' } });
      expectedPdfSignal = request.signal;
      return route(Object.assign(request, { nextUrl: new URL(request.url) }), { params: Promise.resolve({ schoolId: school }) });
    },
  };
}

test('HTML opens an exact own report only after complete student proof', async () => {
  const confirmed = consumer(true);
  const html = await confirmed.html();
  confirmed.verifyCall();
  assert.deepEqual(confirmed.steps, ['html-list', 'html-detail']);
  assert.match(html, /<article>Synthetic learner<\/article>/);
  assert.match(html, /data-pdf="[^"]+\/pdf\?/);

  const incomplete = consumer(false);
  const recovery = await incomplete.html();
  incomplete.verifyCall();
  assert.deepEqual(incomplete.steps, []);
  assert.match(recovery, /Could not verify your student account/);
  assert.ok(recovery.includes('href="' + reportUrl.replaceAll('&', '&amp;') + '">Retry this selection'));
  assert.doesNotMatch(recovery, /Synthetic learner|<article|data-pdf=/);
});

test('PDF re-proves the exact own student before any list or generator call', async () => {
  const confirmed = consumer(true);
  const result = await confirmed.pdf();
  confirmed.verifyCall();
  assert.deepEqual(confirmed.steps, ['pdf-list', 'pdf-generation']);
  assert.equal(result.status, 200);
  assert.equal(result.headers.get('content-type'), 'application/pdf');
  assert.deepEqual(new Uint8Array(await result.arrayBuffer()), pdfBytes);

  const incomplete = consumer(false);
  const recovery = await incomplete.pdf();
  incomplete.verifyCall();
  assert.deepEqual(incomplete.steps, []);
  assert.equal(recovery.status, 503);
  assert.equal(recovery.headers.get('cache-control'), 'private, no-store');
  assert.equal(recovery.headers.get('content-disposition'), null);
});
