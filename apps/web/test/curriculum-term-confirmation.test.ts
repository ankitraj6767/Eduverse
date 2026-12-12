import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import type { CurriculumState } from '../app/workspace/[schoolId]/curriculum/actions.ts';

const web = fileURLToPath(new URL('../', import.meta.url)), external = createRequire(import.meta.url);
const route = 'app/workspace/[schoolId]/curriculum';
const id = (n: number) => '6df86578-1765-4d01-89fd-' + String(n).padStart(12, '0');
const origin = 'https://eduverse.example', token = 'synthetic-curriculum-manager';
const schoolId = id(1);
const year = { id: id(2), label: 'Synthetic year', startsOn: '2027-01-01', endsOn: '2027-12-31' };
const body = { label: 'Synthetic term', startsOn: '2027-02-01', endsOn: '2027-04-30' };
const exact = { id: id(3), ...body };
const membership = '/api/v1/me/schools', years = '/api/v1/schools/' + schoolId + '/academic-years';
const term = years + '/' + year.id + '/terms', workspace = '/workspace/' + schoolId;
const subject = years + '/' + year.id + '/subjects';
const subjectInput = { label: '\u001CSynthetic subject\u001F', code: 'Sci_01' };
const subjectReceipt = { id: id(5), label: 'Synthetic subject', code: 'SCI_01' };
type Submit = (state: CurriculumState, form: FormData) => Promise<CurriculumState>;

function fixture(reply: Response, permissions = ['academics.read', 'academics.manage'], visibleYear = true,
  kind: 'term' | 'subject' = 'term', subjectFields = subjectInput) {
  const calls: string[] = [], revalidated: string[] = [];
  const loaded = new Map<string, Record<string, unknown>>();
  let state: CurriculumState = { kind: 'idle' }, submit: Submit | undefined, resets = 0;
  const request: typeof fetch = async (url, options) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, 'http://127.0.0.1:8080');
    assert.equal(url.search, '');
    assert.equal(options?.cache, 'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'), 'Bearer ' + token);
    calls.push(options?.method + ' ' + url.pathname);
    if (url.pathname === membership && options?.method === 'GET')
      return Response.json([{ id: schoolId, slug: 'synthetic-school', displayName: 'Synthetic school', permissions }]);
    if (url.pathname === years && options?.method === 'GET')
      return Response.json(visibleYear ? [year] : [{ ...year, id: id(4) }]);
    assert.equal(url.pathname, kind === 'term' ? term : subject);
    assert.equal(options?.method, 'POST');
    assert.deepEqual(JSON.parse(String(options?.body)), kind === 'term' ? body : subjectFields);
    return reply;
  };
  function load(file: string): Record<string, unknown> {
    const cached = loaded.get(file);
    if (cached) return cached;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true, compilerOptions: { module: ts.ModuleKind.CommonJS,
        jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022, ignoreDeprecations: '6.0' },
    });
    assert.deepEqual(diagnostics, []);
    const mod: { exports: Record<string, unknown> } = { exports: {} };
    loaded.set(file, mod.exports);
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'])((name: string) => {
      if (name === 'server-only') return {};
      if (name === 'next/cache') return { revalidatePath: (path: string) => revalidated.push(path) };
      if (name === 'next/headers') return { headers: async () => new Headers({ origin }) };
      if (name === 'react') return {
        useSyncExternalStore: () => true,
        useState: () => [resets, (update: (current: number) => number) => { resets = update(resets); }],
        useActionState: (callback: Submit) => { submit = callback; return [state, () => {}, false]; },
      };
      if (!name.startsWith('.')) return external(name);
      const target = resolve(dirname(file), name);
      if (target === resolve(web, 'lib/auth')) return { appOrigin: () => origin, sessionToken: async () => token };
      return load([target, target + '.ts', target + '.tsx'].find(existsSync) ?? target);
    }, mod, mod.exports, request, { env: { EDUVERSE_API_ORIGIN: 'http://127.0.0.1:8080' } });
    return mod.exports;
  }
  const { CurriculumForm } = load(resolve(web, route, 'form.tsx')) as typeof import('../app/workspace/[schoolId]/curriculum/form.tsx');
  const fields = new FormData();
  fields.set('label', '  ' + (kind === 'term' ? body.label : subjectFields.label) + '  ');
  if (kind === 'term') {
    fields.set('startsOn', body.startsOn);
    fields.set('endsOn', body.endsOn);
  } else {
    fields.set('code', subjectFields.code);
  }
  return { calls, revalidated, get resets() { return resets; },
    render: () => renderToStaticMarkup(CurriculumForm({ kind, schoolId, year })),
    async save() { assert.ok(submit); state = await submit(state, fields); return state; },
  };
}
const submissions = ['GET ' + membership, 'GET ' + years, 'POST ' + term];

for (const [name, changed] of [
  ['different label', { label: 'Other synthetic term' }],
  ['different starting date', { startsOn: '2027-02-02' }],
  ['different ending date', { endsOn: '2027-04-29' }],
] as const) {
  test('staff term setup does not confirm or reset for a valid receipt with a ' + name, async () => {
    const f = fixture(Response.json({ ...exact, ...changed }, { status: 201 }));
    assert.match(f.render(), /<input[^>]*min="2027-01-01" max="2027-12-31"[^>]*name="startsOn"/);
    assert.deepEqual(await f.save(), { kind: 'error', message: 'We could not confirm the save. Reload the list before trying again.' });
    assert.match(f.render(), /role="alert"/);
    assert.doesNotMatch(f.render(), /Academic term created/);
    assert.equal(f.resets, 0);
    assert.deepEqual(f.revalidated, []);
    assert.deepEqual(f.calls, submissions);
  });
}

test('exact scoped native 201 confirms the normalized term, invalidates both readers and resets once', async () => {
  const f = fixture(Response.json(exact, { status: 201 }));
  f.render();
  assert.deepEqual(await f.save(), { kind: 'success', message: 'Academic term created.' });
  assert.match(f.render(), /role="status"[^>]*>Academic term created/);
  assert.equal(f.resets, 1);
  assert.deepEqual(f.revalidated, [workspace + '/curriculum', workspace + '/timetable']);
  assert.deepEqual(f.calls, submissions);
});

test('term duplicate, write denial and stale year do not reset or invalidate', async () => {
  const duplicate = fixture(new Response(null, { status: 409 }));
  duplicate.render();
  assert.match((await duplicate.save()).message ?? '', /already exists for this year/);
  assert.deepEqual(duplicate.calls, submissions);
  const denied = fixture(Response.json(exact, { status: 201 }), ['academics.read']);
  denied.render();
  assert.match((await denied.save()).message ?? '', /do not have permission/);
  assert.deepEqual(denied.calls, submissions.slice(0, 1));
  const stale = fixture(Response.json(exact, { status: 201 }), undefined, false);
  stale.render();
  assert.match((await stale.save()).message ?? '', /Academic year not available/);
  assert.deepEqual(stale.calls, submissions.slice(0, 2));
  for (const f of [duplicate, denied, stale]) {
    assert.equal(f.resets, 0);
    assert.deepEqual(f.revalidated, []);
  }
});

const subjectSubmissions = ['GET ' + membership, 'GET ' + years, 'POST ' + subject];

for (const [name, changed] of [
  ['a different subject code', { code: 'MATH_01' }],
  ['a different subject label', { label: 'Other synthetic subject' }],
  ['literal padding not returned by the native create', { label: 'Synthetic subject\u00A0' }],
] as const) {
  test('staff subject setup does not confirm or reset for ' + name, async () => {
    const f = fixture(Response.json({ ...subjectReceipt, ...changed }, { status: 201 }), undefined, true, 'subject');
    f.render();
    assert.deepEqual(await f.save(), { kind: 'error', message: 'We could not confirm the save. Reload the list before trying again.' });
    assert.match(f.render(), /role="alert"/);
    assert.doesNotMatch(f.render(), /Subject created/);
    assert.equal(f.resets, 0);
    assert.deepEqual(f.revalidated, []);
    assert.deepEqual(f.calls, subjectSubmissions);
  });
}

test('staff subject setup confirms the exact native uppercase and Java-stripped label without another request', async () => {
  // Java removes the control-character edge in the request, but retains a no-break space
  // immediately inside it; CSS/JS trimming is not a substitute for exact receipt comparison.
  for (const [fields, receipt] of [
    [subjectInput, subjectReceipt],
    [{ ...subjectInput, label: '\u001C\u00A0Synthetic subject\u001F' },
      { ...subjectReceipt, label: '\u00A0Synthetic subject' }],
  ]) {
    const f = fixture(Response.json(receipt, { status: 201 }), undefined, true, 'subject', fields);
    f.render();
    assert.deepEqual(await f.save(), { kind: 'success', message: 'Subject created.' });
    assert.match(f.render(), /role="status"[^>]*>Subject created/);
    assert.equal(f.resets, 1);
    assert.deepEqual(f.revalidated, [workspace + '/curriculum', workspace + '/timetable']);
    assert.deepEqual(f.calls, subjectSubmissions);
  }
});
