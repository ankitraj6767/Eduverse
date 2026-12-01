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
import { openMemberQuiz, sealMemberQuiz } from '../lib/member-quiz-ticket.ts';

const web = fileURLToPath(new URL('../', import.meta.url));
const external = createRequire(import.meta.url);
const id = (n: number) => '86b48640-aba4-4d1b-98d9-' + String(n).padStart(12, '0');
const school = id(1), otherSchool = id(2), course = id(3), childAfter = id(24), child = id(25);
const token = 'fictional-family-session', key = Buffer.alloc(32, 19);
const root = '/api/v1/schools/' + school;
const picker = root + '/my-children?limit=25&after=' + childAfter;
const courseRoot = root + '/my-learning/children/' + child + '/courses/' + course;
const list = courseRoot + '/quiz-scores?limit=25', score = courseRoot + '/quizzes/' + id(125) + '/score';
const rows = Array.from({ length: 25 }, (_, i) => ({ id: id(i + 101), title: 'Published quiz ' + (i + 1), score: 2, total: 3 }));
const selectorDenied = new Error('synthetic notFound');
const noForm = () => assert.fail('linked quiz scores are read-only');
const lesson = {id:id(31),position:1,title:'Fictional ordered lesson',body:'Fictional plain-text lesson'};
const coursePage='/workspace/'+school+'/my-learning';

function fixture() {
  const reads: string[] = [];
  const cache = new Map<string, Record<string, unknown>>();
  let current = token, allowed = true, status = 200;
  const fetchFixture: typeof fetch = async (url, opts) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, 'http://127.0.0.1:8080');
    assert.equal(opts?.method, 'GET');
    assert.equal(opts?.cache, 'no-store');
    assert.equal(new Headers(opts?.headers).get('authorization'), 'Bearer ' + current);
    const request = url.pathname + url.search;
    reads.push(request);
    if (request === '/api/v1/me/schools')
      return Response.json([school, otherSchool].map((id) => ({ id, slug: 'fictional-school', displayName: 'Fictional School' })));
    if (request === root + '/my-learning/capabilities' || request === '/api/v1/schools/' + otherSchool + '/my-learning/capabilities')
      return Response.json({ enabled: true });
    if (request === picker) return Response.json(allowed ? [{ studentId: child, displayName: 'Fictional child' }] : []);
    if (request === courseRoot) return Response.json({course:{id:course,title:'Fictional course',summary:'Course summary',
      subjectLabel:'Fictional studies',state:'PUBLISHED'},lessons:[lesson]});
    if (request === courseRoot+'/progress') return Response.json({lessonCount:1,completed:[]});
    if (request === list) return Response.json(rows);
    if (request === list + '&after=' + id(124)) return Response.json(rows.slice(-1));
    assert.equal(request, score, 'exact score never receives a cursor or a different child');
    return status === 200 ? Response.json({ score: 2, total: 3 }) : new Response(null, { status });
  };
  function load(file: string): Record<string, unknown> {
    const prior = cache.get(file);
    if (prior) return prior;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true, compilerOptions: { module: ts.ModuleKind.CommonJS,
        jsx: ts.JsxEmit.ReactJSX, esModuleInterop: true, target: ts.ScriptTarget.ES2022, ignoreDeprecations: '6.0' },
    });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    cache.set(file, module.exports);
    const from = (name: string): unknown => {
      if (name === 'server-only' || name.endsWith('.module.css')) return {};
      if (name === 'next/navigation') return { notFound: () => { throw selectorDenied; } };
      if (name === 'next/link') return ({ children, href }: { children?: ReactNode; href: string }) => createElement('a', { href }, children);
      if (!name.startsWith('.')) return external(name);
      const target = resolve(dirname(file), name);
      if (target === resolve(web, 'lib/auth')) return { sessionToken: async () => current, key: () => key };
      if (target.endsWith('/quizzes/answer-form')) return { ConfirmQuiz: noForm, QuizAnswers: noForm };
      if (target.endsWith('/quizzes/entry')) return { MemberQuizEntry: () => null };
      if (target.endsWith('/completion-view')) return {
        CourseCompletion: ({ children, editable }: { children: ReactNode; editable: boolean }) => {
          assert.equal(editable,false);
          return children;
        },
        LessonCompletion: () => null,
      };
      return load([target, target + '.ts', target + '.tsx'].find(existsSync) ?? target);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      from, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: 'http://127.0.0.1:8080' } });
    return module.exports;
  }
  const render = (url: URL, schoolId = school) => {
    const { default: Page } = load(resolve(web, 'app/workspace/[schoolId]/my-learning',
      url.pathname===coursePage?'page.tsx':'quizzes/page.tsx')) as {
      default: (input: { params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string>> }) => Promise<ReactNode>;
    };
    return Page({ params: Promise.resolve({ schoolId }), searchParams: Promise.resolve(Object.fromEntries(url.searchParams)) })
      .then(renderToStaticMarkup);
  };
  return { reads, render, changeSession: () => { current = 'different-fictional-session'; },
    revoke: () => { allowed = false; }, status: (value: number) => { status = value; } };
}

function link(html: string, label: string) {
  const found = [...html.matchAll(/<a ([^>]+)>([^<]+)<\/a>/g)].find(([, attrs, text]) =>
    text === label || attrs.includes('aria-label="' + label + '"'));
  assert.ok(found, 'missing link ' + label);
  const href = found[1]!.match(/href="([^"]+)"/)?.[1];
  assert.ok(href);
  return new URL(href.replaceAll('&amp;', '&'), 'https://fixture.example.test');
}

const scope = { course, child, childAfter };
const route = (selection: string) => new URL('/workspace/' + school + '/my-learning/quizzes?selection=' + selection, 'https://fixture.example.test');

test('guardian score on the next page returns to its exact verified published score page', async () => {
  const f = fixture();
  const start = route(await sealMemberQuiz(key, token, school, { ...scope, kind: 'guardian-list' }));
  const second = link(await f.render(start), 'Next page');
  const laterList = await f.render(second);
  assert.match(laterList, /Published quiz 25/);
  const selection = link(laterList, 'View score for Published quiz 25');
  const beforeDetail = f.reads.length;
  const detail = await f.render(selection);
  assert.match(detail, /Score: 2 out of 3/);
  assert.doesNotMatch(detail, /Review exact answers/);
  const back = link(detail, 'Back to quizzes');
  assert.deepEqual([...back.searchParams.keys()], ['selection']);
  assert.deepEqual(await openMemberQuiz(key, back.searchParams.get('selection')!, token, school),
    { ...scope, kind: 'guardian-list', after: id(124) });
  assert.deepEqual(f.reads.slice(beforeDetail), ['/api/v1/me/schools', root + '/my-learning/capabilities', picker, score]);
  const returned = await f.render(back);
  assert.match(returned, /Published quiz 25/);
  assert.doesNotMatch(returned, /Published quiz 1</);
  const first = link(returned, 'First page');
  assert.deepEqual(await openMemberQuiz(key, first.searchParams.get('selection')!, token, school), { ...scope, kind: 'guardian-list' });
  assert.equal(f.reads.at(-1), list + '&after=' + id(124));
  assert.equal(f.reads.filter((read) => read === score).length, 1);

  f.status(503);
  const unavailable = await f.render(selection);
  assert.match(unavailable, /result is unavailable/);
  assert.doesNotMatch(unavailable, /Score:|Review exact answers/);
  assert.deepEqual(await openMemberQuiz(key, link(unavailable, 'Back to quizzes').searchParams.get('selection')!, token, school),
    { ...scope, kind: 'guardian-list', after: id(124) });
  f.status(403);
  await assert.rejects(f.render(selection), selectorDenied);
  f.status(404);
  await assert.rejects(f.render(selection), selectorDenied);

  f.revoke();
  await assert.rejects(f.render(back), selectorDenied);
  await assert.rejects(f.render(selection), selectorDenied);
  assert.equal(f.reads.at(-1), picker);
  await assert.rejects(f.render(back, otherSchool), selectorDenied);
  f.changeSession();
  await assert.rejects(f.render(back), selectorDenied);
});

test('old or out-of-order guardian score tickets retain canonical first-page navigation', async () => {
  const f = fixture();
  const old = route(await sealMemberQuiz(key, token, school,
    { ...scope, kind: 'guardian-score', quiz: id(125), title: 'Published quiz 25' }));
  const back = link(await f.render(old), 'Back to quizzes');
  assert.deepEqual(await openMemberQuiz(key, back.searchParams.get('selection')!, token, school), { ...scope, kind: 'guardian-list' });
  const outOfOrder = route(await sealMemberQuiz(key, token, school,
    { ...scope, kind: 'guardian-score', quiz: id(125), title: 'Published quiz 25', after: id(126) }));
  const fallback = link(await f.render(outOfOrder), 'Back to quizzes');
  assert.deepEqual(await openMemberQuiz(key, fallback.searchParams.get('selection')!, token, school), { ...scope, kind: 'guardian-list' });
  const beforeInvalid = f.reads.length;
  await assert.rejects(f.render(route('invalid')), selectorDenied);
  assert.equal(f.reads.length, beforeInvalid);
  const tampered = new URL(old);
  const sealed = old.searchParams.get('selection')!;
  tampered.searchParams.set('selection', (sealed[0] === 'A' ? 'B' : 'A') + sealed.slice(1));
  await assert.rejects(f.render(tampered), selectorDenied);
  assert.equal(f.reads.filter((read) => read === score).length, 2);
});

test('guardian score-list exit returns to the verified original course and its linked child',async()=>{
  const f=fixture();
  const entry=route(await sealMemberQuiz(key,token,school,{...scope,kind:'guardian-list'}));
  const markup=await f.render(entry);
  assert.match(markup,/Quiz scores for Fictional child/);
  const back=link(markup,markup.includes('Back to this course')?'Back to this course':'Back to school learning');
  assert.equal(back.pathname,coursePage);
  assert.deepEqual(Object.fromEntries(back.searchParams),{view:'children',...scope});
  assert.deepEqual(f.reads.splice(0),['/api/v1/me/schools',root+'/my-learning/capabilities',picker,list]);
  const courseView=await f.render(back);
  assert.match(courseView,/Fictional course/);
  assert.match(courseView,/Fictional ordered lesson/);
  assert.doesNotMatch(courseView,/Choose whose courses to view/);
  assert.deepEqual(f.reads.splice(0),['/api/v1/me/schools',root+'/my-learning/capabilities',picker,courseRoot,courseRoot+'/progress']);

  f.revoke();
  await assert.rejects(f.render(back),selectorDenied);
  await assert.rejects(f.render(entry),selectorDenied);
  assert.deepEqual(f.reads,[
    '/api/v1/me/schools',root+'/my-learning/capabilities',picker,
    '/api/v1/me/schools',root+'/my-learning/capabilities',picker,
  ]);
});
