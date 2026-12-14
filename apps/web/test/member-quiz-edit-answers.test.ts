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

const web = fileURLToPath(new URL('../', import.meta.url)), external = createRequire(import.meta.url);
const id = (n: number) => '46d612bc-63e7-4a85-9a53-' + String(n).padStart(12, '0');
const school = id(1), course = id(2), quiz = id(3), child = id(4);
const origin = 'http://127.0.0.1:8080', token = 'synthetic-quiz-verified-learner', key = new Uint8Array(32).fill(78);
const base = '/workspace/' + school + '/my-learning/quizzes';
const member = '/api/v1/me/schools', api = '/api/v1/schools/' + school, caps = api + '/my-learning/capabilities', own = api + '/my-student';
const coursePath = api + '/my-learning/courses/' + course;
const paperPath = coursePath + '/quizzes/' + quiz, attempt = paperPath + '/attempt';
const appCourse='/workspace/'+school+'/my-learning';
const privateHeaders = { 'cache-control': 'no-store' };
const denied = new Error('Synthetic private refusal');
const paper = { quiz: { id: quiz, title: 'Fictional practice quiz', state: 'PUBLISHED', revision: 4 },
  questions: Array.from({ length: 2 }, (_, i) => ({
    id: id(i + 10), position: i + 1, prompt: 'Fictional question ' + (i + 1),
    choices: ['Choice A' + (i + 1), 'Choice B' + (i + 1)],
  })) };

function fixture() {
  const calls: string[] = [], modules = new Map<string, { exports: Record<string, unknown> }>();
  let attemptStatus = 404, ownStatus = 200, revision = paper.quiz.revision, courseStatus = 200, editorSelection: string | undefined;
  const fetchFixture: typeof fetch = async (url, options) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, origin);
    assert.equal(options?.method, 'GET', 'opening/editing/preparing is read-only; do not submit a quiz');
    assert.equal(options?.cache, 'no-store');
    assert.equal(options?.body, undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'), 'Bearer ' + token);
    calls.push(url.pathname + url.search);
    if (url.pathname === member) return Response.json([{ id: school, slug: 'fictional', displayName: 'Fictional School' }]);
    if (url.pathname === caps) return Response.json({ enabled: true });
    if (url.pathname === own)
      return ownStatus === 200 ? Response.json({ displayName: 'Fictional own learner' }) : new Response(null, { status: ownStatus });
    if (url.pathname === attempt)
      return attemptStatus === 200 ? Response.json({ score: 1, total: 2 }) : new Response(null, { status: attemptStatus });
    if (url.pathname === coursePath + '/quizzes') return Response.json([paper.quiz]);
    if (url.pathname === coursePath) return courseStatus === 200 ? Response.json({
      course:{id:course,subjectLabel:'Fictional subject',title:'Original learner course',summary:'Fictional course summary',state:'PUBLISHED'},
      lessons:[{id:id(11),position:1,title:'Fictional next lesson',body:'Fictional next lesson body'}],
    }, { headers: privateHeaders }) : new Response(null,{status:courseStatus});
    if (url.pathname === coursePath + '/first-unmarked-lesson') return courseStatus === 200 ?
      Response.json({ state:'FIRST_NOT_MARKED', lessonId:id(11), position:1 }, { headers: privateHeaders }) :
      new Response(null, { status: courseStatus });
    if (url.pathname === coursePath + '/progress') return Response.json({lessonCount:1,completed:[]},{headers:privateHeaders});
    assert.equal(url.pathname, paperPath);
    return Response.json({ ...paper, quiz: { ...paper.quiz, revision } });
  };
  function load(file: string): Record<string, unknown> {
    const previous = modules.get(file);
    if (previous) return previous.exports;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), { fileName: file, reportDiagnostics: true,
      compilerOptions: { module: ts.ModuleKind.CommonJS, jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022, ignoreDeprecations: '6.0' } });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    modules.set(file, module);
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })((name: string) => {
      if (name === 'server-only' || name.endsWith('.module.css')) return {};
      if (name === 'next/navigation') return { notFound: () => { throw denied; }, redirect: () => { throw denied; } };
      if (name === 'next/link') return ({ children }: { children?: ReactNode }) => children;
      if (name === 'next/headers') return { headers: async () => new Headers({ Origin: origin }) };
      if (!name.startsWith('.')) return external(name);
      const target = resolve(dirname(file), name);
      if (target === resolve(web, 'lib/auth')) return { sessionToken: async () => token, key: () => key, appOrigin: () => origin };
      if (target.endsWith('/quizzes/entry')) return { MemberQuizEntry: () => null };
      const loaded = load([target, target + '.ts', target + '.tsx'].find(existsSync) ?? target);
      if (target.endsWith('/quizzes/answer-form')) {
        type Answers = typeof import('../app/workspace/[schoolId]/my-learning/quizzes/answer-form').QuizAnswers;
        return { ...loaded, QuizAnswers: (props: Parameters<Answers>[0]) => {
          editorSelection = props.selection;
          return createElement(loaded.QuizAnswers as Answers, props);
        } };
      }
      return loaded;
    }, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: origin } });
    return module.exports;
  }
  const source = 'app/workspace/[schoolId]/my-learning/quizzes/';
  const { default: Page } = load(resolve(web, source + 'page.tsx')) as typeof import('../app/workspace/[schoolId]/my-learning/quizzes/page');
  const { prepareQuizReview } = load(resolve(web, source + 'actions.ts')) as typeof import('../app/workspace/[schoolId]/my-learning/quizzes/actions');
  return { calls, setAttemptStatus: (status: number) => { attemptStatus = status; },
    revoke: () => { ownStatus = 403; }, changePaper: () => { revision++; },
    getEditorSelection: () => editorSelection,
    prepareQuizReview, changeCourseStatus: (status:number)=>{courseStatus=status;},
    async renderCourse(searchParams: Record<string,string>){
      const {default: Course}=load(resolve(web,'app/workspace/[schoolId]/my-learning/page.tsx')) as
        typeof import('../app/workspace/[schoolId]/my-learning/page');
      return renderToStaticMarkup(await Course({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(searchParams)}));
    },
    async renderContinue(searchParams: Record<string,string>) {
      const {default: Continue}=load(resolve(web,'app/workspace/[schoolId]/my-learning/courses/[courseId]/continue/page.tsx')) as
        typeof import('../app/workspace/[schoolId]/my-learning/courses/[courseId]/continue/page');
      return renderToStaticMarkup(await Continue({
        params:Promise.resolve({schoolId:school,courseId:course}),searchParams:Promise.resolve(searchParams),
      }));
    },
    async render(searchParams: Record<string, string | string[]>) {
      editorSelection = undefined;
      return renderToStaticMarkup(await Page({ params: Promise.resolve({ schoolId: school }),
        searchParams: Promise.resolve(searchParams) }));
    } };
}
const paperticket = () => sealMemberQuiz(key, token, school, { kind: 'student-paper', course, quiz });
const pageReads = [member, caps, own, attempt, paperPath];
const prepareReads = [member, own, paperPath];

async function reviewed(f: ReturnType<typeof fixture>) {
  const reply = await f.prepareQuizReview({ school, selection: await paperticket(), picks: [1, 0] });
  assert.equal(reply.kind, 'ready');
  const selection = new URL(reply.href, origin).searchParams.get('selection')!;
  assert.ok(selection);
  return selection;
}

test('reviewing and returning to the exact unsubmitted quiz keeps the choices editable and still requires a new review', async () => {
  const f = fixture(), selection = await reviewed(f);
  assert.deepEqual(f.calls.splice(0), prepareReads);
  const review = await f.render({ selection });
  assert.match(review, /Selected: Choice B1/);
  assert.match(review, /Selected: Choice A2/);
  assert.deepEqual(f.calls.splice(0), pageReads);
  const href = review.match(/href="([^"]+)">Return to the paper before submitting<[/]a>/)?.[1];
  assert.ok(href);
  const target = new URL(href.replaceAll('&amp;', '&'), origin);
  assert.equal(target.origin + target.pathname, origin + base);
  const edit = await f.render(Object.fromEntries(target.searchParams));
  assert.match(edit, /Answer quiz questions/);
  assert.doesNotMatch(edit, /Confirm exact quiz submission|Submit quiz|Score:/);
  assert.match(edit, /<input(?=[^>]*name="question-1")(?=[^>]*checked="")[^>]*\/> Choice B1/);
  assert.match(edit, /<input(?=[^>]*name="question-2")(?=[^>]*checked="")[^>]*\/> Choice A2/);
  assert.deepEqual(f.calls.splice(0), pageReads);
  assert.deepEqual(Object.fromEntries(target.searchParams), { selection, edit: '1' });
  assert.ok(!target.search.includes(quiz));
  const paperSelection = f.getEditorSelection();
  assert.ok(paperSelection);
  assert.deepEqual(await openMemberQuiz(key, paperSelection, token, school), { kind: 'student-paper', course, quiz });
  const prepared = await f.prepareQuizReview({ school, selection: paperSelection, picks: [0, 0] });
  assert.equal(prepared.kind, 'ready');
  assert.deepEqual(f.calls.splice(0), prepareReads);
  const revised = await f.render(Object.fromEntries(new URL(prepared.href, origin).searchParams));
  assert.match(revised, /Selected: Choice A1/);
  assert.match(revised, /Confirm exact quiz submission/);
  assert.deepEqual(f.calls, pageReads);
});

test('editing requires a still-current learner review; saved or unverified attempts never reopen answers', async () => {
  const f = fixture(), selection = await reviewed(f);
  f.calls.length = 0;
  const review = { selection, edit: '1' };
  f.setAttemptStatus(200);
  const saved = await f.render(review);
  assert.match(saved, /Score: 1 out of 2/);
  assert.doesNotMatch(saved, /Answer quiz questions|Confirm exact quiz submission|Fictional question/);
  assert.deepEqual(f.calls.splice(0), pageReads.slice(0, 4));
  f.setAttemptStatus(503);
  const uncertain = await f.render(review);
  assert.match(uncertain, /result is unavailable/);
  assert.doesNotMatch(uncertain, /Answer quiz questions|Confirm exact quiz submission|Fictional question/);
  assert.deepEqual(f.calls.splice(0), pageReads.slice(0, 4));
  f.setAttemptStatus(404);
  f.changePaper();
  await assert.rejects(f.render(review), denied);
  assert.deepEqual(f.calls.splice(0), pageReads);
  f.revoke();
  await assert.rejects(f.render(review), denied);
  assert.deepEqual(f.calls.splice(0), pageReads.slice(0, 3));
});

test('edit flag cannot be repeated, used for a guardian token, or attached to a blank paper', async () => {
  const f = fixture(), selection = await reviewed(f);
  f.calls.length = 0;
  await assert.rejects(f.render({ selection, edit: ['1', '1'] }), denied);
  assert.deepEqual(f.calls, []);
  await assert.rejects(f.render({ selection, edit: 'yes' }), denied);
  assert.deepEqual(f.calls, []);
  const guardian = await sealMemberQuiz(key, token, school, { kind: 'guardian-score', course, child, quiz, title: 'Synthetic score' });
  for (const wrong of [await paperticket(), guardian]) {
    await assert.rejects(f.render({ selection: wrong, edit: '1' }), denied);
    assert.deepEqual(f.calls.splice(0), pageReads.slice(0, 2));
  }
  const blank = await f.render({ selection: await paperticket() });
  assert.match(blank, /0 of 2 answered/);
  assert.doesNotMatch(blank, /checked=""|Confirm exact quiz submission/);
  assert.deepEqual(f.calls, pageReads);
});

test('learner returns from an exact verified quiz result to the original published course and its next lesson', async () => {
  const f=fixture(), selection=await reviewed(f);
  f.setAttemptStatus(200);
  f.calls.length=0;
  const score=await f.render({selection});
  assert.match(score,/Score: 1 out of 2/);
  assert.deepEqual(f.calls.splice(0),pageReads.slice(0,4));
  const href=score.match(/href="([^"]+)">Back to this course<[/]a>/)?.[1];
  assert.ok(href,'a verified own result should retain the exact course');
  const destination=new URL(href.replaceAll('&amp;','&'),origin);
  assert.equal(destination.origin+destination.pathname,origin+appCourse);
  const query=Object.fromEntries(destination.searchParams);
  assert.deepEqual(query,{view:'self',course});
  assert.ok(!destination.search.includes(selection)&&!destination.search.includes(quiz));
  const courseView=await f.renderCourse(query);
  assert.match(courseView,/Original learner course/);
  const nextHref=courseView.match(/href="([^"]+)">Check first lesson not marked complete<[/]a>/)?.[1];
  assert.ok(nextHref);
  assert.match(courseView,/Fictional next lesson/);
  const next=new URL(nextHref,origin);
  assert.equal(next.origin+next.pathname,origin+appCourse+'/courses/'+course+'/continue');
  assert.equal(next.search,'');
  assert.deepEqual(f.calls.splice(0),[member,caps,own,coursePath,coursePath+'/progress']);
  const checked=await f.renderContinue(Object.fromEntries(next.searchParams));
  assert.match(checked,/Lesson 1: Fictional next lesson/);
  assert.ok(checked.includes('href="'+appCourse+'/courses/'+course+'/lessons/'+id(11)+'">Open this focused lesson'));
  assert.ok(checked.includes('href="'+appCourse+'?view=self&amp;course='+course+'#course-lesson-1">Go to this lesson in my course'));
  assert.doesNotMatch(checked,/Fictional next lesson body|Confirm exact quiz submission/);
  assert.deepEqual(f.calls.splice(0),[member,coursePath+'/first-unmarked-lesson',coursePath,coursePath+'/progress']);
  f.changeCourseStatus(404);
  await assert.rejects(f.renderCourse(query),denied);
  assert.deepEqual(f.calls.splice(0),[member,caps,own,coursePath]);
  await assert.rejects(f.renderContinue({}),denied);
  assert.deepEqual(f.calls.splice(0),[member,coursePath+'/first-unmarked-lesson']);
  f.setAttemptStatus(503);
  const unavailable=await f.render({selection});
  assert.match(unavailable,/The quiz result is unavailable/);
  assert.doesNotMatch(unavailable,/Back to this course|Original learner course/);
  assert.deepEqual(f.calls,pageReads.slice(0,4));
});

test('own quiz list and paper already provide the exact course return before submission',async()=>{
  const f=fixture();
  const query={selection:await sealMemberQuiz(key,token,school,{kind:'student-list',course})};
  const target='href="'+appCourse+'?view=self&amp;course='+course+'">Back to this course';
  assert.ok((await f.render(query)).includes(target));
  assert.deepEqual(f.calls.splice(0),[member,caps,own,coursePath+'/quizzes?limit=25']);
  assert.ok((await f.render({selection:await paperticket()})).includes(target));
  assert.deepEqual(f.calls,pageReads);
});
