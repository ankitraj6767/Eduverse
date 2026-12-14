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
function fixture(mode:Mode,returnedReason:string|number=typedReason,rendered:Reply={kind:'idle'},lost=false,queueAfter?:string, decisionEnvelope:ResponseInit={headers:{'Cache-Control':'no-store'}}){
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
        Response.json({...view,state:mode==='approve'?'APPROVED':'REJECTED',revision:1,decisionReason:returnedReason},decisionEnvelope);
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
  }):forms.DecideMarkCorrection({scope,allow:true,queueAfter,correction:{...correctionView.parse(view),canDecide:true}}));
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
test('reviewed decisions need a whole private HTTP 200 before claiming success',async()=>{
  const envelopes:ResponseInit[]=[
      {status:206,headers:{'Cache-Control':'no-store'}},
      {status:201,headers:{'Cache-Control':'no-store'}},
      {headers:{'Cache-Control':'no-store','Content-Range':'bytes 0-40/500'}},
      {headers:{'Cache-Control':'no-store','Content-Type':'text/plain'}},
      {headers:{}},
      {headers:{'Cache-Control':'no-store, public'}},
  ];
  for(const mode of ['approve','reject'] as const){
    for(const envelope of envelopes){
      const uncertain=fixture(mode,typedReason,{kind:'idle'},false,after,envelope);
      uncertain.html();
      const reply=await uncertain.dispatch({kind:'idle'});
      assert.equal(reply.kind,'unconfirmed');
      assert.doesNotMatch(reply.message??'',/applied|did not change/);
      assert.deepEqual(await uncertain.dispatch(reply),reply);
      assert.equal(uncertain.actionCalls(),1);
      assert.deepEqual(uncertain.apiCalls,[[path+'/'+id+'/decision',token,
        {expectedRevision:0,decision:mode==='approve'?'APPROVE':'REJECT',reason:typedReason},'PUT']]);
      assert.deepEqual(uncertain.invalidate,[]);
      const html=fixture(mode,typedReason,reply,false,after).html();
      assert.match(html,/Check this exact saved correction/);
      assert.match(html,/without resending the decision/);
      assert.doesNotMatch(html,/applied to the official attendance mark|official attendance mark did not change/);
    }
    const whole=fixture(mode,typedReason,{kind:'idle'},false,after,
      {headers:{'Cache-Control':'Private, NO-STORE','Content-Type':'Application/JSON; charset=utf-8'}});
    assert.equal((await whole.invoke(formFor(mode))).kind,'success');
    assert.equal(whole.apiCalls.length,1);
  }
});
test('lost request or decision response never dispatches a duplicate and offers only scoped recovery',async()=>{
  for(const mode of ['request','approve'] as const){
    const lost=fixture(mode,typedReason,{kind:'idle'},true);
    lost.html();
    const reply=await lost.dispatch({kind:'idle'});
    assert.equal(reply.kind,'unconfirmed');
    assert.deepEqual(await lost.dispatch(reply),reply);
    assert.equal(lost.actionCalls(),1);
    const ui=fixture(mode,typedReason,reply,false,after).html();
    if(mode==='request'){
      assert.match(ui,/Reload current attendance/);
      assert.doesNotMatch(ui,/Check this exact saved correction/);
    }else{
      assert.doesNotMatch(ui,/Reload current attendance/);
      assert.match(ui,/without resending the decision/);
      const href=ui.match(/<a[^>]*href="([^"]+)">Check this exact saved correction<\/a>/)?.[1];
      assert.ok(href);
      const url=new URL(href.replaceAll('&amp;','&'),origin);
      assert.equal(url.pathname,'/workspace/'+id+'/attendance/corrections/'+view.id);
      assert.deepEqual(Object.fromEntries(url.searchParams),{year:id,class:id,date:scope.date,after});
    }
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
type Source = typeof correctionContracts.sourceMark._output;
function correctionPage(rows:object[],opts:{canRequest?:boolean;canDecide?:boolean;actualDecision?:boolean;source?:Source[];choice?:string;renderedDecision?:Reply;reads?:Partial<Record<'history'|'marks',()=>Error|undefined>>}={}){
  const canRequest=opts.canRequest??true,canDecide=opts.canDecide??false;
  const permissions=[...(canRequest?[correctionContracts.CORRECTIONS_REQUEST]:[]),
    ...(canDecide?[correctionContracts.CORRECTIONS_DECIDE]:[])];
  const calls:string[]=[],writes:unknown[][]=[];
  let currentRows=rows;
  let decisionDispatch:((prior:Reply,input:FormData)=>Promise<Reply>)|undefined;
  const api={
    ApiError:FixtureApiError,
    memberships:async()=>[{id,permissions}],
    response:async (url:string,key:string,body?:{decision:string;reason:string;expectedRevision:number},method='GET')=>{
      assert.equal(key,token);
      calls.push(url);
      if(method==='PUT'){
        assert.equal(url,path+'/'+view.id+'/decision');
        assert.equal(canDecide,true);
        assert.equal(body?.expectedRevision,0);
        writes.push([url,key,body,method]);
        if(body?.decision!=='REJECT')throw new FixtureApiError(409);
        const settled={...view,state:'REJECTED',revision:1,decisionReason:body.reason};
        currentRows=currentRows.map(row=>'id' in row&&row.id===settled.id?settled:row);
        return Response.json(settled,{headers:{'Cache-Control':'no-store'}});
      }
      assert.equal(method,'GET');
      if(url===path+'/capabilities')return Response.json({canRequest,canDecide,requiresApprovalForExisting:!opts.actualDecision,
        classLabel:'Grade 6',section:'C',yearLabel:'2026'});
      if(url.startsWith(path+'?')) {
        const failure=opts.reads?.history?.();
        if(failure)throw failure;
        return Response.json(currentRows);
      }
      assert.ok(url.startsWith(path+'/source-marks?'));
      const failure=opts.reads?.marks?.();
      if(failure)throw failure;
      return Response.json(opts.source??[{studentId:id,studentName:view.studentName,status:'LATE',revision:5}]);
    },
  };
  const deps=(name:string):unknown=>{
    if(name==='server-only'||name.endsWith('.module.css'))return {};
    if(name.endsWith('/api'))return api;
    if(name.endsWith('/attendance-contracts'))return attendanceContracts;
    if(name.endsWith('/attendance-correction-contracts'))return correctionContracts;
    if(name==='next/navigation')return {notFound:()=>{throw denied;}};
    if(name==='next/headers')return {headers:async()=>new Headers({origin})};
    if(name==='next/cache')return {revalidatePath:()=>{}};
    if(name.endsWith('/auth'))return {appOrigin:()=>origin,sessionToken:async()=>token};
    if(name.endsWith('/contracts'))return commonContracts;
    if(name.endsWith('/academic-view'))return {academicView:(request:Promise<unknown>)=>request,
      signedSchool:async(requested:string)=>{assert.equal(requested,id);return {school:{id,displayName:'Synthetic school',permissions},token};}};
    if(name==='../../homework/frame')return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',null,children)};
    if(name==='./forms')return {RequestMarkCorrection:()=>createElement('form',{'aria-label':'Exact request editor'}),
      DecideMarkCorrection:opts.actualDecision?realDecision:()=>createElement('span',null,'Existing decision component')};
    return external(name);
  };
  const correctionApi=load('../lib/attendance-correction-api.ts',deps);
  const actions=opts.actualDecision?load<Actions>(root+'actions.ts',name=>name.endsWith('/attendance-correction-api')?correctionApi:deps(name)):undefined;
  const realDecision=opts.actualDecision?load<Forms>(root+'forms.tsx',name=>{
    if(name==='react')return {useSyncExternalStore:()=>true,useState:()=>[opts.choice??'REJECT',()=>{}],
      useActionState:(callback:typeof decisionDispatch)=>{decisionDispatch=callback;return [opts.renderedDecision??{kind:'idle'},()=>{},false];}};
    if(name==='./actions')return actions;
    return deps(name);
  }).DecideMarkCorrection:undefined;
  const page=load<typeof import('../app/workspace/[schoolId]/attendance/corrections/page.tsx')>(root+'page.tsx',
    name=>name.endsWith('/attendance-correction-api')?correctionApi:deps(name));
  return {calls,writes,async decide(mode:'approve'|'reject'){
    assert.ok(decisionDispatch);
    return decisionDispatch({kind:'idle'},formFor(mode));
  },async render(query:Record<string,string|undefined>=chooserQuery){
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

test('an independently authorized reviewer can reject, but cannot choose to approve, a request based on a verified older mark',async()=>{
  const f=correctionPage([{...view,canDecide:true}],{canDecide:true,actualDecision:true});
  const html=await f.render();
  assert.match(html,/The official attendance mark was updated after this request/);
  assert.doesNotMatch(html,/<option value="APPROVE"/);
  assert.match(html,/<option value="REJECT" selected="">Reject without changing attendance/);
  assert.deepEqual(f.calls,[path+'/capabilities',path+'?limit=21&after='+after,path+'/source-marks?limit=21&after='+markAfter]);
  assert.deepEqual(f.writes,[]);
  const reply=await f.decide('reject');
  assert.equal(reply.kind,'success');
  assert.match(reply.message??'',/official attendance mark did not change/);
  assert.deepEqual(f.writes,[[path+'/'+view.id+'/decision',token,{decision:'REJECT',reason:typedReason,expectedRevision:0},'PUT']]);
  const settled=await f.render();
  assert.match(settled,/>Rejected<\/p>/);
  assert.doesNotMatch(settled,/Approve and apply|Reject without changing attendance|Save decision/);
  assert.equal(f.writes.length,1);
});

test('new stale proof clears an earlier local Approve choice and never invokes its controller action',async()=>{
  const f=correctionPage([{...view,canDecide:true}],{canDecide:true,actualDecision:true,choice:'APPROVE'});
  const html=await f.render();
  assert.doesNotMatch(html,/Approve and apply|I confirm updating/);
  assert.match(html,/type="submit" disabled="">Save decision/);
  const reads=f.calls.length;
  assert.deepEqual(await f.decide('approve'),{kind:'idle'});
  assert.equal(f.calls.length,reads);
  assert.deepEqual(f.writes,[]);
});

test('same revision, unrelated or hidden source marks and decide-only scope never imply a stale request',async()=>{
  const idAt=(n:number)=>'266ec2d9-d684-49d8-8c9b-ab8410aff'+n;
  const positive:Source={studentId:id,studentName:view.studentName,status:'LATE',revision:5};
  const hiddenStudent=idAt(620);
  for(const [row,source,canRequest] of [
    [{...view,canDecide:true},[{...positive,revision:view.originalRevision,status:'ABSENT'}],true],
    [{...view,canDecide:true},[{...positive,studentId:other}],true],
    [{...view,canDecide:true},[],false],
    [{...view,canDecide:true,studentId:hiddenStudent},[
      ...Array.from({length:20},(_,i)=>({...positive,studentId:idAt(590+i)})),
      {...positive,studentId:hiddenStudent},
    ],true],
  ] as const){
    const f=correctionPage([row],{canRequest,canDecide:true,actualDecision:true,source:[...source]});
    const html=await f.render({...chooserQuery,student:undefined,markAfter:undefined});
    assert.match(html,/Approve and apply correction/);
    assert.doesNotMatch(html,/updated after this request/);
    assert.deepEqual(f.writes,[]);
    if(!canRequest)assert.ok(!f.calls.some(url=>url.includes('source-marks')));
  }
  const sameActor=correctionPage([view],{canDecide:true,actualDecision:true});
  const html=await sameActor.render();
  assert.match(html,/Another authorized staff member must review this request/);
  assert.doesNotMatch(html,/updated after this request|Approve and apply correction|Reject without changing attendance/);
});

test('the pending decision recovery uses the correction history cursor, not the source-mark cursor',async()=>{
  const row={...view,id:other,canDecide:true};
  const f=correctionPage([row],{canDecide:true,actualDecision:true,renderedDecision:correctionContracts.correctionUnconfirmed()});
  const html=await f.render(chooserQuery);
  const href=html.match(/<a[^>]*href="([^"]+)">Check this exact saved correction<\/a>/)?.[1];
  assert.ok(href);
  const url=new URL(href.replaceAll('&amp;','&'),origin);
  assert.equal(url.pathname,'/workspace/'+id+'/attendance/corrections/'+other);
  assert.deepEqual(Object.fromEntries(url.searchParams),{year:id,class:id,date:scope.date,after});
  assert.doesNotMatch(html,/Reload current attendance/);
  assert.match(html,/<button class="button secondary" type="submit" disabled="">Save decision/);
  assert.deepEqual(f.writes,[]);
});

test('an unavailable correction read keeps the exact dates and both queues for an explicit safe retry',async()=>{
  for(const leg of ['history','marks'] as const){
    let online=false;
    const f=correctionPage([],{
      reads:{[leg]:()=>online?undefined:leg==='history'?new FixtureApiError(503):new DOMException('Read timeout','TimeoutError')},
    });
    const loading=await f.render();
    assert.match(loading,/Attendance corrections could not be checked/);
    assert.doesNotMatch(loading,/Synthetic Learner|Exact request editor|Existing decision component|No correction requests|No existing attendance marks/);
    const href=loading.match(/<a[^>]*href="([^"]+)">Reload these attendance corrections<\/a>/)?.[1];
    assert.ok(href);
    const retry=new URL(href.replaceAll('&amp;','&'),origin);
    assert.equal(retry.pathname,'/workspace/'+id+'/attendance/corrections');
    assert.deepEqual(Object.fromEntries(retry.searchParams),chooserQuery);
    online=true;
    const fresh=await f.render(Object.fromEntries(retry.searchParams));
    assert.match(fresh,/Synthetic Learner.*Recorded as Late.*Revision 5/);
    assert.match(fresh,/Exact request editor/);
    assert.doesNotMatch(fresh,/Attendance corrections could not be checked/);
    const history=path+'?limit='+(correctionContracts.CORRECTION_PAGE+1)+'&after='+after,marks=path+'/source-marks?limit='+(correctionContracts.CORRECTION_PAGE+1)+'&after='+markAfter;
    assert.deepEqual(f.calls,[path+'/capabilities',history,marks,path+'/capabilities',history,marks]);
    assert.deepEqual(f.writes,[]);
  }
});
test('explicit authorization denial still wins if the independent source mark read is temporarily unavailable',async()=>{
  const f=correctionPage([],{
    reads:{history:()=>new FixtureApiError(403),marks:()=>new FixtureApiError(503)},
  });
  await assert.rejects(f.render(),(error:unknown)=>error instanceof FixtureApiError&&error.status===403);
  assert.deepEqual(f.writes,[]);
});

test('an uncertain decision can be corroborated without a second PUT or an extra grant', async () => {
  const officialPath = path.slice(0, -'/corrections'.length) + '?limit=1&after=' + correctionContracts.correctionExactCursor(id);
  const savedPath = path + '?limit=1&after=' + correctionContracts.correctionExactCursor(id);
  const reviewer = [correctionContracts.CORRECTIONS_DECIDE];
  const allowedReader = [correctionContracts.CORRECTIONS_REQUEST, attendanceContracts.ATTENDANCE_READ];
  let grants = reviewer;
  let actor = token;
  let approved = false;
  let officialRevision = 2;
  let savedResponse: 'private' | 'missing-cache' | 401 | 403 | 404 = 'private';
  const trace: string[][] = [];
  const api = {
    ApiError: FixtureApiError,
    memberships: async () => [{ id, permissions: grants }],
    response: async (url:string, key:string, body?: unknown, method='GET') => {
      assert.equal(key,actor);
      trace.push([method,url]);
      const saved = { ...view,state:'APPROVED',revision:1,decisionReason:typedReason };
      if (method === 'PUT') {
        assert.equal(url,path+'/'+id+'/decision');
        assert.deepEqual(body,{expectedRevision:0,decision:'APPROVE',reason:typedReason});
        assert.equal(approved,false);
        approved=true;
        return Response.json(saved,{status:206,headers:{'Cache-Control':'no-store'}});
      }
      assert.equal(method,'GET');
      if (url === path+'/capabilities') {
        return Response.json({canRequest:grants===allowedReader,canDecide:grants===reviewer,
          requiresApprovalForExisting:true,classLabel:'Synthetic class',section:'A',yearLabel:'Synthetic year'});
      }
      if (url === savedPath) {
        if (typeof savedResponse === 'number') throw new FixtureApiError(savedResponse);
        return Response.json(approved ? [saved] : [], { headers: savedResponse === 'private' ? { 'Cache-Control': 'no-store' } : {} });
      }
      if (url === officialPath) {
        assert.equal(grants,allowedReader);
        return Response.json([{studentId:id,status:'PRESENT',revision:officialRevision}]);
      }
      throw new Error('Unrelated synthetic request');
    },
  };
  const deps=(name:string):unknown=>{
    if(name==='server-only')return {};
    if(name.endsWith('/api'))return api;
    if(name.endsWith('/auth'))return {appOrigin:()=>origin,sessionToken:async()=>actor};
    if(name==='next/headers')return {headers:async()=>new Headers({origin})};
    if(name==='next/cache')return {revalidatePath:()=>assert.fail('An uncertain receipt must not invalidate the page')};
    if(name==='next/navigation')return {notFound:()=>{throw denied;}};
    if(name.endsWith('/academic-view'))return {academicView:(request:Promise<unknown>)=>request,
      signedSchool:async(requested:string)=>{assert.equal(requested,id);return {school:{id,displayName:'Synthetic school',permissions:grants},token:actor};}};
    if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',null,children)};
    if(name.endsWith('/attendance-contracts'))return attendanceContracts;
    if(name.endsWith('/attendance-correction-contracts'))return correctionContracts;
    if(name.endsWith('/contracts'))return commonContracts;
    return external(name);
  };
  const correctionApi=load('../lib/attendance-correction-api.ts',deps);
  const scoped=(name:string)=>name.endsWith('/attendance-correction-api')?correctionApi:deps(name);
  const actions=load<Actions>(root+'actions.ts',scoped);
  const receipt=load<typeof import('../app/workspace/[schoolId]/attendance/corrections/[correctionId]/page.tsx')>(root+'[correctionId]/page.tsx',scoped);
  const read=async()=>renderToStaticMarkup(await receipt.default({params:Promise.resolve({schoolId:id,correctionId:id}),
    searchParams:Promise.resolve({year:id,class:id,date:scope.date,after})}));

  const result=await actions.resolveCorrection(scope,id,0,formFor('approve'));
  assert.equal(result.kind,'unconfirmed');
  const reviewHTML=await read();
  assert.match(reviewHTML,/Approved/);
  assert.match(reviewHTML,/couldn’t verify the current official mark/);
  assert.doesNotMatch(reviewHTML,/matches this approval/);
  assert.deepEqual(trace,[['PUT',path+'/'+id+'/decision'],['GET',path+'/capabilities'],['GET',savedPath]]);

  grants=allowedReader;
  actor='synthetic-requester-with-ordinary-attendance-read';
  savedResponse='missing-cache';
  const unavailable=await read();
  assert.match(unavailable,/We couldn’t verify this saved correction. Nothing was resent./);
  assert.match(unavailable,/Check this correction again/);
  assert.doesNotMatch(unavailable,/Approved|matches this approval/);
  assert.deepEqual(trace.slice(3),[['GET',path+'/capabilities'],['GET',savedPath]]);
  for (const code of [401,403,404] as const) {
    savedResponse=code;
    const start=trace.length;
    await assert.rejects(read(),(error:unknown)=>error instanceof FixtureApiError&&error.status===code);
    assert.deepEqual(trace.slice(start),[['GET',path+'/capabilities'],['GET',savedPath]]);
  }
  savedResponse='private';
  const confirmedReads=trace.length;
  assert.match(await read(),/The current official mark matches this approval: Present/);
  officialRevision=3;
  assert.match(await read(),/A later official mark revision was recorded after this correction/);
  assert.deepEqual(trace.slice(confirmedReads),[
    ['GET',path+'/capabilities'],['GET',savedPath],['GET',officialPath],
    ['GET',path+'/capabilities'],['GET',savedPath],['GET',officialPath],
  ]);
});
