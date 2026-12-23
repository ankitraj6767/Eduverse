import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {createHash} from 'node:crypto';
import {createElement} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import type {ReviewedScheduleResult} from '../app/workspace/[schoolId]/timetable/reviewed-placement/actions';
import ts from 'typescript';
const external=createRequire(import.meta.url),id=(n:number)=>'afd248a5-cf00-4df7-a683-'+String(n).padStart(12,'0');
const scope={schoolId:id(1),yearId:id(2),classId:id(3),termId:id(4)},subject=id(5),operation=id(6),actor='synthetic-schedule-manager';
const token='eyJhbGciOiJub25lIn0.'+Buffer.from(JSON.stringify({sub:actor})).toString('base64url')+'.synthetic',key=new Uint8Array(32).fill(3),origin='https://synthetic.test';
const headers={'Cache-Control':'no-store'},member={id:scope.schoolId,displayName:'Synthetic school',permissions:['academics.read','academics.manage']};
const catalogue={year:{id:scope.yearId,label:'Synthetic year',startsOn:'2026-01-01',endsOn:'2026-12-31'},
 cls:{id:scope.classId,yearId:scope.yearId,label:'Synthetic class',section:'A'},
 term:{id:scope.termId,label:'Synthetic term',startsOn:'2026-01-01',endsOn:'2026-06-30'},
 subjects:[{id:subject,code:'TEST',label:'Synthetic subject'}]};
const proposal={subjectId:subject,weekday:2,startsAt:'10:00',endsAt:'11:00',room:'Room A',teacherSubject:null};
const root='/api/v1/schools/'+scope.schoolId+'/academic-years',yearPath=root+'/'+scope.yearId,classPath=yearPath+'/classes/'+scope.classId;
const list=classPath+'/terms/'+scope.termId+'/timetable',rv=list+'/reviewed-placement/review',cf=list+'/reviewed-placement/confirm',rc=list+'/reviewed-placement/receipts/'+operation;
function framed(domain:string,values:(string|null)[]){
 const bytes=values.map(v=>{const data=v===null?Buffer.alloc(0):Buffer.from(v);const n=Buffer.alloc(4);n.writeInt32BE(v===null?-1:data.length);return Buffer.concat([n,data]);});
 const d=Buffer.from(domain),len=Buffer.alloc(4);len.writeInt32BE(d.length);
 return createHash('sha256').update(Buffer.concat([len,d,...bytes])).digest();
}
const ids=[actor,scope.schoolId,scope.yearId,scope.classId,scope.termId,operation];
const fingerprint=framed('eduverse:manual-timetable-review-v1',[...ids,catalogue.term.startsOn,catalogue.term.endsOn,subject,'2','600','660',null,'Room A','room a']).toString('hex');
const hash=framed('eduverse:manual-timetable-period-v1',ids);hash[6]=(hash[6]&15)|128;hash[8]=(hash[8]&63)|128;
const hex=hash.subarray(0,16).toString('hex'),periodId=[hex.slice(0,8),hex.slice(8,12),hex.slice(12,16),hex.slice(16,20),hex.slice(20)].join('-');
const review={...scope,termStartsOn:catalogue.term.startsOn,termEndsOn:catalogue.term.endsOn,subjectId:subject,weekday:2,startsAt:'10:00',endsAt:'11:00',room:'Room A',
 teacherSelected:false,operationId:operation,expectedFingerprint:fingerprint,observation:'NO_RECORDED_CLASH'};
const receipt={...scope,operationId:operation,periodId},period={id:periodId,subjectId:subject,subjectCode:'TEST',subjectLabel:'Synthetic subject',weekday:2,startsAt:'10:00',endsAt:'11:00',room:'Room A'};
class ApiError extends Error{readonly status:number;constructor(status:number){super('API status');this.status=status;}}
function load<T>(path:string,deps:Record<string,unknown>):T{
 const url=new URL(path,import.meta.url),out=ts.transpileModule(readFileSync(url,'utf8'),{fileName:url.pathname,reportDiagnostics:true,compilerOptions:{
  module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
 assert.deepEqual(out.diagnostics,[]);const mod={exports:{}};
 compileFunction(out.outputText,['require','module','exports'],{filename:url.pathname})((n:string)=>Object.hasOwn(deps,n)?deps[n]:external(n),mod,mod.exports);return mod.exports as T;
}
type Options={reply?:(p:string,method:string)=>Response|undefined;member?:(n:number)=>typeof member[];current?:()=>string;origin?:string};
function fixture(o:Options={}){
 const trace:string[]=[],posts:{p:string;raw:unknown}[]=[];let reads=0;
 const auth={key:()=>key,sessionToken:async()=>o.current?.()??token,appOrigin:()=>origin};
 const api={ApiError,memberships:async(t:string,opts:unknown)=>{assert.equal(t,token);assert.deepEqual(opts,{requireCompleteResponse:true});trace.push('membership');return o.member?.(++reads)??[member];},
 response:async(p:string,t:string,raw?:unknown,method='GET')=>{
  assert.equal(t,token);trace.push(p);
  if(method==='POST'){assert.ok(p===rv||p===cf);posts.push({p,raw});}else{assert.equal(method,'GET');assert.equal(raw,undefined);}
  const override=o.reply?.(p,method);if(override)return override;
  if(p===rv){assert.deepEqual(raw,proposal);return Response.json(review,{headers});}
  if(p===cf){assert.deepEqual(raw,{...proposal,operationId:operation,expectedFingerprint:fingerprint});return Response.json(receipt,{status:201,headers});}
  if(p===rc)return Response.json(receipt,{headers});if(p===list)return Response.json([period],{headers});
  const choices:Record<string,unknown>={[root]:[catalogue.year],[yearPath+'/classes']:[catalogue.cls],[classPath+'/timetable-terms']:[catalogue.term],[yearPath+'/subjects']:catalogue.subjects};
  assert.ok(Object.hasOwn(choices,p));return Response.json(choices[p],{headers});
 }};
 const contracts=load<typeof import('../lib/curriculum-contracts')>('../lib/curriculum-contracts.ts',{});
 const preview=load<typeof import('../lib/manual-timetable-placement-preview')>('../lib/manual-timetable-placement-preview.ts',{
  'server-only':{},'./api':api,'./auth':auth,'./curriculum-contracts':contracts});
 const helper=load<typeof import('../lib/reviewed-manual-schedule')>('../lib/reviewed-manual-schedule.ts',{
  'server-only':{},'./api':api,'./auth':auth,'./curriculum-contracts':contracts,'./manual-timetable-placement-preview':preview});
 const action=load<typeof import('../app/workspace/[schoolId]/timetable/reviewed-placement/actions')>('../app/workspace/[schoolId]/timetable/reviewed-placement/actions.ts',{
  'next/headers':{headers:async()=>new Headers({origin:o.origin??origin})},'../../../../../lib/auth':auth,
  '../../../../../lib/manual-timetable-placement-preview':preview,'../../../../../lib/reviewed-manual-schedule':helper});
 const initial=()=>helper.sealInitialSchedule(key,token,scope,catalogue);
 return {trace,posts,helper,initial,review:async(f=form())=>action.reviewSchedule(scope,await initial(),f),
  confirm:(ticket:string,f=confirmed())=>action.confirmSchedule(scope,ticket,f),check:(ticket:string)=>action.checkSchedule(scope,ticket)};
}
function form(extra:Record<string,string>={}){
 const f=new FormData();for(const [k,v] of Object.entries({subjectId:subject,weekday:'2',startsAt:'10:00',endsAt:'11:00',room:' Room A ',confirmed:'yes',...extra}))f.set(k,v);return f;
}
function confirmed(){const f=new FormData();f.set('confirmed','yes');return f;}
async function reviewed(f:ReturnType<typeof fixture>){const result=await f.review();assert.equal(result.kind,'reviewed');if(result.kind!=='reviewed')throw Error('review fixture');return result.ticket;}
test('exact read-only review, independent framed fingerprint, one deliberate confirmed creation and GET-only matching operation and period',async()=>{
 const f=fixture(),initial=await f.initial();assert.equal(f.trace.length,0);
 assert.equal(f.helper.schedulingFingerprint(actor,scope,review as Parameters<typeof f.helper.schedulingFingerprint>[2]),fingerprint);
 assert.equal(f.helper.schedulingPeriodId(actor,scope,operation),periodId);
 assert.equal(await f.helper.openReviewedSchedule(key,token,{...scope,yearId:id(8)},initial),null);
 const ticket=await reviewed(f);assert.deepEqual(f.posts.map(x=>x.p),[rv]);assert.ok(!ticket.includes(subject));
 assert.deepEqual(await f.confirm(ticket,new FormData()),{kind:'unconfirmed'});assert.deepEqual(f.posts.map(x=>x.p),[rv]);
 assert.deepEqual(await f.confirm(ticket),{kind:'recorded'});assert.deepEqual(f.posts.map(x=>x.p),[rv,cf]);
 assert.ok(f.trace.indexOf(cf)>=0&&f.trace.indexOf(cf)<f.trace.indexOf(rc)&&f.trace.indexOf(rc)<f.trace.indexOf(list));
 assert.deepEqual(await f.check(ticket),{kind:'recorded'});assert.deepEqual(f.posts.map(x=>x.p),[rv,cf]);
});
test('explicit known fields, current manager, strict normalized reviewed scope and hash before confirmation',async()=>{
 for(const bad of [form({teacherSubject:'synthetic-teacher'}),form({weekday:'2\n'}),form({subjectId:subject.toUpperCase()}),form({confirmed:'no'}),form({room:'broken\uFFFD'})]){
  const f=fixture();assert.deepEqual(await f.review(bad),{kind:'unavailable'});assert.deepEqual(f.trace,[]);
 }
 const wrong=fixture({origin:'https://other.test'});assert.deepEqual(await wrong.review(),{kind:'unavailable'});assert.deepEqual(wrong.trace,[]);
 const denied=fixture({member:()=>[{...member,permissions:['academics.read']}]});assert.deepEqual(await denied.review(),{kind:'unavailable'});assert.deepEqual(denied.posts,[]);
 for(const body of [{...review,room:'Other room'},{...review,teacherSelected:true},{...review,expectedFingerprint:'0'.repeat(64)},{...review,classId:id(9)},{...review,termEndsOn:'2026-12-30'}]){
  const f=fixture({reply:p=>p===rv?Response.json(body,{headers}):undefined});assert.deepEqual(await f.review(),{kind:'unavailable'});assert.deepEqual(f.posts.map(x=>x.p),[rv]);
 }
 const clash=fixture({reply:p=>p===rv?Response.json({...review,observation:'CLASH'},{headers}):undefined});
 const ticket=await reviewed(clash);assert.deepEqual(await clash.confirm(ticket),{kind:'unconfirmed'});assert.deepEqual(clash.posts.map(x=>x.p),[rv]);
});
test('invalid receipt, capped absent or duplicate row, wrong recorded fields, and late manager loss never cause another write or positive observation',async()=>{
 for(const reply of [
  (p:string)=>p===cf?Response.json({...receipt,periodId:id(9)},{status:201,headers}):undefined,
  (p:string)=>p===rc?Response.json({...receipt,operationId:id(9)},{headers}):undefined,
  (p:string)=>p===list?Response.json([],{headers}):undefined,
  (p:string)=>p===list?Response.json([period,period],{headers}):undefined,
  (p:string)=>p===list?Response.json([{...period,room:'Other'}],{headers}):undefined,
  (p:string)=>p===list?Response.json([period]):undefined,
 ]){
  const f=fixture({reply}),ticket=await reviewed(f);assert.deepEqual(await f.confirm(ticket),{kind:'unconfirmed'});assert.deepEqual(f.posts.map(x=>x.p),[rv,cf]);
  await f.check(ticket);assert.deepEqual(f.posts.map(x=>x.p),[rv,cf]);
 }
 let current=token;const rotated=fixture({current:()=>current,reply:p=>{if(p===cf)current='rotated';return undefined;}});
 const ticket=await reviewed(rotated);assert.deepEqual(await rotated.confirm(ticket),{kind:'unconfirmed'});assert.deepEqual(rotated.posts.map(x=>x.p),[rv,cf]);
 assert.ok(!rotated.trace.includes(rc));
});

type Local={epoch:number;result:ReviewedScheduleResult};
type Callback=(previous:Local,f:FormData)=>Promise<Local>;
function deferredSchedule(confirmAction:()=>Promise<ReviewedScheduleResult>,bind=true){
 const p='../app/workspace/[schoolId]/timetable/reviewed-placement/form.tsx',url=new URL(p,import.meta.url);
 const compiled=ts.transpileModule(readFileSync(url,'utf8'),{fileName:url.pathname,reportDiagnostics:true,compilerOptions:{
  module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
 assert.deepEqual(compiled.diagnostics,[]);
 const mod={exports:{}},callbacks:Callback[]=[],submits:((e:{preventDefault:()=>void})=>void)[]=[];
 const win=new EventTarget(),doc=Object.assign(new EventTarget(),{visibilityState:'visible'}),region={hidden:false,inert:false};
 let refs=0,states=0,confirmCalls=0,reviewCalls=0,checkCalls=0;
 const runtime=external('react/jsx-runtime') as typeof import('react/jsx-runtime');
 const capture=(make:typeof runtime.jsx)=>((...args:Parameters<typeof runtime.jsx>)=>{
  const [type,props]=args;
  if(type==='form'&&props&&typeof props==='object'&&'aria-label' in props&&props['aria-label']==='Confirm reviewed schedule'&&'onSubmit' in props&&typeof props.onSubmit==='function')
   submits.push(props.onSubmit as typeof submits[number]);
  return make(...args);
 });
 const previous:Local={epoch:0,result:{kind:'reviewed',ticket:'synthetic-sealed-review',observation:'NO_RECORDED_CLASH',subject:'TEST · Synthetic subject',weekday:2,startsAt:'10:00',endsAt:'11:00',room:'Room A'}};
 const react={...external('react'),useSyncExternalStore:()=>true,useRef:(v:unknown)=>{const n=refs++;return {current:n===5?region:n===6?{reset:()=>{}}:v};},
  useState:()=>[[false,true,0,false,null][states++],()=>{}],useEffect:(effect:()=>unknown)=>{if(bind)effect();},
  useActionState:(callback:Callback)=>{callbacks.push(callback);return [previous,()=>{},false];}};
 const curriculum=load<typeof import('../lib/curriculum-contracts')>('../lib/curriculum-contracts.ts',{});
 const deps:Record<string,unknown>={react,'react/jsx-runtime':{...runtime,jsx:capture(runtime.jsx),jsxs:capture(runtime.jsxs)},
  '../../../../../lib/curriculum-contracts':curriculum,'./actions':{
   reviewSchedule:async()=>{reviewCalls++;return {kind:'unavailable'};},checkSchedule:async()=>{checkCalls++;return {kind:'unconfirmed'};},
   confirmSchedule:async(_scope:unknown,ticket:string,f:FormData)=>{assert.equal(ticket,'synthetic-sealed-review');assert.equal(f.get('confirmed'),'yes');confirmCalls++;return confirmAction();}}};
 compileFunction(compiled.outputText,['require','module','exports','window','document'],{filename:url.pathname})((n:string)=>Object.hasOwn(deps,n)?deps[n]:external(n),mod,mod.exports,win,doc);
 const {ReviewedScheduleForm}=mod.exports as typeof import('../app/workspace/[schoolId]/timetable/reviewed-placement/form');
 const html=renderToStaticMarkup(createElement(ReviewedScheduleForm,{scope,ticket:'synthetic-initial',catalogue}));
 assert.match(html,/Reviewed proposal/);assert.match(html,/No assigned teacher/);assert.match(html,/Confirm scheduling precisely this reviewed period once/);
 return {win,doc,region,counts:()=>[reviewCalls,confirmCalls,checkCalls],callback:()=>callbacks[0](previous,confirmed()),
  submit(){let prevented=false;submits[0]({preventDefault:()=>{prevented=true;}});return !prevented;}};
}
test('actual client accepts confirmation once, fences deferred callback and conceals stale result on hide or pagehide',async()=>{
 const no=deferredSchedule(async()=>({kind:'recorded'}),false);assert.equal(no.submit(),false);assert.deepEqual(no.counts(),[0,0,0]);
 for(const mode of ['hidden','pagehide']){
  const f=deferredSchedule(async()=>({kind:'recorded'}));assert.equal(f.submit(),true);assert.equal(f.submit(),false);
  if(mode==='hidden'){f.doc.visibilityState='hidden';f.doc.dispatchEvent(new Event('visibilitychange'));f.doc.visibilityState='visible';}
  else f.win.dispatchEvent(new Event('pagehide'));
  assert.equal(f.region.hidden,true);assert.equal(f.region.inert,true);
  assert.equal((await f.callback()).result.kind,'idle');assert.deepEqual(f.counts(),[0,0,0]);assert.equal(f.submit(),false);
 }
 let resolve:(v:ReviewedScheduleResult)=>void=()=>{throw Error('not sent');};
 const pending=deferredSchedule(()=>new Promise(r=>{resolve=r;}));assert.equal(pending.submit(),true);const callback=pending.callback();
 assert.deepEqual(pending.counts(),[0,1,0]);assert.equal(pending.submit(),false);
 pending.region.hidden=false;pending.region.inert=false;pending.win.dispatchEvent(new Event('pagehide'));
 assert.equal(pending.region.hidden,true);assert.equal(pending.region.inert,true);
 resolve({kind:'recorded'});assert.equal((await callback).result.kind,'idle');assert.deepEqual(pending.counts(),[0,1,0]);assert.equal(pending.submit(),false);
});

test('same sealed confirmation concurrent or repeat in this process claims one native POST; recovery remains GET-only after unknown',async()=>{
 const f=fixture(),ticket=await reviewed(f);
 const results=await Promise.all([f.confirm(ticket),f.confirm(ticket)]);
 assert.deepEqual(results.map(r=>r.kind).sort(),['recorded','unconfirmed']);
 assert.deepEqual(f.posts.map(v=>v.p),[rv,cf]);
 assert.deepEqual(await f.confirm(ticket),{kind:'unconfirmed'});
 assert.deepEqual(await f.check(ticket),{kind:'recorded'});
 assert.deepEqual(f.posts.map(v=>v.p),[rv,cf]);
 const uncertain=fixture({reply:p=>p===cf?new Response(null,{status:503}):undefined}),held=await reviewed(uncertain);
 assert.deepEqual(await uncertain.confirm(held),{kind:'unconfirmed'});
 assert.deepEqual(await uncertain.confirm(held),{kind:'unconfirmed'});
 assert.deepEqual(uncertain.posts.map(v=>v.p),[rv,cf]);
 assert.deepEqual(await uncertain.check(held),{kind:'recorded'});
 assert.deepEqual(uncertain.posts.map(v=>v.p),[rv,cf]);
});
