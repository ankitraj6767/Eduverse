import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import ts from 'typescript';
import type { ExamActionState } from '../app/workspace/[schoolId]/exams/actions';
import type { NewExam, StaffExam } from '../lib/exam-contracts';

const root = fileURLToPath(new URL('../', import.meta.url));
const external = createRequire(import.meta.url);
const id = (n: number) => '6df86578-1765-4d01-89fd-' + String(n).padStart(12, '0');
const schoolId = id(1), token = 'synthetic-exam-manager', origin = 'http://127.0.0.1:8080';
const body: NewExam = { yearId: id(2), termId: id(3), classId: id(4), subjectId: id(5), title: 'Synthetic exam',
  examOn: '2028-02-29', startsAt: '09:30', endsAt: '10:15', room: null };
const saved: StaffExam = { ...body, id: id(6), classLabel: 'Synthetic class', section: 'A',
  subjectLabel: 'Mathematics', state: 'DRAFT', revision: 0 };
const member = '/api/v1/me/schools', api = '/api/v1/schools/' + schoolId;
const year = api + '/academic-years/' + body.yearId, sessions = api + '/exam-sessions';
const reads = [member, year + '/classes', year + '/terms', year + '/subjects'].map((path) => 'GET ' + path);

function fixture(row = saved, status = 201, permissions = ['exams.manage', 'academics.read']) {
  const calls: string[] = [], invalidations: string[] = [], cache = new Map<string, Record<string, unknown>>();
  const fetchFixture: typeof fetch = async (url, options) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, origin);
    assert.equal(url.search, '');
    assert.equal(options?.cache, 'no-store');
    assert.equal(options?.redirect, 'error');
    assert.equal(new Headers(options?.headers).get('Authorization'), 'Bearer ' + token);
    const path = url.pathname;
    calls.push(options?.method + ' ' + path);
    if (path === sessions) {
      assert.equal(options?.method, 'POST');
      assert.equal(typeof options?.body, 'string');
      assert.deepEqual(JSON.parse(String(options?.body)), body);
      return Response.json(row, { status });
    }
    assert.equal(options?.method, 'GET');
    assert.equal(options?.body, undefined);
    if (path === member) return Response.json([{ id: schoolId, slug: 'synthetic-school', displayName: 'Synthetic school', permissions }]);
    if (path === year + '/classes') return Response.json([{ id: body.classId, yearId: body.yearId, label: saved.classLabel, section: saved.section }]);
    if (path === year + '/terms') return Response.json([{ id: body.termId, label: 'Synthetic term', startsOn: '2028-02-01', endsOn: '2028-03-31' }]);
    assert.equal(path, year + '/subjects');
    return Response.json([{ id: body.subjectId, code: 'MATH', label: saved.subjectLabel }]);
  };
  function load(file: string): Record<string, unknown> {
    const cached = cache.get(file);
    if (cached) return cached;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), { fileName: file, reportDiagnostics: true,
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, esModuleInterop: true, ignoreDeprecations: '6.0' } });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    cache.set(file, module.exports);
    const importPath = (name: string) => {
      if (name === 'server-only') return {};
      if (name === 'next/headers') return { headers: async () => new Headers({ origin }) };
      if (name === 'next/cache') return { revalidatePath: (path: string) => { invalidations.push(path); } };
      if (!name.startsWith('.')) return external(name);
      const path = resolve(dirname(file), name);
      if (path === resolve(root, 'lib/auth')) return { appOrigin: () => origin, sessionToken: async () => token };
      return load([path, path + '.ts'].find(existsSync) ?? path);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      importPath, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: origin } });
    return module.exports;
  }
  const action = load(resolve(root, 'app/workspace/[schoolId]/exams/actions.ts')).addExamDraft as
    (school: string, form: FormData) => Promise<ExamActionState>;
  return { calls, invalidations, async submit() {
    const form = new FormData();
    for (const [key, value] of Object.entries(body)) form.set(key, value ?? '');
    return action(schoolId, form);
  } };
}

for (const delta of [{ examOn: '2028-03-01' }, { startsAt: '09:31' }, { endsAt: '10:14' }]) {
  test('exam draft confirmation requires the reviewed ' + Object.keys(delta)[0], async () => {
    const f = fixture({ ...saved, ...delta });
    assert.deepEqual(await f.submit(), { kind: 'error', message: 'The change could not be confirmed. Check the calendar before retrying.' });
    assert.deepEqual(f.calls, [...reads, 'POST ' + sessions]);
    assert.deepEqual(f.invalidations, []);
  });
}

test('the exact initial 201 draft still confirms after one POST and refreshes only the staff calendar', async () => {
  const f = fixture();
  assert.deepEqual(await f.submit(), { kind: 'success', message: 'Exam draft created. It is not visible to students or families.' });
  assert.deepEqual(f.calls, [...reads, 'POST ' + sessions]);
  assert.deepEqual(f.invalidations, ['/workspace/' + schoolId + '/exams']);
});

test('draft confirmation still refuses other scope, noninitial state and other success statuses', async () => {
  for (const f of [fixture({ ...saved, classId: id(9) }), fixture({ ...saved, state: 'PUBLISHED' }),
    fixture({ ...saved, revision: 1 }), fixture(saved, 200)]) {
    assert.equal((await f.submit()).kind, 'error');
    assert.deepEqual(f.calls, [...reads, 'POST ' + sessions]);
    assert.deepEqual(f.invalidations, []);
  }
});

test('catalogue access is still required before any draft payload is sent', async () => {
  const f = fixture(saved, 201, ['exams.manage']);
  assert.equal((await f.submit()).kind, 'error');
  assert.deepEqual(f.calls, ['GET ' + member]);
  assert.deepEqual(f.invalidations, []);
});
