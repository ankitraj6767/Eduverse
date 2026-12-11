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

const web = fileURLToPath(new URL('../', import.meta.url)), external = createRequire(import.meta.url);
const id = (n: number) => '4b8dcb74-22a7-4fe4-9b03-' + String(n).padStart(12, '0');
const schoolId = id(1), studentId = id(2), year = id(50), anchor = id(120), target = id(121);
const draftReference = 'EXACT-DRAFT-1';
const draftReview = { schoolLabel: 'Fictional school', studentLabel: 'Fictional student',
  academicYearLabel: 'Fictional year', classLabel: 'Fictional class', section: 'A', capturedOn: '2028-02-29' };
const student = '/workspace/' + schoolId + '/students/' + studentId;
const list = student + '/certificates', exact = list + '/' + target;
const api = '/api/v1/schools/' + schoolId + '/students/' + studentId + '/certificates';
const membership = '/api/v1/me/schools';
const token = 'fictional-certificate-reviewer', appOrigin = 'https://fixture.example.test';
const denied = new Error('fixture-not-found');
type Query = Record<string, string | string[]>;
const rows = Array.from({ length: 21 }, (_, i) => ({
  id: id(i + 101), kind: 'BONAFIDE', reference: 'FIXTURE-' + (i + 1), schoolLabel: 'Fictional school',
  studentLabel: 'Fictional student', academicYearLabel: 'Fictional year', classLabel: 'Fictional class',
  section: 'A', capturedOn: '2028-02-29', issuedOn: null, state: 'DRAFT', revision: 0,
}));

function fixture({ withdrawn = false, actionStatus = 200, exactStatus = 200, exactBody, contentRange, transition, draftReceipt }: {
  withdrawn?: boolean; actionStatus?: number; exactStatus?: number; exactBody?: unknown; contentRange?: string;
  transition?: { operation: 'release' | 'withdrawal'; expectedRevision: number; receipt: Response };
  draftReceipt?: Response;
} = {}) {
  const cache = new Map<string, Record<string, unknown>>();
  const reads: string[] = [], writes: string[] = [], refreshed: string[] = [];
  let allowed = true;
  const fetchFixture: typeof fetch = async (url, opts) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, 'https://fixture-api.example.test');
    assert.equal(opts?.cache, 'no-store');
    assert.equal(new Headers(opts?.headers).get('authorization'), 'Bearer ' + token);
    if (opts?.method === 'POST') {
      assert.ok(draftReceipt);
      assert.equal(url.pathname + url.search, api);
      assert.deepEqual(JSON.parse(String(opts.body)), { academicYearId: year, reference: draftReference });
      writes.push('draft:' + url.pathname);
      return draftReceipt;
    }
    if (opts?.method === 'PUT') {
      assert.ok(transition);
      const path = url.pathname + url.search;
      assert.equal(path, api + '/' + target + '/' + transition.operation);
      assert.deepEqual(JSON.parse(String(opts.body)), { expectedRevision: transition.expectedRevision });
      writes.push(path);
      return transition.receipt;
    }
    assert.equal(opts?.method, 'GET');
    reads.push(url.pathname + url.search);
    if (url.pathname === membership)
      return Response.json([{ id: schoolId, slug: 'fictional-school', displayName: 'Fictional school',
        permissions: [draftReceipt ? 'certificates.draft' : transition ? 'certificates.publish' : 'certificates.review'] }]);
    if (url.pathname === api + '/capabilities')
      return allowed ? Response.json({ canDraft: !!draftReceipt, canReview: !draftReceipt && !transition, canPublish: !!transition, schoolToday: '2028-02-29',
        schoolLabel: 'Fictional school', studentLabel: 'Fictional student', eligibleYears: draftReceipt ? [
          { academicYearId: year, academicYearLabel: draftReview.academicYearLabel, classLabel: draftReview.classLabel, section: draftReview.section },
        ] : [] }) : new Response(null, { status: 403 });
    if (url.pathname === api) {
      assert.equal(url.searchParams.get('limit'), '21');
      const after = url.searchParams.get('after');
      return Response.json(rows.filter((row) => !after || row.id > after));
    }
    if (url.pathname === api + '/' + target + '/actions')
      return actionStatus === 200 ? Response.json({ canApprove: false,
        canRelease: transition?.operation === 'release', canWithdraw: transition?.operation === 'withdrawal' })
        : new Response(null, { status: actionStatus });
    assert.equal(url.pathname + url.search, api + '/' + target);
    if (exactStatus >= 400) return new Response(null, { status: exactStatus });
    return Response.json(exactBody ?? (withdrawn ? { ...rows[20], state: 'WITHDRAWN', issuedOn: '2028-02-29', revision: 3 } : rows[20]),
      { status: exactStatus, headers: contentRange === undefined ? {} : { 'Content-Range': contentRange } });
  };
  function load(file: string): Record<string, unknown> {
    const prior = cache.get(file);
    if (prior) return prior;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true, compilerOptions: { module: ts.ModuleKind.CommonJS,
        jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022, esModuleInterop: true, ignoreDeprecations: '6.0' },
    });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    cache.set(file, module.exports);
    const from = (name: string): unknown => {
      if (name === 'server-only' || name.endsWith('.module.css')) return {};
      if (name === 'next/navigation') return { notFound: () => { throw denied; } };
      if (name === 'next/cache') return { revalidatePath: (path: string) => refreshed.push(path) };
      if (name === 'next/headers') return { headers: async () => new Headers({ origin: appOrigin }) };
      if (name === 'next/link') return ({ children, href }: { children?: ReactNode; href: string }) => createElement('a', { href }, children);
      if (!name.startsWith('.')) return external(name);
      const target = resolve(dirname(file), name);
      if (target === resolve(web, 'lib/auth')) return { sessionToken: async () => token, appOrigin: () => appOrigin };
      if (target.endsWith('/certificates/forms')) return {
        CertificateDraftForm: () => assert.fail('no draft authority'),
        CertificateTransitionForm: () => assert.fail('no exact approval authority'),
      };
      return load([target, target + '.ts', target + '.tsx'].find(existsSync) ?? target);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      from, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: 'https://fixture-api.example.test' } });
    return module.exports;
  }
  const render = (route: string, search: Query = {}) => {
    const { default: Page } = load(resolve(web, 'app/workspace/[schoolId]/students/[studentId]/certificates', route, 'page.tsx')) as {
      default: (input: { params: Promise<{ schoolId: string; studentId: string; certificateId?: string }>; searchParams: Promise<Query> }) => Promise<ReactNode>;
    };
    return Page({ params: Promise.resolve({ schoolId, studentId, ...(route ? { certificateId: target } : {}) }), searchParams: Promise.resolve(search) })
      .then(renderToStaticMarkup);
  };
  const change = (row: unknown, operation: 'release' | 'withdrawal') => {
    const { changeReviewedCertificate } = load(resolve(web, 'app/workspace/[schoolId]/students/[studentId]/certificates/actions.ts')) as
      typeof import('../app/workspace/[schoolId]/students/[studentId]/certificates/actions.ts');
    const form = new FormData();
    form.set('confirmed', 'yes');
    return changeReviewedCertificate({ schoolId, studentId }, row, operation, form);
  };
  const draft = () => {
    const { draftReviewedCertificate } = load(resolve(web, 'app/workspace/[schoolId]/students/[studentId]/certificates/actions.ts')) as
      typeof import('../app/workspace/[schoolId]/students/[studentId]/certificates/actions.ts');
    const form = new FormData();
    form.set('confirmed', 'yes');
    form.set('reference', 'exact-draft-1');
    form.set('academicYearId', year);
    return draftReviewedCertificate({ schoolId, studentId }, draftReview, form);
  };
  return { reads, writes, refreshed, render, change, draft, removeAccess: () => { allowed = false; } };
}

const query = (url: URL) => Object.fromEntries(url.searchParams);
function link(html: string, label: string) {
  const href = [...html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<\/a>/g)].find(([, , text]) => text === label)?.[1];
  assert.ok(href, 'missing link ' + label);
  return new URL(href.replaceAll('&amp;', '&'), 'https://fixture.example.test');
}

test('exact staff certificate returns to the same student and originating certificate list page', async () => {
  const f = fixture();
  const first = await f.render('');
  assert.doesNotMatch(first, /FIXTURE-21/);
  const next = link(first, 'Next page');
  assert.deepEqual(query(next), { after: anchor });
  const later = await f.render('', query(next));
  const selected = link(later, 'FIXTURE-21');
  assert.equal(selected.pathname, exact);
  const before = f.reads.length;
  const detail = await f.render('[certificateId]', query(selected));
  assert.match(detail, /Reference FIXTURE-21/);
  assert.doesNotMatch(detail, /Review and confirm|Draft Bonafide/);
  const back = link(detail, 'Back to student certificates');
  assert.equal(back.pathname, list);
  assert.deepEqual(query(back), { after: anchor });
  assert.deepEqual(query(selected), { listAfter: anchor });
  assert.deepEqual(f.reads.slice(before), [membership, api + '/capabilities', api + '/' + target, api + '/' + target + '/actions']);
  const returned = await f.render('', query(back));
  assert.match(returned, /FIXTURE-21/);
  assert.doesNotMatch(returned, /FIXTURE-1</);
  assert.deepEqual(query(link(returned, 'First page')), {});
});

test('direct or unusable return hints do not affect exact certificate authority or its read', async () => {
  for (const listAfter of [undefined, ['wrong', anchor], 'invalid', target, id(122)]) {
    const f = fixture();
    const detail = await f.render('[certificateId]', listAfter === undefined ? {} : { listAfter });
    assert.match(detail, /Reference FIXTURE-21/);
    assert.deepEqual(query(link(detail, 'Back to student certificates')), {});
    assert.deepEqual(f.reads, [membership, api + '/capabilities', api + '/' + target, api + '/' + target + '/actions']);
  }
  const deniedStaff = fixture();
  deniedStaff.removeAccess();
  await assert.rejects(deniedStaff.render('[certificateId]', { listAfter: anchor }), denied);
  assert.deepEqual(deniedStaff.reads, [membership, api + '/capabilities']);
});

test('staff can verify a recorded terminal withdrawal without depending on mutating-action eligibility', async () => {
  const f = fixture({ withdrawn: true, actionStatus: 503 });
  const detail = await f.render('[certificateId]', { listAfter: anchor });
  assert.match(detail, /Reference FIXTURE-21/);
  assert.match(detail, /Status:<\/strong> Withdrawn/);
  assert.match(detail, /Review revision 3/);
  assert.match(detail, /<time dateTime="2028-02-29">2028-02-29<\/time>/);
  assert.match(detail, /This withdrawn record is final/);
  assert.doesNotMatch(detail, /Review and confirm|Release reviewed metadata|Withdraw reviewed metadata|Approve private draft/);
  const back = link(detail, 'Back to student certificates');
  assert.equal(back.pathname, list);
  assert.deepEqual(query(back), { after: anchor });
  assert.deepEqual(f.reads, [membership, api + '/capabilities', api + '/' + target]);
});

test('terminal history still requires authorized exact detail, and actionable records still require eligibility', async () => {
  const exactPath = api + '/' + target;
  for (const exactStatus of [403, 404, 503]) {
    const f = fixture({ withdrawn: true, exactStatus });
    await assert.rejects(f.render('[certificateId]'), exactStatus === 503 ? { status: 503 } : denied);
    assert.deepEqual(f.reads, [membership, api + '/capabilities', exactPath]);
  }
  for (const [exactBody, expected] of [
    [{ ...rows[20], state: 'WITHDRAWN', issuedOn: null, revision: 3 }, { name: 'ZodError' }],
    [{ ...rows[20], id: id(122), state: 'WITHDRAWN', issuedOn: '2028-02-29', revision: 3 }, /Unexpected certificate identity/],
  ] as const) {
    const f = fixture({ exactBody });
    await assert.rejects(f.render('[certificateId]'), expected);
    assert.deepEqual(f.reads, [membership, api + '/capabilities', exactPath]);
  }
  for (const envelope of [{ exactStatus: 202 }, { exactStatus: 206 }, { exactStatus: 206, contentRange: 'bytes 0-10/999' },
    { contentRange: 'bytes 0-10/999' }]) {
    const f = fixture({ withdrawn: true, ...envelope });
    await assert.rejects(f.render('[certificateId]'), /Unconfirmed terminal certificate record/);
    assert.deepEqual(f.reads, [membership, api + '/capabilities', exactPath]);
  }
  for (const actionStatus of [403, 503]) {
    const f = fixture({ actionStatus });
    await assert.rejects(f.render('[certificateId]'), actionStatus === 403 ? denied : { status: 503 });
    assert.deepEqual(f.reads, [membership, api + '/capabilities', exactPath, exactPath + '/actions']);
  }
});

test('the terminal-only guard neither suppresses nonterminal eligibility nor changes that read path', async () => {
  const f = fixture({ exactStatus: 202 });
  assert.match(await f.render('[certificateId]'), /Private draft/);
  assert.deepEqual(f.reads, [membership, api + '/capabilities', api + '/' + target, api + '/' + target + '/actions']);
});

for (const operation of ['release', 'withdrawal'] as const) {
  const release = operation === 'release';
  const before = { ...rows[20], state: release ? 'APPROVED' : 'RELEASED', issuedOn: release ? null : '2028-03-01', revision: release ? 1 : 2 };
  const after = { ...before, state: release ? 'RELEASED' : 'WITHDRAWN', issuedOn: '2028-03-01', revision: before.revision + 1 };
  const exactPath = api + '/' + target;
  for (const [label, media] of [['wrong media', 'text/plain'], ['missing media', null]] as const) {
    test('staff never confirms a ' + operation + ' receipt with ' + label, async () => {
      const receipt = Response.json(after);
      if (media === null) receipt.headers.delete('Content-Type');
      else receipt.headers.set('Content-Type', media);
      const parse = receipt.json.bind(receipt);
      let parsed = 0;
      receipt.json = () => { parsed++; return parse(); };
      const f = fixture({ exactBody: before, transition: { operation, expectedRevision: before.revision, receipt } });
      const result = await f.change(before, operation);
      assert.equal(result.kind, 'stale');
      assert.match(result.message ?? '', /The change was not confirmed. Reload/);
      assert.equal(parsed, 0);
      assert.deepEqual(f.writes, [exactPath + '/' + operation]);
      assert.deepEqual(f.reads, [membership, api + '/capabilities', exactPath, exactPath + '/actions']);
      assert.deepEqual(f.refreshed, []);
    });
  }
  test('staff never confirms an incomplete ' + operation + ' receipt or repeats the write', async () => {
    for (const envelope of [
      { status: 200, headers: { 'Content-Range': 'bytes 0-99/200' } },
      { status: 206, headers: { 'Content-Range': 'bytes 0-99/200' } }, { status: 202 },
    ]) {
      const receipt = Response.json(after, envelope);
      const parse = receipt.json.bind(receipt);
      let parsed = 0;
      receipt.json = () => { parsed++; return parse(); };
      const f = fixture({ exactBody: before, transition: { operation, expectedRevision: before.revision, receipt } });
      const result = await f.change(before, operation);
      assert.equal(result.kind, 'stale');
      assert.match(result.message ?? '', /The change was not confirmed. Reload/);
      assert.equal(parsed, 0);
      assert.deepEqual(f.writes, [exactPath + '/' + operation]);
      assert.deepEqual(f.reads, [membership, api + '/capabilities', exactPath, exactPath + '/actions']);
      assert.deepEqual(f.refreshed, []);
    }
    const f = fixture({ exactBody: before,
      transition: { operation, expectedRevision: before.revision, receipt: Response.json(after, { headers: { 'Content-Type': 'Application/JSON; charset=UTF-8' } }) } });
    const result = await f.change(before, operation);
    assert.equal(result.kind, 'saved');
    assert.match(result.message ?? '', release ? /Metadata released in Eduverse/ : /Released metadata withdrawn/);
    assert.deepEqual(f.writes, [exactPath + '/' + operation]);
    assert.deepEqual(f.refreshed, [list, exact]);
  });
}


test('a complete private draft receipt confirms only the exact reviewed draft', async () => {
  const row = { ...rows[20], reference: draftReference };
  const f = fixture({ draftReceipt: Response.json(row, { status: 201, headers: {
    'Cache-Control': 'private, NO-STORE', 'Content-Type': 'application/json; charset=utf-8',
  } }) });
  assert.deepEqual(await f.draft(), { kind: 'saved', id: target, message: 'Private Bonafide certificate metadata drafted. Nothing was released.' });
  assert.deepEqual(f.reads, [membership, api + '/capabilities']);
  assert.deepEqual(f.writes, ['draft:' + api]);
  assert.deepEqual(f.refreshed, [list]);
});

test('an incomplete or nonprivate draft receipt never confirms creation or supplies an open-draft link', async () => {
  const good = { 'Cache-Control': 'no-store', 'Content-Type': 'application/json' };
  const cases = [
    { name: 'ranged 201', status: 201, headers: { ...good, 'Content-Range': 'bytes 0-42/999' } },
    { name: 'unexpected success status', status: 202, headers: good },
    { name: 'partial success status', status: 206, headers: good },
    { name: 'wrong media', status: 201, headers: { ...good, 'Content-Type': 'text/plain' } },
    { name: 'missing media', status: 201, headers: { 'Cache-Control': 'no-store' } },
    { name: 'missing cache directive', status: 201, headers: { 'Content-Type': 'application/json' } },
    { name: 'cacheable', status: 201, headers: { ...good, 'Cache-Control': 'private, max-age=60' } },
    { name: 'quoted token is not a directive', status: 201, headers: { ...good, 'Cache-Control': 'x-fixture="one, no-store, two"' } },
    { name: 'invalid no-store argument', status: 201, headers: { ...good, 'Cache-Control': 'no-store=fixture' } },
  ];
  for (const { name, status, headers } of cases) {
    const receipt = new Response(new TextEncoder().encode(JSON.stringify({ ...rows[20], reference: draftReference })), {
      status, headers: new Headers(Object.entries(headers).filter(([, value]) => value !== undefined) as [string, string][]),
    });
    let parsed = 0;
    const read = receipt.json.bind(receipt);
    receipt.json = () => { parsed++; return read(); };
    const f = fixture({ draftReceipt: receipt });
    const result = await f.draft();
    assert.equal(result.kind, 'stale', name);
    assert.equal(result.id, undefined, name);
    assert.match(result.message ?? '', /not confirmed/, name);
    assert.equal(parsed, 0, name);
    assert.deepEqual(f.reads, [membership, api + '/capabilities'], name);
    assert.deepEqual(f.writes, ['draft:' + api], name);
    assert.deepEqual(f.refreshed, [], name);
  }
});
