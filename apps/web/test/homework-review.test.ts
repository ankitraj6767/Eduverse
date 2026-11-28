import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as homework from '../lib/homework-contracts.ts';
import * as review from '../lib/homework-review-contracts.ts';
import { gradeInputSchema, homeworkFeedbackSchema, releaseInputSchema, reviewedSubmissionSchema } from '../lib/homework-review-contracts.ts';

const id = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
const form = { submissionRevision: '1', expectedRevision: '0', score: '0', maxScore: '1000', comment: '  Nice work.  ' };
test('feedback validates both exact revisions and whole-number scores against the maximum', () => {
  assert.deepEqual(gradeInputSchema.parse(form), { ...form, submissionRevision: 1, expectedRevision: 0, score: 0, maxScore: 1000, comment: 'Nice work.' });
  for (const bad of [{ submissionRevision: '0' }, { expectedRevision: '9007199254740991' }, { score: '0.5' },
    { score: '1e2' }, { maxScore: '0' }, { maxScore: '1001' }, { score: '2', maxScore: '1' }, { comment: 'x'.repeat(2001) }])
    assert.equal(gradeInputSchema.safeParse({ ...form, ...bad }).success, false);
  assert.equal(releaseInputSchema.safeParse({ published: 'true', expectedRevision: '0' }).success, false);
  assert.equal(releaseInputSchema.parse({ published: 'false', expectedRevision: '1' }).published, false);
});
test('staff submission and feedback views carry only explicit fields and preserve plain text', () => {
  const date = '2026-11-27T13:15:00Z';
  const answer = '<img onerror=bad>\nsecond line';
  const row = reviewedSubmissionSchema.parse({ studentId: id, studentName: 'Synthetic Learner', revision: 1, answer, submittedAt: date, email: 'private@example.test' });
  assert.equal(row.answer, answer);
  assert.equal('email' in row, false);
  const feedback = { submissionRevision: 1, score: 2, maxScore: 3, comment: answer, published: false, revision: 1, gradedAt: date };
  assert.deepEqual(homeworkFeedbackSchema.parse({ ...feedback, actor: 'private' }), feedback);
  assert.equal(homeworkFeedbackSchema.safeParse({ ...feedback, score: 4 }).success, false);
});

const external=createRequire(import.meta.url);
const modulePath='./../app/workspace/[schoolId]/homework/[homeworkId]/submissions/page.tsx';
const libPath='../../../../../../lib/';
const uid=(n:number)=>'266ec2d9-d684-49d8-8c9b-'+String(n).padStart(12,'0');
const scope={schoolId:uid(1),yearId:uid(2),classId:uid(3),homeworkId:uid(4)};
const student=uid(5),after=uid(10),token='synthetic-review-teacher';
const answer='Synthetic selected answer content',comment='Synthetic feedback comment';
const time='2026-11-27T13:15:00Z';
function load<T>(loc:string,imports:(name:string)=>unknown):T{
  const file=new URL(loc,import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
    fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX},
  });
  assert.deepEqual(diagnostics,[]);
  const exports={} as T;
  compileFunction(outputText,['require','exports'])(imports,exports);
  return exports;
}

async function renderReview(feedbackSubmissionRevision:number){
  const calls:unknown[][]=[];
  const apiBase='/api/v1/schools/'+scope.schoolId+'/academic-years/'+scope.yearId+'/classes/'+scope.classId+
    '/homework/'+scope.homeworkId+'/submissions';
  const shared=(name:string):unknown=>{
    if(name==='server-only')return {};
    if(name==='./api')return {response:async(path:string,key:string)=>{
      calls.push([path,key]);
      if(path===apiBase+'?'+new URLSearchParams({limit:'21',after}))
        return Response.json([{studentId:student,studentName:'Synthetic learner',revision:2,answer,submittedAt:time}]);
      assert.equal(path,apiBase+'/'+student+'/feedback');
      return Response.json({submissionRevision:feedbackSubmissionRevision,score:4,maxScore:10,comment,published:true,revision:7,gradedAt:time});
    }};
    if(name.endsWith('/homework-review-contracts'))return review;
    if(name.endsWith('/homework-contracts'))return homework;
    if(name==='next/navigation')return {notFound:()=>{throw new Error('Synthetic page not available');}};
    if(name==='next/link')return ({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children);
    if(name===libPath+'academic-view')return {academicView:(x:Promise<unknown>)=>x,signedSchool:async (requested:string)=>{
      assert.equal(requested,scope.schoolId);
      return {school:{id:scope.schoolId,displayName:'Synthetic school',
        permissions:[review.SUBMISSIONS_READ,review.SUBMISSIONS_GRADE]},token};
    }};
    if(name==='../../frame')return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',{},children),HomeworkPager:()=>null};
    if(name==='./editor')return {ReviewEditor:()=>createElement('span',{},'Synthetic feedback editor')};
    if(name.endsWith('.module.css'))return {};
    return external(name);
  };
  const reviewApi=load('../lib/homework-review-api.ts',shared);
  const page=load<typeof import('../app/workspace/[schoolId]/homework/[homeworkId]/submissions/page.tsx')>(modulePath,
    name=>name===libPath+'homework-review-api'?reviewApi:shared(name));
  const html=renderToStaticMarkup(await page.default({
    params:Promise.resolve({schoolId:scope.schoolId,homeworkId:scope.homeworkId}),
    searchParams:Promise.resolve({year:scope.yearId,class:scope.classId,after,student}),
  }));
  assert.deepEqual(calls,[[apiBase+'?'+new URLSearchParams({limit:'21',after}),token],[apiBase+'/'+student+'/feedback',token]]);
  return html;
}
test('an ahead-of-answer feedback revision shows exact recovery, not mixed content or release controls',async()=>{
  const html=await renderReview(3);
  assert.doesNotMatch(html,/older answer version|Synthetic selected answer content|Synthetic feedback comment|Synthetic feedback editor/);
  const href=review.reviewUrl(scope,after,student).replaceAll('&','&amp;');
  assert.ok(html.includes('href="'+href+'">Reload this submission</a>'));
  assert.match(html,/role="alert"/);
});
test('equal and historical feedback keep their existing distinct copy and editor',async()=>{
  const current=await renderReview(2),older=await renderReview(1);
  assert.match(current,/Released to this student/);
  assert.match(older,/This feedback refers to an older answer version/);
  for(const html of [current,older]){
    assert.match(html,/Synthetic selected answer content/);
    assert.match(html,/Synthetic feedback comment/);
    assert.match(html,/Synthetic feedback editor/);
    assert.doesNotMatch(html,/Reload this submission/);
  }
});
