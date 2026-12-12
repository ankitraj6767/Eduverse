import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import ts from 'typescript';
import { createElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import type { ReturnResult } from '../app/workspace/[schoolId]/library-circulation/actions.ts';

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
const unconfirmed = { kind: 'uncertain',
  message: 'The return could not be confirmed. Check the exact loan status before trying again.' };
const notSent = { kind: 'error', message:'No return request was sent. Check access and the exact loan before trying again.' };
const confirmed = { kind: 'success', message: 'Return recorded for SYNTHETIC-COPY on 2026-12-07 (school local).' };
const observed = { kind: 'success', message: 'Return already recorded for SYNTHETIC-COPY on 2026-12-07 (school local).' };
const confirmation = () => { const form = new FormData(); form.set('confirmed','yes'); return form; };
type Reducer = (previous: ReturnResult, data: FormData) => Promise<ReturnResult>;

// Exercise the real Server Action, current scope/capability checks and API adapter.
function fixture({ read = () => native(record), write = () => native(returned), canIssue = true, scopeLoan = loan }:
  { read?: () => Response; write?: () => Response; canIssue?: boolean; scopeLoan?:string } = {}) {
  const loanPath=library+'/loans/'+scopeLoan;
  const modules = new Map<string, Record<string, unknown>>();
  const calls: string[] = [], invalidated: string[] = [];
  const transportErrors: unknown[] = [];
  let returnState: ReturnResult = { kind: 'idle' };
  let reducer: Reducer | undefined;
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
      if (key === 'GET '+loanPath) return read();
      assert.equal(key, 'PUT '+loanPath+'/return');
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
        jsx: ts.JsxEmit.ReactJSX,
      },
    });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    modules.set(file, module.exports);
    const from = (name: string): unknown => {
      if (name === 'server-only' || name.endsWith('.module.css')) return {};
      if (name === 'react' && file.endsWith('/return-form.tsx')) return { useActionState: (action: Reducer) => {
        reducer = action;
        return [returnState, () => {}, false];
      } };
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
    const outcome = await actions.returnLibraryLoan(school, scopeLoan, confirmation());
    assert.deepEqual(transportErrors, []);
    return outcome;
  }, form: (value: ReturnResult = { kind: 'idle' }) => {
    returnState = value;
    reducer = undefined;
    const { ReturnLoanForm } = load(resolve(web, 'app/workspace/[schoolId]/library-circulation/[loanId]/return-form.tsx')) as
      typeof import('../app/workspace/[schoolId]/library-circulation/[loanId]/return-form.tsx');
    const checkHref = base+'/'+scopeLoan+'?after='+id(1)+'&focus=open';
    const html = renderToStaticMarkup(createElement(ReturnLoanForm,{
      school, loan:scopeLoan, accessionCode:record.accessionCode, borrower:record.studentName, checkHref,
    }));
    assert.ok(reducer);
    return { html, submit: reducer as Reducer, checkHref };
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
      assert.deepEqual(await f.run(), notSent);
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
  assert.deepEqual(await f.run(), observed);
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
  assert.deepEqual(await f.run(), observed);
  assert.deepEqual(f.calls, [...reads, put, ...reads]);
  assert.deepEqual(f.invalidated, [base, base + '/' + loan]);
});

test('a queued exact physical return may not resend after an ambiguous native reply', async () => {
  const f = fixture({ write: () => Response.json(returned, { status: 206 }) });
  const form = f.form();
  const first = await form.submit({ kind:'idle' },confirmation());
  // React can enqueue before disabled state paints; the reducer still gets the prior result.
  const queued = await form.submit(first,confirmation());
  assert.deepEqual(f.calls,[...reads,put],'Exactly one reviewed PUT from the same form');
  assert.deepEqual(first,unconfirmed);
  assert.equal(queued,first);
  const locked = f.form(first);
  assert.match(locked.html,/<fieldset[^>]+disabled=""/);
  assert.ok(locked.html.includes('href="'+locked.checkHref.replace('&','&amp;')+'">Check this exact loan status</a>'));
  assert.doesNotMatch(locked.html,/Return recorded for/);
  assert.deepEqual(f.invalidated,[]);
  const anotherId=id(20), anotherPath=library+'/loans/'+anotherId;
  const another=fixture({scopeLoan:anotherId,
    read:()=>native({...record,id:anotherId}),write:()=>native({...returned,id:anotherId})});
  const independentlyReviewed=another.form();
  assert.doesNotMatch(independentlyReviewed.html,/<fieldset[^>]+disabled=""/);
  assert.deepEqual(await independentlyReviewed.submit({kind:'idle'},confirmation()),confirmed);
  assert.deepEqual(another.calls,[...reads.slice(0,2),'GET '+anotherPath,'PUT '+anotherPath+'/return']);
  assert.deepEqual(f.calls,[...reads,put]);
});

test('definitive return refusals are not marked uncertain and preflight still cannot send',async()=>{
  for(const status of [401,403,404,409]){
    const f = fixture({write:()=>new Response(null,{status})});
    const refused = await f.run();
    assert.equal(refused.kind,'error');
    assert.match(refused.message??'',/did not accept/);
    assert.doesNotMatch(f.form(refused).html,/Check this exact loan status/);
    assert.deepEqual(f.calls,[...reads,put]);
    assert.deepEqual(f.invalidated,[]);
  }
  const fresh = fixture();
  const review = fresh.form();
  const result = await review.submit({kind:'idle'},confirmation());
  assert.deepEqual(result,confirmed);
  assert.equal(await review.submit(result,confirmation()),result);
  assert.deepEqual(fresh.calls,[...reads,put]);
});

test('a mismatched loan or revoked capability stays unconfirmed without revalidating', async () => {
  const wrong = fixture({ write: () => native({ ...returned, id: id(6) }) });
  assert.deepEqual(await wrong.run(), unconfirmed);
  assert.deepEqual(wrong.calls, [...reads, put]);
  assert.deepEqual(wrong.invalidated, []);
  const refused = fixture({ canIssue: false });
  assert.deepEqual(await refused.run(), notSent);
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
