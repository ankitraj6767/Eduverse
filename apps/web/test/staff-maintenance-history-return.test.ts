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
import {openFacility} from '../lib/facility-ticket.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'afd248a5-cf00-4df7-a683-'+String(n).padStart(12,'0');
const school=id(1),categoryId=id(3),facilityId=id(4),after=id(30),request=id(31);
const origin='http://127.0.0.1:8080',token='synthetic-maintenance-reader',member='/api/v1/me/schools';
const api='/api/v1/schools/'+school+'/facilities',capability=api+'/maintenance/capabilities';
const review=api+'/categories/'+categoryId+'/items/'+facilityId+'/maintenance/requests';
const root='/workspace/'+school+'/facility-maintenance/'+categoryId+'/'+facilityId,detail=root+'/'+request;
const denied=new Error('Synthetic not found'),signedOut=new Error('Synthetic signed-out redirect'),put=review+'/'+request+'/state';
const fixtureKey=new Uint8Array(32).fill(47);
type Query=Record<string,string|string[]|undefined>;
const historical={id:request,kind:'LIGHTING',summary:'Synthetic historical entry',
  reportedAt:'2026-12-04T00:00:00Z',changedAt:'2026-12-05T00:00:00Z',state:'RESOLVED',revision:3};
const active={...historical,state:'OPEN',revision:0};
const queue=[...Array.from({length:20},(_,i)=>({...historical,id:id(i+11),summary:'Earlier synthetic row'})),historical];

function fixture(mixed=false){
  const modules=new Map<string,Record<string,unknown>>(),calls:string[]=[];
  let canRead=true,knownOnly=false,manager=false,exactStatus=200,terminal=true,listStatus=200,writeStatus=200;
  let current=active,reviewed=active,canReadSchedule=false;
  const writes:unknown[]=[],revalidations:string[]=[];
  let writeHeaders:HeadersInit={'Cache-Control':'no-store'};
  let listHeaders:HeadersInit={'Cache-Control':'no-store'};
  let detailHeaders:HeadersInit={'Cache-Control':'no-store'};
  let detailFailure:Error|undefined;
  const row=()=>terminal?historical:current;
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname+url.search);
    if(url.pathname===put){
      assert.equal(options?.method,'PUT');assert.equal(url.search,'');assert.equal(typeof options?.body,'string');
      const attempted=JSON.parse(options!.body as string) as {state:string;expectedRevision:number};
      writes.push(attempted);
      const changes={state:attempted.state,revision:attempted.expectedRevision+1};
      if(writeStatus===200)current={...current,...changes};
      return Response.json({id:request,...changes},{status:writeStatus,headers:writeHeaders});
    }
    assert.equal(options?.method,'GET');
    assert.equal(options?.body,undefined);
    if(url.pathname===member)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',
      permissions:[...(!knownOnly?['facilities.maintenance.read']:[]),...(manager||knownOnly?['facilities.maintenance.manage']:[]),
        ...(canReadSchedule?['facilities.reservations.read']:[])]}]);
    if(url.pathname===capability)return Response.json({canReport:false,canRead,canManage:manager||knownOnly});
    if(url.pathname===review){
      assert.equal(url.searchParams.get('limit'),'21');
      const cursor=url.searchParams.get('after')??'';
      const physical=mixed?queue.map(item=>item.id===request?row():{...item,state:'OPEN',revision:0}):queue.map(item=>item.id===request?row():item);
      return Response.json(physical.filter(row=>row.id>cursor).slice(0,21),{status:listStatus,headers:listHeaders});
    }
    assert.equal(url.pathname,review+'/'+request);
    assert.equal(url.search,'','Queue cursors must never reach the exact record API');
    if(detailFailure)throw detailFailure;
    return [200,202,206].includes(exactStatus)?Response.json(row(),{status:exactStatus,headers:detailHeaders}):new Response(null,{status:exactStatus});
  };
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file); if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}}; modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/cache')return {revalidatePath:(path:string)=>revalidations.push(path)};
      if(name==='next/headers')return {headers:async()=>new Headers({Origin:origin})};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(path:string)=>{assert.equal(path,'/workspace');throw signedOut;}};
      if(name.endsWith('.module.css'))return {};
      if(!name.startsWith('.'))return external(name);
      if(name.endsWith('/my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',{},children)};
      if(name.endsWith('/form'))return {MaintenanceTriageForm:({reloadUrl}:{reloadUrl?:string})=>knownOnly
        ?createElement('span',{},'Synthetic permitted known-ID triage')
        :manager?createElement('a',{href:reloadUrl},'Synthetic guided exact triage'):assert.fail('No write controls for the read-only actor')};
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,appOrigin:()=>origin,key:()=>fixtureKey};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  type Page=(args:{params:Promise<{schoolId:string;categoryId:string;facilityId:string;requestId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
  const folder=resolve(web,'app/workspace/[schoolId]/facility-maintenance/[categoryId]/[facilityId]');
  const list=load(resolve(folder,'page.tsx')).default as Page;
  const record=load(resolve(folder,'[requestId]/page.tsx')).default as Page;
  return {calls,writes,revalidations,asGuided(){manager=true;terminal=false;},dropRead(){canRead=false;},setDetailStatus(status:number){exactStatus=status;},asOpen(){terminal=false;},
    enableScheduleRead(){canReadSchedule=true;},
    setListEnvelope(status:number,headers:HeadersInit){listStatus=status;listHeaders=headers;},
    setDetailHeaders(headers:HeadersInit){detailHeaders=headers;},setDetailFailure(error?:Error){detailFailure=error;},
    setManageOnly(){knownOnly=true;canRead=false;terminal=false;},
    setWriteEnvelope(status:number,headers:HeadersInit){writeStatus=status;writeHeaders=headers;},
    setInProgress(){reviewed={...active,state:'IN_PROGRESS',revision:2};current=reviewed;},
    async submit(target='TRIAGED'){
      calls.length=0;
      const action=load(resolve(web,'app/workspace/[schoolId]/facility-maintenance/actions.ts')).changeReviewedMaintenance as
        (scope:unknown,review:unknown,form:FormData)=>Promise<{kind:string;receipt?:unknown;message:string}>;
      const form=new FormData();
      form.set('confirmed','yes');form.set('state',target);
      if(knownOnly){form.set('requestId',request);form.set('knownState',reviewed.state);form.set('expectedRevision',String(reviewed.revision));}
      return action({school,category:categoryId,facility:facilityId},knownOnly?null:reviewed,form);
    },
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
  assert.deepEqual(query(link(later,'Synthetic historical entry')),{queueAfter:after});
  const open=await f.render('detail',{queueAfter:after});
  assert.match(open,/Open · Revision 0/);
  assert.deepEqual(query(link(open,'Back to exact facility queue')),{after});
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
test('closed detail is not an access grant and does not project an open row',async()=>{
  const f=fixture(true);
  f.asOpen();
  await assert.rejects(f.render('detail',{queueView:'closed',queueAfter:after}),(error:unknown)=>error===denied);
  assert.deepEqual(f.calls,[...authorised,review+'/'+request]);
  f.dropRead();
  for(const mode of ['list','detail'] as const){
    await assert.rejects(f.render(mode,mode==='list'?{view:'closed'}:{queueView:'closed'}),(error:unknown)=>error===denied);
    assert.deepEqual(f.calls,authorised);
  }
});

test('temporary or incomplete exact closed detail can recheck only the original private request and return to its page',async()=>{
  const cases:Array<{status:number;headers?:HeadersInit;failure?:Error}>=[
    {status:206},
    {status:200,headers:{'Cache-Control':'no-store','Content-Range':'items 0-0/1'}},
    {status:200,headers:{'Cache-Control':'public, max-age=60'}},
    {status:429},{status:502},{status:503},{status:504},
    {status:200,failure:new DOMException('Synthetic timeout','TimeoutError')},
    {status:200,failure:new TypeError('Synthetic offline fetch')},
  ];
  for(const fault of cases){
    const f=fixture(true),selection={queueView:'closed',queueAfter:after};
    assert.match(await f.render('detail',selection),/Synthetic historical entry/);
    f.setDetailStatus(fault.status);
    if(fault.headers)f.setDetailHeaders(fault.headers);
    f.setDetailFailure(fault.failure);
    const body=await f.render('detail',selection);
    assert.match(body,/The exact request could not be verified/);
    assert.doesNotMatch(body,/Synthetic historical entry|Resolved · Revision|Synthetic guided|Review a maintenance state/);
    assert.deepEqual(f.calls,[...authorised,review+'/'+request]);
    const retry=link(body,'Recheck this exact request');
    assert.equal(retry.pathname,detail);
    assert.deepEqual(query(retry),selection);
    const back=link(body,'Back to recorded closed requests');
    assert.equal(back.pathname,root);
    assert.deepEqual(query(back),{after,view:'closed'});
    assert.deepEqual(f.writes,[]);

    f.setDetailFailure();f.setDetailHeaders({'Cache-Control':'no-store'});f.setDetailStatus(200);
    assert.match(await f.render('detail',query(retry)),/Resolved · Revision 3/);
    assert.deepEqual(f.calls,[...authorised,review+'/'+request]);
    f.asOpen();
    await assert.rejects(f.render('detail',query(retry)),error=>error===denied);
    assert.deepEqual(f.calls,[...authorised,review+'/'+request]);
    assert.deepEqual(f.writes,[]);
  }
});

test('active exact detail can retry after a temporary failure, without disguising auth or not-found responses',async()=>{
  const f=fixture();f.asGuided();f.setDetailStatus(503);
  const body=await f.render('detail',{queueAfter:after});
  assert.match(body,/The exact request could not be verified/);
  assert.doesNotMatch(body,/Synthetic guided exact triage|Synthetic historical entry|Open · Revision/);
  const retry=link(body,'Recheck this exact request');
  assert.equal(retry.pathname,detail);
  assert.deepEqual(query(retry),{queueAfter:after});
  assert.deepEqual(query(link(body,'Back to exact facility queue')),{after});
  for(const closed of [false,true]){
    const selection={queueAfter:after,...(closed?{queueView:'closed'}:{})};
    for(const status of [401,403,404]){
      f.setDetailStatus(status);
      await assert.rejects(f.render('detail',selection),error=>error===(status===401?signedOut:denied));
      assert.deepEqual(f.calls,[...authorised,review+'/'+request]);
    }
  }
  f.setDetailStatus(200);
  assert.match(await f.render('detail',query(retry)),/Synthetic guided exact triage/);
  assert.deepEqual(f.calls,[...authorised,review+'/'+request]);
  assert.deepEqual(f.writes,[]);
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

const unverifiedExact:ReadonlyArray<readonly [number,HeadersInit]>=[
  [206,{'Cache-Control':'no-store'}],
  [202,{'Cache-Control':'no-store'}],
  [200,{'Cache-Control':'no-store','Content-Range':'items 0-0/1'}],
  [200,{'Cache-Control':'public, max-age=60'}],
  [200,{'Cache-Control':'no-store','Content-Type':'text/plain'}],
];
test('active exact detail shows no report or controls for an unverified selected request',async()=>{
  for(const [status,headers] of unverifiedExact){
    const f=fixture();f.asGuided();f.setDetailStatus(status);f.setDetailHeaders(headers);
    const body=await f.render('detail',{queueAfter:after});
    assert.match(body,/The exact request could not be verified/);
    assert.doesNotMatch(body,/Synthetic guided exact triage|Synthetic historical entry|Open · Revision/);
    const retry=link(body,'Recheck this exact request');assert.equal(retry.pathname,detail);assert.deepEqual(query(retry),{queueAfter:after});
    assert.deepEqual(f.calls,[...authorised,review+'/'+request]);
    assert.deepEqual(f.writes,[]);
  }
  const valid=fixture();valid.asGuided();
  assert.match(await valid.render('detail'),/Synthetic guided exact triage/);
});
test('guided triage sends no write when the fresh selected request cannot be verified',async()=>{
  for(const [status,headers] of unverifiedExact){
    const f=fixture();f.asGuided();f.setDetailStatus(status);f.setDetailHeaders(headers);
    const reply=await f.submit();
    assert.equal(reply.kind,'error');
    assert.match(reply.message,/Nothing was submitted/);
    assert.deepEqual(f.calls,[...authorised,review+'/'+request]);
    assert.deepEqual(f.writes,[]);assert.deepEqual(f.revalidations,[]);
  }
  const f=fixture();f.asGuided();
  assert.deepEqual(await f.submit(),{kind:'saved',receipt:{id:request,state:'TRIAGED',revision:1},
    message:'Maintenance status recorded. No room or booking was changed and no notice was sent.'});
  assert.deepEqual(f.calls,[...authorised,review+'/'+request,put]);
  assert.deepEqual(f.writes,[{state:'TRIAGED',expectedRevision:0}]);assert.deepEqual(f.revalidations,[root,detail]);
});
test('an unverifiable write receipt gives no status confirmation or replay in guided or known-ID triage',async()=>{
  const valid=fixture();valid.setManageOnly();
  assert.deepEqual((await valid.submit()).receipt,{id:request,state:'TRIAGED',revision:1});
  assert.deepEqual(valid.calls,[...authorised,put]);
  assert.deepEqual(valid.writes,[{state:'TRIAGED',expectedRevision:0}]);assert.deepEqual(valid.revalidations,[]);
  for(const knownOnly of [false,true]){
    for(const [status,headers] of unverifiedExact){
      const f=fixture();
      if(knownOnly)f.setManageOnly();else f.asGuided();
      f.setWriteEnvelope(status,headers);
      const reply=await f.submit();
      assert.equal(reply.kind,'uncertain');
      assert.equal(reply.receipt,undefined);assert.match(reply.message,/no automatic retry was made/);
      assert.deepEqual(f.calls,[...authorised,...(knownOnly?[]:[review+'/'+request]),put]);
      assert.deepEqual(f.writes,[{state:'TRIAGED',expectedRevision:0}]);assert.deepEqual(f.revalidations,[]);
    }
  }
});

test('a guided active maintenance review preserves the exact queue page across action, reload and return',async()=>{
  const f=fixture();f.asGuided();
  const later=link(await f.render('list'),'Next page');
  assert.deepEqual(query(later),{after});
  const selected=link(await f.render('list',query(later)),'Synthetic historical entry');
  assert.equal(selected.pathname,detail);
  assert.deepEqual(query(selected),{queueAfter:after});
  const exact=await f.render('detail',query(selected));
  assert.match(exact,/Open · Revision 0/);
  assert.deepEqual(f.calls,[...authorised,review+'/'+request]);
  const reload=link(exact,'Synthetic guided exact triage');
  assert.equal(reload.href,selected.href);
  assert.equal((await f.submit()).kind,'saved');
  assert.deepEqual(f.calls,[...authorised,review+'/'+request,put]);
  assert.deepEqual(f.writes,[{state:'TRIAGED',expectedRevision:0}]);
  const refreshed=await f.render('detail',query(reload));
  assert.match(refreshed,/Triaged · Revision 1/);
  assert.deepEqual(f.calls,[...authorised,review+'/'+request]);
  const back=link(refreshed,'Back to exact facility queue');
  assert.equal(back.href,later.href);
  assert.match(await f.render('list',query(back)),/Synthetic historical entry/);
  assert.deepEqual(f.calls,[...authorised,review+'?limit=21&after='+after]);
  f.dropRead();
  await assert.rejects(f.render('detail',query(reload)),err=>err===denied);
  assert.deepEqual(f.calls,authorised);
  assert.deepEqual(f.writes,[{state:'TRIAGED',expectedRevision:0}]);
});

test('a conflicting wire envelope cannot report the same physical request as resolved', async()=>{
  for(const knownOnly of [false,true]){
    for(const headers of [
      {'Cache-Control':'no-store','Content-Type':'application/json; charset=UTF-8, text/html'},
      {'Cache-Control':'Public, No-Store','Content-Type':'application/json'},
    ]){
      const f=fixture();if(knownOnly)f.setManageOnly();else f.asGuided();
      f.setInProgress();
      f.setWriteEnvelope(200,headers);
      const result=await f.submit('RESOLVED');
      assert.equal(result.kind,'uncertain','A matching revision cannot confirm resolution from a contradictory native envelope');
      assert.equal(result.receipt,undefined);
      assert.match(result.message,/The change was not confirmed/);
      assert.deepEqual(f.calls,[...authorised,...(knownOnly?[]:[review+'/'+request]),put]);
      assert.deepEqual(f.writes,[{state:'RESOLVED',expectedRevision:2}]);
      assert.deepEqual(f.revalidations,[]);
    }
  }
});

test('a single mixed-case parameterized JSON and private no-store confirms only the exact reviewed resolution', async()=>{
  for(const knownOnly of [false,true]){
    const f=fixture();if(knownOnly)f.setManageOnly();else f.asGuided();
    f.setInProgress();
    f.setWriteEnvelope(200,{'Cache-Control':'Private, No-Store','Content-Type':'Application/JSON; Charset=UTF-8'});
    assert.deepEqual(await f.submit('RESOLVED'),{
      kind:'saved',receipt:{id:request,state:'RESOLVED',revision:3},
      message:'Maintenance status recorded. No room or booking was changed and no notice was sent.',
    });
    assert.deepEqual(f.calls,[...authorised,...(knownOnly?[]:[review+'/'+request]),put]);
    assert.deepEqual(f.writes,[{state:'RESOLVED',expectedRevision:2}]);
    assert.deepEqual(f.revalidations,knownOnly?[]:[root,detail]);
  }
});

test('verified active maintenance can offer the exact reservation date chooser only to current schedule readers',async()=>{
  const f=fixture(),label='Check this room’s reservation schedule';
  f.asOpen();
  assert.doesNotMatch(await f.render('detail'),/Check this room’s reservation schedule/);
  assert.deepEqual(f.calls,[...authorised,review+'/'+request]);

  f.enableScheduleRead();
  const html=await f.render('detail',{queueAfter:after});
  const href=link(html,label);
  assert.equal(href.pathname,'/workspace/'+school+'/facilities');
  assert.deepEqual([...href.searchParams.keys()],['selection']);
  assert.ok(!href.href.includes(request)&&!href.href.includes(after)&&!href.href.includes(facilityId));
  assert.match(html.match(/<a [^>]*>Check this room’s reservation schedule<\/a>/)?.[0]??'',/referrerPolicy="no-referrer"/i);
  const sealed=href.searchParams.get('selection');
  assert.ok(sealed);
  assert.deepEqual(await openFacility(fixtureKey,sealed,token,school),{
    kind:'schedule-form',exact:{category:categoryId,facility:facilityId},
  });
  assert.equal(await openFacility(fixtureKey,sealed,'another-cookie',school),null);
  assert.equal(await openFacility(fixtureKey,sealed,token,id(2)),null);
  assert.deepEqual(f.calls,[...authorised,review+'/'+request]);
  assert.deepEqual(f.writes,[]);
  assert.deepEqual(f.revalidations,[]);

  f.setDetailStatus(206);
  assert.doesNotMatch(await f.render('detail'),/Check this room’s reservation schedule/);
  assert.deepEqual(f.calls,[...authorised,review+'/'+request]);
  const closed=fixture();
  closed.enableScheduleRead();
  assert.doesNotMatch(await closed.render('detail',{queueView:'closed'}),/Check this room’s reservation schedule/);
  assert.deepEqual(closed.calls,[...authorised,review+'/'+request]);
});
