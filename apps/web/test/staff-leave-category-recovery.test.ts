import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {openMyStaffLeave} from '../lib/my-staff-leave-ticket.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const school='f7250000-0000-4000-8000-000000000001';
const previous={id:'f7250000-0000-4000-8000-000000000002',label:'Synthetic previous category',code:'PREVIOUS'};
const other={id:'f7250000-0000-4000-8000-000000000003',label:'Synthetic alternative category',code:'OTHER'};
const origin='http://127.0.0.1:8080',actor='synthetic-own-leave-member',key=new Uint8Array(32).fill(18);
const member='/api/v1/me/schools',api='/api/v1/schools/'+school,cap=api+'/staff-leave/capabilities',categories=api+'/my-staff-leave/categories';
const denied=new Error('Synthetic not found');
const exactReads=[member,cap,categories+'?limit=25'];

function fixture(token=actor,duplicateLabels=false){
  const calls:string[]=[],modules=new Map<string,Record<string,unknown>>();
  let canRequest=true,includePrevious=true,loseAfterRead=false;
  const availableOther=duplicateLabels?{...other,label:previous.label}:other;
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.body,undefined);
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname+url.search);
    if(url.pathname===member)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions:['leave.request']}]);
    if(url.pathname===cap)return Response.json({canRequest,canReview:false,canConfigure:false,schoolToday:'2026-12-01'});
    assert.equal(url.pathname,categories);
    if(loseAfterRead)canRequest=false;
    return Response.json(includePrevious?[previous,availableOther]:[availableOther]);
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,
        ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,key:()=>key,appOrigin:()=>origin};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',null,children)};
      if(name.endsWith('/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(name==='./forms')return {StaffLeaveDraftForm:({category,categoryCode}:{category:string;categoryCode:string})=>
        createElement('form',{'data-draft':category,'data-category-code':categoryCode}),
        StaffLeaveWithdrawalForm:()=>assert.fail('Category selection is not withdrawal')};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/my-staff-leave/page.tsx')) as
    typeof import('../app/workspace/[schoolId]/my-staff-leave/page.tsx');
  const actions=()=>load(resolve(web,'app/workspace/[schoolId]/my-staff-leave/actions.ts')) as
    typeof import('../app/workspace/[schoolId]/my-staff-leave/actions');
  return {calls,removeCategory:()=>{includePrevious=false;},revoke:()=>{canRequest=false;},loseAfterCategoryRead:()=>{loseAfterRead=true;},
    async prepare(selection:string){
      calls.length=0;
      return actions().prepareMyStaffLeave({school,selection,startsOn:'2026-12-03',endsOn:'2026-12-04'});
    },async render(selection?:string){
    calls.length=0;
    return renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve({selection})}));
  }};
}
function selection(html:string,label:string){
  const href=Array.from(html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<\/a>/g))
    .find((match)=>match[2]===label)?.[1];
  assert.ok(href,'Missing link: '+label);
  const url=new URL(href,origin);
  assert.equal(url.pathname,'/workspace/'+school+'/my-staff-leave');
  assert.doesNotMatch(url.href,new RegExp(previous.id+'|'+other.id));
  return url.searchParams.get('selection')!;
}

test('a previously listed exact leave category that is no longer in the current page offers neutral choose-again recovery',async()=>{
  const f=fixture(),root=await f.render();
  const browse=selection(root,'Request leave');
  const picked=selection(await f.render(browse),previous.label+' ('+previous.code+')');
  assert.deepEqual(f.calls,exactReads);
  assert.match(await f.render(picked),/data-draft="Synthetic previous category"/);
  assert.deepEqual(f.calls,exactReads);

  f.removeCategory();
  const recovering=await f.render(picked);
  assert.match(recovering,/Could not confirm the selected leave category in the current list/);
  assert.doesNotMatch(recovering,/Synthetic previous category|Synthetic alternative category|Draft a leave request|data-draft/);
  assert.deepEqual(f.calls,exactReads);
  const fresh=selection(recovering,'Choose an available category');
  assert.deepEqual(await openMyStaffLeave(key,fresh,actor,school),{kind:'categories'});
  const list=await f.render(fresh);
  assert.match(list,/Synthetic alternative category/);
  assert.doesNotMatch(list,/Synthetic previous category|data-draft/);
  assert.deepEqual(f.calls,exactReads);

  f.revoke();
  await assert.rejects(f.render(picked),denied);
  assert.deepEqual(f.calls,exactReads.slice(0,2));
  const changedIdentity=fixture('different-synthetic-member');
  await assert.rejects(changedIdentity.render(picked),denied);
  assert.deepEqual(changedIdentity.calls,exactReads.slice(0,2));
});

test('same-label leave categories remain exact choices by their canonical codes through review',async()=>{
  const f=fixture(actor,true);
  const browse=selection(await f.render(),'Request leave');
  const page=await f.render(browse);
  const earlier=selection(page,previous.label+' ('+previous.code+')');
  const latter=selection(page,previous.label+' ('+other.code+')');
  assert.notEqual(earlier,latter);
  assert.deepEqual(await openMyStaffLeave(key,earlier,actor,school),{kind:'category',category:previous.id});
  assert.deepEqual(await openMyStaffLeave(key,latter,actor,school),{kind:'category',category:other.id});
  const draft=await f.render(latter);
  assert.match(draft,/data-draft="Synthetic previous category" data-category-code="OTHER"/);
  assert.doesNotMatch(draft,/data-category-code="PREVIOUS"/);
  const ready=await f.prepare(latter);
  assert.equal(ready.kind,'ready');
  if(ready.kind!=='ready') throw denied;
  assert.equal(ready.category,previous.label);
  assert.equal(ready.categoryCode,other.code);
  const review=await openMyStaffLeave(key,ready.selection,actor,school);
  assert.equal(review?.kind,'submit-review');
  if(review?.kind==='submit-review') assert.equal(review.category,other.id);
  assert.deepEqual(f.calls,[...exactReads,member,cap]);

  f.removeCategory();
  const missing=await f.prepare(earlier);
  assert.equal(missing.kind,'denied');
  assert.doesNotMatch(JSON.stringify(missing),/PREVIOUS|OTHER|Synthetic previous category|selection/);
  assert.deepEqual(f.calls,exactReads);

  const revoked=fixture(actor,true);
  revoked.loseAfterCategoryRead();
  const noGrant=await revoked.prepare(latter);
  assert.equal(noGrant.kind,'denied');
  assert.doesNotMatch(JSON.stringify(noGrant),/PREVIOUS|OTHER|Synthetic previous category|selection/);
  assert.deepEqual(revoked.calls,[...exactReads,member,cap]);
});
