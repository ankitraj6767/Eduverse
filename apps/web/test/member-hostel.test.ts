import assert from 'node:assert/strict';
import test from 'node:test';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import { memberHostelAllocation, memberHostelQuery, memberHostelUrl } from '../lib/member-hostel-contracts.ts';
import { openHostelSelection, sealHostelSelection } from '../lib/member-hostel-ticket.ts';
import { sealTransportSelection } from '../lib/member-transport-ticket.ts';

const school = 'c668f228-e88b-4607-b77d-351ad7c33882';
const child = '077a5470-a74f-4535-8a67-4c93b12f8b08';
const other = '3aa50d22-daa6-4a65-9de7-db6c0f763570';
const row = { buildingLabel: 'Fixture building', roomLabel: '<b>Fixture room</b>', bedCode: 'BED_A-1', allocatedOn: '2026-11-26' };
test('members see only labels, a canonical bed code and the school-local allocation date', () => {
  const output = memberHostelAllocation.parse({ ...row, roomId: other, studentId: child, roommates: ['Private'], address: 'Private' });
  assert.deepEqual(output, row);
  assert.ok(!memberHostelAllocation.safeParse({ ...row, bedCode: 'A.1' }).success);
  assert.ok(!memberHostelAllocation.safeParse({ ...row, allocatedOn: '2026-11-26T00:00:00Z' }).success);
  assert.ok(!memberHostelAllocation.safeParse({ ...row, roomLabel: '\u0000X' }).success);
});
test('opaque child room selection is tenant/session/purpose bound and raw learner navigation is rejected', async () => {
  const key = Buffer.alloc(32, 112), token = 'local synthetic boarding member';
  const selection = { kind: 'child' as const, studentId: child, after: other };
  const ticket = await sealHostelSelection(key, token, school, selection);
  assert.ok(!ticket.includes(child) && !ticket.includes(other));
  assert.deepEqual(await openHostelSelection(key, ticket, token, school), selection);
  assert.equal(await openHostelSelection(key, ticket, token + '2', school), null);
  assert.equal(await openHostelSelection(key, ticket, token, other), null);
  assert.equal(await openHostelSelection(key, await sealTransportSelection(key, token, school, selection), token, school), null);
  assert.ok(!memberHostelQuery.safeParse({ view: 'children', child }).success);
  assert.ok(!memberHostelQuery.safeParse({ view: 'self', selection: ticket }).success);
  assert.ok(memberHostelQuery.safeParse({ view: 'children', selection: ticket }).success);
  assert.equal(memberHostelUrl(school, 'children', ticket), '/workspace/' + school + '/my-hostel?view=children&selection=' + ticket);
});


test('a boarding allocation opened from a later guardian chooser returns to that freshly verified chooser page', async () => {
  const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
  const key=Buffer.alloc(32,23), token='synthetic-family-boarding';
  const membership='/api/v1/me/schools', api='/api/v1/schools/'+school, cap=api+'/my-hostel/capabilities';
  const linked=api+'/my-children', app='/workspace/'+school+'/my-hostel';
  const roster=Array.from({length:26},(_,index)=>({studentId:'1da772ef-6fe0-4eac-8d92-'+String(index+1).padStart(12,'0'),
    displayName:'Synthetic child '+(index+1)}));
  const after=roster[23]!.studentId, selected=roster[24]!, sibling=roster[25]!;
  const exact=api+'/my-hostel/children/'+selected.studentId+'/allocation';
  const calls:string[]=[];
  let linkedNow=roster;
  const denied=new Error('synthetic scope denied');
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,'http://127.0.0.1:8080');
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname+url.search);
    if(url.pathname===membership)return Response.json([{id:school,slug:'synthetic-school',displayName:'Fixture school'}]);
    if(url.pathname===cap)return Response.json({enabled:true});
    if(url.pathname===linked){
      assert.equal(url.searchParams.get('limit'),'25');
      const cursor=url.searchParams.get('after');
      return Response.json(linkedNow.filter(({studentId})=>!cursor||studentId>cursor).slice(0,25));
    }
    assert.equal(url.pathname,exact);
    return Response.json(row);
  };
  const files=new Map<string,Record<string,unknown>>();
  function load(file:string):Record<string,unknown>{
    const prior=files.get(file);
    if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};
    files.set(file,mod.exports);
    const from=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound(){throw denied;},redirect(){throw denied;}};
      if(name==='next/link')return ({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children);
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,key:()=>key};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      from,mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return mod.exports;
  }
  const {default:Page}=load(resolve(web,'app/workspace/[schoolId]/my-hostel/page.tsx')) as
    typeof import('../app/workspace/[schoolId]/my-hostel/page.tsx');
  const render=(query:Record<string,string>)=>Page({params:Promise.resolve({schoolId:school}),
    searchParams:Promise.resolve(query)}).then(renderToStaticMarkup);
  const follow=(html:string,label:string)=>{
    const found=[...html.matchAll(/<a ([^>]+)>([^<]+)<[/]a>/g)].find(([,attrs,text])=>
      text===label||attrs.includes('aria-label="'+label+'"'));
    assert.ok(found,label);
    const href=found[1]!.match(/href="([^"]+)"/)?.[1];
    assert.ok(href);
    const target=new URL(href.replaceAll('&amp;','&'),'https://fixture.example');
    assert.equal(target.pathname,app);
    return Object.fromEntries(target.searchParams);
  };
  const first=await render({view:'children'});
  const later=follow(first,'Next page');
  const chosenPage=await render(later);
  assert.match(chosenPage,new RegExp(sibling.displayName));
  const selectedLink=follow(chosenPage,'View boarding bed for '+selected.displayName);
  const assigned=await render(selectedLink);
  assert.match(assigned,/Assigned boarding bed for Synthetic child 25/);
  assert.match(assigned,/BED_A-1/);
  const back=follow(assigned,'Choose another linked child');
  assert.equal(back.view,'children');
  assert.ok(back.selection,'a later chooser return must retain its existing opaque page selection');
  assert.ok(!back.selection.includes(selected.studentId)&&!back.selection.includes(after));
  assert.deepEqual(await openHostelSelection(key,back.selection,token,school),{kind:'page',after});
  const originReads=[membership,cap,linked+'?limit=25&after='+after];
  assert.deepEqual(calls.splice(0),[membership,cap,linked+'?limit=25',...originReads,...originReads,exact]);

  linkedNow=roster.filter(({studentId})=>studentId!==selected.studentId);
  const returned=await render(back);
  assert.match(returned,new RegExp(sibling.displayName));
  assert.doesNotMatch(returned,/Synthetic child 25|BED_A-1/);
  assert.deepEqual(calls.splice(0),originReads);
  assert.deepEqual(follow(returned,'First page'),{view:'children'});
  await assert.rejects(render(selectedLink),denied);
  assert.deepEqual(calls.splice(0),originReads);
});
