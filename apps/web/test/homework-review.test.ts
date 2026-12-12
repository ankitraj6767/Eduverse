import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as jose from 'jose';
import * as homework from '../lib/homework-contracts.ts';
import * as draftDigest from '../lib/homework-draft-digest.ts';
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
// The native roster returns only students strictly above this starting cursor.
const student=uid(5),after=uid(0),token='synthetic-review-teacher';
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
    if(name==='./homework-draft-digest')return draftDigest;
    if(name===libPath+'api')return {ApiError:FixtureApiError};
    if(name==='./api')return {ApiError:FixtureApiError,response:async(path:string,key:string)=>{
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
  assert.match(current,/Released for answer version 2/);
  assert.match(older,/This feedback refers to an older answer version/);
  for(const html of [current,older]){
    assert.match(html,/Synthetic selected answer content/);
    assert.match(html,/Synthetic feedback comment/);
    assert.match(html,/Synthetic feedback editor/);
    assert.doesNotMatch(html,/Reload this submission/);
  }
});

const actionPath='./../app/workspace/[schoolId]/homework/[homeworkId]/submissions/actions.ts';
const verifiedDraft={submissionRevision:2,score:4,maxScore:10,comment:'Keep  this wording',published:false,revision:8,gradedAt:time};
const feedbackApi='/api/v1/schools/'+scope.schoolId+'/academic-years/'+scope.yearId+'/classes/'+scope.classId+
  '/homework/'+scope.homeworkId+'/submissions/'+student+'/feedback';
class FixtureApiError extends Error {
  readonly status:number;
  constructor(status:number){super('Untrusted upstream');this.status=status;}
}
function reviewActionFixture(payload=verifiedDraft,receiptStatus=200,prior:typeof verifiedDraft|number={...verifiedDraft,revision:7}){
  const calls:unknown[][]=[], invalidated:string[]=[];
  const api={
    ApiError:FixtureApiError,
    memberships:async(key:string)=>{
      assert.equal(key,token);
      return [{id:scope.schoolId,permissions:[review.SUBMISSIONS_READ,review.SUBMISSIONS_GRADE]}];
    },
    response:async(path:string,key:string,body?:unknown,method?:string)=>{
      calls.push([path,key,body,method]);
      assert.equal(key,token);
      if(method==='PUT'){
        assert.ok(path===feedbackApi||path===feedbackApi+'/publication');
        if(receiptStatus>=400)throw new FixtureApiError(receiptStatus);
        return Response.json(payload,{status:receiptStatus});
      }
      assert.equal(path,feedbackApi);
      if(typeof prior==='number')throw new FixtureApiError(prior);
      return Response.json(prior);
    },
  };
  const backend=load<typeof import('../lib/homework-review-api.ts')>('../lib/homework-review-api.ts',name=>{
    if(name==='server-only')return {};
    if(name==='./api')return api;
    if(name==='./homework-draft-digest')return draftDigest;
    if(name==='./homework-review-contracts')return review;
    return external(name);
  });
  const readback=load<typeof import('../lib/homework-draft-readback.ts')>('../lib/homework-draft-readback.ts',name=>{
    if(name==='server-only')return {};
    if(name==='jose')return jose;
    if(name==='./homework-review-contracts')return review;
    if(name==='./homework-draft-digest')return draftDigest;
    return external(name);
  });
  const readbackKey = new Uint8Array(32).fill(79);
  const actions=load<typeof import('../app/workspace/[schoolId]/homework/[homeworkId]/submissions/actions.ts')>(actionPath,name=>{
    if(name==='next/headers')return {headers:async()=>new Headers({origin:'https://eduverse.invalid'})};
    if(name==='next/cache')return {revalidatePath:(path:string)=>invalidated.push(path)};
    if(name===libPath+'api')return api;
    if(name===libPath+'auth')return {appOrigin:()=> 'https://eduverse.invalid',sessionToken:async()=>token,key:()=>readbackKey};
    if(name===libPath+'homework-review-api')return backend;
    if(name===libPath+'homework-draft-digest')return draftDigest;
    if(name===libPath+'homework-draft-readback')return readback;
    if(name===libPath+'homework-review-contracts')return review;
    if(name===libPath+'contracts')return {schoolIdSchema:review.homeworkReviewScope.shape.schoolId};
    return external(name);
  });
  return {calls,invalidated,async check(proof:string){return actions.checkReviewDraft(scope,student,proof);},async save(comment='  '+verifiedDraft.comment+'  '){
    const fields=new FormData();
    for(const [key,value] of Object.entries({submissionRevision:'2',expectedRevision:'7',score:'4',maxScore:'10',comment})){
      fields.set(key,value);
    }
    return actions.saveReviewGrade(scope,student,fields);
  },async visibility(published=true,expectedRevision='7'){
    const fields=new FormData();
    fields.set('confirm','on');
    fields.set('published',String(published));
    fields.set('expectedRevision',expectedRevision);
    return actions.changeReviewRelease(scope,student,fields);
  }};
}

test('an exact reviewed homework draft needs its exact saved score, maximum and comment, not just matching revisions',async()=>{
  for(const [response,status] of [
    [{...verifiedDraft,score:5},200],
    [{...verifiedDraft,maxScore:11},200],
    [{...verifiedDraft,comment:'Keep this wording'},200],
    [verifiedDraft,202],
  ] as const){
    const f=reviewActionFixture(response,status);
    const result=await f.save();
    assert.equal(result.kind,'unconfirmed');
    assert.match(result.message??'',/not confirmed/);
    assert.doesNotMatch(result.message??'',/Untrusted upstream|Keep this|Feedback saved/);
    assert.equal(f.calls.length,2);
    assert.deepEqual(f.invalidated,[]);
    if (result.kind !== 'unconfirmed') assert.fail('No exact readback proof');
    assert.match(result.proof,/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
    const checked=await f.check(result.proof);
    assert.equal(checked.kind,'checked');
    assert.match(checked.message??'',/does not currently confirm this draft/);
    assert.deepEqual(f.calls[2],[feedbackApi,token,undefined,undefined]);
    assert.equal(f.calls.length,3);
    assert.deepEqual(f.invalidated,[]);
  }
});

test('verified exact draft feedback remains saveable using the backend’s established strip behavior',async()=>{
  for(const [input,normalized] of [
    ['  Keep  this wording  ','Keep  this wording'],
    ['\u001f \u00a0Keep  this wording\u0020\u001c','\u00a0Keep  this wording'],
  ] as const){
    const f=reviewActionFixture({...verifiedDraft,comment:normalized});
    const result=await f.save(input);
    assert.equal(result.kind,'success');
    assert.match(result.message??'',/saved as a draft/);
    assert.deepEqual(f.calls,[[feedbackApi,token,undefined,undefined],[feedbackApi,token,{
      submissionRevision:2,expectedRevision:7,score:4,maxScore:10,comment:input.trim(),
    },'PUT']]);
    assert.deepEqual(f.invalidated,[review.reviewRoute(scope),'/workspace/'+scope.schoolId+'/student']);
  }
});

const exactPublication={...verifiedDraft,published:true};
test('a feedback publication must confirm the same captured submission, grade, comment and time',async()=>{
  for(const [reply,status] of [
    [{...exactPublication,submissionRevision:1},200],
    [{...exactPublication,score:5},200],
    [{...exactPublication,maxScore:11},200],
    [{...exactPublication,comment:'Other comment'},200],
    [{...exactPublication,gradedAt:'2026-11-27T13:30:00Z'},200],
    [exactPublication,202],
  ] as const){
    const f=reviewActionFixture(reply,status);
    const result=await f.visibility();
    assert.equal(result.kind,'error');
    assert.match(result.message??'',/could not be confirmed/);
    assert.doesNotMatch(result.message??'',/Other comment|Feedback released/);
    assert.deepEqual(f.calls,[[feedbackApi,token,undefined,undefined],
      [feedbackApi+'/publication',token,{expectedRevision:7,published:true},'PUT']]);
    assert.deepEqual(f.invalidated,[]);
  }
});

test('exact release and withdrawal preserve the still-authorized captured answer, including older feedback',async()=>{
  for(const [before,desired] of [
    [{...verifiedDraft,revision:7},true],
    [{...verifiedDraft,submissionRevision:1,revision:7,published:true},false],
  ] as const){
    const f=reviewActionFixture({...before,revision:8,published:desired},200,before);
    const result=await f.visibility(desired);
    assert.equal(result.kind,'success');
    assert.match(result.message??'',desired?/Feedback released/:/Feedback withdrawn/);
    assert.deepEqual(f.calls,[[feedbackApi,token,undefined,undefined],
      [feedbackApi+'/publication',token,{expectedRevision:7,published:desired},'PUT']]);
    assert.deepEqual(f.invalidated,[review.reviewRoute(scope),'/workspace/'+scope.schoolId+'/student']);
  }
});

test('publication does not write after a stale or missing preflight and does not retry a backend conflict',async()=>{
  for(const [prior,kind] of [[{...verifiedDraft,revision:6},'conflict'],[404,'error'],[403,'error'],[401,'error']] as const){
    const f=reviewActionFixture(exactPublication,200,prior);
    assert.equal((await f.visibility()).kind,kind);
    assert.deepEqual(f.calls,[[feedbackApi,token,undefined,undefined]]);
    assert.deepEqual(f.invalidated,[]);
  }
  const finalConflict=reviewActionFixture(exactPublication,409);
  assert.equal((await finalConflict.visibility()).kind,'conflict');
  assert.deepEqual(finalConflict.calls,[[feedbackApi,token,undefined,undefined],
    [feedbackApi+'/publication',token,{expectedRevision:7,published:true},'PUT']]);
  assert.deepEqual(finalConflict.invalidated,[]);
});
