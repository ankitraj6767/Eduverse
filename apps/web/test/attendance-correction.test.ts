import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as correctionContracts from '../lib/attendance-correction-contracts.ts';
import * as attendanceContracts from '../lib/attendance-contracts.ts';
import * as commonContracts from '../lib/contracts.ts';
import { correctionDecision, correctionQuery, correctionRequest, correctionView } from '../lib/attendance-correction-contracts.ts';
const id = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
const view = { id, studentId: id, studentName: 'Synthetic Learner', originalStatus: 'ABSENT', requestedStatus: 'PRESENT',
  originalRevision: 1, state: 'PENDING', revision: 0, reason: '<em>Plain text only</em>', decisionReason: null, canDecide: false };
test('request needs an existing exact mark revision and bounded control-free reason', () => {
  const input = { studentId: id, expectedMarkRevision: '1', requestedStatus: 'PRESENT', reason: '  Corrected roster check.  ' };
  assert.equal(correctionRequest.parse(input).reason, 'Corrected roster check.');
  for (const reason of ['x'.repeat(401), ' ', 'Line\nbreak', 'Hidden\u200f']) assert.equal(correctionRequest.safeParse({ ...input, reason }).success, false);
  for (const expectedMarkRevision of ['0', '01', '9007199254740991', '1.2']) assert.equal(correctionRequest.safeParse({ ...input, expectedMarkRevision }).success, false);
  assert.equal(correctionQuery.safeParse({ year: id, class: id, date: '2026-02-29' }).success, false);
});
test('decisions only apply on pending revision, and views strip staff/learner extras', () => {
  assert.equal(correctionDecision.parse({ expectedRevision: '0', decision: 'REJECT', reason: 'Reviewed.' }).expectedRevision, 0);
  assert.equal(correctionDecision.safeParse({ expectedRevision: '1', decision: 'APPROVE', reason: 'Reviewed.' }).success, false);
  assert.deepEqual(correctionView.parse({ ...view, requesterName: 'unneeded', studentNumber: 'private' }), view);
  assert.equal(correctionView.safeParse({ ...view, state: 'APPROVED', revision: 1, canDecide: true, decisionReason: 'Reviewed' }).success, false);
  assert.equal(correctionView.safeParse({ ...view, requestedStatus: view.originalStatus }).success, false);
});

const external=createRequire(import.meta.url);
const root='../app/workspace/[schoolId]/attendance/corrections/';
type Actions=typeof import('../app/workspace/[schoolId]/attendance/corrections/actions.ts');
type Forms=typeof import('../app/workspace/[schoolId]/attendance/corrections/forms.tsx');
type Reply=Awaited<ReturnType<Actions['resolveCorrection']>>;
type Mode='request'|'approve'|'reject';
const scope={schoolId:id,yearId:id,classId:id,date:'2026-11-10'};
const path='/api/v1/schools/'+id+'/academic-years/'+id+'/classes/'+id+'/attendance/'+scope.date+'/corrections';
const token='synthetic-correction-actor',origin='https://eduverse.example';
const typedReason='Keep the exact reviewed reason.';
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
class FixtureApiError extends Error{
  readonly status:number;
  constructor(status:number){super('Synthetic upstream refusal');this.status=status;}
}
function formFor(mode:Mode) {
  const form=new FormData();
  form.set('reason','  '+typedReason+'  ');
  if(mode==='request')form.set('requestedStatus','PRESENT');
  else{
    form.set('decision',mode==='approve'?'APPROVE':'REJECT');
    form.set('confirm','on');
  }
  return form;
}
function fixture(mode:Mode,returnedReason:string|number=typedReason,rendered:Reply={kind:'idle'},lost=false){
  const apiCalls:unknown[][]=[],invalidate:string[]=[];
  let actionCalls=0;
  let dispatch:((state:Reply,form:FormData)=>Promise<Reply>)|undefined;
  const api={
    ApiError:FixtureApiError,
    memberships:async()=>[{id,permissions:[correctionContracts.CORRECTIONS_REQUEST,correctionContracts.CORRECTIONS_DECIDE]}],
    response:async (...args:unknown[])=>{
      apiCalls.push(args);
      if(typeof returnedReason==='number')throw new FixtureApiError(returnedReason);
      return mode==='request'?Response.json({...view,reason:returnedReason},{status:201}):
        Response.json({...view,state:mode==='approve'?'APPROVED':'REJECTED',revision:1,decisionReason:returnedReason});
    },
  };
  const deps=(name:string):unknown=>{
    if(name==='server-only')return {};
    if(name.endsWith('/api'))return api;
    if(name.endsWith('/auth'))return {appOrigin:()=>origin,sessionToken:async()=>token};
    if(name==='next/headers')return {headers:async()=>new Headers({origin})};
    if(name==='next/cache')return {revalidatePath:(value:string)=>invalidate.push(value)};
    if(name.endsWith('/attendance-contracts'))return attendanceContracts;
    if(name.endsWith('/attendance-correction-contracts'))return correctionContracts;
    if(name.endsWith('/contracts'))return commonContracts;
    if(name.endsWith('.module.css'))return {};
    return external(name);
  };
  const correctionApi=load('../lib/attendance-correction-api.ts',deps);
  const actions=load<Actions>(root+'actions.ts',name=>name.endsWith('/attendance-correction-api')?correctionApi:deps(name));
  const invoke=(form:FormData)=>mode==='request'?actions.submitCorrection(scope,id,1,form):actions.resolveCorrection(scope,id,0,form);
  const forms=load<Forms>(root+'forms.tsx',name=>{
    if(name==='react')return {useSyncExternalStore:()=>true,useState:()=>['APPROVE',()=>{}],
      useActionState:(callback:typeof dispatch)=>{dispatch=callback;return [rendered,()=>{},false];}};
    if(name==='./actions'){
      const replacement=async(...args:unknown[])=>{
        actionCalls++;
        if(lost)throw new Error('Synthetic browser reply lost');
        return invoke(args.at(-1) as FormData);
      };
      return {submitCorrection:replacement,resolveCorrection:replacement};
    }
    return deps(name);
  });
  const html=()=>renderToStaticMarkup(mode==='request'?forms.RequestMarkCorrection({
    scope,mark:{studentId:id,studentName:'Synthetic learner',revision:1,status:'ABSENT'},
  }):forms.DecideMarkCorrection({scope,allow:true,correction:{...correctionView.parse(view),canDecide:true}}));
  return {invoke,apiCalls,invalidate,actionCalls:()=>actionCalls,html,dispatch:(previous:Reply)=>{
    assert.ok(dispatch);
    return dispatch(previous,formFor(mode));
  }};
}
test('request and decisions confirm only the stored canonical reason, not a contradictory successful receipt',async()=>{
  for(const mode of ['request','approve','reject'] as const){
    const stale=fixture(mode,'A different private reason.');
    const reply=await stale.invoke(formFor(mode));
    assert.equal(reply.kind,'unconfirmed');
    assert.doesNotMatch(reply.message??'',/different private reason/);
    assert.deepEqual(stale.invalidate,[]);
    const good=fixture(mode);
    assert.equal((await good.invoke(formFor(mode))).kind,'success');
    assert.ok(good.invalidate.length);
    assert.deepEqual(good.apiCalls,[mode==='request'?
      [path,token,{studentId:id,requestedStatus:'PRESENT',expectedMarkRevision:1,reason:typedReason},'POST']:
      [path+'/'+id+'/decision',token,{expectedRevision:0,decision:mode==='approve'?'APPROVE':'REJECT',reason:typedReason},'PUT']]);
    for(const [status,kind] of [[403,'error'],[409,'conflict']] as const){
      const refusal=fixture(mode,status);
      assert.equal((await refusal.invoke(formFor(mode))).kind,kind);
      assert.deepEqual(refusal.invalidate,[]);
    }
  }
});
test('lost correction response offers manual reload without issuing a queued duplicate',async()=>{
  for(const mode of ['request','approve'] as const){
    const lost=fixture(mode,typedReason,{kind:'idle'},true);
    lost.html();
    const reply=await lost.dispatch({kind:'idle'});
    assert.equal(reply.kind,'unconfirmed');
    assert.deepEqual(await lost.dispatch(reply),reply);
    assert.equal(lost.actionCalls(),1);
    const ui=fixture(mode,typedReason,reply).html();
    assert.match(ui,/Reload current attendance/);
    assert.match(ui,/<button class="button(?: secondary)?" type="submit" disabled=""/);
    assert.match(ui,/role="alert"/);
  }
});


const other='266ec2d9-d684-49d8-8c9b-ab8410aff409';
const after='266ec2d9-d684-49d8-8c9b-ab8410aff401';
const markAfter='266ec2d9-d684-49d8-8c9b-ab8410aff402';
const pendingNotice=/A correction for this student on this date is already awaiting review/;
const denied=new Error('Synthetic not found');
const chooserQuery={year:id,class:id,date:scope.date,student:id,after,markAfter};
function correctionPage(rows:object[],opts:{canRequest?:boolean;canDecide?:boolean}={}){
  const canRequest=opts.canRequest??true,canDecide=opts.canDecide??false;
  const permissions=[...(canRequest?[correctionContracts.CORRECTIONS_REQUEST]:[]),
    ...(canDecide?[correctionContracts.CORRECTIONS_DECIDE]:[])];
  const calls:string[]=[];
  const api={
    ApiError:FixtureApiError,
    response:async (url:string,key:string)=>{
      assert.equal(key,token);
      calls.push(url);
      if(url===path+'/capabilities')return Response.json({canRequest,canDecide,requiresApprovalForExisting:true,
        classLabel:'Grade 6',section:'C',yearLabel:'2026'});
      if(url.startsWith(path+'?')) return Response.json(rows);
      assert.ok(url.startsWith(path+'/source-marks?'));
      return Response.json([{studentId:id,studentName:view.studentName,status:'LATE',revision:5}]);
    },
  };
  const deps=(name:string):unknown=>{
    if(name==='server-only'||name.endsWith('.module.css'))return {};
    if(name.endsWith('/api'))return api;
    if(name.endsWith('/attendance-contracts'))return attendanceContracts;
    if(name.endsWith('/attendance-correction-contracts'))return correctionContracts;
    if(name==='next/navigation')return {notFound:()=>{throw denied;}};
    if(name.endsWith('/academic-view'))return {academicView:(request:Promise<unknown>)=>request,
      signedSchool:async(requested:string)=>{assert.equal(requested,id);return {school:{id,displayName:'Synthetic school',permissions},token};}};
    if(name==='../../homework/frame')return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',null,children)};
    if(name==='./forms')return {RequestMarkCorrection:()=>createElement('form',{'aria-label':'Exact request editor'}),
      DecideMarkCorrection:()=>createElement('span',null,'Existing decision component')};
    return external(name);
  };
  const correctionApi=load('../lib/attendance-correction-api.ts',deps);
  const page=load<typeof import('../app/workspace/[schoolId]/attendance/corrections/page.tsx')>(root+'page.tsx',
    name=>name.endsWith('/attendance-correction-api')?correctionApi:deps(name));
  return {calls,async render(query:Record<string,string|undefined>=chooserQuery){
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:id}),searchParams:Promise.resolve(query)}));
  }};
}

test('a visible pending request blocks only the duplicate editor for the same selected mark, even after the mark revision moves',async()=>{
  for(const canDecide of [false,true]){
    const f=correctionPage([view],{canDecide});
    const html=await f.render();
    assert.match(html,/Recorded as Late · Revision 5/);
    assert.match(html,pendingNotice);
    assert.match(html,/href="#attendance-correction-requests">See correction requests/);
    assert.match(html,/id="attendance-correction-requests"/);
    assert.match(html,/Existing decision component/);
    assert.doesNotMatch(html,/Exact request editor/);
    assert.deepEqual(f.calls,[path+'/capabilities',path+'?limit=21&after='+after,
      path+'/source-marks?limit=21&after='+markAfter]);
  }
});

test('terminal, different-learner and invisible lookahead requests do not suppress the exact request form',async()=>{
  const terminal={...view,state:'REJECTED',revision:1,decisionReason:'Checked'};
  const visible=Array.from({length:20},(_,i)=>({...terminal,
    id:'266ec2d9-d684-49d8-8c9b-ab8410aff'+String(490+i),studentId:other}));
  for(const rows of [[],[terminal],[{...view,studentId:other}],
    [...visible,{...view,id:'266ec2d9-d684-49d8-8c9b-ab8410aff600',reason:'Private fixture lookahead'}]]){
    const html=await correctionPage(rows).render();
    assert.match(html,/Exact request editor/);
    assert.doesNotMatch(html,pendingNotice);
    assert.doesNotMatch(html,/Private fixture lookahead/);
  }
  const decide=correctionPage([view],{canRequest:false,canDecide:true});
  await assert.rejects(decide.render(),denied);
  const page=await decide.render({...chooserQuery,student:undefined,markAfter:undefined});
  assert.doesNotMatch(page,/Exact request editor|A correction for this student/);
  assert.ok(decide.calls.every(url=>!url.includes('/source-marks')));
});


test('a paged correction must be strictly past its own history anchor, including lookahead',async()=>{
  const terminal={...view,state:'REJECTED',revision:1,decisionReason:'Checked'};
  const visible=Array.from({length:20},(_,i)=>({...terminal,
    id:'266ec2d9-d684-49d8-8c9b-ab8410aff'+String(490+i),studentId:other}));
  const ordered=correctionPage([...visible,{...view,id:other.slice(0,-3)+'600',reason:'Synthetic lookahead'}]);
  const html=await ordered.render();
  assert.match(html,/Exact request editor/);
  assert.match(html,new RegExp('after='+visible[19]!.id+'&amp;markAfter='+markAfter+'&amp;student='+id+'">Next page'));
  assert.doesNotMatch(html,/Synthetic lookahead/);
  const invalid=[ [{...view,id:after}], [visible[1]!,visible[0]!], [...visible,visible[19]!], [view,{...view,id:view.id.toUpperCase()}] ];
  for(const rows of invalid){
    const f=correctionPage(rows);
    await assert.rejects(f.render(),/Unexpected attendance correction page order/);
    assert.deepEqual(f.calls,[path+'/capabilities',path+'?limit=21&after='+after,path+'/source-marks?limit=21&after='+markAfter]);
  }
});

test('a selected recorded mark cannot be redisplayed from at or before its source-mark cursor',async()=>{
  const f=correctionPage([]);
  await assert.rejects(f.render({...chooserQuery,markAfter:id}),/Unexpected attendance correction page order/);
  assert.deepEqual(f.calls,[path+'/capabilities',path+'?limit=21&after='+after,path+'/source-marks?limit=21&after='+id]);
});
