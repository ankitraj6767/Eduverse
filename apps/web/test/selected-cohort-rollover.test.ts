import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync,existsSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import * as React from 'react';
import type {SelectedCohortAction} from '../app/workspace/[schoolId]/academic-rollover-preview/selected-cohort/actions.ts';
import * as contracts from '../lib/selected-cohort-rollover-contracts.ts';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {exactSelectedResult,parseSelectedLearners,selectedCohortResult,selectedCohortApiPath,
 selectedCohortPagePath} from '../lib/selected-cohort-rollover-contracts.ts';

const id=(n:number)=>'a1510000-0000-4000-8000-'+String(n).padStart(12,'0');
const scope={school:id(1),sourceYearId:id(2),sourceClassId:id(3),targetYearId:id(4),targetClassId:id(5)};
const A=id(10),C=id(11),other=id(99),{school,...choice}=scope;
const grants=['academic_rollover.preview','academics.manage','students.read'];
const member={id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions:[...grants,'academics.read']};
const counts={total:2,readyNewPlacement:1,readyExistingTargetPlacement:0,alreadyPromoted:0,otherPromotion:0,targetClassConflict:1,targetNotNextYear:0};
const answer={schoolId:school,...choice,schoolDay:'2027-01-04',policy:'manual-next-year-v1',targetIsNextYear:true,
 rows:[{studentId:A,reason:'READY_NEW_PLACEMENT'},{studentId:C,reason:'TARGET_CLASS_CONFLICT'}],counts};
const path=selectedCohortApiPath(scope),members='/api/v1/me/schools',cap='/api/v1/schools/'+school+'/academic-rollover/capabilities',
 roster='/api/v1/schools/'+school+'/academic-years/'+scope.sourceYearId+'/classes/'+scope.sourceClassId+'/students?after=&limit=25';
const noStore={'Cache-Control':'no-store'},token='synthetic-selected-rollover-session',origin='https://synthetic.example.test';
const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
type Options={member?:(n:number)=>Response;capability?:()=>Response;reply?:()=>Response;roster?:()=>Response;current?:()=>string;origin?:string};
function fixture(opts:Options={}){
 const calls:string[]=[],submitted:unknown[]=[],modules=new Map<string,Record<string,unknown>>();let membershipCalls=0;
 const fetcher:typeof fetch=async(input,init)=>{
   assert.ok(input instanceof URL);assert.equal(input.origin,'http://127.0.0.1:8080');
   assert.equal(init?.cache,'no-store');assert.equal(init?.redirect,'error');assert.equal(new Headers(init?.headers).get('authorization'),'Bearer '+token);
   const p=input.pathname+input.search;calls.push(p);assert.doesNotMatch(p,new RegExp(A+'|'+C));
   if(p===members){assert.equal(init?.method,'GET');return opts.member?.(++membershipCalls)??Response.json([member]);}
   if(p===cap){assert.equal(init?.method,'GET');return opts.capability?.()??Response.json({enabled:true},{headers:noStore});}
   if(p===roster){assert.equal(init?.method,'GET');return opts.roster?.()??Response.json([{id:A,studentNumber:'SYN-A',displayName:'Existing roster name'}],{headers:noStore});}
   assert.equal(p,path);assert.equal(init?.method,'POST');assert.equal(new Headers(init?.headers).get('content-type'),'application/json');
   assert.equal(typeof init?.body,'string');submitted.push(JSON.parse(init?.body as string));
   return opts.reply?.()??Response.json(answer,{headers:noStore});
 };
 function load(file:string):Record<string,unknown>{
   if(file.endsWith('/lib/auth.ts'))return {sessionToken:async()=>opts.current?.()??token,appOrigin:()=>origin};
   if(file.endsWith('/homework/frame.tsx'))return {HomeworkFrame:({children,beforeMain}:{children?:ReactNode;beforeMain?:ReactNode})=>createElement('div',null,beforeMain,createElement('main',null,children))};
   const cached=modules.get(file);if(cached)return cached;
   const out=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,compilerOptions:{
     module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
   assert.deepEqual(out.diagnostics,[]);const mod={exports:{}};modules.set(file,mod.exports);
   compileFunction(out.outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
     if(name==='server-only')return {};
     if(name==='next/navigation')return {notFound:()=>{throw Error('not found');},redirect:()=>{throw Error('redirect');}};
     if(name==='next/headers')return {headers:async()=>new Headers({origin:opts.origin??origin})};
     if(!name.startsWith('.'))return external(name);
     const local=resolve(dirname(file),name);
     for(const p of [local,local+'.ts',local+'.tsx'])if(existsSync(p)&&(p.endsWith('.ts')||p.endsWith('.tsx')))return load(p);
     throw Error('Unexpected dependency '+name);
   },mod,mod.exports,fetcher,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
   return mod.exports;
 }
 const root=resolve(web,'app/workspace/[schoolId]/academic-rollover-preview/selected-cohort');
 async function submit(form:FormData,raw:unknown=scope){
   const action=load(resolve(root,'actions.ts')).reviewSelectedCohort as (raw:unknown,form:FormData)=>Promise<unknown>;
   return action(raw,form);
 }
 async function render(query:Record<string,string|string[]|undefined>=choice){
   const Page=load(resolve(root,'page.tsx')).default as (input:{params:Promise<{schoolId:string}>;
     searchParams:Promise<Record<string,string|string[]|undefined>>})=>Promise<ReactNode>;
   return renderToStaticMarkup(await Page({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(query)}));
 }
 return {calls,submitted,submit,render};
}
function form(known=C,checked=[A],confirmed=true){
 const f=new FormData();f.append('known',known);for(const r of checked)f.append('rosterSelection',r);
 if(confirmed)f.append('confirmed','yes');return f;
}

test('bounded canonical known selection, exact rows and manual reason counts',()=>{
 assert.deepEqual(parseSelectedLearners(C,[A]),[C,A]);
 for(const invalid of [[A,[A]],[' '+A,[]],[A.toUpperCase(),[]],['',[]],[A+'\n',[]],[A,Array.from({length:50},(_,i)=>id(100+i))]])
   assert.equal(parseSelectedLearners(invalid[0],invalid[1]),null);
 const parsed=selectedCohortResult.parse(answer);
 assert.equal(exactSelectedResult(scope,[C,A],parsed),true);assert.equal(exactSelectedResult(scope,[A,other],parsed),false);
 for(const bad of [{...answer,rows:[answer.rows[0],answer.rows[0]]},{...answer,rows:[...answer.rows].reverse()},
   {...answer,counts:{...counts,targetClassConflict:0}},{...answer,targetIsNextYear:false},{...answer,applyAvailable:true},
   {...answer,rows:[{...answer.rows[0],displayName:'private'},answer.rows[1]]}]){
   assert.equal(selectedCohortResult.safeParse(bad).success,false);
 }
 assert.doesNotMatch(selectedCohortPagePath(scope,true),new RegExp(A+'|'+C));
});

test('same current authority exact confirmed read-only request body, no selected IDs in URLs',async()=>{
 const f=fixture();assert.deepEqual(await f.submit(form()),{kind:'shown',result:answer});
 assert.deepEqual(f.calls,[members,cap,path,members,cap]);
 assert.deepEqual(f.submitted,[{targetYearId:scope.targetYearId,targetClassId:scope.targetClassId,studentIds:[C,A]}]);
 for(const invalid of [form(A,[A]),form(C,[A],false),form('',[]),form(C,Array.from({length:50},(_,i)=>id(100+i)))]){
   const bad=fixture();assert.deepEqual(await bad.submit(invalid),{kind:'invalid'});assert.deepEqual(bad.calls,[]);
 }
 const wrong=fixture({origin:'https://other.example.test'});assert.deepEqual(await wrong.submit(form()),{kind:'invalid'});assert.deepEqual(wrong.calls,[]);
 const dup=form();dup.append('confirmed','yes');const repeated=fixture();assert.deepEqual(await repeated.submit(dup),{kind:'invalid'});assert.deepEqual(repeated.calls,[]);
});

test('wrong scope, incomplete rows, private framing and current bearer or authority change withhold all results',async()=>{
 for(const reply of [
   ()=>Response.json({...answer,schoolId:other},{headers:noStore}),
   ()=>Response.json({...answer,targetClassId:other},{headers:noStore}),
   ()=>Response.json({...answer,rows:[answer.rows[0],{...answer.rows[1],studentId:other}]},{headers:noStore}),
   ()=>Response.json({...answer,rows:[answer.rows[0]]},{headers:noStore}),
   ()=>Response.json(answer),
   ()=>Response.json(answer,{status:206,headers:noStore}),
   ()=>Response.json(answer,{headers:{...noStore,Age:'1'}}),
   ()=>new Response(JSON.stringify(answer).replace('"total":2','"total":2.0'),{headers:{...noStore,'Content-Type':'application/json'}}),
   ()=>new Response(JSON.stringify(answer).replace('"total":2','"total":1,"total":2'),{headers:{...noStore,'Content-Type':'application/json'}}),
   ()=>new Response(JSON.stringify(answer),{headers:{...noStore,'Content-Type':'application/json','Content-Length':'1'}}),
   ()=>new Response(null,{status:404}),
 ]){
   const f=fixture({reply});assert.deepEqual(await f.submit(form()),{kind:'unavailable'});
 }
 let current=token;
 const rotated=fixture({current:()=>current,reply:()=>{current='different';return Response.json(answer,{headers:noStore});}});
 assert.deepEqual(await rotated.submit(form()),{kind:'unavailable'});assert.deepEqual(rotated.calls,[members,cap,path]);
 const lost=fixture({member:n=>Response.json(n===1?[member]:[{...member,permissions:['students.read']}])});
 assert.deepEqual(await lost.submit(form()),{kind:'unavailable'});assert.deepEqual(lost.calls,[members,cap,path,members]);
 const duplicate=fixture({member:()=>Response.json([member,member])});
 assert.deepEqual(await duplicate.submit(form()),{kind:'unavailable'});assert.deepEqual(duplicate.calls,[members]);
 const off=fixture({capability:()=>new Response(null,{status:403})});
 assert.deepEqual(await off.submit(form()),{kind:'unavailable'});assert.deepEqual(off.calls,[members,cap]);
});

test('SSR manual selection is private, roster is explicit existing first page only with independent authority',async()=>{
 const initial=fixture(),html=await initial.render();
 assert.match(html,/Other exact known learner UUIDs/);assert.match(html,/Check selected learners \(read only\)/);
 assert.match(html,/<fieldset disabled=""/);assert.doesNotMatch(html,/Existing roster name|READY_NEW_PLACEMENT/);
 assert.deepEqual(initial.calls,[members,cap]);
 const first=fixture({roster:()=>Response.json(Array.from({length:25},(_,i)=>({id:id(100+i),studentNumber:'SYN-'+i,
    displayName:'Existing roster '+String(i).padStart(2,'0')})),{headers:noStore})});
 const selected=await first.render({...choice,roster:'1'});
 assert.match(selected,/Existing roster 00/);assert.match(selected,/Existing roster 23/);assert.doesNotMatch(selected,/Existing roster 24/);
 assert.match(selected,/first page of the existing roster/);assert.doesNotMatch(selected,/checked=""/);
 assert.equal(first.calls.filter(p=>p===roster).length,1);assert.equal(first.calls.filter(p=>p===path).length,0);
 const manual=fixture({member:()=>Response.json([{...member,permissions:grants}])});
 const unavailable=await manual.render({...choice,roster:'1'});assert.match(unavailable,/No roster details are shown/);
 assert.doesNotMatch(unavailable,/Existing roster name/);assert.ok(!manual.calls.includes(roster));
 const lost=fixture({member:n=>Response.json([{...member,permissions:n<3?member.permissions:grants}])});
 assert.doesNotMatch(await lost.render({...choice,roster:'1'}),/Existing roster name/);
 const invalid=fixture();await assert.rejects(()=>invalid.render({...choice,studentId:A}),/not found/);assert.deepEqual(invalid.calls,[]);
});

type LocalResult={epoch:number;value:SelectedCohortAction};
type Callback=(previous:LocalResult,data:FormData)=>Promise<LocalResult>;
type Submit=(event:{preventDefault:()=>void})=>void;
type Toggle=(event:{target:{checked:boolean}})=>void;
function deferredForm(review:()=>Promise<SelectedCohortAction>,bind=true){
 const filename=resolve(web,'app/workspace/[schoolId]/academic-rollover-preview/selected-cohort/form.tsx');
 const out=ts.transpileModule(readFileSync(filename,'utf8'),{fileName:filename,reportDiagnostics:true,compilerOptions:{
   module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
 assert.deepEqual(out.diagnostics,[]);
 const mod={exports:{}},callbacks:Callback[]=[],submits:Submit[]=[],toggles:Toggle[]=[];
 const win=new EventTarget(),doc=Object.assign(new EventTarget(),{visibilityState:'visible'}),region={hidden:false,inert:false};
 let refs=0,states=0,calls=0;
 const runtime=external('react/jsx-runtime') as typeof import('react/jsx-runtime');
 const capture=(make:typeof runtime.jsx)=>((...args:Parameters<typeof runtime.jsx>)=>{
   const [type,props]=args;
   if(props&&typeof props==='object'){
     if(type==='form'&&'onSubmit' in props&&typeof props.onSubmit==='function')submits.push(props.onSubmit as Submit);
     if(type==='input'&&'name' in props&&props.name==='confirmed'&&'onChange' in props&&typeof props.onChange==='function')toggles.push(props.onChange as Toggle);
   }
   return make(...args);
 });
 const initial:LocalResult={epoch:0,value:{kind:'shown',result:selectedCohortResult.parse(answer)}};
 const react={...React,useSyncExternalStore:()=>true,
   useRef:(value:unknown)=>({current:refs++===2?region:value}),
   useState:()=>[[C,[A],true,0][states++],()=>{}],
   useEffect:(effect:()=>unknown)=>{if(bind)effect();},
   useActionState:(callback:Callback)=>{callbacks.push(callback);return [initial,()=>{},false];}};
 const deps:Record<string,unknown>={react,'react/jsx-runtime':{...runtime,jsx:capture(runtime.jsx),jsxs:capture(runtime.jsxs)},
   '../../../../../lib/selected-cohort-rollover-contracts':contracts,'./actions':{reviewSelectedCohort:async()=>{calls++;return review();}}};
 compileFunction(out.outputText,['require','module','exports','window','document'],{filename})((name:string)=>{
   if(name in deps)return deps[name];if(!name.startsWith('.'))return external(name);assert.fail('Unexpected dependency '+name);
 },mod,mod.exports,win,doc);
 const {SelectedCohortForm}=mod.exports as typeof import('../app/workspace/[schoolId]/academic-rollover-preview/selected-cohort/form');
 const html=renderToStaticMarkup(React.createElement(SelectedCohortForm,{scope,roster:[]}));
 assert.match(html,/Recorded observations for these selected learners only/);assert.equal(callbacks.length,1);
 return {win,doc,region,calls:()=>calls,callback:()=>callbacks[0](initial,form()),
   submit(){let prevented=false;submits[0]({preventDefault:()=>{prevented=true;}});return !prevented;},
   toggle(){toggles[0]({target:{checked:false}});}};
}
test('accepted deferred submit stays fenced through hide or confirmation change, until its own callback consumes it',async()=>{
 for(const invalidate of ['pagehide','hidden','toggle']){
   const f=deferredForm(async()=>({kind:'shown',result:selectedCohortResult.parse(answer)}));
   assert.equal(f.submit(),true);
   // Conceal the previously visible region before React can commit its new state.
   assert.equal(f.region.hidden,true);assert.equal(f.region.inert,true);
   if(invalidate==='pagehide')f.win.dispatchEvent(new Event('pagehide'));
   else if(invalidate==='hidden'){f.doc.visibilityState='hidden';f.doc.dispatchEvent(new Event('visibilitychange'));f.doc.visibilityState='visible';}
   else f.toggle();
   assert.equal(f.submit(),false,'a new submit must not take ownership of an old deferred callback');
   assert.equal((await f.callback()).value.kind,'idle');assert.equal(f.calls(),0);
   assert.equal(f.submit(),true);assert.equal((await f.callback()).value.kind,'shown');assert.equal(f.calls(),1);
 }
});
test('late completed selected preview cannot repaint after synchronous pagehide and no new dispatch is accepted meanwhile',async()=>{
 let release:(result:SelectedCohortAction)=>void=()=>{throw Error('Review did not start');};
 const f=deferredForm(()=>new Promise(resolve=>{release=resolve;}));
 assert.equal(f.submit(),true);const waiting=f.callback();assert.equal(f.calls(),1);
 f.region.hidden=false;f.region.inert=false;
 f.win.dispatchEvent(new Event('pagehide'));
 assert.equal(f.region.hidden,true);assert.equal(f.region.inert,true);assert.equal(f.submit(),false);
 release({kind:'shown',result:selectedCohortResult.parse(answer)});
 assert.equal((await waiting).value.kind,'idle');assert.equal(f.calls(),1);
});

test('hydrated submit before private page invalidation listeners bind cannot accept or dispatch',()=>{
 const early=deferredForm(async()=>({kind:'shown',result:selectedCohortResult.parse(answer)}),false);
 assert.equal(early.submit(),false);assert.equal(early.calls(),0);
});
