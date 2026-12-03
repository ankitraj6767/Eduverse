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

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'afd248a5-cf00-4df7-a683-'+String(n).padStart(12,'0');
const school=id(1),categoryId=id(3),facilityId=id(4),after=id(30),request=id(31);
const origin='http://127.0.0.1:8080',token='synthetic-maintenance-reader',member='/api/v1/me/schools';
const api='/api/v1/schools/'+school+'/facilities',capability=api+'/maintenance/capabilities';
const review=api+'/categories/'+categoryId+'/items/'+facilityId+'/maintenance/requests';
const root='/workspace/'+school+'/facility-maintenance/'+categoryId+'/'+facilityId,detail=root+'/'+request;
const denied=new Error('Synthetic not found');
type Query=Record<string,string|string[]|undefined>;
const historical={id:request,kind:'LIGHTING',summary:'Synthetic historical entry',
  reportedAt:'2026-12-04T00:00:00Z',changedAt:'2026-12-05T00:00:00Z',state:'RESOLVED',revision:3};
const queue=[...Array.from({length:20},(_,i)=>({...historical,id:id(i+11),summary:'Earlier synthetic row'})),historical];

function fixture(mixed=false){
  const modules=new Map<string,Record<string,unknown>>(),calls:string[]=[];
  let canRead=true,knownOnly=false,exactStatus=200,terminal=true,listStatus=200;
  let listHeaders:HeadersInit={'Cache-Control':'no-store'};
  let detailHeaders:HeadersInit={'Cache-Control':'no-store'};
  const row=()=>terminal?historical:{...historical,state:'OPEN',revision:0};
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname+url.search);
    if(url.pathname===member)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions:[knownOnly?'facilities.maintenance.manage':'facilities.maintenance.read']}]);
    if(url.pathname===capability)return Response.json({canReport:false,canRead,canManage:knownOnly});
    if(url.pathname===review){
      assert.equal(url.searchParams.get('limit'),'21');
      const cursor=url.searchParams.get('after')??'';
      const physical=mixed?queue.map(item=>item.id===request?row():{...item,state:'OPEN',revision:0}):queue.map(item=>item.id===request?row():item);
      return Response.json(physical.filter(row=>row.id>cursor).slice(0,21),{status:listStatus,headers:listHeaders});
    }
    assert.equal(url.pathname,review+'/'+request);
    assert.equal(url.search,'','Queue cursors must never reach the exact record API');
    return [200,206].includes(exactStatus)?Response.json(row(),{status:exactStatus,headers:detailHeaders}):new Response(null,{status:exactStatus});
  };
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file); if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}}; modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name.endsWith('.module.css'))return {};
      if(!name.startsWith('.'))return external(name);
      if(name.endsWith('/my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',{},children)};
      if(name.endsWith('/form'))return {MaintenanceTriageForm:()=>knownOnly
        ?createElement('span',{},'Synthetic permitted known-ID triage')
        :assert.fail('No write controls for the read-only actor')};
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  type Page=(args:{params:Promise<{schoolId:string;categoryId:string;facilityId:string;requestId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
  const folder=resolve(web,'app/workspace/[schoolId]/facility-maintenance/[categoryId]/[facilityId]');
  const list=load(resolve(folder,'page.tsx')).default as Page;
  const record=load(resolve(folder,'[requestId]/page.tsx')).default as Page;
  return {calls,dropRead(){canRead=false;},setDetailStatus(status:number){exactStatus=status;},asOpen(){terminal=false;},
    setListEnvelope(status:number,headers:HeadersInit){listStatus=status;listHeaders=headers;},
    setDetailHeaders(headers:HeadersInit){detailHeaders=headers;},
    setManageOnly(){knownOnly=true;canRead=false;},
    async render(mode:'list'|'detail',search:Query={}){
      calls.length=0;
      return renderToStaticMarkup(await (mode==='list'?list:record)({
        params:Promise.resolve({schoolId:school,categoryId,facilityId,requestId:request}),searchParams:Promise.resolve(search),
      }));
    }};
}
function link(markup:string,label:string){
  const href=[...markup.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<\/a>/g)].find(([, ,text])=>text===label)?.[1];
  assert.ok(href,'Missing '+label);
  return new URL(href.replaceAll('&amp;','&'),origin);
}
const query=(url:URL)=>Object.fromEntries(url.searchParams);
const authorised=[member,capability];

test('an exact resolved maintenance record can return to the same authorized facility queue page',async()=>{
  const f=fixture(),first=await f.render('list');
  const next=link(first,'Next page');
  assert.equal(next.pathname,root);
  assert.deepEqual(query(next),{after});
  const later=await f.render('list',query(next));
  const selection=link(later,'Synthetic historical entry');
  assert.equal(selection.pathname,detail);
  const exact=await f.render('detail',query(selection));
  assert.match(exact,/Resolved · Revision 3/);
  assert.deepEqual(f.calls,[...authorised,review+'/'+request]);
  const back=link(exact,'Back to exact facility queue');
  assert.equal(back.pathname,root);
  assert.deepEqual(query(back),{after});
  assert.deepEqual(query(selection),{queueAfter:after});
  const restored=await f.render('list',query(back));
  assert.match(restored,/Synthetic historical entry/);
  assert.doesNotMatch(restored,/Earlier synthetic row/);
  assert.deepEqual(f.calls,[...authorised,review+'?limit=21&after='+after]);
  const canonical=link(await f.render('detail',{queueAfter:after.toUpperCase()}),'Back to exact facility queue');
  // Accepted navigation UUIDs use the same canonical lower-case comparison as the queue.
  assert.deepEqual(query(canonical),{after});
  f.dropRead();
  await assert.rejects(f.render('detail',query(selection)),err=>err===denied);
  assert.deepEqual(f.calls,authorised);
  await assert.rejects(f.render('list',query(back)),err=>err===denied);
  assert.deepEqual(f.calls,authorised);
});

test('missing, malformed, repeated, equal or later navigation hints do not block an exact maintenance read',async()=>{
  const f=fixture();
  for(const hint of [undefined,'not-a-cursor',[after,after],request,id(32)]){
    const exact=await f.render('detail',{queueAfter:hint});
    assert.match(exact,/Synthetic historical entry/);
    const back=link(exact,'Back to exact facility queue');
    assert.equal(back.pathname,root);
    assert.deepEqual(query(back),{});
    assert.deepEqual(f.calls,[...authorised,review+'/'+request]);
  }
  f.asOpen();
  const later=await f.render('list',{after});
  assert.deepEqual(query(link(later,'Synthetic historical entry')),{});
  const open=await f.render('detail',{queueAfter:after});
  assert.match(open,/Open · Revision 0/);
  assert.deepEqual(query(link(open,'Back to exact facility queue')),{});
  f.setDetailStatus(404);
  await assert.rejects(f.render('detail',{queueAfter:after}),err=>err===denied);
  assert.deepEqual(f.calls,[...authorised,review+'/'+request]);
});

test('recorded closed maintenance shows only terminal states on the current exact page and retains a next page through an empty filter',async()=>{
  const f=fixture(true),normal=await f.render('list');
  assert.match(normal,/Earlier synthetic row/);
  const closed=link(normal,'Show recorded closed requests on this page');
  assert.deepEqual(query(closed),{view:'closed'});
  const empty=await f.render('list',query(closed));
  assert.match(empty,/No closed requests were returned on this page/);
  assert.doesNotMatch(empty,/Earlier synthetic row|Synthetic historical entry/);
  assert.deepEqual(f.calls,[...authorised,review+'?limit=21']);
  const next=link(empty,'Next page');
  assert.deepEqual(query(next),{after,view:'closed'});
  const later=await f.render('list',query(next));
  assert.match(later,/Last recorded change/);
  assert.deepEqual(f.calls,[...authorised,review+'?limit=21&after='+after]);
  const open=link(later,'Synthetic historical entry');
  assert.equal(open.pathname,detail);
  assert.deepEqual(query(open),{queueView:'closed',queueAfter:after});
  const exact=await f.render('detail',query(open));
  assert.match(exact,/Resolved · Revision 3/);
  assert.deepEqual(f.calls,[...authorised,review+'/'+request]);
  const back=link(exact,'Back to recorded closed requests');
  assert.equal(back.pathname,root);
  assert.deepEqual(query(back),{after,view:'closed'});
});
test('unverified closed pages expose no statuses or next cursor and can retry the exact authorized selection',async()=>{
  const unverifiedEnvelopes:ReadonlyArray<readonly [number,HeadersInit]>=[
    [206,{'Cache-Control':'no-store'}],
    [200,{'Cache-Control':'no-store','Content-Range':'items 0-0/1'}],
    [200,{'Cache-Control':'public, max-age=60'}],
  ];
  for(const [status,headers] of unverifiedEnvelopes){
    const f=fixture(true);
    f.setListEnvelope(status,headers);
    const body=await f.render('list',{view:'closed',after});
    assert.match(body,/This page could not be verified/);
    assert.doesNotMatch(body,/No closed requests|Synthetic historical entry|Next page|First page/);
    assert.deepEqual(query(link(body,'Recheck this exact page')),{after,view:'closed'});
    assert.deepEqual(f.calls,[...authorised,review+'?limit=21&after='+after]);
  }
});
test('closed detail is not an access grant, does not project an open row and rejects incomplete exact replies',async()=>{
  const f=fixture(true);
  f.setDetailHeaders({'Cache-Control':'no-store','Content-Range':'items 0-0/1'});
  await assert.rejects(f.render('detail',{queueView:'closed',queueAfter:after}),/Incomplete maintenance history/);
  assert.deepEqual(f.calls,[...authorised,review+'/'+request]);
  f.setDetailHeaders({'Cache-Control':'no-store'});
  f.asOpen();
  await assert.rejects(f.render('detail',{queueView:'closed',queueAfter:after}),(error:unknown)=>error===denied);
  assert.deepEqual(f.calls,[...authorised,review+'/'+request]);
  f.dropRead();
  for(const mode of ['list','detail'] as const){
    await assert.rejects(f.render(mode,mode==='list'?{view:'closed'}:{queueView:'closed'}),(error:unknown)=>error===denied);
    assert.deepEqual(f.calls,authorised);
  }
});

test('known-ID triage manage-only does not grant the closed lane; ambiguous modes cannot reveal or mutate a record',async()=>{
  const f=fixture(true);
  for(const queueView of [['closed','closed'],'OPEN']){
    await assert.rejects(f.render('detail',{queueView}),(error:unknown)=>error===denied);
    assert.deepEqual(f.calls,[]);
  }
  f.setManageOnly();
  const page=await f.render('list');
  assert.match(page,/Synthetic permitted known-ID triage/);
  assert.doesNotMatch(page,/Show recorded closed requests|Synthetic historical entry/);
  assert.deepEqual(f.calls,authorised);
  await assert.rejects(f.render('list',{view:'closed'}),(error:unknown)=>error===denied);
  assert.deepEqual(f.calls,authorised);
  await assert.rejects(f.render('detail',{queueView:'closed'}),(error:unknown)=>error===denied);
  assert.deepEqual(f.calls,authorised);
});
