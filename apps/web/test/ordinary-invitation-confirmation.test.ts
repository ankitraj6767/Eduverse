import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync,existsSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import * as React from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {bindInvitationDisclosure,createInvitationDisclosure,type OrdinaryInviteDisclosure} from '../lib/ordinary-invitation-disclosure.ts';
import type {InviteState} from '../app/workspace/[schoolId]/invitations/actions.ts';
const school='4b015a56-bceb-48ae-bdcd-536e529ee9e6',id='22a2bc75-3b94-4427-bde4-cc46b70cfd58',code='x'.repeat(43);
const receipt={id,token:code,expiresAt:'2028-01-02T03:04:05Z'},origin='https://eduverse.test',token='synthetic-manager';
const path='/api/v1/schools/'+school+'/member-invites',members='/api/v1/me/schools',granted={id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions:['schools.roles.manage']};
const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url),route='app/workspace/[schoolId]/invitations/';
type Options={member?:(n:number)=>Response;reply?:()=>Response;current?:()=>string;origin?:string};
function fixture(opts:Options={}){
 const calls:{path:string;method:string}[]=[],modules=new Map<string,Record<string,unknown>>();let reads=0;
 const fetcher:typeof fetch=async(url,init)=>{
   assert.ok(url instanceof URL);assert.equal(url.origin,'http://127.0.0.1:8080');assert.equal(url.search,'');
   assert.equal(init?.redirect,'error');assert.equal(init?.cache,'no-store');assert.equal(new Headers(init?.headers).get('authorization'),'Bearer '+token);
   const p=url.pathname,method=init?.method??'GET';calls.push({path:p,method});
   if(p===members){assert.equal(method,'GET');return opts.member?.(++reads)??Response.json([granted]);}
   if(method==='POST'){assert.equal(p,path);assert.deepEqual(JSON.parse(String(init?.body)),{email:'synthetic@example.test'});}
   else {assert.equal(method,'DELETE');assert.equal(p,path+'/'+id);assert.equal(init?.body,undefined);}
   return opts.reply?.()??(method==='POST'?Response.json(receipt,{status:201,headers:{'Cache-Control':'no-store'}}):new Response(null,{status:204}));
 };
 function load(file:string):Record<string,unknown>{
   if(file.endsWith('/lib/auth.ts'))return {appOrigin:()=>origin,sessionToken:async()=>opts.current?.()??token};
   const cached=modules.get(file);if(cached)return cached;
   const out=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,compilerOptions:{module:ts.ModuleKind.CommonJS,
    jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
   assert.deepEqual(out.diagnostics,[]);const mod={exports:{}};modules.set(file,mod.exports);
   compileFunction(out.outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
     if(name==='server-only')return {};
     if(name==='next/headers')return {headers:async()=>new Headers({origin:opts.origin??origin})};
     if(!name.startsWith('.'))return external(name);
     const local=resolve(dirname(file),name);for(const p of [local,local+'.ts',local+'.tsx'])if(existsSync(p)&&(p.endsWith('.ts')||p.endsWith('.tsx')))return load(p);
     throw Error('Unexpected dependency '+name);
   },mod,mod.exports,fetcher,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
   return mod.exports;
 }
 const {changeInvitation}=load(resolve(web,route+'actions.ts')) as typeof import('../app/workspace/[schoolId]/invitations/actions');
 async function act(operation:'issue'|'revoke',previous:InviteState={kind:'idle'},alter?:(f:FormData)=>void){
   const form=new FormData();
   if(operation==='issue')form.set('email','synthetic@example.test');
   else{form.set('inviteId',id);form.set('confirmed','yes');}
   alter?.(form);return changeInvitation(school,operation,previous,form);
 }
 return {act,calls};
}
test('ordinary receipt confirms exact single 201 no-store or native 204 and complete current manager',async()=>{
 const issue=fixture(),result=await issue.act('issue');assert.equal(result.kind,'issued');assert.equal(result.invitation?.id,id);assert.equal(result.invitation?.token===code,true);
 assert.deepEqual(issue.calls,[{path:members,method:'GET'},{path,method:'POST'},{path:members,method:'GET'}]);
 const revoke=fixture();assert.equal((await revoke.act('revoke')).kind,'revoked');
 assert.deepEqual(revoke.calls,[{path:members,method:'GET'},{path:path+'/'+id,method:'DELETE'},{path:members,method:'GET'}]);
});
test('partial, wrong-status, cacheable or extra-field issue never discloses code or retries',async()=>{
 const h={'Cache-Control':'no-store','Content-Type':'application/json'};
 for(const reply of [
  ()=>Response.json(receipt,{status:200,headers:h}),
  ()=>Response.json(receipt,{status:201}),
  ()=>Response.json({...receipt,email:'private'},{status:201,headers:h}),
  ()=>Response.json({...receipt,id:id.toUpperCase()},{status:201,headers:h}),
  ()=>new Response(JSON.stringify(receipt).replace('"id":','"id":"'+id+'","id":'),{status:201,headers:h}),
  ()=>new Response(JSON.stringify(receipt),{status:201,headers:{...h,'Content-Range':'items 0-1/2'}}),
  ()=>new Response(JSON.stringify(receipt),{status:201,headers:{...h,'Content-Length':'1'}}),
  ()=>new Response(JSON.stringify(receipt),{status:201,headers:{...h,'Cache-Control':'no-store,public'}}),
  ()=>{throw Error('synthetic lost response');},
 ]){
   const f=fixture({reply}),r=await f.act('issue');assert.equal(r.kind,'unconfirmed');assert.equal(r.invitation,undefined);
   assert.equal(JSON.stringify(r).includes(code),false);assert.equal((await f.act('issue',r)).kind,'unconfirmed');
   assert.equal(f.calls.filter(c=>c.method==='POST').length,1);
 }
 for(const reply of [()=>new Response(null,{status:202}),()=>new Response(null,{status:204,headers:{'Content-Range':'items 0-1/2'}}),()=>new Response(null,{status:204,headers:{Age:'12'}})]){
   const f=fixture({reply}),r=await f.act('revoke');assert.equal(r.kind,'unconfirmed');await f.act('revoke',r);
   assert.equal(f.calls.filter(c=>c.method==='DELETE').length,1);
 }
 const absent=fixture({reply:()=>new Response(null,{status:404})});assert.equal((await absent.act('revoke')).kind,'error');
});
test('invalid origin/duplicates/unknown authority and pre/post session loss never leak a code',async()=>{
 const bad=fixture({origin:'https://outside.test'});assert.equal((await bad.act('issue')).kind,'error');assert.deepEqual(bad.calls,[]);
 for(const alter of [(f:FormData)=>f.append('inviteId',id),(f:FormData)=>f.set('inviteId',id.toUpperCase()),(f:FormData)=>f.delete('confirmed')]){
  const f=fixture();assert.equal((await f.act('revoke',undefined,alter)).kind,'error');assert.deepEqual(f.calls,[]);
 }
 const partial=fixture({member:()=>Response.json([granted],{status:206})});assert.equal((await partial.act('issue')).kind,'error');
 assert.ok(partial.calls.every(c=>c.method==='GET'));
 const dup=fixture({member:()=>Response.json([granted,granted])});assert.equal((await dup.act('issue')).kind,'error');assert.ok(dup.calls.every(c=>c.method==='GET'));
 const denied=fixture({member:n=>Response.json([n===1?granted:{...granted,permissions:[]}])});const late=await denied.act('issue');
 assert.equal(late.kind,'unconfirmed');assert.equal(late.invitation,undefined);
 let actor=token;const swapped=fixture({current:()=>actor,reply:()=>{actor='other';return Response.json(receipt,{status:201,headers:{'Cache-Control':'no-store'}});}});
 const lost=await swapped.act('issue');assert.equal(lost.kind,'unconfirmed');assert.equal(lost.invitation,undefined);assert.equal(swapped.calls.at(-1)?.method,'POST');
});
test('one-time disclosure clears visible value on hide, pagehide, hidden tab and cleanup; late results cannot repaint',()=>{
 let shown:OrdinaryInviteDisclosure|undefined,domCode='';
 const disclosure=createInvitationDisclosure(value=>{shown=value;domCode=value.token;},()=>{shown=undefined;domCode='';});
 const win=new EventTarget(),doc=Object.assign(new EventTarget(),{visibilityState:'visible'});
 const dispose=bindInvitationDisclosure(disclosure,win as unknown as Window,doc as unknown as Document);
 let epoch=disclosure.begin();assert.equal(disclosure.receive(epoch,receipt,true),true);assert.equal(domCode===code,true);
 assert.equal(disclosure.receive(epoch,receipt,true),false);disclosure.clear();assert.equal(shown,undefined);assert.equal(domCode,'');
 epoch=disclosure.begin();win.dispatchEvent(new Event('pagehide'));assert.equal(disclosure.receive(epoch,receipt,true),false);
 epoch=disclosure.begin();doc.visibilityState='hidden';doc.dispatchEvent(new Event('visibilitychange'));assert.equal(disclosure.receive(epoch,receipt,false),false);assert.equal(domCode,'');
 doc.visibilityState='visible';epoch=disclosure.begin();assert.equal(disclosure.receive(epoch,receipt,true),true);
 dispose();assert.equal(shown,undefined);assert.equal(domCode,'');assert.equal(disclosure.receive(epoch,receipt,true),false);
});

type Callback=(previous:InviteState,form:FormData)=>Promise<InviteState>;
function renderForm(hydrated?:boolean){
 const file=new URL('../app/workspace/[schoolId]/invitations/form.tsx',import.meta.url);
 const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,reportDiagnostics:true,compilerOptions:{
   module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
 assert.deepEqual(diagnostics,[]);const m={exports:{}},callbacks:Callback[]=[],submits:Array<(event:{preventDefault:()=>void})=>void>=[];
 const win=new EventTarget(),doc=Object.assign(new EventTarget(),{visibilityState:'visible'});let calls=0;
 const runtime=external('react/jsx-runtime') as typeof import('react/jsx-runtime');
 const capture=(make:typeof runtime.jsx)=>((...args:Parameters<typeof runtime.jsx>)=>{
   const [type,props]=args;
   if(type==='form'&&props&&typeof props==='object'&&'onSubmit' in props&&typeof props.onSubmit==='function')submits.push(props.onSubmit as typeof submits[number]);
   return make(...args);
 });
 const react={...React,...(hydrated?{
   useSyncExternalStore:()=>true,useEffect:(effect:()=>unknown)=>{effect();},
   useState:(initial?:unknown)=>[typeof initial==='function'?initial():initial,()=>{}],
   useActionState:(callback:Callback,initial:InviteState)=>{callbacks.push(callback);return [initial,()=>{},false];}
 }: {})};
 const deps:Record<string,unknown>={react,'react/jsx-runtime':{...runtime,jsx:capture(runtime.jsx),jsxs:capture(runtime.jsxs)},
   './actions':{changeInvitation:async()=>{calls++;return {kind:'issued',invitation:receipt,message:'Synthetic success'};}},
   '../../../../lib/ordinary-invitation-disclosure':{bindInvitationDisclosure,createInvitationDisclosure}};
 compileFunction(outputText,['require','module','exports','window','document'],{filename:file.pathname})((name:string)=>{
   if(name in deps)return deps[name];if(!name.startsWith('.'))return external(name);assert.fail('Unexpected dependency '+name);
 },m,m.exports,win,doc);
 const {InvitationForms}=m.exports as typeof import('../app/workspace/[schoolId]/invitations/form');
 const html=renderToStaticMarkup(React.createElement(InvitationForms,{school}));
 return {html,callbacks,win,doc,calls:()=>calls,submit(index:number){let prevented=false;submits[index]({preventDefault:()=>{prevented=true;}});return !prevented;}};
}
test('ordinary invite forms wait for hydration and local action status strips the credential',async()=>{
 for(let reload=0;reload<2;reload++){
   const {html}=renderForm();assert.equal((html.match(/<fieldset[^>]+disabled=""/g)??[]).length,2);
   assert.match(html,/<button[^>]+disabled=""[^>]*>Create invitation/);assert.match(html,/<button[^>]+disabled=""[^>]*>Revoke invitation/);
 }
 const form=renderForm(true);assert.doesNotMatch(form.html,/<fieldset[^>]+disabled=""/);assert.equal(form.callbacks.length,2);
 assert.equal(form.submit(0),true);
 const result=await form.callbacks[0]({kind:'idle'},new FormData());assert.equal(form.calls(),1);assert.equal(result.kind,'issued');assert.equal(result.invitation,undefined);assert.equal(JSON.stringify(result).includes(code),false);
});
test('a hidden or invalidated accepted submit cannot dispatch when React invokes the deferred action',async()=>{
 for(const operation of [0,1]){
   for(const invalidate of ['pagehide','hidden']){
     const form=renderForm(true);assert.equal(form.submit(operation),true);
     if(invalidate==='pagehide')form.win.dispatchEvent(new Event('pagehide'));
     else {form.doc.visibilityState='hidden';form.doc.dispatchEvent(new Event('visibilitychange'));form.doc.visibilityState='visible';}
     const result=await form.callbacks[operation]({kind:'idle'},new FormData());
     assert.equal(form.calls(),0);assert.equal(result.kind,'unconfirmed');assert.equal(result.invitation,undefined);
   }
 }
 const hidden=renderForm(true);hidden.doc.visibilityState='hidden';assert.equal(hidden.submit(0),false);assert.equal(hidden.calls(),0);
});
test('private invitation form retains same-origin referrer for strict Origin checks',()=>{
 const page=readFileSync(new URL('../app/workspace/[schoolId]/invitations/page.tsx',import.meta.url),'utf8');
 assert.match(page,/referrer:'same-origin'/);assert.match(page,/robots: \{ index: false, follow: false \}/);
});
