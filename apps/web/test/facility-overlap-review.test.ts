import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import { FACILITY_PAGE, facilityReservationPredecessor, type FacilityCaps } from '../lib/facility-contracts.ts';
import { openFacility, sealFacility } from '../lib/facility-ticket.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'5301adb5-7682-4772-a9ed-'+String(n).padStart(12,'0');
const school=id(1), foreign=id(2), category=id(3), facility=id(4), other=id(5);
const origin='http://127.0.0.1:8080', token='test-office-reservation-review', key=new Uint8Array(32).fill(29);
const zone='America/New_York', day='2027-11-07';
const base='/api/v1/schools/'+school+'/facilities', path=base+'/categories/'+category+'/items/'+facility+'/reservations';
const capsPath=base+'/capabilities', membership='/api/v1/me/schools';
const slots=path+'?from='+day+'&to='+day+'&limit='+String(FACILITY_PAGE+1);
const route='app/workspace/[schoolId]/facilities';
const caps:FacilityCaps={canReadCatalogue:false,canManageCatalogue:false,canReadReservations:true,canBook:true,
  canManageReservations:false,schoolToday:'2027-10-20',timezone:zone};
const draft={kind:'book',category,facility,startsAt:day+'T01:45:00-04:00',endsAt:day+'T01:15:00-05:00'} as const;
const overlapping={id:id(90),startsAt:day+'T01:00:00-05:00',endsAt:day+'T01:30:00-05:00',timezone:zone,
  state:'BOOKED',revision:0} as const;
const before={...overlapping,id:id(89),startsAt:day+'T01:00:00-04:00',endsAt:draft.startsAt};
const after={...overlapping,id:id(91),startsAt:draft.endsAt,endsAt:day+'T01:31:00-05:00'};
const cancelled={...overlapping,state:'CANCELLED',revision:1};
const exactPath=path+'?from='+day+'&to='+day+'&limit=1&after=5301adb5-7682-4772-a9ed-0000000000ff';
const bookedRow={id:id(100),startsAt:draft.startsAt,endsAt:draft.endsAt,timezone:zone,state:'BOOKED',revision:0};
const deniedView=new Error('Synthetic not found');
const wrap=(value:unknown,status=200,headers?:HeadersInit)=>
  Response.json(value,{status,headers:{'Cache-Control':'no-store',...headers}});

function fixture() {
  const store=new Map<string,Record<string,unknown>>();
  const calls:{method:string;path:string;body?:unknown}[]=[];
  const state={ actor:token, origin, initial:caps, latest:undefined as FacilityCaps|undefined,
    exact:()=>wrap([bookedRow]), replay:false, capsResponse:undefined as (()=>Response)|undefined, schedule:()=>wrap([overlapping]), capabilityCalls:0,
    bookingReply:undefined as (()=>Response)|undefined, cancellationReply:undefined as (()=>Response)|undefined,
    hookCursor:0, prepared:undefined as Awaited<ReturnType<typeof actions.prepareFacilityChange>>|undefined };
  const fetcher:typeof fetch=async(url,opts)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.ok(opts?.method==='GET'||opts?.method==='POST'||opts?.method==='PUT');
    assert.equal(opts?.cache,'no-store');
    assert.equal(opts?.redirect,'error');
    assert.equal(new Headers(opts?.headers).get('Authorization'),'Bearer '+state.actor);
    const body=typeof opts.body==='string'?JSON.parse(opts.body) as unknown:undefined;
    const sent=url.pathname+url.search;
    calls.push({method:opts.method,path:sent,body});
    if (sent===membership) return Response.json([{id:school,slug:'qa-school',displayName:'Synthetic school',permissions:[]}]);
    if (sent===capsPath) {
      if (++state.capabilityCalls%2===1) return Response.json(state.initial);
      return state.capsResponse?.()??Response.json(state.latest??state.initial);
    }
    if (opts.method==='POST') { assert.equal(sent,path); return state.bookingReply?.()??wrap({id:id(100),revision:0},state.replay?200:201); }
    if (opts.method==='PUT') {
      assert.equal(sent,path+'/'+id(100)+'/cancellation');
      if (!state.cancellationReply) throw new Error('Unexpected synthetic cancellation');
      return state.cancellationReply();
    }
    if(sent===exactPath)return state.exact();
    assert.ok(sent===slots || sent===path+'?from='+day+'&to='+day+'&limit=25');
    assert.equal(body,undefined);
    return state.schedule();
  };
  function load(file:string):Record<string,unknown> {
    const prior=store.get(file); if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}}; store.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw deniedView;},redirect:()=>{throw deniedView;}};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:unknown})=>children};
      if(name.endsWith('/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(name==='next/headers')return {headers:async()=>new Headers({origin:state.origin})};
      if(name==='react'&&file.endsWith('controls.tsx')) return {
        useSyncExternalStore:(_a:unknown,_b:unknown,ssr:()=>boolean)=>ssr(),
        useTransition:()=>[false,()=>{}],useState:(v:unknown)=>[++state.hookCursor===2?state.prepared:v,()=>{}],
        useRef:(current:unknown)=>({current}), useEffect:()=>{},
      };
      if(!name.startsWith('.'))return external(name);
      const internal=resolve(dirname(file),name);
      if (internal===resolve(web,'lib/auth'))
        return { appOrigin:()=>origin, key:()=>key, sessionToken:async()=>state.actor||null };
      return load([internal,internal+'.ts',internal+'.tsx'].find(existsSync)??internal);
    },mod,mod.exports,fetcher,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const actions=load(resolve(web,route,'actions.ts')) as typeof import('../app/workspace/[schoolId]/facilities/actions.ts');
  const ui=load(resolve(web,route,'controls.tsx')) as typeof import('../app/workspace/[schoolId]/facilities/controls.tsx');
  return { state,calls,actions,writes:()=>calls.filter(({method})=>method!=='GET'),
    async review(form={school,draft}) {state.capabilityCalls=0; return actions.prepareFacilityChange(form);},
    async receipt(url:string) {
      const page=load(resolve(web,route,'page.tsx')) as typeof import('../app/workspace/[schoolId]/facilities/page.tsx');
      const selection=new URL(url,origin).searchParams.get('selection');
      assert.ok(selection);
      const node=await page.default({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve({selection})});
      return renderToStaticMarkup(node);
    },
    render(prepared:Awaited<ReturnType<typeof actions.prepareFacilityChange>>) {
      state.hookCursor=0; state.prepared=prepared;
      return renderToStaticMarkup(createElement(ui.BookingControls,{school,caps:state.initial,exact:{category,facility}}));
    }};
}

test('actual booking review observes exact school day, uses instant overlap across repeated wall hours, and discloses no neighbor details',async()=>{
  const f=fixture(); f.state.schedule=()=>wrap([before,overlapping,after]);
  const result=await f.review();
  assert.equal(result.kind,'ready');
  if(result.kind!=='ready')return;
  assert.equal(result.schedulePreview,'overlap');
  assert.deepEqual(f.calls.map(({path})=>path),[membership,capsPath,slots,capsPath]);
  assert.deepEqual(f.writes(),[]);
  const html=f.render(result);
  assert.match(html,/An active reservation overlapped this time/);
  assert.match(html,/not a hold or confirmation of availability/);
  assert.match(html,/Confirm change/);
  assert.doesNotMatch(html,new RegExp(overlapping.id));
  const sealed=await openFacility(key,result.selection,token,school);
  assert.equal(sealed?.kind,'review');
  assert.deepEqual(Object.keys(result).sort(),['draft','kind','schedulePreview','selection','timezone']);
  const book=await f.actions.confirmFacilityChange({school,selection:result.selection,confirmed:true});
  assert.equal(book.kind,'saved');
  const proof=f.writes();
  assert.equal(proof.length,1);
  assert.deepEqual(proof[0],{method:'POST',path,body:{
    startsAt:draft.startsAt,endsAt:draft.endsAt,operationId:sealed?.kind==='review'&&sealed.change.kind==='book'?sealed.change.operation:''
  }});
});

test('touching boundaries, cancelled reservations and exact empty reads do not report an active overlap or guarantee availability',async()=>{
  for (const rows of [[],[before,cancelled,after]]) {
    const f=fixture(); f.state.schedule=()=>wrap(rows);
    const result=await f.review();
    assert.equal(result.kind==='ready'&&result.schedulePreview,'none-returned');
    assert.match(f.render(result),/returned no active overlap/);
    assert.match(f.render(result),/not a hold or confirmation of availability/);
    assert.equal(f.writes().length,0);
  }
});

test('a saturated, partial or untrustworthy list never becomes no-overlap evidence',async()=>{
  const saturated=Array.from({length:FACILITY_PAGE+1},(_,i)=>({...after,id:id(301+i)}));
  for (const response of [
    ()=>wrap(saturated),()=>wrap([],206),()=>wrap([],200,{'Content-Range':'items 0-0/2'}),
    ()=>Response.json([]),()=>wrap([],200,{'Cache-Control':'private'}),()=>new Response('[',{headers:{'Content-Type':'application/json','Cache-Control':'no-store'}}),
    ()=>wrap([overlapping,overlapping]),()=>wrap([overlapping,before]),()=>wrap([{...after,endsAt:day+'T01:30:00.000001-05:00'}]),
    ()=>wrap([{...after,extra:'a'.repeat(17_000)}]),()=>new Response(null,{status:503}),
  ]) {
    const f=fixture(); f.state.schedule=response;
    const result=await f.review();
    assert.equal(result.kind==='ready'&&result.schedulePreview,'unverified');
    assert.match(f.render(result),/could not rule out an overlap/);
    assert.equal(f.writes().length,0);
  }
  const explicit=fixture(); explicit.state.schedule=()=>wrap([overlapping,...saturated.slice(0,-1)]);
  const result=await explicit.review();
  assert.equal(result.kind==='ready'&&result.schedulePreview,'overlap');
});

test('book-only users never read schedule; loss of schedule authority hides the result and lost book/zone/date proof stops the review',async()=>{
  const f=fixture(); f.state.initial={...caps,canReadReservations:false};
  const without=await f.review();
  assert.equal(without.kind==='ready'&&without.schedulePreview,undefined);
  assert.deepEqual(f.calls.map(({path})=>path),[membership,capsPath]);
  assert.doesNotMatch(f.render(without),/Schedule check/);
  for(const latest of [{...caps,canReadReservations:false},{...caps,canBook:false},{...caps,timezone:'UTC'},{...caps,schoolToday:'2027-10-21'}]) {
    const g=fixture(); g.state.latest=latest;
    const result=await g.review();
    if(!latest.canReadReservations) assert.equal(result.kind==='ready'&&result.schedulePreview,undefined);
    else assert.notEqual(result.kind,'ready');
    assert.equal(g.writes().length,0);
  }
  const denied=fixture(); denied.state.capsResponse=()=>new Response(null,{status:403});
  assert.equal((await denied.review()).kind,'denied');
  const unavailable=fixture(); unavailable.state.capsResponse=()=>new Response(null,{status:503});
  const timed=await unavailable.review();
  assert.equal(timed.kind==='ready'&&timed.schedulePreview,'unverified');
});

test('foreign school, missing booking access, invalid exact offsets or unauthenticated review do not read any schedule',async()=>{
  const f=fixture();
  assert.equal((await f.review({school:foreign,draft})).kind,'denied');
  f.state.initial={...caps,canBook:false};
  assert.equal((await f.review()).kind,'denied');
  f.state.initial=caps;
  assert.equal((await f.review({school,draft:{...draft,facility:other,endsAt:day+'T01:15:00-04:00'}})).kind,'error');
  f.state.actor='';
  assert.equal((await f.review()).kind,'denied');
  f.state.actor=token; f.state.origin='https://synthetic-foreign.invalid';
  assert.equal((await f.review()).kind,'denied');
  assert.ok(f.calls.every(({path})=>path===membership||path===capsPath));
  assert.equal(f.writes().length,0);
});


test('database UUID predecessor can borrow across groups without assuming variant',()=>{
  assert.equal(facilityReservationPredecessor('00000000-0000-0000-0000-000000000000'),null);
  assert.equal(facilityReservationPredecessor('5301adb5-7682-4772-a9ed-000000000000'),
    '5301adb5-7682-4772-a9ec-ffffffffffff');
});

async function confirmed(f:ReturnType<typeof fixture>){
  const reviewed=await f.review();
  if(reviewed.kind!=='ready')throw new Error('Expected ready synthetic review');
  const result=await f.actions.confirmFacilityChange({school,selection:reviewed.selection,confirmed:true});
  if(result.kind!=='saved')throw new Error('Expected saved synthetic booking');
  return result;
}

test('a successful or replayed booking opens one exact current reservation and can read a later cancellation',async()=>{
  for(const replay of [false,true]){
    const f=fixture(); f.state.replay=replay;
    const confirmedReceipt=await confirmed(f);
    assert.ok(confirmedReceipt.reservationUrl);
    if(replay)assert.match(confirmedReceipt.message,/does not confirm its current status/);
    assert.equal(f.calls.filter(c=>c.path===exactPath).length,0);
    const shown=await f.receipt(confirmedReceipt.reservationUrl);
    assert.match(shown,/Booked in Eduverse/);
    assert.doesNotMatch(shown,new RegExp(id(100)+'|Cancel a known reservation'));
    f.state.exact=()=>wrap([{...bookedRow,state:'CANCELLED',revision:1}]);
    assert.match(await f.receipt(confirmedReceipt.reservationUrl),/Cancelled in Eduverse/);
    assert.equal(f.calls.filter(c=>c.path===exactPath).length,2);
    assert.equal(f.writes().length,1);
  }
});

test('booking confirmation rejects a shape-valid untrusted write receipt and retains the same reviewed operation',async()=>{
  const receipt={id:id(100),revision:0};
  for(const rejected of [
    ()=>new Response(JSON.stringify(receipt),{status:201,headers:{'Content-Type':'text/plain','Cache-Control':'no-store'}}),
    ()=>Response.json(receipt,{status:201}),
    ()=>wrap(receipt,200,{'Cache-Control':'public, max-age=3600'}),
    ()=>wrap(receipt,201,{'Cache-Control':'private="field, no-store, other"'}),
    ()=>wrap(receipt,201,{'Cache-Control':'no-store, no-store="field"'}),
    ()=>wrap(receipt,201,{'Content-Range':'items 0-0/2'}),
    ()=>wrap(receipt,202),
  ]){
    const f=fixture();
    f.state.bookingReply=rejected;
    const review=await f.review();
    if(review.kind!=='ready')throw new Error('Expected ready synthetic review');
    const input={school,selection:review.selection,confirmed:true};
    const failed=await f.actions.confirmFacilityChange(input);
    assert.equal(failed.kind,'error');
    assert.match(failed.message,/Retry this same review, not a duplicate/);
    assert.equal('reservationUrl' in failed,false);
    assert.equal(f.writes().length,1);
    assert.equal(f.calls.filter(c=>c.path===exactPath).length,0);
    f.state.bookingReply=()=>wrap(receipt,200,{'Content-Type':'application/json; charset=utf-8','Cache-Control':'private="marker, other", no-store'});
    const replay=await f.actions.confirmFacilityChange(input);
    assert.equal(replay.kind,'saved');
    if(replay.kind!=='saved')throw new Error('Expected confirmed exact retry');
    assert.match(replay.message,/does not confirm its current status/);
    assert.ok(replay.reservationUrl);
    assert.equal(f.writes().length,2);
    assert.deepEqual(f.writes()[0],f.writes()[1]);
  }
});

test('partial and uncorroborated records hide the state; missing is never called a cancellation',async()=>{
  const f=fixture(), result=await confirmed(f);
  assert.ok(result.reservationUrl);
  for(const response of [
    ()=>wrap([bookedRow],206),
    ()=>wrap([bookedRow],200,{'Content-Range':'items 0-0/2'}),
    ()=>Response.json([bookedRow]),
    ()=>wrap([bookedRow,bookedRow]),
    ()=>wrap([{...bookedRow,extra:'a'.repeat(5000)}]),
    ()=>wrap([{...bookedRow,startsAt:day+'T00:45:00-05:00'}]),
    ()=>wrap([{...bookedRow,timezone:'UTC'}]),
    ()=>wrap([] ,503),
  ]){
    f.state.exact=response;
    const html=await f.receipt(result.reservationUrl);
    assert.match(html,/could not be checked/);
    assert.doesNotMatch(html,/Booked in Eduverse|Cancelled in Eduverse/);
  }
  for(const rows of [[],[{...bookedRow,id:id(101)}]]){
    f.state.exact=()=>wrap(rows);
    assert.match(await f.receipt(result.reservationUrl),/does not establish that it was cancelled/);
  }
  assert.equal(f.writes().length,1);
});

test('no links for booking-only, no reads across actor or stale window or revoked schedule grant',async()=>{
  const b=fixture(); b.state.initial={...caps,canReadReservations:false};
  assert.equal((await confirmed(b)).reservationUrl,undefined);
  const f=fixture(), result=await confirmed(f);
  assert.ok(result.reservationUrl);
  f.state.actor='other';
  await assert.rejects(f.receipt(result.reservationUrl),deniedView);
  f.state.actor=token;
  f.state.initial={...caps,canReadReservations:false};
  await assert.rejects(f.receipt(result.reservationUrl),deniedView);
  f.state.initial={...caps,schoolToday:'2028-01-01'};
  assert.match(await f.receipt(result.reservationUrl),/outside the current school schedule window/);
  assert.equal(f.calls.filter(c=>c.path===exactPath).length,0);
  assert.equal(f.writes().length,1);
});

test('staff cancellation requires one complete private JSON receipt before confirmation, without automatic resend',async()=>{
  const reservation=id(100);
  const cancelPath=path+'/'+reservation+'/cancellation';
  const receipt={id:reservation,revision:1};
  const cases=[
    ['native exact response',()=>wrap(receipt,200,{'Content-Type':'application/json; charset=utf-8'}),true],
    ['wrong media',()=>new Response(JSON.stringify(receipt),{status:200,headers:{
      'Content-Type':'text/plain','Cache-Control':'no-store',
    }}),false],
    ['ranged 200',()=>wrap(receipt,200,{'Content-Range':'items 0-0/2'}),false],
    ['missing no-store',()=>Response.json(receipt),false],
    ['public caching',()=>wrap(receipt,200,{'Cache-Control':'public, max-age=60'}),false],
    ['wrong status',()=>wrap(receipt,202),false],
    ['missing object terminator',()=>new Response('{',{headers:{'Content-Type':'application/json','Cache-Control':'no-store'}}),false],
    ['unexpected receipt data',()=>wrap({...receipt,state:'CANCELLED'}),false],
    ['overlong response',()=>new Response(JSON.stringify(receipt)+' '.repeat(513),{headers:{
      'Content-Type':'application/json','Cache-Control':'no-store',
    }}),false],
    ['another reservation',()=>wrap({...receipt,id:id(101)}),false],
    ['nonterminal revision',()=>wrap({...receipt,revision:0}),false],
  ] as const;
  for(const [label,reply,accepted] of cases){
    const f=fixture();
    f.state.initial={...caps,canBook:false,canManageReservations:true};
    f.state.cancellationReply=reply;
    const selection=await sealFacility(key,token,school,
      {kind:'review',change:{kind:'cancel',category,facility,reservation,expectedRevision:0}});
    const result=await f.actions.confirmFacilityChange({school,selection,confirmed:true});
    if(accepted){
      assert.deepEqual(result,{kind:'saved',id:reservation,revision:1,message:'Reservation cancelled.'},label);
    }else{
      assert.equal(result.kind,'denied',label);
      assert.match(result.message,/Verify the current record before attempting another/,label);
      assert.doesNotMatch(result.message,/Reservation cancelled/,label);
    }
    assert.deepEqual(f.writes(),[{method:'PUT',path:cancelPath,body:{expectedRevision:0}}],label);
    assert.deepEqual(f.calls.map(({path})=>path),[membership,capsPath,cancelPath],label);
  }
});
