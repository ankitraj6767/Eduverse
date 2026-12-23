import assert from 'node:assert/strict';
import test from 'node:test';
import {createRequire} from 'node:module';
import {readFileSync,existsSync} from 'node:fs';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import * as React from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import type {AccentContext} from '../lib/reviewed-school-accent';
import type {AccentState} from '../app/workspace/[schoolId]/branding/accent/actions';

const school='c115de39-bbb0-4e19-8d37-6154f5db9b65',other='d840c0ce-532c-48ac-9d76-c5a15ba05ad5',target='#2b674a';
const before:AccentContext={schoolId:school,slug:'synthetic-school',displayName:' Synthetic school ',brandColor:'#245Ea8',
 timezone:'Asia/Kolkata',locale:'en-in',publicEnabled:false,brandRevision:5};
const after={...before,brandColor:target,brandRevision:6};
let sessionSequence=0;
const h={'Cache-Control':'no-store','Content-Type':'application/json'};
const good=(value:unknown)=>Response.json(value,{headers:h});
const origin='https://eduverse.test',path='/api/v1/schools/'+school+'/branding/accent';
const web=fileURLToPath(new URL('../',import.meta.url)),require=createRequire(import.meta.url),route='app/workspace/[schoolId]/branding/accent/';
type Opts={grant?:boolean;members?:(n:number)=>unknown[];reply?:(n:number,method:string)=>Response|Promise<Response>;current?:()=>string|null;origin?:string};
function fixture(opts:Opts={}){
 const token='synthetic-accent-session-'+(++sessionSequence);
 const calls:Array<{method:string;path:string;body?:unknown}>=[];let stored:AccentContext=before,reads=0,grants=0;
 const member={id:school,slug:before.slug,displayName:before.displayName.trim(),permissions:opts.grant===false?[]:['schools.brand.configure']};
 const mods=new Map<string,Record<string,unknown>>();
 function load(file:string):Record<string,unknown>{
  if(file.endsWith('/lib/auth.ts'))return {sessionToken:async()=>opts.current?opts.current():token,appOrigin:()=>origin,key:()=>Buffer.alloc(32,9)};
  if(file.endsWith('/lib/api.ts'))return {
   memberships:async(t:string,options:unknown)=>{assert.equal(t,token);assert.deepEqual(options,{requireCompleteResponse:true});return opts.members?.(++grants)??[member];},
   response:async(p:string,t:string,body?:unknown,method='GET')=>{
    assert.equal(t,token);assert.equal(p,path);calls.push({method,path:p,body});
    if(method==='PUT'){assert.deepEqual(body,{expectedSlug:before.slug,expectedColor:before.brandColor,expectedRevision:5,expectedPublicEnabled:false,brandColor:target});stored=after;}
    return opts.reply?.(++reads,method)??good(stored);
   }};
  if(file.endsWith('/my-report-cards/print-controls.tsx'))return {RevalidatePrivatePage:()=>null};
  const cached=mods.get(file);if(cached)return cached;
  const out=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,compilerOptions:{
   module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
  assert.deepEqual(out.diagnostics,[]);
  const m={exports:{}};mods.set(file,m.exports);
  compileFunction(out.outputText,['require','module','exports'],{filename:file})((name:string)=>{
   if(name==='server-only')return {};
   if(name==='next/headers')return {headers:async()=>new Headers({origin:opts.origin??origin})};
   if(name==='next/navigation')return {notFound:()=>{throw Error('not found');},redirect:()=>{throw Error('redirect');}};
   if(name==='next/link')return {__esModule:true,default:({href,children}:{href:string;children:React.ReactNode})=>React.createElement('a',{href},children)};
   if(!name.startsWith('.'))return require(name);
   const local=resolve(dirname(file),name);
   for(const p of [local,local+'.ts',local+'.tsx'])if(existsSync(p)&&(p.endsWith('.ts')||p.endsWith('.tsx')))return load(p);
   throw Error('Unexpected import '+name);
  },m,m.exports);return m.exports;
 }
 const api=load(resolve(web,'lib/reviewed-school-accent.ts')) as typeof import('../lib/reviewed-school-accent');
 const actions=load(resolve(web,route+'actions.ts')) as typeof import('../app/workspace/[schoolId]/branding/accent/actions');
 const session=api.accentSessionProof(token);
 async function act(op:string,previous:AccentState={kind:'idle'},change?:(f:FormData)=>void,sessionOverride=session){
  const f=new FormData();f.set('target',target);f.set('operation',op);
  if(op==='confirm')f.set('confirmed','yes');change?.(f);
  return actions.changeReviewedAccent(before,sessionOverride,previous,f);
 }
 async function render(id=school){
  const page=load(resolve(web,route+'page.tsx')).default as (p:{params:Promise<{schoolId:string}>})=>Promise<React.ReactNode>;
  return renderToStaticMarkup(await page({params:Promise.resolve({schoolId:id})}));
 }
 return {act,render,calls,api};
}
test('private exact route renders current school context and waits for client hydration',async()=>{
 const f=fixture(),html=await f.render();
 assert.match(html,/Reviewed school accent/);assert.match(html,/Synthetic school/);assert.match(html,/synthetic-school/);
 assert.match(html,/Asia\/Kolkata/);assert.match(html,/en-in/);assert.match(html,/Private/);
 assert.match(html,/<fieldset[^>]+disabled=""/);assert.doesNotMatch(html,/Confirm this exact school accent change/);
 assert.deepEqual(f.calls.map(c=>c.method),['GET']);
 await assert.rejects(()=>fixture({grant:false}).render(),/not found/);
 await assert.rejects(()=>fixture().render(other),/not found/);
});
test('one reviewed CAS and fresh full readback, with no repeat after success',async()=>{
 const f=fixture(),r=await f.act('review');assert.equal(r.kind,'reviewed');assert.equal(r.target,target);
 assert.deepEqual(f.calls.map(c=>c.method),['GET']);
 assert.equal((await f.act('confirm',r)).kind,'saved');
 assert.deepEqual(f.calls.map(c=>c.method),['GET','GET','PUT','GET']);
 assert.equal((await f.act('confirm',{kind:'saved'})).kind,'unavailable');
 assert.equal(f.calls.length,4);
});
test('missing review, changed target, duplicate fields, origin and session mismatch prevent PUT',async()=>{
 for(const op of ['confirm','review']){
  const f=fixture({origin:'https://outside.test'});assert.notEqual((await f.act(op)).kind,'saved');assert.equal(f.calls.length,0);
 }
 const f=fixture(),r=await f.act('review');
 for(const alter of [(v:FormData)=>v.delete('confirmed'),(v:FormData)=>v.append('target',target),(v:FormData)=>v.set('target','#111111')]){
  assert.notEqual((await f.act('confirm',r,alter)).kind,'saved');
 }
 assert.equal((await f.act('confirm',{kind:'reviewed',target,reviewProof:'f'.repeat(64)})).kind,'unavailable');
 assert.equal((await f.act('confirm',r,undefined,'e'.repeat(64))).kind,'unavailable');
 assert.ok(f.calls.every(c=>c.method==='GET'));
});
test('changed review or grant revocation before confirm makes zero writes; bad receipt or changed readback is uncertain',async()=>{
 const stale=fixture({reply:n=>good(n===1?before:{...before,locale:'fr-FR'})});
 assert.equal((await stale.act('confirm',await stale.act('review'))).kind,'unavailable');
 assert.ok(stale.calls.every(c=>c.method==='GET'));
 const denied=fixture({members:n=>n<3?[{id:school,slug:before.slug,permissions:['schools.brand.configure']}]:[]});
 assert.equal((await denied.act('confirm',await denied.act('review'))).kind,'unavailable');
 assert.ok(denied.calls.every(c=>c.method==='GET'));
 for(const bad of ['receipt','readback']){
  const f=fixture({reply:(n,method)=>good(n<=2?before:bad==='receipt'&&method==='PUT'?{...after,locale:'fr-FR'}:n===4?{...after,publicEnabled:true}:after)});
  const result=await f.act('confirm',await f.act('review'));assert.equal(result.kind,'unconfirmed');
  await f.act('confirm',result);assert.equal(f.calls.filter(c=>c.method==='PUT').length,1);
 }
});
test('strict native reply rejects missing cache, duplicate JSON keys and wrong/extra context',async()=>{
 const f=fixture();
 for(const bad of [
  Response.json(before),good({...before,schoolId:other}),good({...before,extra:true}),
  new Response(JSON.stringify(before).replace('"brandRevision":5','"brandRevision":5.0'),{headers:h}),
  new Response(JSON.stringify(before).replace('"brandRevision":5','"brandRevision":5,"brandRevision":5'),{headers:h}),
  new Response(JSON.stringify(before),{headers:{...h,'Content-Length':'1'}}),
  new Response(JSON.stringify(before),{headers:{...h,'Cache-Control':'no-store, public'}}),
 ])await assert.rejects(()=>f.api.exactAccentReply(bad,school));
});

test('mixed-case UUID alias or any noncanonical membership ID closes authority before native read',async()=>{
 const member={id:school,slug:before.slug,displayName:before.displayName,permissions:['schools.brand.configure']};
 for(const rows of [[member,{...member,id:school.toUpperCase()}],[member,{...member,id:other.toUpperCase()}]]){
  const f=fixture({members:()=>rows});
  assert.equal((await f.act('review')).kind,'unavailable');
  await assert.rejects(()=>f.render(),/not found/);
  assert.equal(f.calls.length,0);
 }
});
test('two valid reviewed confirmations race preflight but only one local PUT dispatches',{timeout:5000},async()=>{
 let acknowledge!:()=>void,release!:()=>void,committed=false;
 const started=new Promise<void>(r=>{acknowledge=r;});
 const continuePut=new Promise<void>(r=>{release=r;});
 const f=fixture({reply:async(_n,method)=>{
  if(method==='PUT'){acknowledge();await continuePut;committed=true;return good(after);}
  return good(committed?after:before);
 }});
 const review=await f.act('review');assert.equal(review.kind,'reviewed');
 const first=f.act('confirm',review);
 await started;
 try{
  const second=await f.act('confirm',review);
  assert.equal(second.kind,'unconfirmed');
  assert.equal(f.calls.filter(c=>c.method==='PUT').length,1);
 }finally{release();}
 assert.equal((await first).kind,'saved');
 // A valid earlier proof cannot re-dispatch even if an erroneous transport
 // presents the same old snapshot after a completed/uncertain local attempt.
 committed=false;
 assert.equal((await f.act('confirm',review)).kind,'unconfirmed');
 assert.equal(f.calls.filter(c=>c.method==='PUT').length,1);
});
