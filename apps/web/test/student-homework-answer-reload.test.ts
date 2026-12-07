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
const id = (n: number) => '75c78a30-ba28-4554-8325-' + String(n).padStart(12, '0');
const school = id(1), after = id(41), work = id(42);
const member = '/api/v1/me/schools', api = '/api/v1/schools/' + school;
const own = api + '/my-student', listing = api + '/my-student-homework';
const exact = listing + '/' + work + '/submission';
const page = '/workspace/' + school + '/student';
const anchor = page + '?after=' + after + '&work=' + work + '#written-answer';
const origin = 'http://127.0.0.1:8080', token = 'synthetic-own-student-session';
const assignment = { id: work, title: 'Fictional exact assignment', instructions: 'Synthetic instructions', dueOn: '2028-02-29',
  classLabel: 'Fictional class', section: 'A', subjectLabel: 'Fictional studies', submissionRevision: 3 };
const answer = { answer: 'Fictional saved answer', revision: 3, submittedAt: '2026-11-28T07:30:00Z' };
const notFound = new Error('synthetic intended notFound');
const redirect = new Error('synthetic intended sign-in');
type Query = { after?: string; work?: string };

function fixture() {
  const cache = new Map<string, Record<string, unknown>>();
  const reads: string[] = [];
  let readAnswer: () => Response = () => Response.json(answer);
  let submitted = true;
  let listed: (() => Response) | undefined;
  const fetchFixture: typeof fetch = async (url, init) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, origin);
    assert.equal(init?.method, 'GET');
    assert.equal(init?.cache, 'no-store');
    assert.equal(new Headers(init?.headers).get('authorization'), 'Bearer ' + token);
    reads.push(url.pathname + url.search);
    if (url.pathname === member) return Response.json([{ id: school, slug: 'fictional-school', displayName: 'Fictional school' }]);
    if (url.pathname === own) return Response.json({ displayName: 'Fictional learner' });
    if (url.pathname === listing)
      return listed ? listed() : Response.json([{ ...assignment, submissionRevision: submitted ? 3 : null }]);
    assert.equal(url.pathname + url.search, exact);
    return readAnswer();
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
      if (file.endsWith('/student/form.tsx') && name === './actions')
        return { submitAnswer: () => assert.fail('read route must not submit') };
      return load([path, path + '.ts', path + '.tsx'].find(existsSync) ?? path);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      from, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: origin } });
    return module.exports;
  }
  const { default: Page } = load(resolve(web, 'app/workspace/[schoolId]/student/page.tsx')) as {
    default: (input: { params: Promise<{ schoolId: string }>; searchParams: Promise<Query> }) => Promise<ReactNode>;
  };
  return { reads, change: (next: () => Response) => { readAnswer = next; },
    notSubmitted: () => { submitted = false; },
    changeList: (next?: () => Response) => { listed = next; },
    page: (query: Query) => Page({ params: Promise.resolve({ schoolId: school }), searchParams: Promise.resolve(query) })
      .then(renderToStaticMarkup) };
}

test('a temporary saved-answer read failure resumes the same assignment, without showing an editor or sending a write', async () => {
  const f = fixture();
  const pageReads = [member, own, listing + '?limit=31&after=' + after, exact];
  for (const failure of [502, 503, 504, 'timeout'] as const) {
    f.change(() => {
      if (failure === 'timeout') throw new DOMException('Synthetic deadline', 'TimeoutError');
      return new Response(null, { status: failure });
    });
    const markup = await f.page({ after, work });
    assert.match(markup, /Fictional exact assignment/);
    assert.match(markup, /role="status">We couldn’t check your saved answer/);
    const retry = markup.match(/href="([^"]+)">Reload latest answer<\/a>/)?.[1]?.replaceAll('&amp;', '&');
    assert.equal(retry, anchor);
    assert.match(markup, new RegExp('href="' + page + '\\?after=' + after + '">Back to assignments'));
    assert.doesNotMatch(markup, /Fictional saved answer|Submit revised answer|View feedback|Last submitted|textarea/);
    assert.deepEqual(f.reads.splice(0), pageReads);
    f.change(() => Response.json(answer));
    const query = Object.fromEntries(new URL(retry!, origin).searchParams);
    const resumed = await f.page(query);
    assert.match(resumed, /Fictional saved answer/);
    assert.match(resumed, /name="expectedRevision" value="3"/);
    assert.match(resumed, /Submit revised answer/);
    assert.deepEqual(f.reads.splice(0), pageReads);
  }
});

test('absence, denial and malformed answers never render the retry or an empty editor as verified', async () => {
  const f = fixture();
  for (const status of [403, 404]) {
    f.change(() => new Response(null, { status }));
    await assert.rejects(f.page({ after, work }), notFound);
  }
  f.change(() => new Response(null, { status: 401 }));
  await assert.rejects(f.page({ after, work }), redirect);
  f.change(() => new Response('{'));
  await assert.rejects(f.page({ after, work }), SyntaxError);
  f.reads.length = 0;
  await assert.rejects(f.page({ after, work: id(99) }), notFound);
  assert.ok(!f.reads.includes(exact));
  f.notSubmitted();
  f.reads.length = 0;
  const first = await f.page({ after, work });
  assert.match(first, /name="expectedRevision" value="0"/);
  assert.doesNotMatch(first, /Reload latest answer/);
  assert.ok(!f.reads.includes(exact));
});

test('mismatched list and exact answer revisions require a manual same-assignment reload', async () => {
  const f = fixture();
  const pageReads = [member, own, listing + '?limit=31&after=' + after, exact];
  for (const revision of [2, 4]) {
    f.change(() => Response.json({ ...answer, answer: 'Unverified snapshot answer', revision }));
    const markup = await f.page({ after, work });
    assert.match(markup, /Fictional exact assignment/);
    assert.match(markup, /role="status">Your saved answer changed while this assignment was loading/);
    const retry = markup.match(/href="([^"]+)">Reload latest answer<\/a>/)?.[1]?.replaceAll('&amp;', '&');
    assert.equal(retry, anchor);
    assert.doesNotMatch(markup, /Unverified snapshot answer|Submit revised answer|View feedback|Last submitted|textarea/);
    assert.deepEqual(f.reads.splice(0), pageReads);

    f.change(() => Response.json(answer));
    const resumed = await f.page(Object.fromEntries(new URL(retry!, origin).searchParams));
    assert.match(resumed, /Fictional saved answer/);
    assert.match(resumed, /name="expectedRevision" value="3"/);
    assert.match(resumed, /Submit revised answer/);
    assert.deepEqual(f.reads.splice(0), pageReads);
  }
});

test('accepted and partial exact saved answers remain unverified even if their revision matches', async () => {
  const f = fixture();
  const reads = [member, own, listing + '?limit=31&after=' + after, exact];
  for (const envelope of [{ status: 201 }, { status: 202 }, { status: 206 },
    { headers: { 'Content-Range': 'bytes 0-25/75' } }]) {
    let discarded = 0;
    f.change(() => new Response(new ReadableStream({
      start(controller) { controller.enqueue(new TextEncoder().encode(JSON.stringify(answer))); controller.close(); },
      cancel() { discarded++; },
    }), envelope));
    const waiting = await f.page({ after, work });
    assert.match(waiting, /Fictional exact assignment/);
    assert.match(waiting, /role="status">We couldn’t check your saved answer/);
    assert.doesNotMatch(waiting, /Fictional saved answer|Submit revised answer|View feedback|Last submitted|textarea/);
    assert.equal(discarded, 1, 'The ambiguous saved-answer body must not be opened.');
    const retry = waiting.match(/href="([^"]+)">Reload latest answer<\/a>/)?.[1]?.replaceAll('&amp;', '&');
    assert.equal(retry, anchor);
    assert.deepEqual(f.reads.splice(0), reads, 'Do not retry or change scope automatically.');

    f.change(() => Response.json(answer));
    const resumed = await f.page(Object.fromEntries(new URL(retry!, origin).searchParams));
    assert.match(resumed, /Fictional saved answer/);
    assert.match(resumed, /name="expectedRevision" value="3"/);
    assert.match(resumed, /Submit revised answer/);
    assert.deepEqual(f.reads.splice(0), reads);
  }
});


test('a conflicting or stale learner keyset cannot claim a submission status or open a receipt', async () => {
  const f = fixture();
  const reloadList = page + '?after=' + after;
  const listReads = [member, own, listing + '?limit=31&after=' + after];
  for (const rows of [
    [{ ...assignment, submissionRevision: null }, assignment],
    [{ ...assignment, id: id(43) }, assignment],
    [{ ...assignment, id: after }, assignment],
  ]) {
    f.changeList(() => Response.json(rows));
    for (const selection of [{ after, work }, { after }]) {
      const markup = await f.page(selection);
      assert.match(markup, /role="status">We couldn’t verify this page of assignments/);
      assert.doesNotMatch(markup, /Fictional exact assignment|Not submitted|>Submitted<|View submission receipt|textarea|Next page/);
      const retry = markup.match(/href="([^"]+)">Reload this assignment page<\/a>/)?.[1]?.replaceAll('&amp;', '&');
      assert.equal(retry, selection.work ? anchor : reloadList);
      assert.deepEqual(f.reads.splice(0), listReads);
    }
  }
  f.changeList();
  const ready = await f.page(Object.fromEntries(new URL(reloadList, origin).searchParams));
  assert.match(ready, />Submitted</);
  assert.deepEqual(f.reads.splice(0), listReads);
  const selected = await f.page(Object.fromEntries(new URL(anchor, origin).searchParams));
  assert.match(selected, /View submission receipt/);
  assert.match(selected, /Fictional saved answer/);
  assert.deepEqual(f.reads.splice(0), [...listReads, exact]);
});

test('an incomplete assignment response cannot imply a submitted or unsubmitted answer', async () => {
  const f = fixture();
  for (const init of [{ status: 202 }, { status: 206 }, { headers: { 'Content-Range': 'items 0-0/31' } }]) {
    f.changeList(() => Response.json([{ ...assignment, submissionRevision: null }], init));
    const markup = await f.page({ after, work });
    assert.match(markup, /We couldn’t verify this page of assignments/);
    assert.doesNotMatch(markup, /Fictional exact assignment|Not submitted|View submission receipt|textarea/);
    assert.match(markup.replaceAll('&amp;', '&'), new RegExp('href="' + anchor.replace('?', '\\?') + '"'));
    assert.deepEqual(f.reads.splice(0), [member, own, listing + '?limit=31&after=' + after]);
  }
});
