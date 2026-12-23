import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {renderToStaticMarkup} from 'react-dom/server';
import {createElement,Fragment,type ReactNode} from 'react';
import ts from 'typescript';
const external=createRequire(import.meta.url),id=(n:number)=>'afd248a5-cf00-4df7-a683-'+String(n).padStart(12,'0');
const scope={schoolId:id(1),yearId:id(2),classId:id(3),termId:id(4)},subject=id(5),token='synthetic-token',key=new Uint8Array(32).fill(2),origin='https://synthetic.test';
const year={id:scope.yearId,label:'Synthetic year',startsOn:'2026-01-01',endsOn:'2026-12-31'},term={...year,id:scope.termId,label:'Synthetic term'};
const catalogue={year,term,cls:{id:scope.classId,yearId:scope.yearId,label:'Synthetic class',section:'A'},subjects:[{id:subject,code:'TEST',label:'Synthetic subject'}]};
const base='/api/v1/schools/'+scope.schoolId+'/academic-years',yp=base+'/'+scope.yearId,cp=yp+'/classes/'+scope.classId;
const endpoint=cp+'/terms/'+scope.termId+'/timetable/placement-preview',headers={'Cache-Control':'no-store'};
const answer={...scope,observation:'NO_RECORDED_CLASH'},member={id:scope.schoolId,displayName:'Synthetic school',permissions:['academics.read','academics.manage']};
class ApiError extends Error{readonly status:number;constructor(status:number){super('API status');this.status=status;}}
function load<T>(path:string,deps:Record<string,unknown>):T{
 const url=new URL(path,import.meta.url),script=ts.transpileModule(readFileSync(url,'utf8'),{fileName:url.pathname,reportDiagnostics:true,compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true,ignoreDeprecations:'6.0'}});
 assert.deepEqual(script.diagnostics,[]);const mod={exports:{}};
 compileFunction(script.outputText,['require','module','exports'],{filename:url.pathname})((name:string)=>Object.hasOwn(deps,name)?deps[name]:external(name),mod,mod.exports);return mod.exports as T;
}
type Options={reply?:()=>Response;member?:(n:number)=>typeof member[];current?:()=>string;origin?:string;catalogue?:(p:string)=>Response|undefined};
function fixture(opts:Options={}){
 const trace:string[]=[],posts:unknown[]=[];let reads=0;
 const auth={key:()=>key,sessionToken:async()=>opts.current?.()??token,appOrigin:()=>origin};
 const api={ApiError,memberships:async(t:string,options:unknown)=>{assert.equal(t,token);assert.deepEqual(options,{requireCompleteResponse:true});trace.push('membership');return opts.member?.(++reads)??[member];},
  response:async(p:string,t:string,body?:unknown,method='GET')=>{
   assert.equal(t,token);trace.push(p);
   if(p===endpoint){assert.equal(method,'POST');posts.push(body);return opts.reply?.()??Response.json(answer,{headers});}
   assert.equal(method,'GET');assert.equal(body,undefined);
   const override=opts.catalogue?.(p);if(override)return override;
   const choices:Record<string,unknown>={[base]:[year],[yp+'/classes']:[catalogue.cls],[cp+'/timetable-terms']:[term],[yp+'/subjects']:catalogue.subjects};
   assert.ok(Object.hasOwn(choices,p));return Response.json(choices[p],{headers});
  }};
 const curriculum=load<typeof import('../lib/curriculum-contracts')>('../lib/curriculum-contracts.ts',{});
 const helper=load<typeof import('../lib/manual-timetable-placement-preview')>('../lib/manual-timetable-placement-preview.ts',{
  'server-only':{},'./api':api,'./auth':auth,'./curriculum-contracts':curriculum});
 const action=load<typeof import('../app/workspace/[schoolId]/timetable/placement-preview/actions')>('../app/workspace/[schoolId]/timetable/placement-preview/actions.ts',{
  'next/headers':{headers:async()=>new Headers({origin:opts.origin??origin})},
  '../../../../../lib/auth':auth,'../../../../../lib/manual-timetable-placement-preview':helper});
 const page=load<typeof import('../app/workspace/[schoolId]/timetable/placement-preview/page')>('../app/workspace/[schoolId]/timetable/placement-preview/page.tsx',{
  'next/navigation':{notFound:()=>{throw Error('not found');},redirect:()=>{throw Error('redirect');}},
  '../../../../../lib/auth':auth,'../../../../../lib/manual-timetable-placement-preview':helper,
  '../../homework/frame':{HomeworkFrame:({beforeMain,children}:{beforeMain:ReactNode;children:ReactNode})=>createElement(Fragment,null,beforeMain,children)},
  '../../my-report-cards/print-controls':{RetainedReportGuard:()=> 'retained guard fixture'},
  './form':{PlacementPreviewForm:()=> 'explicit placement form fixture'}});
 const seal=()=>helper.sealPlacementPreview(key,token,scope,catalogue);
 return {helper,trace,posts,seal,submit:async(f=form(),ticket?:string)=>action.checkManualPlacement(scope,ticket??await seal(),f),
  render:async(q:Record<string,string|string[]|undefined>={year:scope.yearId,class:scope.classId,term:scope.termId})=>renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:scope.schoolId}),searchParams:Promise.resolve(q)}))};
}
function form(override:Record<string,string>={}){
 const f=new FormData();
 for(const [k,v] of Object.entries({subjectId:subject,weekday:'2',startsAt:'10:00',endsAt:'11:00',room:' Room A ',teacherSubject:'synthetic-known-teacher',confirmed:'yes',...override}))f.set(k,v);return f;
}
test('explicit exact known catalogue and native read-only POST normalized existing scheduling fields',async()=>{
 const page=fixture(),html=await page.render();assert.match(html,/explicit placement form fixture/);assert.match(html,/retained guard fixture/);assert.match(html,/does not reserve/);assert.deepEqual(page.posts,[]);
 const invalid=fixture();await assert.rejects(invalid.render({year:scope.yearId,class:scope.classId,term:scope.termId,teacherSubject:'x'}),/not found/);assert.deepEqual(invalid.trace,[]);
 const f=fixture(),ticket=await f.seal();assert.deepEqual(f.trace,[]);
 assert.equal(await f.helper.openPlacementPreview(key,'other',ticket,scope),null);
 assert.equal(await f.helper.openPlacementPreview(key,token,ticket,{...scope,yearId:id(7)}),null);
 assert.deepEqual(await f.submit(form(),ticket),{kind:'NO_RECORDED_CLASH'});
 assert.deepEqual(f.posts,[{subjectId:subject,weekday:2,startsAt:'10:00',endsAt:'11:00',room:'Room A',teacherSubject:'synthetic-known-teacher'}]);
 assert.deepEqual(f.trace,['membership',base,yp+'/classes',cp+'/timetable-terms',yp+'/subjects','membership',endpoint,'membership']);
 const clash=fixture({reply:()=>Response.json({...answer,observation:'CLASH'},{headers})});
 assert.deepEqual(await clash.submit(),{kind:'CLASH'});assert.equal(clash.posts.length,1);
});
test('invalid selection and origin deny without native calls, changed catalogue/current authority deny before proposal',async()=>{
 for(const bad of [form({confirmed:'no'}),form({subjectId:subject.toUpperCase()}),form({weekday:'2\n'}),form({teacherSubject:'broken\uFFFD'}),form({startsAt:'10:00\n'}),form({endsAt:'09:00'})]){
  const f=fixture();assert.deepEqual(await f.submit(bad),{kind:'unavailable'});assert.deepEqual(f.trace,[]);
 }
 const dup=form();dup.append('room','other');const f=fixture();assert.deepEqual(await f.submit(dup),{kind:'unavailable'});assert.deepEqual(f.trace,[]);
 const wrong=fixture({origin:'https://other.test'});assert.deepEqual(await wrong.submit(),{kind:'unavailable'});assert.deepEqual(wrong.trace,[]);
 for(const m of [[{...member,permissions:['academics.manage']}],[member,{...member,id:id(9).toUpperCase()}],[]]){
  const x=fixture({member:()=>m});assert.deepEqual(await x.submit(),{kind:'unavailable'});assert.deepEqual(x.trace,['membership']);
 }
 const changed=fixture({catalogue:p=>p===yp+'/subjects'?Response.json([{...catalogue.subjects[0],label:'Changed'}],{headers}):undefined});
 assert.deepEqual(await changed.submit(),{kind:'unavailable'});assert.deepEqual(changed.posts,[]);
});
test('strict exact result rejects peer, malformed, partial, cache, identity disclosure and late authority; no resend',async()=>{
 for(const reply of [
  ()=>Response.json({...answer,classId:id(9)},{headers}),
  ()=>Response.json({...answer,teacherSubject:'private'},{headers}),
  ()=>Response.json(answer,{status:206,headers}),
  ()=>Response.json(answer),
  ()=>Response.json(answer,{headers:{...headers,Age:'3'}}),
  ()=>Response.json(answer,{headers:{...headers,'Content-Length':'1'}}),
  ()=>new Response(JSON.stringify(answer).replace('"observation":"NO_RECORDED_CLASH"','"observation":"CLASH","observation":"NO_RECORDED_CLASH"'),{headers:{...headers,'Content-Type':'application/json'}}),
 ]){
  const f=fixture({reply});assert.deepEqual(await f.submit(),{kind:'unavailable'});assert.equal(f.posts.length,1);
 }
 const revoked=fixture({member:n=>n<=2?[member]:[]});assert.deepEqual(await revoked.submit(),{kind:'unavailable'});assert.equal(revoked.posts.length,1);
 let current=token;const rotate=fixture({current:()=>current,reply:()=>{current='rotated';return Response.json(answer,{headers});}});
 assert.deepEqual(await rotate.submit(),{kind:'unavailable'});assert.equal(rotate.posts.length,1);
});

type Local={epoch:number;value:{kind:'idle'|'unavailable'|'CLASH'|'NO_RECORDED_CLASH'};proposal?:{subject:string;weekday:string;startsAt:string;endsAt:string;room:string;teacherSupplied:boolean}};
type Callback=(previous:Local,form:FormData)=>Promise<Local>;
function deferredForm(check:()=>Promise<Local['value']>,bind=true,initial?:Local){
 const p='../app/workspace/[schoolId]/timetable/placement-preview/form.tsx',url=new URL(p,import.meta.url);
 const out=ts.transpileModule(readFileSync(url,'utf8'),{fileName:url.pathname,reportDiagnostics:true,compilerOptions:{
  module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
 assert.deepEqual(out.diagnostics,[]);
 const mod={exports:{}},callbacks:Callback[]=[],submits:((e:{preventDefault:()=>void})=>void)[]=[],changes:(()=>void)[]=[];
 const win=new EventTarget(),doc=Object.assign(new EventTarget(),{visibilityState:'visible'}),region={hidden:false,inert:false};
 let refs=0,states=0,calls=0,resets=0;
 const runtime=external('react/jsx-runtime') as typeof import('react/jsx-runtime');
 const capture=(make:typeof runtime.jsx)=>((...args:Parameters<typeof runtime.jsx>)=>{
  const [type,props]=args;
  if(props&&typeof props==='object'){
   if(type==='form'&&'onSubmit' in props&&typeof props.onSubmit==='function')submits.push(props.onSubmit as typeof submits[number]);
   if(type==='input'&&'name' in props&&props.name==='startsAt'&&'onChange' in props&&typeof props.onChange==='function')changes.push(props.onChange as ()=>void);
  }
  return make(...args);
 });
 const previous:Local=initial??{epoch:0,value:{kind:'idle'}};
 const react={...external('react'),useSyncExternalStore:()=>true,useRef:(value:unknown)=>{
  const n=refs++;return {current:n===3?region:n===4?{reset:()=>{resets++;}}:value};
 },useState:()=>[[true,initial?initial.epoch:null][states++],()=>{}],
 useEffect:(effect:()=>unknown)=>{if(bind)effect();},
 useActionState:(callback:Callback)=>{callbacks.push(callback);return [previous,()=>{},false];}};
 const curriculum=load<typeof import('../lib/curriculum-contracts')>('../lib/curriculum-contracts.ts',{});
 const deps:Record<string,unknown>={react,'react/jsx-runtime':{...runtime,jsx:capture(runtime.jsx),jsxs:capture(runtime.jsxs)},
  '../../../../../lib/curriculum-contracts':curriculum,'./actions':{checkManualPlacement:async()=>{calls++;return check();}}};
 compileFunction(out.outputText,['require','module','exports','window','document'],{filename:url.pathname})((n:string)=>Object.hasOwn(deps,n)?deps[n]:external(n),mod,mod.exports,win,doc);
 const {PlacementPreviewForm}=mod.exports as typeof import('../app/workspace/[schoolId]/timetable/placement-preview/form');
 const html=renderToStaticMarkup(createElement(PlacementPreviewForm,{scope,ticket:'sealed',catalogue}));
 return {html,doc,win,region,calls:()=>calls,resets:()=>resets,change:()=>changes[0](),
  callback:()=>callbacks[0](previous,form()),submit(){let prevented=false;submits[0]({preventDefault:()=>{prevented=true;}});return !prevented;}};
}
test('submitted result identifies the reviewed local proposal, never teacher identity or future availability',async()=>{
 const f=deferredForm(async()=>({kind:'NO_RECORDED_CLASH'}));assert.equal(f.submit(),true);
 const returned=await f.callback();assert.deepEqual(returned.value,{kind:'NO_RECORDED_CLASH'});
 assert.deepEqual(returned.proposal,{subject:'TEST · Synthetic subject',weekday:'Tuesday',startsAt:'10:00',endsAt:'11:00',room:'Room A',teacherSupplied:true});
 assert.equal(f.calls(),1);
 const rendered=deferredForm(async()=>({kind:'CLASH'}),true,returned);
 assert.match(rendered.html,/Submitted proposal/);assert.match(rendered.html,/TEST · Synthetic subject/);
 assert.match(rendered.html,/Tuesday · 10:00 to 11:00 · Room: Room A/);
 assert.match(rendered.html,/Teacher ID supplied \(not displayed\)/);
 assert.match(rendered.html,/not a guarantee/);assert.doesNotMatch(rendered.html,/synthetic-known-teacher/);
});
test('accepted deferred or in-flight preview cannot repaint after input change, hide or pagehide',async()=>{
 for(const mode of ['change','hidden','pagehide']){
  const f=deferredForm(async()=>({kind:'CLASH'}));assert.equal(f.submit(),true);
  if(mode==='change')f.change();
  else if(mode==='hidden'){f.doc.visibilityState='hidden';f.doc.dispatchEvent(new Event('visibilitychange'));f.doc.visibilityState='visible';}
  else f.win.dispatchEvent(new Event('pagehide'));
  assert.equal(f.region.hidden,true);assert.equal(f.region.inert,true);
  assert.equal(f.submit(),false);assert.equal((await f.callback()).value.kind,'idle');assert.equal(f.calls(),0);
  assert.equal(f.resets(),mode==='change'?0:1);
 }
 let resolve:(v:Local['value'])=>void=()=>{throw Error('not dispatched');};
 const f=deferredForm(()=>new Promise(r=>{resolve=r;}));assert.equal(f.submit(),true);
 const pending=f.callback();assert.equal(f.calls(),1);f.region.hidden=false;f.region.inert=false;f.change();
 assert.equal(f.region.hidden,true);assert.equal(f.region.inert,true);assert.equal(f.submit(),false);
 resolve({kind:'NO_RECORDED_CLASH'});const result=await pending;assert.equal(result.value.kind,'idle');assert.equal(result.proposal,undefined);
 const early=deferredForm(async()=>({kind:'CLASH'}),false);assert.equal(early.submit(),false);assert.equal(early.calls(),0);
});
