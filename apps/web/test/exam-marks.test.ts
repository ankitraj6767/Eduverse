import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { compileFunction } from 'node:vm';
import ts from 'typescript';
import { createContext, createElement, isValidElement, type ReactElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import * as commonContracts from '../lib/contracts.ts';
import * as examContracts from '../lib/exam-contracts.ts';
import * as markContracts from '../lib/exam-mark-contracts.ts';
import { policySchema, markInputSchema, markPolicyInput, markQuery, markRosterRowSchema, markTransitionInput, staffMarkSchema } from '../lib/exam-mark-contracts.ts';

test('mark input parses exact scale without scientific notation and distinguishes scores from absences', () => {
  assert.equal(markPolicyInput.parse({ maximumPoints: '999999.99' }).maximumPoints, 999999.99);
  for (const maximumPoints of ['0', '1e2', '00.1', '.5', '0.001', '1000000'])
    assert.equal(markPolicyInput.safeParse({ maximumPoints }).success, false);
  assert.deepEqual(markInputSchema.parse({ status: 'SCORED', points: '0.00', expectedRevision: '0' }), { status: 'SCORED', points: 0, expectedRevision: 0 });
  assert.deepEqual(markInputSchema.parse({ status: 'ABSENT', points: null, expectedRevision: '1' }), { status: 'ABSENT', points: null, expectedRevision: 1 });
  assert.equal(markInputSchema.safeParse({ status: 'EXEMPT', points: '1', expectedRevision: '1' }).success, false);
});
test('mark views preserve separate released and current versions, approval and exact optimistic versions', () => {
  const row = { status: 'SCORED', points: 8.25, maximumPoints: 10, revision: 5, version: 2, approvedVersion: null, releasedVersion: 1 };
  assert.deepEqual(staffMarkSchema.parse(row), row);
  assert.equal(staffMarkSchema.safeParse({ ...row, points: 10.001 }).success, false);
  assert.equal(staffMarkSchema.safeParse({ ...row, approvedVersion: 1 }).success, false);
  assert.equal(markTransitionInput.parse({ action: 'WITHDRAW', expectedRevision: '5', version: '1' }).version, 1);
  assert.equal(markTransitionInput.safeParse({ action: 'RELEASE', expectedRevision: '9007199254740991', version: '5' }).success, false);
});
test('roster strips private extras and refuses an independent student URL', () => {
  const uid = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
  const row = { studentId: uid, studentName: 'Synthetic Learner' };
  assert.deepEqual(markRosterRowSchema.parse({ ...row, studentNumber: 'Not needed', birthDate: '2000-01-01' }), row);
  assert.equal(markQuery.safeParse({ student: uid }).success, false);
});

test('policy setup accepts only an explicit immutable scale ID and keeps scale and roster routes separate', () => {
  const id = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
  assert.equal(markPolicyInput.parse({ maximumPoints: '100' }).gradingScaleId, null);
  assert.equal(markPolicyInput.parse({ maximumPoints: '100', gradingScaleId: id }).gradingScaleId, id);
  assert.equal(markPolicyInput.safeParse({ maximumPoints: '100', gradingScaleId: 'latest' }).success, false);
  assert.equal(policySchema.parse({ maximumPoints: 100, gradingScaleId: id }).gradingScaleId, id);
  assert.equal(markQuery.safeParse({ exam: id, scale: id, student: id }).success, false);
  assert.equal(markQuery.safeParse({ exam: id, pickScale: '1', scale: id }).success, false);
  assert.equal(markQuery.safeParse({ exam: id, pickScale: '1', scaleAfter: id }).success, true);
});

const external = createRequire(import.meta.url);
const receiptSchool = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
const receiptExam = '266ec2d9-d684-49d8-8c9b-ab8410aff409';
const receiptLearner = '266ec2d9-d684-49d8-8c9b-ab8410aff410';
const receiptBase = '/api/v1/schools/' + receiptSchool + '/exam-sessions/' + receiptExam + '/students/' + receiptLearner + '/mark';
const syntheticToken = 'synthetic-mark-review';
const modePath='/api/v1/schools/'+receiptSchool+'/exam-sessions/'+receiptExam+'/mark-roster-mode';
const sessionsPath='/api/v1/schools/'+receiptSchool+'/exam-mark-sessions';
const firstPath='/api/v1/schools/'+receiptSchool+'/exam-sessions/'+receiptExam+'/first-mark-candidates';
const recordedPath='/api/v1/schools/'+receiptSchool+'/exam-sessions/'+receiptExam+'/recorded-mark-roster';
const policyPath = '/api/v1/schools/' + receiptSchool + '/exam-sessions/' + receiptExam + '/mark-policy';
const workflowScale = {id:'266ec2d9-d684-49d8-8c9b-ab8410aff412',label:'Synthetic reviewed scale',version:1};

function receiptFixture(payload: markContracts.StaffMark) {
  const calls: unknown[][] = [];
  const file = new URL('../lib/exam-mark-api.ts', import.meta.url);
  const {outputText, diagnostics} = ts.transpileModule(readFileSync(file, 'utf8'), {
    fileName: file.pathname, reportDiagnostics: true, compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  });
  assert.deepEqual(diagnostics, []);
  const implementation = {} as typeof import('../lib/exam-mark-api.ts');
  const fakeApi = {
    ApiError: Error,
    response: async (...args: unknown[]) => {
      calls.push(args);
      return Response.json(payload);
    },
  };
  compileFunction(outputText, ['require', 'exports'])((name: string) => {
    if (name === 'server-only') return {};
    if (name === './api') return fakeApi;
    if (name === './exam-mark-contracts') return markContracts;
    assert.equal(name, 'zod');
    return external(name);
  }, implementation);
  return { implementation, calls };
}

test('first mark receipt cannot claim a released version, and a correction can preserve the prior released version', async () => {
  const first: markContracts.MarkInput = {status: 'SCORED', points: 8.25, expectedRevision: 0};
  const row: markContracts.StaffMark = {status: 'SCORED', points: 8.25, maximumPoints: 10, revision: 1,
    version: 1, approvedVersion: null, releasedVersion: null};
  const good = receiptFixture(row);
  assert.deepEqual(await good.implementation.saveExamMark(syntheticToken, receiptSchool, receiptExam, receiptLearner, first), row);
  assert.deepEqual(good.calls, [[receiptBase, syntheticToken, first, 'PUT']]);
  const impossible = receiptFixture({...row, releasedVersion: 1});
  await assert.rejects(impossible.implementation.saveExamMark(syntheticToken, receiptSchool, receiptExam, receiptLearner, first),
    /Unexpected saved examination mark/);
  assert.deepEqual(impossible.calls, [[receiptBase, syntheticToken, first, 'PUT']]);
  const correction = {...first, expectedRevision: 4};
  const correctedRow = {...row, revision: 5, version: 2, releasedVersion: 1};
  const corrected = receiptFixture(correctedRow);
  assert.deepEqual(await corrected.implementation.saveExamMark(syntheticToken, receiptSchool, receiptExam, receiptLearner, correction), correctedRow);
  assert.deepEqual(corrected.calls, [[receiptBase, syntheticToken, correction, 'PUT']]);
});

test('mark release confirms only the exact current approved and released version', async () => {
  const release: markContracts.MarkTransition = {action: 'RELEASE', expectedRevision: 4, version: 2};
  const exact: markContracts.StaffMark = {status:'SCORED',points:8.25,maximumPoints:10,revision:5,version:2,approvedVersion:2,releasedVersion:2};
  const before = {...exact,revision:4,releasedVersion:1};
  for (const payload of [{...exact, version:3, approvedVersion:3}, {...exact, approvedVersion:null},
    {...exact, releasedVersion:1}, {...exact, revision:6}]) {
    assert.equal(staffMarkSchema.safeParse(payload).success, true, 'Test real schema-valid inconsistent receipt');
    const f = receiptFixture(payload);
    await assert.rejects(f.implementation.transitionExamMark(syntheticToken, receiptSchool, receiptExam, receiptLearner, release, before),
      /Unexpected examination mark transition/);
    assert.deepEqual(f.calls, [[receiptBase + '/state', syntheticToken, release, 'PUT']]);
  }
  const f = receiptFixture(exact);
  assert.deepEqual(await f.implementation.transitionExamMark(syntheticToken, receiptSchool, receiptExam, receiptLearner, release, before), exact);
  assert.deepEqual(f.calls, [[receiptBase + '/state', syntheticToken, release, 'PUT']]);
});

type Reply = import('../app/workspace/[schoolId]/exam-marks/actions.ts').MarkActionReply;
type WorkflowKind = 'receipt-mismatch' | 'success' | 'conflict' | 'denial' | 'read-failure' | 'lost-client' | 'lost-record-client' | 'lost-policy-client' | 'approval-read-denied' | 'approval-read-failed';
const markPath = '../app/workspace/[schoolId]/exam-marks/';
const origin = 'https://eduverse.example';
const workflowMark: markContracts.StaffMark = {
  status:'SCORED',points:8.25,maximumPoints:10,revision:4,version:2,approvedVersion:2,releasedVersion:1,
};
const workflowExam = markContracts.markSessionSchema.parse({
  id:receiptExam,title:'Synthetic test',examOn:'2027-01-12',classLabel:'Class 7',section:'A',subjectLabel:'Exam',
  state:'PUBLISHED',maximumPoints:10,
});

function loadWorkflow<T>(loc:string, imports:(name:string)=>unknown, browser?: unknown):T{
  const file = new URL(loc, import.meta.url);
  const {outputText, diagnostics} = ts.transpileModule(readFileSync(file,'utf8'), {
    fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true},
  });
  assert.deepEqual(diagnostics,[]);
  const exports = {} as T;
  compileFunction(outputText,['require','exports','window'])(imports,exports,browser);
  return exports;
}
class WorkflowApiError extends Error {
  readonly status:number;
  constructor(status:number) {super('Synthetic response status');this.status=status;}
}
function workflow(mode:WorkflowKind, rendered:Reply={kind:'idle'}, fixture:{
  before?:markContracts.StaffMark; after?:markContracts.StaffMark; recordStatus?:number; recordEnvelope?:Response; permissions?:readonly string[]; transitionEnvelope?:Response;
  approvalReadEnvelope?:Response; policyEnvelope?:Response; policyStatus?:number; policyScopeFailure?:boolean;
  decisionChecks?:Partial<Record<'APPROVE'|'RELEASE',string>>;
  splitMode?:'first'|'recorded'; splitFiltered?:boolean; staleGrant?:boolean; splitLateReadFailure?:boolean;
  splitPostState?:markContracts.MarkSession['state'];
}={}){
  const requests:unknown[][]=[], invalidations:string[]=[];
  let clientCalls=0,widgetHook=0,acceptedPolicy=false,membershipReads=0;
  const proofReads:string[]=[];let splitSaved:markContracts.StaffMark|undefined;
  const widgetState:unknown[]=[];
  let viewReply=rendered;
  let dispatch:((previous:Reply, form:FormData)=>Promise<Reply>)|undefined;
  const api = {
    ApiError:WorkflowApiError,
    memberships:async (token:string)=>{
      assert.equal(token,syntheticToken);
      if(mode==='read-failure')throw new Error('Synthetic membership unavailable');
      membershipReads++;
      if(fixture.staleGrant&&membershipReads>1)return [{id:receiptSchool,permissions:[]}];
      return [{id:receiptSchool,permissions:fixture.permissions??[markContracts.MARKS_ENTER,markContracts.MARKS_APPROVE,markContracts.MARKS_PUBLISH]}];
    },
    response:async (...args:unknown[])=>{
      if(args[0]===modePath){proofReads.push(modePath);return Response.json({schoolId:receiptSchool,examId:receiptExam,
        mode:fixture.splitMode?'SPLIT':'LEGACY',firstAvailable:!!fixture.splitMode,recordedAvailable:!!fixture.splitMode},
        {headers:{'Cache-Control':'no-store'}});}
      const requestPath=args[0];
      if(typeof requestPath==='string'&&[sessionsPath,firstPath,recordedPath].some(path=>requestPath.startsWith(path+'?'))){
        proofReads.push(requestPath);
        if(requestPath.startsWith(sessionsPath))return Response.json([splitSaved&&fixture.splitPostState?{...workflowExam,state:fixture.splitPostState}:workflowExam],{headers:{'Cache-Control':'no-store'}});
        return Response.json(fixture.splitFiltered?[]:[{studentId:receiptLearner,studentName:'Synthetic selected learner'}],{headers:{'Cache-Control':'no-store'}});
      }
      requests.push(args);
      if(args[0]===receiptBase&&args.length===2){
        if(fixture.splitMode){
          if(splitSaved){
            if(fixture.splitLateReadFailure)throw new WorkflowApiError(403);
            return Response.json(splitSaved);
          }
          if(fixture.splitMode==='first')throw new WorkflowApiError(404);
        }
        if(mode==='approval-read-denied')throw new WorkflowApiError(404);
        if(mode==='approval-read-failed')throw new Error('Synthetic current mark unavailable');
        return fixture.approvalReadEnvelope??Response.json(fixture.before??workflowMark);
      }
      if(args[0]===policyPath){
        if(fixture.policyStatus)throw new WorkflowApiError(fixture.policyStatus);
        if(acceptedPolicy)throw new WorkflowApiError(409);
        acceptedPolicy=true;
        return fixture.policyEnvelope??Response.json({maximumPoints:55.5,gradingScaleId:workflowScale.id},{status:201});
      }
      if(mode==='conflict')throw new WorkflowApiError(409);
      if(mode==='denial')throw new WorkflowApiError(403);
      if(args[0]===receiptBase && args[3]==='PUT'){
        if(fixture.recordStatus)throw new WorkflowApiError(fixture.recordStatus);
        if(fixture.splitMode){
          splitSaved=fixture.splitMode==='first'?{status:'SCORED',points:6.25,maximumPoints:10,revision:1,version:1,approvedVersion:null,releasedVersion:null}:
            {...workflowMark,points:6.25,revision:5,version:3,approvedVersion:null};
          return Response.json(splitSaved);
        }
        return fixture.recordEnvelope??Response.json(fixture.after??{...workflowMark,points:6.25,revision:5,version:3,approvedVersion:null});
      }
      assert.equal(args[0],receiptBase+'/state');
      if(fixture.transitionEnvelope)return fixture.transitionEnvelope;
      const decision=fixture.after??{...workflowMark,revision:5,releasedVersion:mode==='receipt-mismatch'?1:2};
      if(fixture.splitMode)splitSaved=decision;
      return Response.json(decision);
    },
  };
  const shared=(name:string):unknown=>{
    if(name==='server-only')return {};
    if(name==='next/cache')return {revalidatePath:(path:string)=>invalidations.push(path)};
    if(name==='next/headers')return {headers:async()=>new Headers({origin})};
    if(name.endsWith('/auth'))return {appOrigin:()=>origin,sessionToken:async()=>syntheticToken};
    if(name.endsWith('/api'))return api;
    if(name.endsWith('/contracts'))return commonContracts;
    if(name.endsWith('/exam-contracts'))return examContracts;
    if(name.endsWith('/exam-mark-contracts'))return markContracts;
    if(name.endsWith('/grading-scale-api'))return {gradingScale:async(token:string,school:string,scaleId:string)=>{
      assert.deepEqual([token,school,scaleId],[syntheticToken,receiptSchool,workflowScale.id]);
      if(fixture.policyScopeFailure)throw new WorkflowApiError(404);
      return workflowScale;
    }};
    if(name.endsWith('.module.css'))return {};
    return external(name);
  };
  const markApi=loadWorkflow<typeof import('../lib/exam-mark-api.ts')>('../lib/exam-mark-api.ts',shared);
  const actions=loadWorkflow<typeof import('../app/workspace/[schoolId]/exam-marks/actions.ts')>(markPath+'actions.ts',
    name=>name.endsWith('/exam-mark-api')?markApi:shared(name));
  const form=loadWorkflow<typeof import('../app/workspace/[schoolId]/exam-marks/forms.tsx')>(markPath+'forms.tsx',name=>{
    if(name==='react'){
      return {createContext,useContext:()=>null,useLayoutEffect:()=>{},useSyncExternalStore:()=>true,useActionState:(fn:typeof dispatch)=>{dispatch=fn;return [viewReply,()=>{},false];},
        useState:(seed?:unknown)=>{
          const index=widgetHook++;
          if(!(index in widgetState))widgetState[index]=index===0?'RELEASE':seed;
          return [widgetState[index],(value:unknown)=>{widgetState[index]=value;}];
        }};
    }
    if(name==='./actions')return {...actions,changeMark:async(...args:Parameters<typeof actions.changeMark>)=>{
      clientCalls++;
      if(mode==='lost-client')throw new Error('Synthetic browser response lost');
      return actions.changeMark(...args);
    },recordMark:async(...args:Parameters<typeof actions.recordMark>)=>{
      clientCalls++;
      if(mode==='lost-record-client')throw new Error('Synthetic browser response lost');
      return actions.recordMark(...args);
    },defineMarkPolicy:async(...args:Parameters<typeof actions.defineMarkPolicy>)=>{
      clientCalls++;
      if(mode==='lost-policy-client')throw new Error('Synthetic browser response lost');
      return actions.defineMarkPolicy(...args);
    }};
    return shared(name);
  });
  const html=(value:markContracts.StaffMark|null=workflowMark,state=rendered,
    permissions:string[]=[markContracts.MARKS_ENTER,markContracts.MARKS_PUBLISH],studentId=receiptLearner,selection?:markContracts.MarkRosterSelection)=>{
    widgetHook=0;
    viewReply=state;
    return renderToStaticMarkup(createElement(form.MarkEditor,{schoolId:receiptSchool,exam:workflowExam,studentId,value,permissions,decisionChecks:fixture.decisionChecks,selection,
      recordedReturn:selection?.mode==='first'?'/workspace/'+receiptSchool+'/exam-marks?exam='+receiptExam+'&rosterMode=recorded':undefined}));
  };
  const policyHtml=(state=rendered,maximumPoints:number|null=null)=>{
    viewReply=state;
    return renderToStaticMarkup(createElement(form.PermanentMarkPolicy,{schoolId:receiptSchool,
      exam:{...workflowExam,maximumPoints},scale:workflowScale}));
  };
  return {actions,requests,proofReads,invalidations,clientCalls:()=>clientCalls,html,policyHtml,dispatch:(state:Reply, form:FormData)=>{
    assert.ok(dispatch);
    return dispatch(state,form);
  }};
}
function policyForm(confirm=true){
  const data=new FormData();
  data.set('maximumPoints','55.50');
  if(confirm)data.set('confirm','on');
  return data;
}
const managerPermissions=[examContracts.EXAMS_MANAGE];
const policyWrite=[policyPath,syntheticToken,{maximumPoints:55.5,gradingScaleId:workflowScale.id},'POST'];
const expectPolicyLocked=(markup:string)=>{
  assert.match(markup,/<input\b(?=[^>]*name="maximumPoints")(?=[^>]*disabled="")[^>]*>/);
  assert.match(markup,/<button[^>]*type="submit"[^>]*disabled=""/);
  assert.match(markup,/Reload current marks/);
};

test('an immutable maximum stays confirmed and cannot be posted twice while its catalog read still lags',async()=>{
  const f=workflow('success',{kind:'idle'},{permissions:managerPermissions});
  f.policyHtml();
  const result=await f.dispatch({kind:'idle'},policyForm());
  assert.equal(result.kind,'success');
  assert.match(result.message??'',/Synthetic reviewed scale/);
  const lagged=f.policyHtml(result);
  assert.deepEqual(await f.dispatch(result,policyForm()),result);
  expectPolicyLocked(lagged);
  assert.deepEqual(f.requests,[policyWrite]);
  assert.equal(f.clientCalls(),1);
  const fresh=f.policyHtml(result,55.5);
  assert.doesNotMatch(fresh,/Set permanent mark maximum|Reload current marks/);
  assert.match(fresh,/maximum was set/);
});

for(const [mode,policyEnvelope,expected] of [
  ['success',Response.json({maximumPoints:60,gradingScaleId:workflowScale.id},{status:201}),[policyWrite]],
  ['lost-policy-client',undefined,[]],
] as const){
  test('permanent mark policy requires exact reload after '+(mode==='success'?'an inconsistent receipt':'browser action loss'),async()=>{
    const f=workflow(mode,{kind:'idle'},{permissions:managerPermissions,policyEnvelope});
    f.policyHtml();
    const outcome=await f.dispatch({kind:'idle'},policyForm());
    assert.equal(outcome.kind,'unconfirmed');
    expectPolicyLocked(f.policyHtml(outcome));
    assert.deepEqual(await f.dispatch(outcome,policyForm()),outcome);
    assert.equal(f.clientCalls(),1);
    assert.deepEqual(f.requests,expected);
    assert.deepEqual(f.invalidations,[]);
  });
}

test('permanent mark policy keeps known preflight refusals, invalid input and conflicts distinct',async()=>{
  for(const [options,formData,expected,writes] of [
    [{permissions:[]},policyForm(),'error',[]],
    [{permissions:managerPermissions,policyScopeFailure:true},policyForm(),'error',[]],
    [{permissions:managerPermissions},policyForm(false),'error',[]],
    [{permissions:managerPermissions,policyStatus:403},policyForm(),'error',[policyWrite]],
    [{permissions:managerPermissions,policyStatus:409},policyForm(),'conflict',[policyWrite]],
  ] as const){
    const f=workflow('success',{kind:'idle'},options);
    f.policyHtml();
    const outcome=await f.dispatch({kind:'idle'},formData);
    assert.equal(outcome.kind,expected);
    assert.deepEqual(f.requests,writes);
    assert.deepEqual(f.invalidations,[]);
  }
});

function releaseForm(){
  const form=new FormData();
  form.set('intent','transition');form.set('action','RELEASE');form.set('version','2');
  form.set('expectedRevision','4');form.set('confirm','on');
  return form;
}

test('an inconsistent but schema-valid transition receipt requires reloading the exact mark before another action', async()=>{
  const f=workflow('receipt-mismatch');
  const reply=await f.actions.changeMark(receiptSchool,receiptExam,receiptLearner,releaseForm());
  assert.deepEqual(f.requests,[[receiptBase,syntheticToken],[receiptBase+'/state',syntheticToken,{action:'RELEASE',expectedRevision:4,version:2},'PUT']]);
  assert.deepEqual(f.invalidations,[]);
  assert.equal(reply.kind,'unconfirmed');
  const ui=workflow('receipt-mismatch',reply);
  const html=ui.html();
  assert.match(html,/Reload current marks/);
  assert.match(html,/<select name="action"[^>]* disabled=""/);
  assert.match(html,/<button type="submit" class="button secondary" disabled=""/);
  assert.deepEqual(await ui.dispatch(reply,releaseForm()),reply);
  assert.equal(ui.clientCalls(),0);
  assert.deepEqual(ui.requests,[]);
});

test('losing the transition action response locks queued duplicates in the actual editor', async()=>{
  const f=workflow('lost-client');
  f.html();
  const reply=await f.dispatch({kind:'idle'},releaseForm());
  assert.equal(reply.kind,'unconfirmed');
  assert.deepEqual(await f.dispatch(reply,releaseForm()),reply);
  assert.equal(f.clientCalls(),1);
  assert.deepEqual(f.requests,[]);
});

test('exact transition success, definite API denial/conflict and pre-write read failure remain distinct',async()=>{
  for(const [mode,kind,writes] of [
    ['success','success',2],['conflict','conflict',2],['denial','access-unavailable',2],['read-failure','error',0],
  ] as const){
    const f=workflow(mode);
    const reply=await f.actions.changeMark(receiptSchool,receiptExam,receiptLearner,releaseForm());
    assert.equal(reply.kind,kind);
    assert.equal(f.requests.length,writes);
    assert.deepEqual(f.invalidations,kind==='success'?[markContracts.examMarksUrl(receiptSchool),'/workspace/'+receiptSchool+'/my-exams']:[]);
  }
});

function transitionForm(action:markContracts.MarkTransition['action'],version:number,expectedRevision=4){
  const data=releaseForm();
  data.set('action',action);data.set('version',String(version));data.set('expectedRevision',String(expectedRevision));
  return data;
}

test('approval cannot claim success if the exact response rewrites the previously released mark or private score', async()=>{
  const before={...workflowMark,approvedVersion:null};
  const reply={...workflowMark,revision:5};
  for(const after of [{...reply,releasedVersion:null},{...reply,releasedVersion:2},{...reply,points:7.25}]){
    assert.equal(staffMarkSchema.safeParse(after).success,true);
    const f=workflow('success',{kind:'idle'},{before,after});
    const result=await f.actions.changeMark(receiptSchool,receiptExam,receiptLearner,transitionForm('APPROVE',2));
    assert.deepEqual(f.requests,[[receiptBase,syntheticToken],
      [receiptBase+'/state',syntheticToken,{action:'APPROVE',expectedRevision:4,version:2},'PUT']]);
    assert.equal(result.kind,'unconfirmed');
    assert.deepEqual(f.invalidations,[]);
  }
  const valid=workflow('success',{kind:'idle'},{before,after:reply});
  assert.equal((await valid.actions.changeMark(receiptSchool,receiptExam,receiptLearner,transitionForm('APPROVE',2))).kind,'success');
});

test('an approval preflight never writes against a changed revision, version or approval',async()=>{
  for(const before of [{...workflowMark,revision:5,approvedVersion:null},
    {...workflowMark,version:3,approvedVersion:null},workflowMark]){
    assert.equal(staffMarkSchema.safeParse(before).success,true);
    const f=workflow('success',{kind:'idle'},{before});
    assert.equal((await f.actions.changeMark(receiptSchool,receiptExam,receiptLearner,transitionForm('APPROVE',2))).kind,'conflict');
    assert.deepEqual(f.requests,[[receiptBase,syntheticToken]]);
    assert.deepEqual(f.invalidations,[]);
  }
});

test('a missing or failed approval preflight is a known unsent write, not an unconfirmed transition',async()=>{
  for(const mode of ['approval-read-denied','approval-read-failed'] as const){
    const f=workflow(mode);
    const result=await f.actions.changeMark(receiptSchool,receiptExam,receiptLearner,transitionForm('APPROVE',2));
    assert.equal(result.kind,mode==='approval-read-denied'?'access-unavailable':'error');
    assert.deepEqual(f.requests,[[receiptBase,syntheticToken]]);
    assert.deepEqual(f.invalidations,[]);
  }
});

function approvalMedia(snapshot: markContracts.StaffMark, contentType?: string) {
  return new Response(new TextEncoder().encode(JSON.stringify(snapshot)), {
    headers: contentType ? { 'Content-Type': contentType } : undefined,
  });
}

test('a matching approval preflight with missing or wrong media never dispatches the exact PUT', async () => {
  const before = {...workflowMark,approvedVersion:null}, after = {...workflowMark,revision:5};
  for (const media of [undefined,'text/plain']) {
    const f = workflow('success',{kind:'idle'},{approvalReadEnvelope:approvalMedia(before,media),after});
    const result = await f.actions.changeMark(receiptSchool,receiptExam,receiptLearner,transitionForm('APPROVE',2));
    assert.equal(result.kind,'error');
    assert.deepEqual(f.requests,[[receiptBase,syntheticToken]]);
    assert.deepEqual(f.invalidations,[]);
  }
});

test('a matching approval acknowledgement with missing or wrong media stays unconfirmed', async () => {
  const before = {...workflowMark,approvedVersion:null}, after = {...workflowMark,revision:5};
  for (const media of [undefined,'text/plain']) {
    const f = workflow('success',{kind:'idle'},{before,transitionEnvelope:approvalMedia(after,media)});
    const result = await f.actions.changeMark(receiptSchool,receiptExam,receiptLearner,transitionForm('APPROVE',2));
    assert.equal(result.kind,'unconfirmed');
    assert.deepEqual(f.requests,[[receiptBase,syntheticToken],
      [receiptBase+'/state',syntheticToken,{action:'APPROVE',expectedRevision:4,version:2},'PUT']]);
    assert.deepEqual(f.invalidations,[]);
  }
});

test('canonical parameterized JSON allows the same isolated approval and refresh', async () => {
  const before = {...workflowMark,approvedVersion:null}, after = {...workflowMark,revision:5};
  const f = workflow('success',{kind:'idle'},{
    approvalReadEnvelope:approvalMedia(before,'Application/JSON; charset=utf-8'),
    transitionEnvelope:approvalMedia(after,'application/json; charset=utf-8'),
    permissions:[markContracts.MARKS_APPROVE],
  });
  const result = await f.actions.changeMark(receiptSchool,receiptExam,receiptLearner,transitionForm('APPROVE',2));
  assert.equal(result.kind,'success');
  assert.match(result.message??'',/approved.*not released/i);
  assert.deepEqual(f.requests,[[receiptBase,syntheticToken],
    [receiptBase+'/state',syntheticToken,{action:'APPROVE',expectedRevision:4,version:2},'PUT']]);
  assert.deepEqual(f.invalidations,['/workspace/'+receiptSchool+'/exam-marks','/workspace/'+receiptSchool+'/my-exams']);
});

type MarkInputProps = {
  children?: ReactNode; name?: string; value?: string | number; defaultValue?: number; disabled?: boolean; type?: string;
  'aria-label'?: string; onChange?: (event: {target: {value: string}}) => void; onClick?: () => void;
};
function findMarkElement(tree: ReactNode, match: (node: ReactElement<MarkInputProps>) => boolean): ReactElement<MarkInputProps> | undefined {
  if (Array.isArray(tree)) return tree.map((child) => findMarkElement(child, match)).find(Boolean);
  if (!isValidElement<MarkInputProps>(tree)) return undefined;
  return match(tree) ? tree : findMarkElement(tree.props.children, match);
}
function authorEditor(adjacent?: {previous?: string; next?: string}) {
  // Run the actual components and their change handlers, with state isolated by the rendered component key.
  const rootState: unknown[] = [], childState = new Map<string | null, unknown[]>();
  let state = rootState, index = 0;
  const navigationCheck:{current:(()=>boolean)|null}={current:null};
  let lastCleanup:(()=>void)|void=undefined;
  let actionState: Reply = {kind:'idle'}, pending = false, accepts = false;
  const prompts: string[] = [], navigation: string[] = [];
  const browser = {confirm: (message: string) => { prompts.push(message); return accepts; },
    location: {assign: (href: string) => navigation.push(href)}};
  const forms = loadWorkflow<typeof import('../app/workspace/[schoolId]/exam-marks/forms.tsx')>(markPath + 'forms.tsx', (name) => {
    if (name === 'react') return { createContext,useRef:()=>navigationCheck,useContext:()=>navigationCheck,
      useLayoutEffect:(fn:()=>void|(()=>void))=>{lastCleanup?.();lastCleanup=fn();},useSyncExternalStore: () => true, useActionState: () => [actionState, () => {}, pending],
      useState: (seed?: unknown) => {
        const activeState = state, i = index++;
        if (!(i in activeState)) activeState[i] = seed;
        return [activeState[i], (value: unknown) => { activeState[i] = value; }];
      } };
    if (name === './actions' || name.endsWith('.module.css')) return {};
    if (name.endsWith('/exam-mark-contracts')) return markContracts;
    return external(name);
  }, browser);
  const renderTree = (value: markContracts.StaffMark | null, permissions: string[]) => {
    index = 0; state = rootState;
    return forms.MarkEditor({schoolId:receiptSchool,exam:workflowExam,studentId:receiptLearner,value,permissions,adjacent});
  };
  const render = (value: markContracts.StaffMark | null, editorPermissions = [markContracts.MARKS_ENTER]) => {
    const tree = renderTree(value,editorPermissions);
    const direct = findMarkElement(tree, (node) => node.props['aria-label'] === 'Record private exam mark');
    if (direct) return direct;
    const child = findMarkElement(tree, (node) => typeof node.type === 'function' && node.type.name === 'RecordMarkForm');
    if (!child || typeof child.type !== 'function') return undefined;
    state = childState.get(child.key) ?? [];
    childState.set(child.key, state);
    index = 0;
    const renderRecord = child.type as (props: MarkInputProps) => ReactNode;
    return findMarkElement(renderRecord(child.props), (node) => node.props['aria-label'] === 'Record private exam mark');
  };
  const input = (form: ReactNode, name: string) => findMarkElement(form, (node) => node.props.name === name);
  const edit = (form: ReactNode, name: string, value: string) => {
    const field = input(form, name);
    assert.ok(field, 'Missing field ' + name);
    // Native uncontrolled inputs do not require an onChange handler.
    field.props.onChange?.({target:{value}});
  };
  const transition = (value: markContracts.StaffMark) =>
    findMarkElement(renderTree(value,[markContracts.MARKS_PUBLISH]),(node)=>node.props['aria-label']==='Approve, release or withdraw exam mark');
  const button = (label: string, value = workflowMark, permissions = [markContracts.MARKS_ENTER]) =>
    findMarkElement(renderTree(value, permissions), node => node.type === 'button' && node.props.children === label);
  const activate=(options:{marked?:boolean;inside?:boolean;modifier?:boolean;button?:number}={})=>{
    const wrapper=forms.ExamMarksRosterNavigation({className:'synthetic',children:null});
    const region=(wrapper.props as {children:ReactElement<{onClickCapture:(event:unknown)=>void}>}).children;
    let cancelled=false;
    const link={};
    region.props.onClickCapture({
      button:options.button??0,ctrlKey:options.modifier??false,target:{closest:()=>options.marked===false?null:link},
      currentTarget:{contains:(candidate:unknown)=>options.inside!==false&&candidate===link},
      preventDefault:()=>{cancelled=true;},
    });
    return cancelled;
  };
  return {render, input, edit, transition, button, prompts, navigation, activate,
    setAccepts: (value: boolean) => { accepts = value; },
    setPending: (value: boolean) => { pending = value; },
    setAction: (value: Reply) => { actionState = value; }};

}

test('adjacent mark choices never select the roster lookahead or another page', () => {
  const rows = Array.from({ length: markContracts.MARK_PAGE + 1 }, (_, i) => ({ studentId: String(i) }));
  assert.deepEqual(markContracts.adjacentMarkRosterStudents(rows, '0'), { previous: undefined, next: '1' });
  assert.deepEqual(markContracts.adjacentMarkRosterStudents(rows, '12'), { previous: '11', next: '13' });
  assert.deepEqual(markContracts.adjacentMarkRosterStudents(rows, '24'), { previous: '23', next: undefined });
  assert.deepEqual(markContracts.adjacentMarkRosterStudents(rows, '25'), {});
});

test('adjacent mark editor navigation confirms unsaved work and stops during pending or unverified writes', () => {
  const target = '/workspace/' + receiptSchool + '/exam-marks?exam=' + receiptExam + '&student=synthetic-next';
  const f = authorEditor({next:target});
  assert.equal(f.button('Previous student'), undefined);
  f.edit(f.render(workflowMark), 'points', '0.25');
  f.button('Next student')?.props.onClick?.();
  assert.equal(f.prompts.length, 1);
  assert.deepEqual(f.navigation, []);
  assert.equal(f.input(f.render(workflowMark), 'points')?.props.value, '0.25');
  f.setAccepts(true);
  f.button('Next student')?.props.onClick?.();
  assert.deepEqual(f.navigation, [target]);

  const refreshed = {...workflowMark, revision: workflowMark.revision + 1};
  f.setAccepts(false);
  f.button('Next student', refreshed)?.props.onClick?.();
  assert.equal(f.prompts.length, 2);
  assert.deepEqual(f.navigation, [target, target]);

  f.setPending(true);
  assert.equal(f.button('Next student')?.props.disabled, true);
  f.button('Next student')?.props.onClick?.();
  f.setPending(false);
  f.setAction({kind:'unconfirmed'});
  assert.equal(f.button('Next student')?.props.disabled, true);
  f.button('Next student')?.props.onClick?.();
  assert.deepEqual(f.navigation, [target, target]);
  f.setAction({kind:'access-unavailable'});
  assert.equal(f.button('Next student'), undefined);
});

test('choosing a mark publication action also protects the exact editor from an accidental adjacent move', () => {
  const target = '/workspace/' + receiptSchool + '/exam-marks?exam=' + receiptExam + '&student=synthetic-previous';
  const f = authorEditor({previous:target});
  f.edit(f.transition(workflowMark), 'action', 'RELEASE');
  f.button('Previous student', workflowMark, [markContracts.MARKS_PUBLISH])?.props.onClick?.();
  assert.equal(f.prompts.length, 1);
  assert.deepEqual(f.navigation, []);
});

test('a teacher’s edited score survives a status toggle on the same exact record, but only scored marks send points', () => {
  const f = authorEditor();
  f.edit(f.render(workflowMark), 'points', '0.00');
  for (const status of ['ABSENT', 'EXEMPT']) {
    f.edit(f.render(workflowMark), 'status', status);
    assert.equal(f.input(f.render(workflowMark), 'points'), undefined);
    f.edit(f.render(workflowMark), 'status', 'SCORED');
    const restored = f.input(f.render(workflowMark), 'points');
    assert.equal(restored?.props.value ?? restored?.props.defaultValue, '0.00');
  }
  assert.equal(f.input(f.render(workflowMark), 'expectedRevision')?.props.value, 4);
});

test('a changed exact record starts a clean editor at the verified new mark without stale status or points', () => {
  const f = authorEditor();
  f.edit(f.render(workflowMark), 'points', '7.50');
  f.edit(f.render(workflowMark), 'status', 'EXEMPT');
  const approvedSameVersion = {...workflowMark,revision:5,releasedVersion:2};
  assert.equal(f.input(f.render(approvedSameVersion), 'status')?.props.value, 'SCORED');
  assert.equal(f.input(f.render(approvedSameVersion), 'expectedRevision')?.props.value, 5);
  assert.equal(f.input(f.render(approvedSameVersion), 'points')?.props.value, '8.25');
  const corrected = {...workflowMark,revision:6,version:3,approvedVersion:null,status:'ABSENT' as const,points:null};
  assert.equal(f.input(f.render(corrected), 'status')?.props.value, 'ABSENT');
  assert.equal(f.input(f.render(corrected), 'points'), undefined);
  assert.equal(f.render(corrected,[markContracts.MARKS_APPROVE]), undefined);
});


test('a selected publication action is not transferred to a refreshed mark revision or corrected version',()=>{
  const f=authorEditor();
  const current=f.transition(workflowMark);
  assert.ok(current);
  f.edit(current,'action','RELEASE');
  const confirmedSelection=f.transition(workflowMark);
  assert.equal(f.input(confirmedSelection,'action')?.props.value,'RELEASE');
  assert.equal(f.input(confirmedSelection,'version')?.props.value,2);
  assert.equal(f.input(confirmedSelection,'expectedRevision')?.props.value,4);
  assert.ok(f.input(confirmedSelection,'confirm'));

  const next={...workflowMark,revision:5,version:3,approvedVersion:3,points:7.5};
  const refreshed=f.transition(next);
  assert.ok(refreshed);
  assert.notEqual(refreshed.key,confirmedSelection?.key);
  assert.equal(f.input(refreshed,'action')?.props.value,'');
  assert.equal(f.input(refreshed,'expectedRevision')?.props.value,5);
  assert.equal(f.input(refreshed,'version'),undefined);
  assert.equal(f.input(refreshed,'confirm'),undefined);
  assert.equal(findMarkElement(refreshed,(node)=>node.type==='button'&&node.props.type==='submit')?.props.disabled,true);

  f.edit(refreshed,'action','RELEASE');
  assert.equal(f.input(f.transition(next),'version')?.props.value,3);
  assert.ok(f.input(f.transition(next),'confirm'));
  const sameVersionNewRevision=f.transition({...next,revision:6});
  assert.equal(f.input(sameVersionNewRevision,'action')?.props.value,'');
  assert.equal(f.input(sameVersionNewRevision,'version'),undefined);
});

function recordingForm(){
  const form=new FormData();
  form.set('intent','record');form.set('status','SCORED');form.set('points','6.25');form.set('expectedRevision','4');
  return form;
}

test('an ambiguous private mark recording requires a fresh exact read before either workflow action',async()=>{
  const expected=[receiptBase,syntheticToken,{status:'SCORED',points:6.25,expectedRevision:4},'PUT'];
  const releasedCorrection=markContracts.staffMarkSchema.parse({
    ...workflowMark,revision:5,version:3,points:6.25,approvedVersion:null,releasedVersion:3,
  });
  for(const uncertain of [
    {after:releasedCorrection},
    {recordStatus:503},
    {after:{...workflowMark,revision:5,version:3,points:7.25,approvedVersion:null}},
  ]){
    const f=workflow('success',{kind:'idle'},uncertain);
    const reply=await f.actions.recordMark(receiptSchool,receiptExam,receiptLearner,recordingForm());
    assert.deepEqual(f.requests,[expected]);
    assert.deepEqual(f.invalidations,[]);
    assert.equal(reply.kind,'unconfirmed');
    const ui=workflow('success',reply);
    const html=ui.html();
    assert.match(html,/could not confirm.*private mark.*Reload the current mark/);
    assert.match(html,/Reload current marks/);
    assert.match(html,/<select name="status"[^>]* disabled=""/);
    assert.match(html,/<select name="action"[^>]* disabled=""/);
    for(const form of [recordingForm(),releaseForm()])assert.deepEqual(await ui.dispatch(reply,form),reply);
    assert.equal(ui.clientCalls(),0);
    assert.deepEqual(ui.requests,[]);
  }
});

test('a private exam mark does not claim a save for an accepted, partial, or non-JSON receipt',async()=>{
  const snapshot={...workflowMark,points:6.25,revision:5,version:3,approvedVersion:null};
  assert.equal(staffMarkSchema.safeParse(snapshot).success,true);
  const body=new TextEncoder().encode(JSON.stringify(snapshot));
  const attempts=[
    ['accepted',Response.json(snapshot,{status:202})],
    ['partial',Response.json(snapshot,{status:206})],
    ['ranged',Response.json(snapshot,{headers:{'Content-Range':'bytes 0-63/256'}})],
    ['wrong media',new Response(body,{headers:{'Content-Type':'text/plain'}})],
    ['absent media',new Response(body)],
    ['combined media',new Response(body,{headers:{'Content-Type':'application/json; charset=utf-8, text/plain'}})],
  ] as const;
  for(const [why,recordEnvelope] of attempts){
    const f=workflow('success',{kind:'idle'},{recordEnvelope});
    f.html();
    const reply=await f.dispatch({kind:'idle'},recordingForm());
    assert.equal(reply.kind,'unconfirmed',why);
    const html=f.html(workflowMark,reply);
    assert.match(html,/could not confirm.*private mark.*Reload the current mark/);
    assert.match(html,/Reload current marks/);
    assert.match(html,/<select name="status"[^>]* disabled=""/);
    assert.doesNotMatch(html,/A new private mark version was saved/);
    assert.equal(await f.dispatch(reply,recordingForm()),reply);
    assert.equal(await f.dispatch(reply,releaseForm()),reply);
    assert.equal(f.clientCalls(),1);
    assert.deepEqual(f.requests,[[receiptBase,syntheticToken,{status:'SCORED',points:6.25,expectedRevision:4},'PUT']]);
    assert.deepEqual(f.invalidations,[]);
  }
  const canonical=workflow('success',{kind:'idle'},{recordEnvelope:new Response(body,{
    status:200,headers:{'Content-Type':'application/json; charset=UTF-8'},
  })});
  canonical.html();
  const saved=await canonical.dispatch({kind:'idle'},recordingForm());
  assert.equal(saved.kind,'success');
  assert.match(canonical.html(workflowMark,saved),/A new private mark version was saved\. Nothing was published/);
  assert.equal(canonical.requests.length,1);
  assert.equal(canonical.invalidations.length,2);
});

test('losing the browser recording response returns an unconfirmed result without a queued retry',async()=>{
  const f=workflow('lost-record-client');
  f.html();
  const reply=await f.dispatch({kind:'idle'},recordingForm());
  assert.equal(reply.kind,'unconfirmed');
  assert.deepEqual(await f.dispatch(reply,recordingForm()),reply);
  assert.deepEqual(await f.dispatch(reply,releaseForm()),reply);
  assert.equal(f.clientCalls(),1);
  assert.deepEqual(f.requests,[]);
});

test('recording an exact receipt succeeds, while definite denial, conflict and unattempted saves are distinct',async()=>{
  const badInput=recordingForm();badInput.delete('points');
  for(const [mode,recordStatus,data,kind,writes] of [
    ['success',undefined,recordingForm(),'success',1],
    ['success',400,recordingForm(),'error',1],
    ['success',401,recordingForm(),'access-unavailable',1],
    ['success',403,recordingForm(),'access-unavailable',1],
    ['success',404,recordingForm(),'access-unavailable',1],
    ['success',409,recordingForm(),'conflict',1],
    ['read-failure',undefined,recordingForm(),'error',0],
    ['success',undefined,badInput,'error',0],
  ] as const){
    const f=workflow(mode,{kind:'idle'},{recordStatus});
    const reply=await f.actions.recordMark(receiptSchool,receiptExam,receiptLearner,data);
    assert.equal(reply.kind,kind);
    assert.equal(f.requests.length,writes);
    assert.deepEqual(f.invalidations,kind==='success'?[markContracts.examMarksUrl(receiptSchool),'/workspace/'+receiptSchool+'/my-exams']:[]);
  }
});

test('a definitive access refusal hides stale mark editors and allows only a fresh exact reload',async()=>{
  const enter=recordingForm();
  for(const [mode,detail,data,requestCount] of [
    ['success',{recordStatus:401},enter,1],['success',{recordStatus:403},enter,1],['success',{recordStatus:404},enter,1],
    ['success',{permissions:[markContracts.MARKS_PUBLISH]},enter,0],
    ['denial',{},releaseForm(),2],
    ['approval-read-denied',{},transitionForm('APPROVE',2),1],
  ] as const){
    const f=workflow(mode,{kind:'idle'},detail);
    const initial=data.get('intent')==='record'
      ? await f.actions.recordMark(receiptSchool,receiptExam,receiptLearner,data)
      : await f.actions.changeMark(receiptSchool,receiptExam,receiptLearner,data);
    assert.equal(f.requests.length,requestCount);
    if(mode==='approval-read-denied') assert.deepEqual(f.requests,[[receiptBase,syntheticToken]]);
    assert.deepEqual(f.invalidations,[]);
    const before=workflow(mode,{kind:'idle'},detail);
    assert.match(before.html(),/Record private exam mark/);
    const stale=workflow(mode,initial,detail);
    const html=stale.html();
    assert.match(html,/Reload current marks/);
    assert.doesNotMatch(html,/Record private exam mark|Approve, release or withdraw exam mark|Save private mark|Apply mark action|6\.25|8\.25/);
    assert.equal(await stale.dispatch(initial,enter),initial);
    assert.equal(await stale.dispatch(initial,releaseForm()),initial);
    assert.equal(stale.clientCalls(),0);
    assert.deepEqual(stale.requests,[]);
  }
});


for(const [name,changed] of [
  ['score',{points:8.5}],['maximum',{maximumPoints:11}],['status',{status:'ABSENT',points:null}],
] as const){
  test('manual mark release cannot confirm an exact version receipt with a changed '+name,async()=>{
    const receipt={...workflowMark,revision:5,releasedVersion:2,...changed};
    assert.equal(staffMarkSchema.safeParse(receipt).success,true);
    const f=workflow('success',{kind:'idle'},{permissions:[markContracts.MARKS_PUBLISH],after:receipt});
    const form=releaseForm();
    const result=await f.actions.changeMark(receiptSchool,receiptExam,receiptLearner,form);
    assert.equal(result.kind,'unconfirmed');
    assert.doesNotMatch(result.message??'',/released to authorized/);
    assert.deepEqual(f.invalidations,[]);
    assert.deepEqual(f.requests,[
      [receiptBase,syntheticToken],
      [receiptBase+'/state',syntheticToken,{action:'RELEASE',version:2,expectedRevision:4},'PUT'],
    ]);
    const ui=workflow('success',result);
    ui.html(workflowMark,result,[markContracts.MARKS_PUBLISH]);
    assert.deepEqual(await ui.dispatch(result,form),result);
    assert.deepEqual(ui.requests,[]);
  });
}

for(const media of ['text/plain',null] as const){
  test('manual mark release cannot confirm an otherwise exact receipt with '+(media??'no Content-Type'),async()=>{
    const payload={...workflowMark,revision:5,releasedVersion:2};
    assert.equal(staffMarkSchema.safeParse(payload).success,true);
    const bytes=new TextEncoder().encode(JSON.stringify(payload));
    const transitionEnvelope=new Response(bytes,{headers:media===null?undefined:{'Content-Type':media}});
    assert.equal(transitionEnvelope.headers.get('Content-Type'),media);
    let bodyReads=0;
    const json=transitionEnvelope.json.bind(transitionEnvelope);
    transitionEnvelope.json=()=>{bodyReads++;return json();};
    const permissions=[markContracts.MARKS_PUBLISH];
    const f=workflow('success',{kind:'idle'},{permissions,transitionEnvelope});
    const form=releaseForm();
    const result=await f.actions.changeMark(receiptSchool,receiptExam,receiptLearner,form);
    assert.equal(result.kind,'unconfirmed');
    assert.doesNotMatch(result.message??'',/released to authorized/);
    assert.equal(bodyReads,0);
    assert.deepEqual(f.invalidations,[]);
    assert.deepEqual(f.requests,[
      [receiptBase,syntheticToken],
      [receiptBase+'/state',syntheticToken,{action:'RELEASE',version:2,expectedRevision:4},'PUT'],
    ]);
    const ui=workflow('success',result);
    assert.match(ui.html(workflowMark,result,permissions),/Reload current marks/);
    assert.deepEqual(await ui.dispatch(result,form),result);
    assert.equal(ui.clientCalls(),0);
    assert.deepEqual(ui.requests,[]);
  });
}

test('manual release rechecks only the exact still-approved mark and writes once only when it matches',async()=>{
  const permissions=[markContracts.MARKS_PUBLISH];
  const read=[receiptBase,syntheticToken];
  const write=[receiptBase+'/state',syntheticToken,{action:'RELEASE',version:2,expectedRevision:4},'PUT'];
  for(const before of [{...workflowMark,revision:5},{...workflowMark,approvedVersion:null},{...workflowMark,releasedVersion:2}]){
    const f=workflow('success',{kind:'idle'},{permissions,before});
    assert.equal((await f.actions.changeMark(receiptSchool,receiptExam,receiptLearner,releaseForm())).kind,'conflict');
    assert.deepEqual(f.requests,[read]);
    assert.deepEqual(f.invalidations,[]);
  }
  for(const [mode,expected] of [['approval-read-denied','access-unavailable'],['approval-read-failed','error']] as const){
    const f=workflow(mode,{kind:'idle'},{permissions});
    assert.equal((await f.actions.changeMark(receiptSchool,receiptExam,receiptLearner,releaseForm())).kind,expected);
    assert.deepEqual(f.requests,[read]);
    assert.deepEqual(f.invalidations,[]);
  }
  const transitionEnvelope=Response.json({...workflowMark,revision:5,releasedVersion:2},
    {headers:{'Content-Type':'application/json; charset=UTF-8'}});
  const f=workflow('success',{kind:'idle'},{permissions,transitionEnvelope});
  const result=await f.actions.changeMark(receiptSchool,receiptExam,receiptLearner,releaseForm());
  assert.equal(result.kind,'success');
  assert.match(result.message??'',/released to authorized linked viewers/);
  assert.deepEqual(f.requests,[read,write]);
  assert.deepEqual(f.invalidations,[markContracts.examMarksUrl(receiptSchool),'/workspace/'+receiptSchool+'/my-exams']);
});

test('a confirmed current-version withdrawal cannot lead the same editor back into an impossible release',async()=>{
  const before={...workflowMark,releasedVersion:2},after={...before,revision:5,releasedVersion:null};
  const f=workflow('success',{kind:'idle'},{before,after});
  assert.match(f.html(before),/Withdraw released version/);
  const commandsBeforeRefresh=(action:'WITHDRAW'|'RELEASE')=>transitionForm(action,2,4);
  const withdrawal=await f.dispatch({kind:'idle'},commandsBeforeRefresh('WITHDRAW'));
  assert.equal(withdrawal.kind,'success');
  assert.equal(await f.dispatch(withdrawal,commandsBeforeRefresh('WITHDRAW')),withdrawal);
  assert.equal(await f.dispatch(withdrawal,commandsBeforeRefresh('RELEASE')),withdrawal);
  assert.deepEqual(f.requests,[[receiptBase+'/state',syntheticToken,{action:'WITHDRAW',expectedRevision:4,version:2},'PUT']]);
  assert.doesNotMatch(f.html(before,withdrawal),/Withdraw released version/);
  const refreshed=f.html(after,withdrawal);
  assert.doesNotMatch(refreshed,/Release approved version/);
  assert.match(refreshed,/Withdrawn version 2 cannot be released again/);
  assert.match(refreshed,/Record a corrected version/);
  const publisherOnly=f.html(after,withdrawal,[markContracts.MARKS_PUBLISH]);
  assert.match(publisherOnly,/Ask a staff member with mark-entry permission/);
  assert.doesNotMatch(publisherOnly,/Record private exam mark|Release approved version/);
  assert.match(f.html({...after,revision:6,version:3,approvedVersion:3},withdrawal),/Release approved version \(version 3\)/);
  assert.match(f.html(after,withdrawal,undefined,receiptExam),/Release approved version \(version 2\)/);
  assert.match(workflow('success').html(after),/Release approved version \(version 2\)/);
  assert.equal(f.requests.length,1,'refresh rendering does not send or check any mutation');
});

test('withdrawal of an older released version leaves the newer approved mark eligible',async()=>{
  const after={...workflowMark,revision:5,releasedVersion:null};
  const f=workflow('success',{kind:'idle'},{after});
  f.html();
  const withdrawal=await f.dispatch({kind:'idle'},transitionForm('WITHDRAW',1));
  assert.equal(withdrawal.kind,'success');
  const view=f.html(after,withdrawal);
  assert.match(view,/Release approved version \(version 2\)/);
  assert.doesNotMatch(view,/cannot be released again/);
  assert.deepEqual(f.requests,[[receiptBase+'/state',syntheticToken,{action:'WITHDRAW',expectedRevision:4,version:1},'PUT']]);
});

test('an incomplete withdrawal acknowledgement does not establish a withdrawn release version',async()=>{
  const before={...workflowMark,releasedVersion:2},after={...before,revision:5,releasedVersion:null};
  for(const transitionEnvelope of [Response.json(after,{status:202}),Response.json(after,{status:206}),
    Response.json(after,{headers:{'Content-Range':'bytes 0-199/250'}})]){
    const f=workflow('success',{kind:'idle'},{transitionEnvelope});
    f.html(before);
    const result=await f.dispatch({kind:'idle'},transitionForm('WITHDRAW',2));
    assert.equal(result.kind,'unconfirmed');
    assert.doesNotMatch(f.html(after,result),/Withdrawn version 2 cannot be released again/);
    assert.deepEqual(f.invalidations,[]);
    assert.equal(f.requests.length,1);
  }
});

test('an accepted or partial approval/release body is not a successful decision receipt',async()=>{
  const before={...workflowMark,approvedVersion:null}, approved={...workflowMark,revision:5};
  const released={...workflowMark,revision:5,releasedVersion:2};
  for(const [action,snapshot] of [['APPROVE',approved],['RELEASE',released]] as const){
    for(const envelope of [Response.json(snapshot,{status:202}),Response.json(snapshot,{status:206}),
      Response.json(snapshot,{headers:{'Content-Range':'bytes 0-100/140'}})]){
      const f=workflow('success',{kind:'idle'},{before:action==='APPROVE'?before:workflowMark,transitionEnvelope:envelope});
      const result=await f.actions.changeMark(receiptSchool,receiptExam,receiptLearner,transitionForm(action,2));
      assert.equal(result.kind,'unconfirmed');
      assert.equal(f.requests.filter(row=>row[3]==='PUT').length,1);
      assert.deepEqual(f.invalidations,[]);
    }
  }
});

test('an exact unconfirmed editor action offers an independent check and cannot resend',async()=>{
  const link='/workspace/'+receiptSchool+'/exam-marks/decision-check?selection=synthetic-reviewed-action';
  const f=workflow('lost-client',{kind:'idle'},{decisionChecks:{RELEASE:link}});
  assert.doesNotMatch(f.html(),/Check this exact decision/);
  const result=await f.dispatch({kind:'idle'},releaseForm());
  assert.equal(result.kind,'unconfirmed');
  assert.match(f.html(workflowMark,result),/Check this exact decision/);
  assert.ok(f.html(workflowMark,result).includes(link));
  assert.equal(await f.dispatch(result,releaseForm()),result);
  assert.equal(f.clientCalls(),1);
  assert.deepEqual(f.requests,[]);
  const wrong=workflow('lost-client',{kind:'idle'},{decisionChecks:{RELEASE:link}});
  wrong.html();
  const unrelated=await wrong.dispatch({kind:'idle'},transitionForm('RELEASE',1));
  assert.doesNotMatch(wrong.html(workflowMark,unrelated),/Check this exact decision/);
  const withdrawal=workflow('lost-client',{kind:'idle'},{decisionChecks:{RELEASE:link}});
  withdrawal.html();
  const unresolved=await withdrawal.dispatch({kind:'idle'},transitionForm('WITHDRAW',1));
  assert.doesNotMatch(withdrawal.html(workflowMark,unresolved),/Check this exact decision/);
});

test('same-page roster links share the exact editor guard without discarding mounted fields or suppressing other links', () => {
  const f=authorEditor();
  assert.equal(f.activate(),false); // no registered editor
  f.render(workflowMark);
  assert.equal(f.activate(),false); // clean
  f.edit(f.render(workflowMark),'points','7.25');
  f.render(workflowMark);
  for(const options of [{marked:false},{inside:false},{modifier:true},{button:1}])assert.equal(f.activate(options),false);
  assert.deepEqual(f.prompts,[]);
  assert.equal(f.activate(),true);
  assert.equal(f.input(f.render(workflowMark),'points')?.props.value,'7.25');
  assert.equal(f.prompts.length,1);
  f.setAccepts(true);
  assert.equal(f.activate(),false);
  assert.equal(f.prompts.length,2);
  for(const kind of ['unconfirmed','conflict','access-unavailable'] as const){
    f.setAction({kind});
    f.render(workflowMark);
    assert.equal(f.activate(),true);
  }
  f.setAction({kind:'idle'});
  f.setPending(true);
  f.render(workflowMark);
  assert.equal(f.activate(),true);
  assert.equal(f.prompts.length,2);
  assert.deepEqual(f.navigation,[]); // native safe links navigate normally, not by a new manual request
});

test('same-page roster links protect an exact selected decision as well as mark entry', () => {
  const f=authorEditor();
  f.edit(f.transition(workflowMark),'action','RELEASE');
  f.transition(workflowMark);
  assert.equal(f.activate(),true);
  assert.equal(f.prompts.length,1);
  const refreshed={...workflowMark,revision:workflowMark.revision+1};
  f.transition(refreshed);
  assert.equal(f.activate(),false);
  assert.equal(f.prompts.length,1);
});

function firstSplitForm(){
  const form=new FormData();form.set('intent','record');form.set('status','SCORED');
  form.set('points','6.25');form.set('expectedRevision','0');return form;
}
const splitFirst:markContracts.MarkRosterSelection={mode:'first'};
const splitRecorded:markContracts.MarkRosterSelection={mode:'recorded'};

test('split action preflight excludes legacy fallback, filtered candidate and late action grant loss',async()=>{
  for(const [options,selection] of [
    [{splitMode:'first' as const},undefined],
    [{splitMode:'first' as const,splitFiltered:true},splitFirst],
    [{splitMode:'first' as const,staleGrant:true},splitFirst],
    [{splitMode:'recorded' as const},splitRecorded],
  ] as const){
    const f=workflow('success',{kind:'idle'},options);
    const result=await f.actions.recordMark(receiptSchool,receiptExam,receiptLearner,firstSplitForm(),selection);
    assert.notEqual(result.kind,'success');assert.ok(f.proofReads.includes(modePath));
    assert.ok(f.requests.every(args=>args[3]!=='PUT'));
    assert.ok(f.proofReads.every(path=>!path.includes('/mark-roster?')));
  }
});
test('first split mark confirms one receipt with fresh recorded scope and never retries after lost readback',async()=>{
  for(const splitLateReadFailure of [false,true]){
    const f=workflow('success',{kind:'idle'},{splitMode:'first',splitLateReadFailure});
    const result=await f.actions.recordMark(receiptSchool,receiptExam,receiptLearner,firstSplitForm(),splitFirst);
    assert.equal(result.kind,splitLateReadFailure?'unconfirmed':'success');
    assert.equal(f.requests.filter(args=>args[3]==='PUT').length,1);
    assert.equal(f.requests.filter(args=>args[0]===receiptBase&&args.length===2).length,2);
    assert.ok(f.proofReads.some(path=>path.startsWith(firstPath+'?')));
    assert.ok(f.proofReads.every(path=>!path.includes('/mark-roster?')));
    assert.deepEqual(f.invalidations,[]);
  }
});
test('recorded split approval/release keeps exact native revision and fresh receipt proof',async()=>{
  const f=workflow('success',{kind:'idle'},{splitMode:'recorded'});
  const result=await f.actions.changeMark(receiptSchool,receiptExam,receiptLearner,releaseForm(),splitRecorded);
  assert.equal(result.kind,'success');
  assert.ok(f.proofReads.some(path=>path.startsWith(recordedPath+'?')));
  assert.equal(f.requests.filter(args=>args[3]==='PUT').length,1);
  assert.equal(f.requests.filter(args=>args[0]===receiptBase&&args.length===2).length,2);
});

test('mounted first mark form locks after success and offers the recorded workflow without resending',async()=>{
  const f=workflow('success',{kind:'idle'},{splitMode:'first'});
  f.html(null,{kind:'idle'},[markContracts.MARKS_ENTER],receiptLearner,splitFirst);
  const result=await f.dispatch({kind:'idle'},firstSplitForm());
  assert.equal(result.kind,'success');
  const html=f.html(null,result,[markContracts.MARKS_ENTER],receiptLearner,splitFirst);
  assert.match(html,/Open recorded marks to check current versions/);
  assert.match(html,/<button[^>]*type="submit"[^>]*disabled=""/);
  assert.deepEqual(await f.dispatch(result,firstSplitForm()),result);
  assert.equal(f.requests.filter(args=>args[3]==='PUT').length,1);
});

test('recorded split release retains the confirmed receipt without claiming portal visibility after the exam is unpublished',async()=>{
  const f=workflow('success',{kind:'idle'},{splitMode:'recorded',splitPostState:'DRAFT'});
  const result=await f.actions.changeMark(receiptSchool,receiptExam,receiptLearner,releaseForm(),splitRecorded);
  assert.equal(result.kind,'success');
  assert.match(result.message??'',/recorded as released/);
  assert.match(result.message??'',/unpublished or cancelled/);
  assert.match(result.message??'',/does not confirm portal visibility/);
  assert.doesNotMatch(result.message??'',/released to authorized linked viewers/);
  assert.equal(f.requests.filter(args=>args[3]==='PUT').length,1);
});
