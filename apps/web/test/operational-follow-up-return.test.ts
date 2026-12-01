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
import {openOwnFollowUp,sealOwnFollowUp} from '../lib/operational-follow-ups-ticket.ts';
import type {FollowUpRow} from '../lib/operational-follow-ups-contracts.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'f90a1000-0000-4000-8000-'+String(n).padStart(12,'0');
const school=id(1),other=id(2),item=id(11),anchor=id(10),date='2026-12-02';
const app='/workspace/'+school+'/my-operational-follow-ups',origin='http://127.0.0.1:8080';
const api='/api/v1/schools/'+school+'/staff-followups',member='/api/v1/me/schools',token='synthetic-follow-up-reader';
const key=new Uint8Array(32).fill(11),denied=new Error('Synthetic not found');
const list={screen:'list',state:'COMPLETED',after:{afterDueOn:date,afterId:anchor}} as const;
const record:FollowUpRow={id:item,kind:'REVIEW_SUPPLY_LEVEL',priority:'NORMAL',dueOn:date,timezone:'Asia/Kolkata',state:'COMPLETED',revision:2};

function fixture({permission=true,actor=token}:{permission?:boolean;actor?:string}={}){
  const calls:string[]=[],modules=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.body,undefined);
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+actor);
    calls.push(url.pathname+url.search);
    if(url.pathname===member)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',
      permissions:permission?['staff_followups.own']:[]}]);
    if(url.pathname===api+'/capabilities')return Response.json({schoolToday:'2026-11-27',timezone:record.timezone,latestDueOn:'2027-02-25'});
    if(url.pathname===api+'/mine'){
      assert.deepEqual(Object.fromEntries(url.searchParams),{state:'COMPLETED',limit:'31',afterDueOn:date,afterId:anchor});
      return Response.json([record]);
    }
    assert.equal(url.search,'');
    assert.equal(url.pathname,api+'/mine/'+item);
    return Response.json(record);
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
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>actor,key:()=>key};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',null,children)};
      if(name.endsWith('/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(name==='./review')return {ChangeFollowUpReview:()=>assert.fail('Read-only item must not include changes'),
        CreateFollowUpReview:()=>assert.fail('Read-only journey must not include create')};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/my-operational-follow-ups/page.tsx')) as
    typeof import('../app/workspace/[schoolId]/my-operational-follow-ups/page.tsx');
  return {calls,async render(selection:string){return renderToStaticMarkup(await route.default(
    {params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve({selection})}));}};
}
function selection(html:string,label:string){
  const href=html.match(new RegExp('href="([^"]+)"[^>]*>'+label+'</a>'))?.[1];
  assert.ok(href,'Missing link: '+label);
  const link=new URL(href,origin);
  assert.equal(link.pathname,app);
  assert.ok(link.searchParams.has('selection'));
  assert.doesNotMatch(link.href,new RegExp(item+'|'+anchor));
  return link.searchParams.get('selection')!;
}

test('same staff member can return from an exact follow-up to the original filtered page without any extra read or write',async()=>{
  const f=fixture(),listToken=await sealOwnFollowUp(key,token,school,list);
  const listed=await f.render(listToken),detailToken=selection(listed,'Review supply level');
  const detail=await f.render(detailToken);
  assert.match(detail,/Exact follow-up/);
  assert.match(detail,/Marked complete/);
  const returnToken=selection(detail,'Back to this follow-up list');
  assert.deepEqual(await openOwnFollowUp(key,token,school,returnToken),list);
  assert.equal(await openOwnFollowUp(key,token,other,returnToken),null);
  assert.equal(await openOwnFollowUp(key,'different-synthetic-account',school,returnToken),null);
  assert.match(await f.render(returnToken),/Review supply level/);
  const cap=api+'/capabilities',paginated=api+'/mine?state=COMPLETED&limit=31&afterDueOn='+date+'&afterId='+anchor;
  assert.deepEqual(f.calls,[member,cap,paginated,member,cap,api+'/mine/'+item,member,cap,paginated]);

  const noGrant=fixture({permission:false});
  await assert.rejects(noGrant.render(returnToken),denied);
  assert.deepEqual(noGrant.calls,[member]);
  const otherActor=fixture({actor:'different-synthetic-account'});
  await assert.rejects(otherActor.render(returnToken),denied);
  assert.deepEqual(otherActor.calls,[member,cap]);
});

test('pre-existing direct own detail has no invented list context',async()=>{
  const f=fixture(),legacy=await sealOwnFollowUp(key,token,school,{screen:'detail',id:item});
  const html=await f.render(legacy);
  assert.match(html,/Exact follow-up/);
  assert.doesNotMatch(html,/Back to this follow-up list/);
  assert.deepEqual(f.calls,[member,api+'/capabilities',api+'/mine/'+item]);
});
