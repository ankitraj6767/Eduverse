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

type DueFixture={
  rows:FollowUpRow[];today:string;latest:string;timezone:string;listStatus?:number;exact?:FollowUpRow;
};
function fixture({permission=true,actor=token,due}:{permission?:boolean;actor?:string;due?:DueFixture}={}){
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
    if(url.pathname===api+'/capabilities')return Response.json({
      schoolToday:due?.today??'2026-11-27',timezone:due?.timezone??record.timezone,latestDueOn:due?.latest??'2027-02-25',
    },{headers:{'Cache-Control':'no-store'}});
    if(url.pathname===api+'/mine'){
      if(due){
        const {state,limit,afterDueOn,afterId}=Object.fromEntries(url.searchParams);
        assert.equal(state,'OPEN');
        assert.equal(limit,'31');
        assert.equal(Boolean(afterDueOn),Boolean(afterId));
        const rows=due.rows.filter(row=>!afterDueOn||row.dueOn+'|'+row.id>afterDueOn+'|'+afterId).slice(0,31);
        return Response.json(rows,{status:due.listStatus??200,headers:{'Cache-Control':'no-store'}});
      }
      assert.deepEqual(Object.fromEntries(url.searchParams),{state:'COMPLETED',limit:'31',afterDueOn:date,afterId:anchor});
      return Response.json([record],{headers:{'Cache-Control':'no-store'}});
    }
    assert.equal(url.search,'');
    assert.equal(url.pathname,api+'/mine/'+(due?.exact?.id??item));
    return Response.json(due?.exact??record,{headers:{'Cache-Control':'no-store'}});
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
  return {calls,async render(selection?:string){return renderToStaticMarkup(await route.default(
    {params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(selection?{selection}:{})}));}};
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
  assert.deepEqual(f.calls,[member,cap,paginated,member,cap,
    member,cap,api+'/mine/'+item,member,cap,member,cap,paginated,member,cap]);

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
  assert.deepEqual(f.calls,[member,api+'/capabilities',api+'/mine/'+item,member,api+'/capabilities']);
});

const schoolClock={today:'2026-11-27',latest:'2027-02-25',timezone:'Asia/Kolkata'};
const dueView={screen:'list',state:'OPEN',due:{schoolToday:schoolClock.today,timezone:schoolClock.timezone}} as const;
const ownOpen=(n:number,dueOn:string,kind:FollowUpRow['kind']='CHECK_SHARED_EQUIPMENT'):FollowUpRow=>
  ({...record,id:id(n),dueOn,kind,state:'OPEN',revision:1});

test('due view only paginates when the complete ordered native page has a due lookahead',async()=>{
  const onToday=ownOpen(50,schoolClock.today,'PREPARE_SHARED_MATERIALS');
  const later=ownOpen(51,'2026-11-28','CHECK_RESOURCE_RETURN');
  const cap=api+'/capabilities',current=api+'/mine?state=OPEN&limit=31';
  const raw=Array.from({length:30},(_,i)=>ownOpen(i+100,'2026-11-26'));
  const f=fixture({due:{...schoolClock,rows:[...raw,onToday,later],
    exact:{...onToday,state:'COMPLETED',revision:2}}});
  const initial=await f.render(),dueToken=selection(initial,'Due today and overdue');
  const first=await f.render(dueToken),nextToken=selection(first,'Next page');
  assert.doesNotMatch(first,/Prepare shared materials|Check resource return/);
  const after={afterDueOn:raw[29].dueOn,afterId:raw[29].id};
  assert.deepEqual(await openOwnFollowUp(key,token,school,nextToken),{...dueView,after});
  assert.equal(await openOwnFollowUp(key,'synthetic-other-staff',school,nextToken),null);
  assert.equal(await openOwnFollowUp(key,token,other,nextToken),null);
  const page=await f.render(nextToken);
  assert.match(page,/Prepare shared materials/);
  assert.doesNotMatch(page,/Check resource return|Next page/);
  assert.deepEqual(await openOwnFollowUp(key,token,school,selection(page,'First page')),dueView);
  const detail=await f.render(selection(page,'Prepare shared materials'));
  assert.match(detail,/Exact follow-up/);
  assert.match(detail,/Marked complete/);
  assert.deepEqual(await openOwnFollowUp(key,token,school,selection(detail,'Back to this follow-up list')),{...dueView,after});
  assert.deepEqual(f.calls,[member,cap,current,member,cap,member,cap,current,member,cap,member,cap,
    current+'&afterDueOn='+after.afterDueOn+'&afterId='+after.afterId,member,cap,member,cap,api+'/mine/'+onToday.id,member,cap]);

  const onlyFutureLookahead=fixture({due:{...schoolClock,rows:[...raw,later]}});
  const last=await onlyFutureLookahead.render(dueToken);
  assert.doesNotMatch(last,/Check resource return|Next page/);
  assert.deepEqual(onlyFutureLookahead.calls,[member,cap,current,member,cap]);

  const partial=fixture({due:{...schoolClock,rows:[...raw,later],listStatus:206}});
  await assert.rejects(partial.render(dueToken),/Incomplete own follow-up read/);
  assert.deepEqual(partial.calls,[member,cap,current]);
});

test('past school-clock cursor restarts the due view and invented non-OPEN due view is denied',async()=>{
  const cap=api+'/capabilities',current=api+'/mine?state=OPEN&limit=31';
  const tomorrow={today:'2026-11-28',latest:'2027-02-26',timezone:'Asia/Kolkata'};
  const f=fixture({due:{...tomorrow,rows:[ownOpen(44,tomorrow.today,'CHECK_RESOURCE_RETURN')]}});
  const state={...dueView,after:{afterDueOn:schoolClock.today,afterId:id(129)}};
  const html=await f.render(await sealOwnFollowUp(key,token,school,state));
  assert.match(html,/Check resource return/);
  assert.doesNotMatch(html,/First page/);
  assert.deepEqual(f.calls,[member,cap,current,member,cap]);
  const impossible=fixture({due:{...schoolClock,rows:[]}});
  await assert.rejects(impossible.render(await sealOwnFollowUp(key,token,school,{...dueView,state:'DISMISSED'})),denied);
  assert.deepEqual(impossible.calls,[member,cap]);
});
