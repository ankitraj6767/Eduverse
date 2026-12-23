import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {renderToStaticMarkup} from 'react-dom/server';
import * as React from 'react';
import ts from 'typescript';
import type {PublicationSummaryAction} from '../app/workspace/[schoolId]/curriculum-objectives/selected-publication-summary/actions';

const external=createRequire(import.meta.url),id=(n:number)=>'afd248a5-cf00-4df7-a683-'+String(n).padStart(12,'0');
const school=id(1),yearId=id(2),termId=id(3),classId=id(4),A=id(5),B=id(6),other=id(8);
const token='synthetic-catalogue-reader',key=new Uint8Array(32).fill(4),origin='https://synthetic.test';
const noStore={'Cache-Control':'no-store'};
const catalogue={
 year:{id:yearId,label:'Synthetic year',startsOn:'2026-01-01',endsOn:'2026-12-31'},
 terms:[{id:termId,label:'Synthetic term',startsOn:'2026-01-01',endsOn:'2026-06-30'}],
 classes:[{id:classId,yearId,label:'Synthetic class',section:'A'}],
 subjects:[{id:A,code:'SYN-A',label:'Synthetic subject A'},{id:B,code:'SYN-B',label:'Synthetic subject B'}],
};
const perms=['academics.read','curriculum_objectives.read'],member={id:school,displayName:'Synthetic school',permissions:perms};
const apiRoot='/api/v1/schools/'+school,years=apiRoot+'/academic-years',yearPath=years+'/'+yearId,cap=apiRoot+'/curriculum-objectives/capabilities';
const path=yearPath+'/terms/'+termId+'/classes/'+classId+'/curriculum-objectives/selected-publication-summary';
const answer={schoolId:school,yearId,termId,classId,subjects:[{subjectId:A,publishedObjectiveCount:null},{subjectId:B,publishedObjectiveCount:12}]};
const shown={kind:'shown',rows:[{subjectId:A,code:'SYN-A',label:'Synthetic subject A',publishedObjectiveCount:null},
 {subjectId:B,code:'SYN-B',label:'Synthetic subject B',publishedObjectiveCount:12}]} as const;
class ApiError extends Error{readonly status:number;constructor(status:number){super('API status');this.status=status;}}
function form(subjectIds=[B,A],confirmed=true){
 const f=new FormData();f.set('termId',termId);f.set('classId',classId);
 for(const x of subjectIds)f.append('subjectId',x);
 if(confirmed)f.set('confirmed','yes');return f;
}
function load<T>(path:string,deps:Record<string,unknown>):T{
 const url=new URL(path,import.meta.url),out=ts.transpileModule(readFileSync(url,'utf8'),{fileName:url.pathname,reportDiagnostics:true,
 compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
 assert.deepEqual(out.diagnostics,[]);const mod={exports:{}};
 compileFunction(out.outputText,['require','module','exports'],{filename:url.pathname})((name:string)=>{
  if(Object.hasOwn(deps,name))return deps[name];return external(name);
 },mod,mod.exports);return mod.exports as T;
}
type Member={id:string;displayName:string;permissions:string[]};
type Options={origin?:string;current?:()=>string;member?:(n:number)=>Member[];capability?:()=>Response;reply?:()=>Response;catalogue?:(path:string)=>Response|undefined;};
function fixture(opts:Options={}){
 const calls:string[]=[],submitted:unknown[]=[];let membershipCalls=0;
 const auth={sessionToken:async()=>opts.current?.()??token,key:()=>key,appOrigin:()=>origin};
 const api={ApiError,memberships:async(t:string,mode:unknown)=>{
  assert.equal(t,token);assert.deepEqual(mode,{requireCompleteResponse:true});calls.push('membership');
  return opts.member?.(++membershipCalls)??[member];
 },response:async(p:string,t:string,body?:unknown,method='GET')=>{
  assert.equal(t,token);calls.push(p);
  if(p===path){assert.equal(method,'POST');submitted.push(body);return opts.reply?.()??Response.json(answer,{headers:noStore});}
  assert.equal(method,'GET');assert.equal(body,undefined);
  if(p===cap)return opts.capability?.()??Response.json({canRead:true,canDraft:false,canPublish:false},{headers:noStore});
  const custom=opts.catalogue?.(p);if(custom)return custom;
  const choices:Record<string,unknown>={[years]:[catalogue.year],[yearPath+'/classes']:catalogue.classes,
   [yearPath+'/terms']:catalogue.terms,[yearPath+'/subjects']:catalogue.subjects};
  assert.ok(Object.hasOwn(choices,p));return Response.json(choices[p],{headers:noStore});
 }};
 const helper=load<typeof import('../lib/selected-curriculum-publication-summary.ts')>('../lib/selected-curriculum-publication-summary.ts',{
  'server-only':{},'./api':api,'./auth':auth,
 });
 const action=load<typeof import('../app/workspace/[schoolId]/curriculum-objectives/selected-publication-summary/actions.ts')>(
  '../app/workspace/[schoolId]/curriculum-objectives/selected-publication-summary/actions.ts',{
   'next/headers':{headers:async()=>new Headers({origin:opts.origin??origin})},
   '../../../../../lib/auth':auth,'../../../../../lib/selected-curriculum-publication-summary':helper,
  });
 const page=load<typeof import('../app/workspace/[schoolId]/curriculum-objectives/selected-publication-summary/page.tsx')>(
  '../app/workspace/[schoolId]/curriculum-objectives/selected-publication-summary/page.tsx',{
   'next/navigation':{notFound:()=>{throw Error('not found');},redirect:()=>{throw Error('redirect');}},
   '../../../../../lib/api':api,'../../../../../lib/auth':auth,'../../../../../lib/selected-curriculum-publication-summary':helper,
   '../../homework/frame':{HomeworkFrame:({beforeMain,children}:{beforeMain:React.ReactNode;children:React.ReactNode})=>React.createElement(React.Fragment,null,beforeMain,children)},
   '../../my-report-cards/print-controls':{RetainedReportGuard:()=> 'Fixture retained guard only'},
   './form':{SelectedPublicationForm:({catalogue:c}:{catalogue:typeof catalogue})=>React.createElement('p',null,'Explicit choices '+c.subjects.length)},
  });
 async function sealed(){return helper.sealPublicationSummaryCatalogue(key,token,school,catalogue);}
 return {helper,calls,submitted,sealed,submit:async(f=form(),override?:string)=>action.checkSelectedCurriculumPublications(school,override??await sealed(),f),
  render:async(q:Record<string,string|string[]|undefined>={})=>renderToStaticMarkup(await page.default({
   params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(q)
  }))};
}
test('exact canonical selection, explicit same catalogue review and one complete native read-only POST',async()=>{
 const f=fixture(),ticket=await f.sealed();
 assert.ok(!ticket.includes(A));assert.deepEqual(f.calls,[]);
 assert.equal(await f.helper.openPublicationSummaryCatalogue(key,'other',school,ticket),null);
 assert.equal(await f.helper.openPublicationSummaryCatalogue(key,token,other,ticket),null);
 assert.equal(await f.helper.openPublicationSummaryCatalogue(key,token,school,ticket+'\n'),null);
 assert.deepEqual(await f.submit(form(),ticket),shown);
 assert.deepEqual(f.submitted,[{subjectIds:[B,A]}]);
 assert.equal(f.calls.filter(x=>x===path).length,1);
 assert.deepEqual(f.calls,['membership',cap,years,yearPath+'/classes',yearPath+'/terms',yearPath+'/subjects','membership',cap,path,'membership',cap]);
 for(const bad of [form([]),form([A,A]),form([A.toUpperCase()]),form([A],false),form(Array.from({length:51},(_,i)=>id(100+i)))]){
  const x=fixture();assert.deepEqual(await x.submit(bad),{kind:'unavailable'});assert.deepEqual(x.calls,[]);
 }
 const wrong=fixture({origin:'https://other.test'});assert.deepEqual(await wrong.submit(),{kind:'unavailable'});assert.deepEqual(wrong.calls,[]);
 const repeated=form();repeated.append('termId',termId);
 const dup=fixture();assert.deepEqual(await dup.submit(repeated),{kind:'unavailable'});assert.deepEqual(dup.calls,[]);
});
test('configuration and authority are rechecked before native POST; nothing selected automatically',async()=>{
 const first=fixture(),initial=await first.render();assert.doesNotMatch(initial,/Explicit choices/);assert.ok(!first.calls.includes(path));
 const selected=fixture(),html=await selected.render({yearId});assert.match(html,/Explicit choices 2/);assert.match(html,/Loaded academic year/);assert.match(html,/Synthetic year · 2026-01-01 to 2026-12-31/);assert.match(html,/Fixture retained guard only/);
 assert.ok(!selected.calls.includes(path));
 const invalid=fixture();await assert.rejects(invalid.render({yearId,subjectId:A}),/not found/);assert.deepEqual(invalid.calls,[]);
 for(const row of [{...member,permissions:['academics.read']},{...member,permissions:['curriculum_objectives.read']}]){
  const f=fixture({member:()=>[row]});assert.deepEqual(await f.submit(),{kind:'unavailable'});assert.deepEqual(f.calls,['membership']);
 }
 const alias=fixture({member:()=>[member,{...member,id:other.toUpperCase()}]});
 assert.deepEqual(await alias.submit(),{kind:'unavailable'});assert.deepEqual(alias.calls,['membership']);
 const off=fixture({capability:()=>Response.json({canRead:false,canDraft:false,canPublish:false},{headers:noStore})});
 assert.deepEqual(await off.submit(),{kind:'unavailable'});assert.deepEqual(off.calls,['membership',cap]);
 const forged=fixture();assert.deepEqual(await forged.submit(form([other])),{kind:'unavailable'});assert.ok(!forged.calls.includes(path));
 const changed=fixture({catalogue:p=>p===yearPath+'/subjects'?Response.json([catalogue.subjects[0]],{headers:noStore}):undefined});
 assert.deepEqual(await changed.submit(),{kind:'unavailable'});assert.ok(!changed.calls.includes(path));
 const outside=fixture({catalogue:p=>p===yearPath+'/terms'?Response.json([{...catalogue.terms[0],startsOn:'2025-12-31'}],{headers:noStore}):undefined});
 assert.deepEqual(await outside.submit(),{kind:'unavailable'});assert.ok(!outside.calls.includes(path));
 const partial=fixture({catalogue:p=>p===yearPath+'/subjects'?Response.json(catalogue.subjects,{status:206,headers:noStore}):undefined});
 assert.deepEqual(await partial.submit(),{kind:'unavailable'});assert.ok(!partial.calls.includes(path));
});
test('strict complete result denies malformed, substituted, partial, duplicate, zero, nonprivate and late role response',async()=>{
 for(const reply of [
  ()=>Response.json({...answer,schoolId:other},{headers:noStore}),
  ()=>Response.json({...answer,subjects:[answer.subjects[1],answer.subjects[0]]},{headers:noStore}),
  ()=>Response.json({...answer,subjects:[answer.subjects[0]]},{headers:noStore}),
  ()=>Response.json({...answer,subjects:[answer.subjects[0],{...answer.subjects[1],subjectId:other}]},{headers:noStore}),
  ()=>Response.json({...answer,subjects:[answer.subjects[0],{...answer.subjects[1],publishedObjectiveCount:0}]},{headers:noStore}),
  ()=>Response.json({...answer,subjects:[answer.subjects[0],{...answer.subjects[1],draftText:'private'}]},{headers:noStore}),
  ()=>Response.json(answer),
  ()=>Response.json(answer,{status:206,headers:noStore}),
  ()=>Response.json(answer,{headers:{...noStore,Age:'8'}}),
  ()=>Response.json(answer,{headers:{...noStore,'Content-Length':'1'}}),
  ()=>new Response(JSON.stringify(answer).replace('"publishedObjectiveCount":12','"publishedObjectiveCount":12e0'),{headers:{...noStore,'Content-Type':'application/json'}}),
  ()=>new Response(JSON.stringify(answer).replace('"publishedObjectiveCount":12','"publishedObjectiveCount":1,"publishedObjectiveCount":12'),{headers:{...noStore,'Content-Type':'application/json'}}),
  ()=>new Response(null,{status:409}),
 ]){
  const f=fixture({reply});assert.deepEqual(await f.submit(),{kind:'unavailable'});assert.equal(f.submitted.length,1);
 }
 const revoked=fixture({member:n=>n<=2?[member]:[]});
 assert.deepEqual(await revoked.submit(),{kind:'unavailable'});assert.equal(revoked.submitted.length,1);
 let current=token;const rotated=fixture({current:()=>current,reply:()=>{current='other';return Response.json(answer,{headers:noStore});}});
 assert.deepEqual(await rotated.submit(),{kind:'unavailable'});assert.equal(rotated.submitted.length,1);
});
type LocalResult={epoch:number;value:PublicationSummaryAction};
type Callback=(previous:LocalResult,data:FormData)=>Promise<LocalResult>;
function deferredForm(check:()=>Promise<PublicationSummaryAction>,bind=true){
 const p='../app/workspace/[schoolId]/curriculum-objectives/selected-publication-summary/form.tsx',url=new URL(p,import.meta.url);
 const out=ts.transpileModule(readFileSync(url,'utf8'),{fileName:url.pathname,reportDiagnostics:true,compilerOptions:{
  module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
 assert.deepEqual(out.diagnostics,[]);
 const mod={exports:{}},callbacks:Callback[]=[],submits:((e:{preventDefault:()=>void})=>void)[]=[],toggles:((e:{target:{checked:boolean}})=>void)[]=[];
 const picker=Object.assign(new EventTarget(),{querySelector:()=>({value:yearId})}),win=new EventTarget(),doc=Object.assign(new EventTarget(),{visibilityState:'visible',getElementById:(id:string)=>id==='selected-publication-year-picker'?picker:null}),region={hidden:false,inert:false};
 let refs=0,states=0,calls=0;
 const runtime=external('react/jsx-runtime') as typeof import('react/jsx-runtime');
 const capture=(make:typeof runtime.jsx)=>((...args:Parameters<typeof runtime.jsx>)=>{
  const [type,props]=args;
  if(props&&typeof props==='object'){
   if(type==='form'&&'onSubmit' in props&&typeof props.onSubmit==='function')submits.push(props.onSubmit as typeof submits[number]);
   if(type==='input'&&'name' in props&&props.name==='confirmed'&&'onChange' in props&&typeof props.onChange==='function')toggles.push(props.onChange as typeof toggles[number]);
  }
  return make(...args);
 });
 const initial:LocalResult={epoch:0,value:{kind:'shown',rows:shown.rows.map(r=>({...r}))}};
 const react={...React,useSyncExternalStore:()=>true,useRef:(value:unknown)=>({current:refs++===2?region:value}),
  useState:()=>[[termId,classId,[A,B],true,0,false][states++],()=>{}],useEffect:(effect:()=>unknown)=>{if(bind)effect();},
  useActionState:(callback:Callback)=>{callbacks.push(callback);return [initial,()=>{},false];}};
 const deps:Record<string,unknown>={react,'react/jsx-runtime':{...runtime,jsx:capture(runtime.jsx),jsxs:capture(runtime.jsxs)},
  './actions':{checkSelectedCurriculumPublications:async()=>{calls++;return check();}}};
 compileFunction(out.outputText,['require','module','exports','window','document'],{filename:url.pathname})((n:string)=>{
  if(Object.hasOwn(deps,n))return deps[n];return external(n);
 },mod,mod.exports,win,doc);
 const {SelectedPublicationForm}=mod.exports as typeof import('../app/workspace/[schoolId]/curriculum-objectives/selected-publication-summary/form');
 const html=renderToStaticMarkup(React.createElement(SelectedPublicationForm,{school,ticket:'sealed',catalogue}));
 assert.match(html,/No current published pointer/);assert.match(html,/Recorded published objective counts for only these selected subjects/);
 return {picker,win,doc,region,calls:()=>calls,callback:()=>callbacks[0](initial,form()),toggle:()=>toggles[0]({target:{checked:false}}),
  submit(){let prevented=false;submits[0]({preventDefault:()=>{prevented=true;}});return !prevented;}};
}
test('accepted deferred observation remains fenced through hide/confirmation changes and late responses cannot repaint',async()=>{
 const value:PublicationSummaryAction={kind:'shown',rows:shown.rows.map(r=>({...r}))};
 for(const change of ['pagehide','hidden','toggle','year']){
  const f=deferredForm(async()=>value);assert.equal(f.submit(),true);assert.equal(f.region.hidden,true);assert.equal(f.region.inert,true);
  if(change==='pagehide')f.win.dispatchEvent(new Event('pagehide'));
  else if(change==='hidden'){f.doc.visibilityState='hidden';f.doc.dispatchEvent(new Event('visibilitychange'));f.doc.visibilityState='visible';}
  else if(change==='year')f.picker.dispatchEvent(new Event('change'));
  else f.toggle();
  assert.equal(f.submit(),false);assert.equal((await f.callback()).value.kind,'idle');assert.equal(f.calls(),0);
 }
 let resolve:(v:PublicationSummaryAction)=>void=()=>{throw Error('Not dispatched');};
 const f=deferredForm(()=>new Promise(r=>{resolve=r;}));assert.equal(f.submit(),true);const waiting=f.callback();assert.equal(f.calls(),1);
 f.region.hidden=false;f.region.inert=false;f.win.dispatchEvent(new Event('pagehide'));
 assert.equal(f.region.hidden,true);assert.equal(f.region.inert,true);assert.equal(f.submit(),false);resolve(value);
 assert.equal((await waiting).value.kind,'idle');assert.equal(f.calls(),1);
 const changed=deferredForm(async()=>value);changed.picker.dispatchEvent(new Event('change'));assert.equal(changed.submit(),false);assert.equal(changed.region.hidden,true);assert.equal(changed.calls(),0);
 const early=deferredForm(async()=>value,false);assert.equal(early.submit(),false);assert.equal(early.calls(),0);
});
