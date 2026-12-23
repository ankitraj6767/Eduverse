import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {createHash} from 'node:crypto';
import {createElement,Fragment,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import type {ReviewedHomeworkResult} from '../app/workspace/[schoolId]/homework/reviewed-creation/actions';
const external=createRequire(import.meta.url),id=(n:number)=>'afd248a5-cf00-4df7-a683-'+String(n).padStart(12,'0');
const scope={schoolId:id(1),yearId:id(2),classId:id(3)},termId=id(4),subject=id(5),operation=id(6),actor='synthetic-homework-manager';
const token='eyJhbGciOiJub25lIn0.'+Buffer.from(JSON.stringify({sub:actor})).toString('base64url')+'.synthetic',key=new Uint8Array(32).fill(3),origin='https://synthetic.test';
const headers={'Cache-Control':'no-store'},member={id:scope.schoolId,displayName:'Synthetic school',permissions:['academics.assignments.manage']};
const catalogue={canManage:true,terms:[{id:termId,label:'Synthetic term',startsOn:'2026-01-01',endsOn:'2026-06-30'}],subjects:[{id:subject,code:'TEST',label:'Synthetic subject'}]};
const assignment={yearId:scope.yearId,classId:scope.classId,label:'Synthetic class',section:'A',yearLabel:'Synthetic year'};
const input={termId,subjectId:subject,title:'Synthetic title',instructions:'Synthetic plain text\nSecond line',dueOn:'2026-03-03'};
const root='/api/v1/schools/'+scope.schoolId+'/academic-years/'+scope.yearId+'/classes/'+scope.classId+'/homework/reviewed-creation',rv=root+'/review',cf=root+'/confirm',rc=root+'/receipts/'+operation;
function framed(domain:string,values:string[]){
 return createHash('sha256').update(Buffer.concat([domain,...values].map(v=>{const data=Buffer.from(v),n=Buffer.alloc(4);n.writeInt32BE(data.length);return Buffer.concat([n,data]);}))).digest();
}
const ids=[actor,scope.schoolId,scope.yearId,scope.classId,operation],fp=framed('eduverse:homework-creation-intent-v1',[...ids,termId,subject,input.dueOn,input.title,input.instructions]).toString('hex');
const bytes=framed('eduverse:homework-creation-row-v1',ids);bytes[6]=(bytes[6]&15)|128;bytes[8]=(bytes[8]&63)|128;
const hex=bytes.subarray(0,16).toString('hex'),homeworkId=[hex.slice(0,8),hex.slice(8,12),hex.slice(12,16),hex.slice(16,20),hex.slice(20)].join('-');
const review={...scope,...input,termStartsOn:'2026-01-01',termEndsOn:'2026-06-30',operationId:operation,expectedFingerprint:fp};
const receipt={...scope,operationId:operation,homeworkId,intentFingerprint:fp};
class ApiError extends Error{readonly status:number;constructor(status:number){super('API status');this.status=status;}}
function load<T>(path:string,deps:Record<string,unknown>):T{
 const url=new URL(path,import.meta.url),out=ts.transpileModule(readFileSync(url,'utf8'),{fileName:url.pathname,reportDiagnostics:true,compilerOptions:{
  module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
 assert.deepEqual(out.diagnostics,[]);const mod={exports:{}};
 compileFunction(out.outputText,['require','module','exports'],{filename:url.pathname})((n:string)=>Object.hasOwn(deps,n)?deps[n]:external(n),mod,mod.exports);return mod.exports as T;
}
type Options={reply?:(p:string,method:string)=>Response|undefined;member?:(n:number)=>typeof member[];catalogue?:(n:number)=>typeof catalogue;current?:()=>string;origin?:string};
function fixture(o:Options={}){
 const trace:string[]=[],posts:{p:string;raw:unknown}[]=[];let reads=0,optionsReads=0;
 const auth={key:()=>key,sessionToken:async()=>o.current?.()??token,appOrigin:()=>origin};
 const api={ApiError,memberships:async(t:string,opts:unknown)=>{assert.equal(t,token);assert.deepEqual(opts,{requireCompleteResponse:true});trace.push('membership');return o.member?.(++reads)??[member];},
 response:async(p:string,t:string,raw?:unknown,method='GET')=>{
  assert.equal(t,token);trace.push(p);
  if(method==='POST'){assert.ok(p===rv||p===cf);posts.push({p,raw});}else{assert.equal(method,'GET');assert.equal(raw,undefined);}
  const override=o.reply?.(p,method);if(override)return override;
  if(p===rv){assert.deepEqual(raw,input);return Response.json(review,{headers});}
  if(p===cf){assert.deepEqual(raw,{...input,operationId:operation,expectedFingerprint:fp});return Response.json(receipt,{status:201,headers});}
  assert.equal(p,rc);return Response.json(receipt,{headers});
 }};
 const catalogueApi={homeworkOptions:async(t:string,s:unknown,opts:unknown)=>{assert.equal(t,token);assert.deepEqual(s,scope);assert.deepEqual(opts,{complete:true});trace.push('options');return o.catalogue?.(++optionsReads)??catalogue;}};
 const assignmentApi={assignedClasses:async(t:string,s:string,opts:unknown)=>{assert.equal(t,token);assert.equal(s,scope.schoolId);assert.deepEqual(opts,{requireCompleteResponse:true});trace.push('assignment');return [assignment];}};
 const curriculum=load<typeof import('../lib/curriculum-contracts')>('../lib/curriculum-contracts.ts',{});
 const contracts=load<typeof import('../lib/homework-contracts')>('../lib/homework-contracts.ts',{'./curriculum-contracts.ts':curriculum});
 const helper=load<typeof import('../lib/reviewed-homework-creation')>('../lib/reviewed-homework-creation.ts',{
  'server-only':{},'./api':api,'./auth':auth,'./homework-api':catalogueApi,'./homework-contracts':contracts,'./assigned-class-api':assignmentApi});
 const action=load<typeof import('../app/workspace/[schoolId]/homework/reviewed-creation/actions')>('../app/workspace/[schoolId]/homework/reviewed-creation/actions.ts',{
  'next/headers':{headers:async()=>new Headers({origin:o.origin??origin})},'../../../../../lib/auth':auth,
  '../../../../../lib/homework-contracts':contracts,'../../../../../lib/reviewed-homework-creation':helper});
 const page=load<typeof import('../app/workspace/[schoolId]/homework/reviewed-creation/page')>('../app/workspace/[schoolId]/homework/reviewed-creation/page.tsx',{
  'next/navigation':{notFound:()=>{throw Error('not found');},redirect:()=>{throw Error('redirect');}},
  '../../../../../lib/auth':auth,'../../../../../lib/homework-contracts':contracts,'../../../../../lib/reviewed-homework-creation':helper,
  '../frame':{HomeworkFrame:({beforeMain,children}:{beforeMain:ReactNode;children:ReactNode})=>createElement(Fragment,null,beforeMain,children)},
  '../../my-report-cards/print-controls':{RetainedReportGuard:()=> 'retained fixture'},'./form':{ReviewedHomeworkCreationForm:()=> 'explicit homework review fixture'}});
 const initial=()=>helper.sealInitialHomeworkCreation(key,token,scope,catalogue);
 return {trace,posts,helper,initial,review:async(f=form())=>action.reviewHomework(scope,await initial(),f),
  confirm:(ticket:string,f=confirmed())=>action.confirmHomework(scope,ticket,f),check:(ticket:string)=>action.checkHomework(scope,ticket),
  render:async(q:Record<string,string|string[]|undefined>={year:scope.yearId,class:scope.classId})=>renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:scope.schoolId}),searchParams:Promise.resolve(q)}))};
}
function form(extra:Record<string,string>={}){
 const f=new FormData();for(const [k,v] of Object.entries({...input,title:' Synthetic title ',instructions:'Synthetic plain text\nSecond line ',confirmed:'yes',...extra}))f.set(k,v);return f;
}
function confirmed(){const f=new FormData();f.set('confirmed','yes');return f;}
async function reviewed(f:ReturnType<typeof fixture>){const result=await f.review();assert.equal(result.kind,'reviewed');if(result.kind!=='reviewed')throw Error('review fixture');return result.ticket;}
test('explicit existing assigned manager exact class, read-only reviewed intention, one native confirmation and immutable GET receipt',async()=>{
 const page=fixture(),html=await page.render();assert.match(html,/Synthetic class · Section A · Synthetic year/);assert.match(html,/retained fixture/);assert.match(html,/explicit homework review fixture/);assert.equal(page.posts.length,0);
 const invalid=fixture();await assert.rejects(invalid.render({year:scope.yearId,class:scope.classId,title:'unexpected'}),/not found/);assert.equal(invalid.trace.length,0);
 const f=fixture(),initial=await f.initial();assert.equal(f.trace.length,0);
 assert.equal(f.helper.homeworkCreationFingerprint(actor,scope,operation,input),fp);
 assert.equal(f.helper.homeworkCreationId(actor,scope,operation),homeworkId);
 assert.equal(await f.helper.openHomeworkCreation(key,token,{...scope,classId:id(9)},initial),null);
 const ticket=await reviewed(f);assert.deepEqual(f.posts.map(x=>x.p),[rv]);assert.ok(!ticket.includes(input.title)&&!ticket.includes(input.instructions));
 assert.deepEqual(await f.confirm(ticket,new FormData()),{kind:'unconfirmed'});assert.deepEqual(f.posts.map(x=>x.p),[rv]);
 assert.deepEqual(await f.confirm(ticket),{kind:'recorded'});assert.deepEqual(f.posts.map(x=>x.p),[rv,cf]);
 assert.ok(f.trace.indexOf(cf)>=0&&f.trace.indexOf(cf)<f.trace.indexOf(rc));
 assert.deepEqual(await f.check(ticket),{kind:'recorded'});assert.deepEqual(f.posts.map(x=>x.p),[rv,cf]);
});
test('malformed input, current manager, inconsistent exact normalized review and wrong fingerprint fail closed',async()=>{
 for(const bad of [form({subjectId:subject.toUpperCase()}),form({title:'broken\uFFFD'}),form({confirmed:'no'}),form({dueOn:'2026-03-03\n'})]){
  const f=fixture();assert.deepEqual(await f.review(bad),{kind:'unavailable'});assert.equal(f.trace.length,0);
 }
 const wrong=fixture({origin:'https://other.test'});assert.deepEqual(await wrong.review(),{kind:'unavailable'});assert.equal(wrong.trace.length,0);
 const no=fixture({member:()=>[{...member,permissions:['academics.assignments.read']}]});assert.deepEqual(await no.review(),{kind:'unavailable'});assert.equal(no.posts.length,0);
 for(const body of [{...review,instructions:'different'},{...review,termEndsOn:'2026-06-29'},{...review,expectedFingerprint:'0'.repeat(64)},{...review,classId:id(9)},{...review,title:'Synthetic title',student:'private'}]){
  const f=fixture({reply:p=>p===rv?Response.json(body,{headers}):undefined});assert.deepEqual(await f.review(),{kind:'unavailable'});assert.deepEqual(f.posts.map(x=>x.p),[rv]);
 }
});
test('one process claim, unknown or malformed receipt, and late current loss never cause another write; native GET recovery only',async()=>{
 const f=fixture(),ticket=await reviewed(f);const results=await Promise.all([f.confirm(ticket),f.confirm(ticket)]);
 assert.deepEqual(results.map(r=>r.kind).sort(),['recorded','unconfirmed']);assert.deepEqual(f.posts.map(x=>x.p),[rv,cf]);
 assert.deepEqual(await f.check(ticket),{kind:'recorded'});assert.deepEqual(f.posts.map(x=>x.p),[rv,cf]);
 for(const reply of [
  (p:string)=>p===cf?Response.json({...receipt,homeworkId:id(9)},{status:201,headers}):undefined,
  (p:string)=>p===rc?Response.json({...receipt,intentFingerprint:'0'.repeat(64)},{headers}):undefined,
  (p:string)=>p===rc?Response.json({...receipt,published:false},{headers}):undefined,
  (p:string)=>p===cf?new Response(null,{status:503}):undefined,
 ]){
  const bad=fixture({reply}),held=await reviewed(bad);assert.deepEqual(await bad.confirm(held),{kind:'unconfirmed'});assert.deepEqual(await bad.confirm(held),{kind:'unconfirmed'});
  await bad.check(held);assert.deepEqual(bad.posts.map(x=>x.p),[rv,cf]);
 }
 let current=token;const late=fixture({current:()=>current,reply:p=>{if(p===cf)current='rotated';return undefined;}});
 const held=await reviewed(late);assert.deepEqual(await late.confirm(held),{kind:'unconfirmed'});assert.deepEqual(late.posts.map(x=>x.p),[rv,cf]);assert.ok(!late.trace.includes(rc));
});
type Local={epoch:number;result:ReviewedHomeworkResult};
type Callback=(previous:Local,f:FormData)=>Promise<Local>;
function deferredHomework(confirmAction:()=>Promise<ReviewedHomeworkResult>,bind=true){
 const p='../app/workspace/[schoolId]/homework/reviewed-creation/form.tsx',url=new URL(p,import.meta.url);
 const compiled=ts.transpileModule(readFileSync(url,'utf8'),{fileName:url.pathname,reportDiagnostics:true,compilerOptions:{
  module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
 assert.deepEqual(compiled.diagnostics,[]);
 const mod={exports:{}},callbacks:Callback[]=[],submits:((e:{preventDefault:()=>void})=>void)[]=[];
 const win=new EventTarget(),doc=Object.assign(new EventTarget(),{visibilityState:'visible'}),region={hidden:false,inert:false};
 let refs=0,states=0,confirmCalls=0,reviewCalls=0,checkCalls=0;
 const runtime=external('react/jsx-runtime') as typeof import('react/jsx-runtime');
 const capture=(make:typeof runtime.jsx)=>((...args:Parameters<typeof runtime.jsx>)=>{
  const [type,props]=args;
  if(type==='form'&&props&&typeof props==='object'&&'aria-label' in props&&props['aria-label']==='Confirm reviewed homework creation'&&'onSubmit' in props&&typeof props.onSubmit==='function')
   submits.push(props.onSubmit as typeof submits[number]);
  return make(...args);
 });
 const previous:Local={epoch:0,result:{kind:'reviewed',ticket:'synthetic-sealed-review',term:'Synthetic term',subject:'TEST · Synthetic subject',title:'Synthetic title',instructions:'Synthetic plain text',dueOn:'2026-03-03'}};
 const react={...external('react'),useSyncExternalStore:()=>true,useRef:(v:unknown)=>{const n=refs++;return {current:n===5?region:n===6?{reset:()=>{}}:v};},
  useState:()=>[[false,true,0,false,null][states++],()=>{}],useEffect:(effect:()=>unknown)=>{if(bind)effect();},
  useActionState:(callback:Callback)=>{callbacks.push(callback);return [previous,()=>{},false];}};
 const deps:Record<string,unknown>={react,'react/jsx-runtime':{...runtime,jsx:capture(runtime.jsx),jsxs:capture(runtime.jsxs)},
  './actions':{
   reviewHomework:async()=>{reviewCalls++;return {kind:'unavailable'};},checkHomework:async()=>{checkCalls++;return {kind:'unconfirmed'};},
   confirmHomework:async(_scope:unknown,ticket:string,f:FormData)=>{assert.equal(ticket,'synthetic-sealed-review');assert.equal(f.get('confirmed'),'yes');confirmCalls++;return confirmAction();}}};
 compileFunction(compiled.outputText,['require','module','exports','window','document'],{filename:url.pathname})((n:string)=>Object.hasOwn(deps,n)?deps[n]:external(n),mod,mod.exports,win,doc);
 const {ReviewedHomeworkCreationForm}=mod.exports as typeof import('../app/workspace/[schoolId]/homework/reviewed-creation/form');
 const html=renderToStaticMarkup(createElement(ReviewedHomeworkCreationForm,{scope,ticket:'synthetic-initial',catalogue}));
 assert.match(html,/Reviewed draft/);assert.match(html,/Synthetic plain text/);assert.match(html,/Confirm creating precisely this reviewed homework draft once/);
 return {win,doc,region,counts:()=>[reviewCalls,confirmCalls,checkCalls],callback:()=>callbacks[0](previous,confirmed()),
  submit(){let prevented=false;submits[0]({preventDefault:()=>{prevented=true;}});return !prevented;}};
}
test('actual client accepts confirmation once, fences deferred callback and conceals stale result on hide or pagehide',async()=>{
 const no=deferredHomework(async()=>({kind:'recorded'}),false);assert.equal(no.submit(),false);assert.deepEqual(no.counts(),[0,0,0]);
 for(const mode of ['hidden','pagehide']){
  const f=deferredHomework(async()=>({kind:'recorded'}));assert.equal(f.submit(),true);assert.equal(f.submit(),false);
  if(mode==='hidden'){f.doc.visibilityState='hidden';f.doc.dispatchEvent(new Event('visibilitychange'));f.doc.visibilityState='visible';}
  else f.win.dispatchEvent(new Event('pagehide'));
  assert.equal(f.region.hidden,true);assert.equal(f.region.inert,true);
  assert.equal((await f.callback()).result.kind,'idle');assert.deepEqual(f.counts(),[0,0,0]);assert.equal(f.submit(),false);
 }
 let resolve:(v:ReviewedHomeworkResult)=>void=()=>{throw Error('not sent');};
 const pending=deferredHomework(()=>new Promise(r=>{resolve=r;}));assert.equal(pending.submit(),true);const callback=pending.callback();
 assert.deepEqual(pending.counts(),[0,1,0]);assert.equal(pending.submit(),false);
 pending.region.hidden=false;pending.region.inert=false;pending.win.dispatchEvent(new Event('pagehide'));
 assert.equal(pending.region.hidden,true);assert.equal(pending.region.inert,true);
 resolve({kind:'recorded'});assert.equal((await callback).result.kind,'idle');assert.deepEqual(pending.counts(),[0,1,0]);assert.equal(pending.submit(),false);
});


test('late class manager/options loss after exact label and late native review catalogue drift fail closed',async()=>{
 const lost=fixture({catalogue:n=>n===1?catalogue:{...catalogue,canManage:false}});
 await assert.rejects(lost.render(),/not found/);assert.ok(lost.trace.includes('assignment'));assert.equal(lost.posts.length,0);
 const relabel=fixture({catalogue:n=>n===1?catalogue:{...catalogue,subjects:[{...catalogue.subjects[0],label:'Changed subject'}]}});
 await assert.rejects(relabel.render(),/not found/);assert.equal(relabel.posts.length,0);
 for(const changed of [
  {...catalogue,terms:[{...catalogue.terms[0],endsOn:'2026-06-29'}]},
  {...catalogue,terms:[{...catalogue.terms[0],label:'Changed term'}]},
  {...catalogue,subjects:[{...catalogue.subjects[0],label:'Changed subject'}]},
 ]){
  const result=fixture({catalogue:n=>n===1?catalogue:changed});
  assert.deepEqual(await result.review(),{kind:'unavailable'});assert.deepEqual(result.posts.map(v=>v.p),[rv]);
 }
});
