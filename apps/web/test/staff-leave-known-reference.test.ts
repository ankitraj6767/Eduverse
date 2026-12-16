import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';

const root=fileURLToPath(new URL('../',import.meta.url));
const external=createRequire(import.meta.url);
const origin='http://127.0.0.1:8080';
const id=(n:number)=>'8d7a8092-bdf4-45ce-bc3b-'+String(n).padStart(12,'0');
const school={id:id(601),displayName:'Synthetic School',slug:'synthetic-school'};
const ref=id(603);
const secondary={id:id(604),displayName:'Secondary Synthetic School',slug:'secondary-synthetic-school'};
const item={id:ref,categoryId:id(602),categoryLabel:'Synthetic leave category',startsOn:'2027-01-25',endsOn:'2027-01-27',
  state:'APPROVED',revision:1,staffLabel:'Synthetic colleague'};
const {staffLabel:_,...own}=item;
const schoolApi='/api/v1/schools/'+school.id;
const reviewApi=schoolApi+'/staff-leave/review';
const queue='/workspace/'+school.id+'/staff-leave/review';
const ownApi=schoolApi+'/my-staff-leave/requests/'+ref;
const exactRoute=queue+'/'+ref;
const knownRoute=queue+'/known';
const denied=new Error('Scope unavailable');
const authToken='synthetic-staff-identity';
const clientRoute='app/workspace/[schoolId]/my-staff-leave/';
const adminRoute='app/workspace/[schoolId]/staff-leave/review/';
type Query=Record<string,string|string[]|undefined>;
type Props={params:Promise<{schoolId:string;leaveId:string}>;searchParams:Promise<Query>};
class Navigation extends Error {
  readonly destination:string;
  constructor(destination:string){super('Synthetic route navigation');this.destination=destination;}
}
function fixture({permissions=['leave.review'],canReview=true,canRequest=false,review=()=>Response.json(item),
  ownRead=()=>Response.json(own,{headers:{'Cache-Control':'no-store'}}),active=true,secondaryActive=false}:{
  permissions?:string[]; canReview?:boolean; canRequest?:boolean; review?:()=>Response;
  ownRead?:()=>Response; active?:boolean; secondaryActive?:boolean;
}={}){
  const files=new Map<string,Record<string,unknown>>();
  const calls:{path:string;query:Record<string,string>;method:string}[]=[];
  const key=new Uint8Array(32).fill(11);
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+authToken);
    const row={path:url.pathname,query:Object.fromEntries(url.searchParams),method:options?.method??'GET'};
    calls.push(row);
    assert.equal(row.method,'GET','reference navigation must not write');
    if(row.path==='/api/v1/me/schools') return Response.json([
      ...(active?[{...school,permissions}]:[]),
      ...(secondaryActive?[{...secondary,permissions}]:[]),
    ]);
    if(row.path===schoolApi+'/staff-leave/capabilities' ||
      (secondaryActive && row.path==='/api/v1/schools/'+secondary.id+'/staff-leave/capabilities'))
      return Response.json({canReview,canRequest,canConfigure:false,schoolToday:'2027-01-24'});
    if(row.path===reviewApi) return Response.json([]);
    if(row.path===reviewApi+'/'+ref) return review();
    if(row.path===ownApi) return ownRead();
    return new Response(null,{status:404});
  };
  function load(file:string):Record<string,unknown>{
    const cached=files.get(file);if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
      fileName:file,reportDiagnostics:true,compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,
        target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};files.set(file,module.exports);
    const local=(name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(url:string)=>{throw new Navigation(url);}};
      if(name==='next/link')return ({href,children}:{href:string;children?:ReactNode})=>createElement('a',{href},children);
      if(name==='next/cache')return {revalidatePath:()=>{}};
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(name.endsWith('.module.css'))return {form:'form'};
      if(!name.startsWith('.'))return external(name);
      const p=resolve(dirname(file),name);
      if(p===resolve(root,'lib/auth'))return {key:()=>key,sessionToken:async()=>authToken,appOrigin:()=>origin};
      if(p.endsWith('/staff-leave/forms'))return {LeaveDecisionForm:()=>createElement('button',null,'Synthetic approved review action')};
      if(p.endsWith('/my-staff-leave/forms'))return {StaffLeaveDraftForm:()=>null,StaffLeaveWithdrawalForm:()=>null};
      return load([p,p+'.ts',p+'.tsx'].find(existsSync)??p);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      local,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  async function page(route:string,query:Query={},schoolId=school.id,leaveId=ref){
    const {default:render}=load(resolve(root,route)) as {default:(props:Props)=>Promise<ReactNode>};
    return renderToStaticMarkup(await render({params:Promise.resolve({schoolId,leaveId}),searchParams:Promise.resolve(query)}));
  }
  async function ownSelection(){
    const t=load(resolve(root,'lib/my-staff-leave-ticket.ts')) as typeof import('../lib/my-staff-leave-ticket.ts');
    return t.sealMyStaffLeave(key,authToken,school.id,{kind:'detail',leave:ref});
  }
  return {calls,
    queue:()=>page(adminRoute+'page.tsx'),
    known:(q:Query={},schoolId=school.id)=>page(adminRoute+'known/page.tsx',q,schoolId),
    detail:(leaveId=ref)=>page(adminRoute+'[leaveId]/page.tsx',{},school.id,leaveId),
    ownPage:(selection?:string,schoolId=school.id)=>page(clientRoute+'page.tsx',{...(selection?{selection}:{})},schoolId),ownSelection,
    openOwnReference:()=>{
      const {openKnownOwnLeave}=load(resolve(root,clientRoute+'reference-action.ts')) as
        typeof import('../app/workspace/[schoolId]/my-staff-leave/reference-action.ts');
      const form=new FormData();
      form.set('reference',' '+ref.toUpperCase()+' ');
      return openKnownOwnLeave(school.id,form);
    },
  };
}

test('an empty pending-only queue still offers an explicit known-reference route',async()=>{
  const f=fixture();
  const queuePage=await f.queue();
  assert.match(queuePage,/No pending requests on this page/);
  assert.ok(queuePage.includes('href="'+knownRoute+'"'),'the reviewer needs a way to open a known request outside the pending queue');
  assert.deepEqual(f.calls.map(x=>x.path),['/api/v1/me/schools',schoolApi+'/staff-leave/capabilities',reviewApi]);
  const entry=await f.known();
  assert.match(entry,/name="reference"/);
  assert.ok(entry.includes('action="'+knownRoute+'"'));
  assert.doesNotMatch(entry,/Synthetic colleague|Synthetic leave category/);
  assert.equal(f.calls.some(x=>x.path===reviewApi+'/'+ref),false);
});

test('known reference redirects to the exact school record; the authorized native read may return a terminal decision',async()=>{
  const f=fixture();
  await assert.rejects(f.known({reference:' '+ref.toUpperCase()+' '}),(error:unknown)=>error instanceof Navigation&&error.destination===exactRoute);
  assert.deepEqual(f.calls.map(x=>x.path),['/api/v1/me/schools',schoolApi+'/staff-leave/capabilities']);
  const exact=await f.detail();
  assert.match(exact,/Synthetic colleague/);
  assert.match(exact,/Approved · Revision 1/);
  assert.match(exact,/No decision is available/);
  assert.doesNotMatch(exact,/Synthetic approved review action/);
  assert.deepEqual(f.calls.slice(-3).map(x=>x.path),['/api/v1/me/schools',schoolApi+'/staff-leave/capabilities',reviewApi+'/'+ref]);
  assert.deepEqual(f.calls.at(-1)?.query,{});
});

test('syntax, same-school current reviewer authority, and native self/foreign denial are independent',async()=>{
  const bad=fixture();
  const html=await bad.known({reference:'not the reference'});
  assert.match(html,/Enter the full request reference/);
  assert.doesNotMatch(html,/not the reference|Synthetic colleague/);
  await assert.rejects(bad.known({reference:[ref,ref]}),denied);
  await assert.rejects(bad.known({reference:ref,next:'https://external.example'}),denied);
  await assert.rejects(bad.known({reference:ref},id(900)),denied);
  for(const pair of [{permissions:['leave.categories.manage']},{canReview:false},{active:false}]){
    const f=fixture(pair);
    await assert.rejects(f.known({reference:ref}),denied);
    await assert.rejects(f.detail(),denied);
    assert.equal(f.calls.some(x=>x.path===reviewApi+'/'+ref),false);
  }
  for(const status of [403,404]){
    const f=fixture({review:()=>new Response(null,{status})});
    await assert.rejects(f.detail(),denied);
    assert.equal(f.calls.at(-1)?.path,reviewApi+'/'+ref);
  }
  await assert.rejects(fixture().detail(id(901)),denied);
});

test('the exact read cannot render incomplete apparent history, wrong identities, or earlier pinned decisions',async()=>{
  for(const reply of [
    ()=>Response.json(item,{status:202}),()=>Response.json(item,{status:206}),
    ()=>Response.json(item,{headers:{'Content-Range':'records 0-0/2'}}),
    ()=>Response.json({...item,id:id(999)}),
  ])await assert.rejects(fixture({review:reply}).detail());
  const pending=fixture({review:()=>Response.json({...item,state:'PENDING',revision:0})});
  const html=await pending.detail();
  assert.match(html,/Pending review/);
  assert.match(html,/Synthetic approved review action/);
  assert.doesNotMatch(html,/Approved · Revision/);
});

test('self-service shows exact portable reference only inside a current authorized own request',async()=>{
  const f=fixture({permissions:['leave.request'],canReview:false,canRequest:true});
  const home=await f.ownPage();
  assert.doesNotMatch(home,/Request reference|Open a known request/);
  assert.equal(f.calls.some(x=>x.path===ownApi),false);
  const selected=await f.ownSelection();
  const exact=await f.ownPage(selected);
  assert.ok(exact.includes('<code>'+ref+'</code>'));
  assert.doesNotMatch(exact,/Synthetic colleague|Open a known request|Private reviewer workspace/);
  assert.equal(f.calls.at(-1)?.path,ownApi);
  for(const status of [403,404]){
    const retired=fixture({permissions:['leave.request'],canReview:false,canRequest:true,ownRead:()=>new Response(null,{status})});
    await assert.rejects(retired.ownPage(await retired.ownSelection()),denied);
    assert.equal(retired.calls.at(-1)?.path,ownApi);
  }
  const expired=fixture({permissions:['leave.request'],canReview:false,canRequest:true,ownRead:()=>new Response(null,{status:401})});
  await assert.rejects(expired.ownPage(await expired.ownSelection()),error=>error instanceof Navigation && error.destination==='/workspace');
  const reviewer=fixture({permissions:['leave.review'],canRequest:false});
  await assert.rejects(reviewer.ownPage(await reviewer.ownSelection()),denied);
  assert.equal(reviewer.calls.some(x=>x.path===ownApi),false);
});

test('unverified own detail returns only a same-selection read and no retained record, then checks the exact current state',async()=>{
  const cache={'Cache-Control':'no-store'};
  for(const ownRead of [
    ()=>Response.json(own,{status:202,headers:cache}),
    ()=>Response.json(own,{status:206,headers:cache}),
    ()=>Response.json(own,{headers:{...cache,'Content-Range':'records 0-0/2'}}),
    ()=>Response.json(own),
    ()=>Response.json({...own,id:id(999)},{headers:cache}),
    ()=>new Response(null,{status:503}),
  ]){
    let reading=ownRead;
    const f=fixture({permissions:['leave.request'],canReview:false,canRequest:true,ownRead:()=>reading()});
    const selection=await f.ownSelection(), html=await f.ownPage(selection);
    assert.match(html,/Current leave status not verified/);
    assert.doesNotMatch(html,/Request reference|Synthetic leave category|2027-01-25|Approved|Review withdrawal/);
    assert.ok(!html.includes(ref));
    const href='/workspace/'+school.id+'/my-staff-leave?selection='+selection;
    assert.ok(html.includes('href="'+href+'">Check this exact request again</a>'));
    const exactGet={path:ownApi,query:{},method:'GET'};
    assert.deepEqual(f.calls.filter(call=>call.path===ownApi),[exactGet]);
    reading=()=>Response.json({...own,state:'WITHDRAWN',revision:2},{headers:cache});
    const current=await f.ownPage(new URL(href,origin).searchParams.get('selection')!);
    assert.match(current,/Withdrawn/);
    assert.ok(current.includes('<code>'+ref+'</code>'));
    assert.doesNotMatch(current,/Current leave status not verified|Review withdrawal/);
    assert.deepEqual(f.calls.filter(call=>call.path===ownApi),[exactGet,exactGet]);
  }
});

test('known own reference never discloses an ambiguous response and retries one exact authorized read',async()=>{
  const untrusted=[
    ()=>Response.json(own,{headers:{'Content-Type':'application/json; charset=utf-8, text/plain','Cache-Control':'no-store'}}),
    ()=>Response.json(own,{headers:{'Cache-Control':'private="first, no-store, last"'}}),
    ()=>Response.json(own,{headers:{'Cache-Control':'no-store=1, no-store'}}),
    ()=>Response.json({...own,id:id(999)},{headers:{'Cache-Control':'no-store'}}),
    ()=>new Response(null,{status:404}),
  ];
  for(const reply of untrusted){
    let reading=reply;
    const f=fixture({permissions:['leave.request'],canReview:false,canRequest:true,ownRead:()=>reading()});
    let selection='';
    await assert.rejects(f.openOwnReference(),error=>{
      if(!(error instanceof Navigation))return false;
      const selected=new URL(error.destination,origin);
      assert.equal(selected.pathname,'/workspace/'+school.id+'/my-staff-leave');
      assert.deepEqual([...selected.searchParams.keys()],['selection']);
      assert.ok(!error.destination.includes(ref));
      selection=selected.searchParams.get('selection')??'';
      return !!selection;
    });
    const scopeReads=['/api/v1/me/schools',schoolApi+'/staff-leave/capabilities'];
    assert.deepEqual(f.calls.splice(0).map(call=>call.path),scopeReads);
    const html=await f.ownPage(selection);
    assert.match(html,/Request not verified/);
    assert.doesNotMatch(html,/Request reference|Synthetic leave category|2027-01-25|Approved|Review withdrawal/);
    assert.ok(!html.includes(ref));
    const retry='/workspace/'+school.id+'/my-staff-leave?selection='+selection;
    assert.ok(html.includes('href="'+retry+'">Check this reference again</a>'));
    const expected=[...scopeReads,ownApi].map(path=>({path,query:{},method:'GET'}));
    assert.deepEqual(f.calls.splice(0),expected);
    reading=()=>Response.json({...own,state:'WITHDRAWN',revision:2},{headers:{
      'Content-Type':'Application/JSON; charset=UTF-8','Cache-Control':'private="a, b", No-Store',
    }});
    const verified=await f.ownPage(new URL(retry,origin).searchParams.get('selection')!);
    assert.match(verified,/Withdrawn/);
    assert.ok(verified.includes('<code>'+ref+'</code>'));
    assert.doesNotMatch(verified,/Request not verified|Review withdrawal/);
    assert.deepEqual(f.calls,expected);
  }
});

test('known own reference never falls back for a wrong role, another active school, or revoked API access',async()=>{
  const f=fixture({permissions:['leave.request'],canRequest:true});
  let ticket='';
  await assert.rejects(f.openOwnReference(),error=>{
    if(!(error instanceof Navigation))return false;
    ticket=new URL(error.destination,origin).searchParams.get('selection')??'';
    return !!ticket;
  });
  const reviewer=fixture({permissions:['leave.review'],canRequest:false});
  await assert.rejects(reviewer.ownPage(ticket),denied);
  assert.deepEqual(reviewer.calls.map(call=>call.path),['/api/v1/me/schools',schoolApi+'/staff-leave/capabilities']);
  const cross=fixture({permissions:['leave.request'],canRequest:true,secondaryActive:true});
  await assert.rejects(cross.ownPage(ticket,secondary.id),denied);
  assert.deepEqual(cross.calls.map(call=>call.path),['/api/v1/me/schools',
    '/api/v1/schools/'+secondary.id+'/staff-leave/capabilities']);
  for(const status of [401,403]){
    const revoked=fixture({permissions:['leave.request'],canRequest:true,ownRead:()=>new Response(null,{status})});
    await assert.rejects(revoked.ownPage(ticket),error=>status===403?error===denied:
      error instanceof Navigation && error.destination==='/workspace');
    assert.deepEqual(revoked.calls.map(call=>call.path),['/api/v1/me/schools',schoolApi+'/staff-leave/capabilities',ownApi]);
  }
});
