import assert from 'node:assert/strict';
import {test} from 'node:test';
import { createHash } from 'node:crypto';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';

import { classifyReleasedStudentFeedback, studentFeedbackQuery, studentFeedbackRoute } from '../lib/student-feedback-contracts.ts';

const expected = { score: 0, maxScore: 12, comment: '<script>plain</script>' };
const input = { ...expected, gradedAt: '2026-11-26T09:20:00Z', published: true, submissionRevision: 2, revision: 3, staffSubject: 'never expose' };
test('student sees only exact presently released answer feedback and no internal fields', () => {
  assert.deepEqual(classifyReleasedStudentFeedback(input, 2), {kind: 'released', feedback: expected});
  assert.deepEqual(classifyReleasedStudentFeedback(input, 1), {kind: 'changed'});
  assert.deepEqual(classifyReleasedStudentFeedback(input, 3), {kind: 'absent'});
  assert.deepEqual(classifyReleasedStudentFeedback({...input, published: false}, 1), {kind: 'absent'});
  assert.throws(() => classifyReleasedStudentFeedback({...input, score: 13}, 2));
});
test('feedback action pins the exact assignment fingerprint and positive safe submission revision', () => {
  const base = '/workspace/test/student';
  const assignment = 'a'.repeat(64);
  const link = new URL(studentFeedbackRoute(base, 'my-work', assignment, 2), 'https://local.example');
  assert.equal(link.pathname, base + '/my-work/feedback');
  assert.deepEqual(studentFeedbackQuery.parse(Object.fromEntries(link.searchParams)), {assignment, revision: 2});
  for (const revision of ['0', '01', '-1', '9007199254740992', ['2', '2']]) {
    assert.equal(studentFeedbackQuery.safeParse({assignment, revision}).success, false);
  }
  assert.equal(studentFeedbackQuery.safeParse({assignment, revision: '2', student: 'not accepted'}).success, false);
});

const web = fileURLToPath(new URL('../', import.meta.url));
const external = createRequire(import.meta.url);
const id = (n: number) => '75c78a30-ba28-4554-8325-' + String(n).padStart(12, '0');
const school = id(1), after = id(41), work = id(42);
const member = '/api/v1/me/schools', api = '/api/v1/schools/' + school;
const own = api + '/my-student', listing = api + '/my-student-homework';
const exact = listing + '/' + work + '/submission';
const page = '/workspace/' + school + '/student';
const origin = 'http://127.0.0.1:8080', token = 'synthetic-own-student-session';
const assignment = { id: work, title: 'Fictional exact assignment', instructions: 'Synthetic instructions', dueOn: '2028-02-29',
  classLabel: 'Fictional class', section: 'A', subjectLabel: 'Fictional studies', submissionRevision: 3 };
const answer = { answer: 'Fictional saved answer', revision: 3, submittedAt: '2026-11-28T07:30:00Z' };
const notFound = new Error('synthetic intended notFound');
const redirect = new Error('synthetic intended sign-in');
const feedback = listing + '/' + work + '/feedback';
const assignmentFingerprint = createHash('sha256').update(JSON.stringify([assignment.id, assignment.title,
  assignment.instructions, assignment.dueOn, assignment.classLabel, assignment.section, assignment.subjectLabel])).digest('hex');
type Query = Record<string, string | string[] | undefined>;


function fixture() {
  const cache = new Map<string, Record<string, unknown>>();
  const reads: string[] = [];
  let readFeedback: () => Response = () => Response.json({ ...input, submissionRevision: answer.revision });
  let linked = true;
  const fetchFixture: typeof fetch = async (url, init) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, origin);
    assert.equal(init?.method, 'GET');
    assert.equal(init?.cache, 'no-store');
    assert.equal(new Headers(init?.headers).get('authorization'), 'Bearer ' + token);
    reads.push(url.pathname + url.search);
    if (url.pathname === member) return Response.json([{ id: school, slug: 'fictional-school', displayName: 'Fictional school' }]);
    if (url.pathname === own) return linked ? Response.json({ displayName: 'Fictional learner' }) : new Response(null, { status: 403 });
    if (url.pathname + url.search === listing + '?limit=31&after=' + after) return Response.json([assignment]);
    if (url.pathname + url.search === exact) return Response.json(answer);
    assert.equal(url.pathname + url.search, feedback);
    return readFeedback();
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
      if (name === 'next/navigation')
        return { notFound: () => { throw notFound; }, redirect: () => { throw redirect; } };
      if (name === 'next/link') return ({ children, prefetch: _prefetch, ...props }: { children?: ReactNode; prefetch?: boolean }) =>
        createElement('a', props, children);
      if (!name.startsWith('.')) return external(name);
      const path = resolve(dirname(file), name);
      if (path === resolve(web, 'lib/auth')) return { sessionToken: async () => token };
      return load([path, path + '.ts', path + '.tsx'].find(existsSync) ?? path);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      from, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: origin } });
    return module.exports;
  }
  const { default: Page } = load(resolve(web, 'app/workspace/[schoolId]/student/[workId]/feedback/page.tsx')) as {
    default: (input: { params: Promise<{ schoolId: string; workId: string }>; searchParams: Promise<Query> }) => Promise<ReactNode>;
  };
  return { reads, change: (next: () => Response) => { readFeedback = next; },
    revoke: () => { linked = false; },
    page: (query: Query) => Page({ params: Promise.resolve({ schoolId: school, workId: work }), searchParams: Promise.resolve(query) })
      .then(renderToStaticMarkup) };
}


test('newly published feedback for a newer answer is not mistaken for missing feedback', async () => {
  const f = fixture();
  const selected = { after, assignment: assignmentFingerprint, revision: '3' };
  const expectedReads = [member, own, listing + '?limit=31&after=' + after, exact, feedback];
  f.change(() => Response.json({ ...input, submissionRevision: 4, score: 7, comment: 'Newer grade must not show here' }));
  const stale = await f.page(selected);
  assert.match(stale, /The assignment or answer changed/);
  assert.doesNotMatch(stale, /No feedback has been released|Score:|Newer grade must not show here/);
  assert.match(stale, /href="[^"]+">Back to assignment<\/a>/);
  const href = stale.match(/href="([^"]+)">Back to assignment<\/a>/)![1].replaceAll('&amp;', '&');
  assert.equal(href, page + '?work=' + work + '&after=' + after);
  assert.deepEqual(f.reads.splice(0), expectedReads);

  f.change(() => Response.json({ ...input, submissionRevision: 3 }));
  const released = await f.page(selected);
  assert.match(released, /Score:<\/strong> 0 \/ 12/);
  assert.match(released, /plain/);
  assert.deepEqual(f.reads.splice(0), expectedReads);

  f.change(() => new Response(null, { status: 404 }));
  const absent = await f.page(selected);
  assert.match(absent, /No feedback has been released/);
  assert.doesNotMatch(absent, /Score:|The assignment or answer changed/);
  assert.deepEqual(f.reads.splice(0), expectedReads);
  f.change(() => Response.json({ ...input, submissionRevision: 4 }, { status: 206, headers: { 'Content-Range': 'items 0-0/2' } }));
  const partial = await f.page(selected);
  assert.doesNotMatch(partial, /Score:|The assignment or answer changed/);
  assert.deepEqual(f.reads.splice(0), expectedReads);
  f.change(() => Response.json({ ...input, submissionRevision: 4, published: false }));
  const withdrawn = await f.page(selected);
  assert.match(withdrawn, /No feedback has been released/);
  assert.doesNotMatch(withdrawn, /Score:|The assignment or answer changed/);
  assert.deepEqual(f.reads.splice(0), expectedReads);
  f.change(() => new Response(null, { status: 403 }));
  const denied = await f.page(selected);
  assert.match(denied, /Feedback is not available with your current access/);
  assert.doesNotMatch(denied, /Score:|The assignment or answer changed/);
  assert.deepEqual(f.reads.splice(0), expectedReads);
  f.revoke();
  await assert.rejects(f.page(selected), notFound);
  assert.deepEqual(f.reads.splice(0), [member, own]);
});

test('only complete feedback can report an exact grade or a change to the selected answer', async () => {
  const f = fixture();
  const selected = { after, assignment: assignmentFingerprint, revision: '3' };
  const expectedReads = [member, own, listing + '?limit=31&after=' + after, exact, feedback];
  for (const envelope of [{ status: 202 }, { status: 206 }, { headers: { 'Content-Range': 'items 0-0/2' } }]) {
    for (const submissionRevision of [3, 4]) {
      f.change(() => Response.json({ ...input, submissionRevision, score: 7, comment: 'Partial teacher comment' }, envelope));
      const partial = await f.page(selected);
      assert.doesNotMatch(partial, /Score:|Partial teacher comment|No feedback has been released|The assignment or answer changed/);
      assert.match(partial, /Could not verify the released feedback for this answer/);
      const href = partial.match(/href="([^"]+)">Back to assignment<[/]a>/)?.[1]?.replaceAll('&amp;', '&');
      assert.equal(href, page + '?work=' + work + '&after=' + after);
      assert.deepEqual(f.reads.splice(0), expectedReads);
    }
  }
  f.change(() => Response.json({ ...input, submissionRevision: 3, score: 7 }));
  const verified = await f.page(selected);
  assert.match(verified, /Score:<[/]strong> 7 \/ 12/);
  assert.doesNotMatch(verified, /Could not verify/);
  assert.deepEqual(f.reads, expectedReads);
});
