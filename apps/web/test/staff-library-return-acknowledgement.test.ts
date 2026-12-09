import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import ts from 'typescript';

const web = fileURLToPath(new URL('../', import.meta.url));
const external = createRequire(import.meta.url);
const id = (n: number) => 'a3970ca3-8aeb-41fe-aaf6-' + String(n).padStart(12, '0');
const school = id(1), loan = id(2);
const origin = 'http://127.0.0.1:8080';
const token = 'synthetic-circulation-staff';
const library = '/api/v1/schools/' + school + '/library';
const exact = library + '/loans/' + loan;
const base = '/workspace/' + school + '/library-circulation';
const reads = ['GET /api/v1/me/schools', 'GET ' + library + '/loan-capabilities', 'GET ' + exact];
const put = 'PUT ' + exact + '/return';
const record = { id: loan, bookId: id(3), copyId: id(4), studentId: id(5), title: 'Synthetic book',
  accessionCode: 'SYNTHETIC-COPY', studentName: 'Synthetic learner', issuedOn: '2026-12-04', dueOn: '2026-12-11',
  returnedOn: null };
const returned = { ...record, returnedOn: '2026-12-07' };
const native = (body: typeof record | typeof returned) => Response.json(body, { headers: { 'Cache-Control': 'no-store' } });
const unconfirmed = { kind: 'error',
  message: 'Return could not be confirmed. Check the exact loan and retry; repeating a return does not create another record.' };
const confirmed = { kind: 'success', message: 'Return recorded for SYNTHETIC-COPY on 2026-12-07 (school local).' };

// Exercise the real Server Action, current scope/capability checks and API adapter.
function fixture({ read = () => native(record), write = () => native(returned), canIssue = true }:
  { read?: () => Response; write?: () => Response; canIssue?: boolean } = {}) {
  const modules = new Map<string, Record<string, unknown>>();
  const calls: string[] = [], invalidated: string[] = [];
  const transportErrors: unknown[] = [];
  const fetchFixture: typeof fetch = async (url, request) => {
    try {
      assert.ok(url instanceof URL);
      assert.equal(url.origin, origin);
      assert.equal(url.search, '');
      assert.equal(request?.cache, 'no-store');
      assert.equal(request?.redirect, 'error');
      assert.equal(request?.body, undefined);
      assert.equal(new Headers(request?.headers).get('authorization'), 'Bearer ' + token);
      const key = request?.method + ' ' + url.pathname;
      calls.push(key);
      if (key === reads[0]) return Response.json([{ id: school, slug: 'synthetic-school',
        displayName: 'Synthetic school', permissions: ['library.loans.manage'] }]);
      if (key === reads[1]) return Response.json({ canRead: true, canIssue, schoolToday: '2026-12-07' });
      if (key === reads[2]) return read();
      assert.equal(key, put);
      return write();
    } catch (error) {
      transportErrors.push(error);
      throw error;
    }
  };
  function load(file: string): Record<string, unknown> {
    const cached = modules.get(file);
    if (cached) return cached;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true, compilerOptions: {
        module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, esModuleInterop: true, ignoreDeprecations: '6.0',
      },
    });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    modules.set(file, module.exports);
    const from = (name: string): unknown => {
      if (name === 'server-only') return {};
      if (name === 'next/headers') return { headers: async () => new Headers({ origin }) };
      if (name === 'next/cache') return { revalidatePath: (path: string) => invalidated.push(path) };
      if (name === 'next/navigation') return {
        notFound: () => { throw new Error('Fixture refused scope'); },
        redirect: () => { throw new Error('Fixture requires sign-in'); },
      };
      if (!name.startsWith('.')) return external(name);
      const path = resolve(dirname(file), name);
      if (path === resolve(web, 'lib/auth')) return { sessionToken: async () => token, appOrigin: () => origin };
      return load([path, path + '.ts', path + '.tsx'].find(existsSync) ?? path);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      from, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: origin } });
    return module.exports;
  }
  const actions = load(resolve(web, 'app/workspace/[schoolId]/library-circulation/actions.ts')) as
    typeof import('../app/workspace/[schoolId]/library-circulation/actions.ts');
  return { calls, invalidated, run: async () => {
    const form = new FormData();
    form.set('confirmed', 'yes');
    const outcome = await actions.returnLibraryLoan(school, loan, form);
    assert.deepEqual(transportErrors, []);
    return outcome;
  } };
}

const incomplete = [
  ['queued 202', { status: 202 }],
  ['partial 206', { status: 206 }],
  ['ranged 200', { status: 200, headers: { 'Content-Range': 'bytes 0-10/100' } }],
  ['non-JSON 200', { status: 200, headers: { 'Content-Type': 'text/plain' } }],
] as const;
for (const [problem, init] of incomplete) {
  const unverified = (body: typeof record | typeof returned) => Response.json(body, init);
  test('an exact loan preflight with ' + problem + ' cannot dispatch or confirm a return', async () => {
    for (const row of [record, returned]) {
      const f = fixture({ read: () => unverified(row) });
      assert.deepEqual(await f.run(), unconfirmed);
      assert.deepEqual(f.calls, reads);
      assert.deepEqual(f.invalidated, []);
    }
  });
  test('an exact return acknowledgement with ' + problem + ' cannot confirm or refresh the loan', async () => {
    const f = fixture({ write: () => unverified(returned) });
    assert.deepEqual(await f.run(), unconfirmed);
    assert.deepEqual(f.calls, [...reads, put]);
    assert.deepEqual(f.invalidated, []);
  });
}

test('a complete exact native return confirms once and a subsequent returned read does not repeat the write', async () => {
  let saved = false;
  const f = fixture({
    read: () => native(saved ? returned : record),
    write: () => { saved = true; return native(returned); },
  });
  assert.deepEqual(await f.run(), confirmed);
  assert.deepEqual(await f.run(), confirmed);
  assert.deepEqual(f.calls, [...reads, put, ...reads]);
  assert.deepEqual(f.invalidated, [base, base + '/' + loan, base, base + '/' + loan]);
});

test('uncertain return does not replay and an explicit recheck recovers the already-returned exact loan', async () => {
  let saved = false;
  const f = fixture({
    read: () => native(saved ? returned : record),
    write: () => { saved = true; return Response.json(returned, { status: 206 }); },
  });
  assert.deepEqual(await f.run(), unconfirmed);
  assert.deepEqual(f.invalidated, []);
  assert.deepEqual(await f.run(), confirmed);
  assert.deepEqual(f.calls, [...reads, put, ...reads]);
  assert.deepEqual(f.invalidated, [base, base + '/' + loan]);
});

test('a mismatched loan or revoked capability stays unconfirmed without revalidating', async () => {
  const wrong = fixture({ write: () => native({ ...returned, id: id(6) }) });
  assert.deepEqual(await wrong.run(), unconfirmed);
  assert.deepEqual(wrong.calls, [...reads, put]);
  assert.deepEqual(wrong.invalidated, []);
  const refused = fixture({ canIssue: false });
  assert.deepEqual(await refused.run(), unconfirmed);
  assert.deepEqual(refused.calls, reads.slice(0, 2));
  assert.deepEqual(refused.invalidated, []);
});

for (const changes of [
  { bookId: id(11) }, { copyId: id(12) }, { accessionCode: 'SYNTHETIC-OTHER-COPY' },
  { studentId: id(13) }, { issuedOn: '2026-12-05' }, { dueOn: '2026-12-12' },
]) {
  test('a return receipt with the same UUID cannot change ' + Object.keys(changes)[0], async () => {
    const f = fixture({ write: () => native({ ...returned, ...changes }) });
    assert.deepEqual(await f.run(), unconfirmed);
    assert.deepEqual(f.calls, [...reads, put]);
    assert.deepEqual(f.invalidated, []);
  });
}

test('a borrower display-name correction does not invalidate the return of the exact same loan', async () => {
  const f = fixture({ write: () => native({ ...returned, studentName: 'Synthetic corrected display name' }) });
  assert.deepEqual(await f.run(), confirmed);
  assert.deepEqual(f.calls, [...reads, put]);
  assert.deepEqual(f.invalidated, [base, base + '/' + loan]);
});
