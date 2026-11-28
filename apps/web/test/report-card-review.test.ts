import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { compileFunction } from 'node:vm';
import { createElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import * as draftContracts from '../lib/report-card-draft-contracts.ts';
import * as reviewContracts from '../lib/report-card-review-contracts.ts';
import { REPORT_CARD_APPROVE, REPORT_CARD_DRAFT } from '../lib/report-card-draft-contracts.ts';
import { availableReviewActions, REPORT_CARD_PUBLISH, reportReviewInput } from '../lib/report-card-review-contracts.ts';

const state = { reviewRevision: 4, approvedVersion: 1, releasedVersion: 1 };

test('review access and exact versions gate each action independently', () => {
  assert.deepEqual(availableReviewActions(state, 2, [REPORT_CARD_DRAFT]), []);
  assert.deepEqual(availableReviewActions(state, 2, [REPORT_CARD_APPROVE]), [{ action: 'APPROVE', version: 2 }]);
  assert.deepEqual(availableReviewActions(state, 2, [REPORT_CARD_PUBLISH]), [{ action: 'WITHDRAW', version: 1 }]);
  assert.deepEqual(availableReviewActions({ ...state, approvedVersion: 2 }, 2, [REPORT_CARD_PUBLISH]),
    [{ action: 'RELEASE', version: 2 }, { action: 'WITHDRAW', version: 1 }]);
  assert.deepEqual(availableReviewActions({ ...state, reviewRevision: Number.MAX_SAFE_INTEGER }, 2, [REPORT_CARD_APPROVE]), []);
});

test('review form parses canonical exact version and revision only', () => {
  assert.deepEqual(reportReviewInput.parse({ action: 'WITHDRAW', version: '2', expectedReviewRevision: '0' }),
    { action: 'WITHDRAW', version: 2, expectedReviewRevision: 0 });
  for (const fields of [
    { version: '0', expectedReviewRevision: '0', action: 'RELEASE' },
    { version: '1e1', expectedReviewRevision: '0', action: 'APPROVE' },
    { version: '1', expectedReviewRevision: '9007199254740991', action: 'RELEASE' },
    { version: '1', expectedReviewRevision: '0', action: 'PUBLISH' },
  ]) assert.equal(reportReviewInput.safeParse(fields).success, false);
});

const id = (n: number) => '34f5f2c8-2150-4499-ac5d-' + String(n).padStart(12, '0');
const reportScope = {schoolId:id(1),yearId:id(2),termId:id(3),studentId:id(4)};
const report = reviewContracts.reviewedReportSchema.parse({
  review: state,
  current: {id:id(5),templateId:id(6),cardRevision:2,version:2,content: {
    studentName:'Synthetic learner',classLabel:'Grade 7',section:'A',termLabel:'Term one',templateLabel:'Test template',
    sections:[{kind:'TEACHER_REMARKS',heading:'Teacher remarks'}],exams:[],attendance:[],teacherRemarks:null,principalRemarks:null,
  }},
});
const approved = {...report, review:{...state, approvedVersion:2}};
const afterApprove = {...approved, review:{...approved.review, reviewRevision:5}};
const afterRelease = {...approved, review:{...afterApprove.review, releasedVersion:2}};
const afterWithdrawal = {...approved, review:{...afterApprove.review,releasedVersion:null}};
const origin = 'https://eduverse.example';
const token = 'synthetic-report-review';
const apiPath = '/api/v1/schools/' + reportScope.schoolId + '/academic-years/' + reportScope.yearId +
  '/terms/' + reportScope.termId + '/students/' + reportScope.studentId + '/report-card/review';
const webPath = reviewContracts.reportCardReviewUrl(reportScope);
const fileRoot = '../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/review/';
const external = createRequire(import.meta.url);
type Reply = import('../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/review/actions.ts').ReviewSaveState;
type Reviewed = reviewContracts.ReviewedReport;
const unconfirmed: Reply = {kind:'unconfirmed',message:reviewContracts.reportReviewUnconfirmedMessage};

function load<T>(loc:string, imports:(name:string)=>unknown):T{
  const file = new URL(loc, import.meta.url);
  const {outputText, diagnostics} = ts.transpileModule(readFileSync(file,'utf8'),{
    fileName:file.pathname, reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true},
  });
  assert.deepEqual(diagnostics,[]);
  const exports = {} as T;
  compileFunction(outputText,['require','exports'])(imports,exports);
  return exports;
}

class FixtureApiError extends Error {
  readonly status:number;
  constructor(status:number) {super('Synthetic API refusal');this.status=status;}
}
function wire(previous:Reviewed, output:Reviewed|Error, opts:{readError?:Error; permissions?:string[]; renderState?:Reply; lostClient?:boolean}={}){
  const requests:unknown[][]=[], revalidations:string[]=[], clientUpdates:unknown[]=[];
  let dispatch: ((state:Reply,form:FormData)=>Promise<Reply>)|undefined;
  let clientCalls=0;
  const api = {
    ApiError:FixtureApiError,
    memberships:async (active:string)=>{
      assert.equal(active,token);
      return [{id:reportScope.schoolId,permissions:opts.permissions??[REPORT_CARD_APPROVE,REPORT_CARD_PUBLISH]}];
    },
    response:async (path:string, active:string, input?:reviewContracts.ReportReviewInput, method?:string) => {
      assert.equal(path,apiPath); assert.equal(active,token);
      requests.push([method??'GET', input??null]);
      if(!method){if(opts.readError) throw opts.readError; return Response.json(previous);}
      assert.equal(method,'PUT');
      if(output instanceof Error) throw output;
      return Response.json(output);
    },
  };
  const shared = (name:string):unknown => {
    if(name==='server-only') return {};
    if(name.endsWith('/report-card-draft-contracts') || name==='./report-card-draft-contracts')return draftContracts;
    if(name.endsWith('/report-card-review-contracts') || name==='./report-card-review-contracts')return reviewContracts;
    if(name.endsWith('/api') || name==='./api') return api;
    if(name==='next/cache')return {revalidatePath:(path:string)=>revalidations.push(path)};
    if(name==='next/headers')return {headers:async()=>new Headers({origin})};
    if(name.endsWith('/auth'))return {appOrigin:()=>origin,sessionToken:async()=>token};
    if(name.endsWith('.module.css'))return {};
    return external(name);
  };
  const reviewApi=load<typeof import('../lib/report-card-review-api.ts')>('../lib/report-card-review-api.ts',shared);
  const actions=load<typeof import('../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/review/actions.ts')>(fileRoot+'actions.ts',
    name=>name.endsWith('/report-card-review-api')?reviewApi:shared(name));
  const forms=load<typeof import('../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/review/form.tsx')>(fileRoot+'form.tsx',name=>{
    if(name==='./actions')return opts.lostClient?{saveReportReview:async()=>{clientCalls++;throw new Error('Synthetic response lost');}}:actions;
    if(name==='react')return {useActionState:(fn:typeof dispatch)=>{dispatch=fn;return [opts.renderState??{kind:'idle'},()=>{},false];},
      useState:(value?:unknown)=>[value,(e:unknown)=>clientUpdates.push(e)],useSyncExternalStore:()=>true};
    return shared(name);
  });
  return {actions,requests,revalidations,clientUpdates,clientCalls:()=>clientCalls, dispatch:(state:Reply,f:FormData)=>{
    assert.ok(dispatch);return dispatch(state,f);
  },html:()=>renderToStaticMarkup(createElement(forms.ReportReviewForm,{scope:reportScope,report:previous,canApprove:true,canPublish:true}))};
}

function confirm(action:reviewContracts.ReportReviewAction,version:number){
  const f=new FormData();
  f.set('reviewAction',action);f.set('version',String(version));f.set('expectedReviewRevision','4');f.set('confirm','on');
  return f;
}

test('report approval and release confirm only exact returned card and review pointers',async()=>{
  for(const [action,previous,positive,negatives] of [
    ['APPROVE',report,afterApprove,[afterRelease,{...afterApprove,review:{...afterApprove.review,releasedVersion:null}}]],
    ['RELEASE',approved,afterRelease,[{...afterRelease,review:{...afterRelease.review,approvedVersion:1}},
      {...afterRelease,current:{...afterRelease.current,version:3,cardRevision:3}},
      {...afterRelease,current:{...afterRelease.current,id:id(20)}},
      {...afterRelease,current:{...afterRelease.current,templateId:id(21)}},
      {...afterRelease,review:{...afterRelease.review,reviewRevision:6}}]],
  ] as const){
    const form=confirm(action,2);
    for(const bad of negatives){
      assert.equal(reviewContracts.reviewedReportSchema.safeParse(bad).success,true);
      const f=wire(previous,bad);
      assert.deepEqual(await f.actions.saveReportReview(reportScope,form),unconfirmed);
      assert.deepEqual(f.requests,[['GET',null],['PUT',{action,version:2,expectedReviewRevision:4}]]);
      assert.deepEqual(f.revalidations,[]);
    }
    const good=wire(previous,positive);
    assert.equal((await good.actions.saveReportReview(reportScope,form)).kind,'success');
    assert.deepEqual(good.revalidations,[webPath]);
  }
});

test('withdrawal can preserve a newer private draft, but cannot change its current approval',async()=>{
  const form=confirm('WITHDRAW',1);
  const next={...afterWithdrawal,current:{...afterWithdrawal.current,version:3,cardRevision:3,templateId:id(21)}};
  const good=wire(approved,next);
  assert.equal((await good.actions.saveReportReview(reportScope,form)).kind,'success');
  assert.deepEqual(good.revalidations,[webPath]);
  const contradictory=wire(approved,{...next,review:{...next.review,approvedVersion:1}});
  assert.deepEqual(await contradictory.actions.saveReportReview(reportScope,form),unconfirmed);
  assert.deepEqual(contradictory.revalidations,[]);
});

test('review uncertainty blocks queued duplicate requests and shows a link to reload the exact review',async()=>{
  const f=wire(approved,afterRelease,{renderState:unconfirmed});
  const html=f.html();
  assert.ok(html.includes('href="'+webPath+'">Reload review status</a>'));
  assert.match(html,/<fieldset[^>]* disabled=""/);
  assert.match(html,/role="alert"[^>]*>We could not confirm the change/);
  assert.equal(await f.dispatch(unconfirmed,confirm('RELEASE',2)),unconfirmed);
  assert.deepEqual(f.requests,[]);
  const lost=wire(approved,afterRelease,{lostClient:true});
  lost.html();
  assert.deepEqual(await lost.dispatch({kind:'idle'},confirm('RELEASE',2)),unconfirmed);
  assert.equal(await lost.dispatch(unconfirmed,confirm('RELEASE',2)),unconfirmed);
  assert.equal(lost.clientCalls(),1);
  assert.deepEqual(lost.requests,[]);
  assert.deepEqual(lost.clientUpdates,[null,false]);
});

test('report review retains a definite error before a write and source-outdated behavior after 409',async()=>{
  const form=confirm('RELEASE',2);
  const noAccess=wire(approved,afterRelease,{readError:new Error('Synthetic read failure')});
  assert.equal((await noAccess.actions.saveReportReview(reportScope,form)).kind,'error');
  assert.deepEqual(noAccess.requests,[['GET',null]]);
  const stale=wire(approved,new FixtureApiError(409));
  assert.equal((await stale.actions.saveReportReview(reportScope,form)).kind,'outdated');
  assert.deepEqual(stale.requests,[['GET',null],['PUT',{action:'RELEASE',version:2,expectedReviewRevision:4}],['GET',null]]);
  assert.deepEqual(stale.revalidations,[]);
});
