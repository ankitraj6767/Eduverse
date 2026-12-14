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
import {seal} from '../lib/session-crypto.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const school='b472777a-9863-43c1-bb19-000000000001',entry='b472777a-9863-43c1-bb19-000000000002',
  token='synthetic-staff-time-session',origin='http://127.0.0.1:8080',today='2026-11-27',oldest='2026-10-28',
  timezone='Asia/Kolkata',recordZone='Europe/London',member='/api/v1/me/schools';
const api='/api/v1/schools/'+school+'/my-staff-time',root='/workspace/'+school+'/my-staff-time';
const denied=new Error('Synthetic not found');

const privateHeaders={'cache-control':'no-store'};
const cap=(schoolToday=today,zone=timezone)=>Response.json({enabled:true,schoolToday,timezone:zone},{headers:privateHeaders});
const recorded=(days:string[]=[],schoolToday=today)=>Response.json({schoolToday,days},{headers:privateHeaders});
async function fixture(dayResponse:(day:string)=>Response,{hasGrant=true,clock=cap,recordedResponse}:{
  hasGrant?:boolean;clock?:()=>Response;recordedResponse?:()=>Response;
}={}){
  const env={EDUVERSE_API_ORIGIN:origin,EDUVERSE_WEB_ORIGIN:'https://eduverse.example',
    EDUVERSE_SESSION_KEY:Buffer.alloc(32,65).toString('base64url')};
  const session=await seal({accessToken:token},'session',600,Buffer.alloc(32,65));
  const modules=new Map<string,Record<string,unknown>>(),calls:string[]=[];
  let capReads=0;
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(url.search,'');
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname);
    if(url.pathname===member)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',
      permissions:hasGrant?['staff_time.self']:[]}]);
    if(url.pathname===api+'/capabilities')return capReads++===0?cap():clock();
    if(url.pathname===api+'/recorded-days'){
      assert.ok(recordedResponse,'No eager recorded-dates request is allowed.');
      return recordedResponse();
    }
    assert.ok(url.pathname.startsWith(api+'/days/'));
    return dayResponse(url.pathname.slice((api+'/days/').length));
  };
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file); if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}}; modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/headers')return {cookies:async()=>({get:()=>({value:session})})};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name.endsWith('.module.css'))return {};
      if(!name.startsWith('.'))return external(name);
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',{},children)};
      if(name.endsWith('/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(name==='./review')return {StaffTimeReview:({action}:{action:string})=>createElement('p',null,'Synthetic review: '+action)};
      const path=resolve(dirname(file),name);
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env});
    return mod.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/my-staff-time/page.tsx')) as typeof import('../app/workspace/[schoolId]/my-staff-time/page.tsx');
  async function renderQuery(query:Record<string,string|string[]|undefined>){
    calls.length=0;capReads=0;
    return renderToStaticMarkup(await route.default({
      params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(query),
    }));
  }
  return {calls,renderQuery,render:(day?:string)=>renderQuery(day===undefined?{}:{day})};
}
const reads=[member,api+'/capabilities'];
const dayRead=(day:string)=>[...reads,api+'/days/'+day];
const currentReviewReads=[...dayRead(today),api+'/capabilities'];

test('an oldest history day closed between the two authorized reads does not claim no check-in was recorded',async()=>{
  const f=await fixture(day=>{
    // Capability still shows November 27; the independent date-addressed GET
    // now applies November 28 at school and the same date is outside its window.
    assert.equal(day,oldest);
    return new Response(null,{status:404});
  });
  const html=await f.render(oldest);
  assert.match(html,/Could not confirm a check-in for this date/);
  assert.match(html,/history window may have changed/);
  assert.doesNotMatch(html,/No check-in was (?:recorded|found)|Synthetic review|Recorded timezone/);
  assert.ok(html.includes('href="'+root+'"'));
  assert.deepEqual(f.calls,dayRead(oldest));
});

test('confirmed historical times keep the recorded zone and neither historical read offers a write',async()=>{
  const f=await fixture(day=> Response.json({id:entry,day,timezone:recordZone,state:'CLOSED',
    checkedInAt:day+'T09:00:00Z',checkedOutAt:day+'T15:00:00Z'}));
  const html=await f.render(oldest);
  assert.match(html,/Recorded timezone: Europe\/London/);
  assert.ok(html.includes('dateTime="'+oldest+'T09:00:00Z"'));
  assert.ok(html.includes('dateTime="'+oldest+'T15:00:00Z"'));
  assert.doesNotMatch(html,/Synthetic review|Could not confirm/);
  assert.deepEqual(f.calls,dayRead(oldest));
});

test('today, date validation, denied reads and temporary errors keep their old boundary',async()=>{
  const missing=await fixture(()=>new Response(null,{status:404}));
  const current=await missing.render(today);
  assert.match(current,/No check-in was found for this date/);
  assert.match(current,/Synthetic review: CHECK_IN/);
  assert.doesNotMatch(current,/Could not confirm/);
  assert.deepEqual(missing.calls,currentReviewReads);
  assert.match(await missing.render('2026-10-27'),/Choose an exact date within/);
  assert.deepEqual(missing.calls,reads);
  const noGrant=await fixture(()=>assert.fail('An ungranted actor does not read a record.'),{hasGrant:false});
  await assert.rejects(noGrant.render(oldest),err=>err===denied);
  assert.deepEqual(noGrant.calls,[member]);
  const rejected=await fixture(()=>new Response(null,{status:403}));
  await assert.rejects(rejected.render(oldest),err=>err===denied);
  const unavailable=await fixture(()=>new Response(null,{status:503}));
  await assert.rejects(unavailable.render(oldest),{status:503});
  for(const f of [rejected,unavailable])assert.deepEqual(f.calls,dayRead(oldest));
});

test('midnight rollover or a changed timezone cannot show check-in controls for the original date',async()=>{
  for(const [requested,clock] of [
    [undefined,()=>cap('2026-11-28')],
    [today,()=>cap(today,recordZone)],
  ] as const){
    const f=await fixture(day=>{
      assert.equal(day,today);
      return new Response(null,{status:404});
    },{clock});
    const html=await f.render(requested);
    assert.match(html,/The school date or timezone changed/);
    assert.match(html,/Could not confirm a check-in for this date. This view is read-only/);
    assert.ok(html.includes('<h2 id="time-own">My record for <time dateTime="'+today+'">'+today+'</time>'));
    assert.ok(html.includes('href="'+root+'"'));
    assert.doesNotMatch(html,/No check-in was (?:found|recorded)|Synthetic review|School today is|2026-11-28|Europe\/London/);
    assert.deepEqual(f.calls,currentReviewReads);
  }
});

test('an otherwise actionable checkout requires a fresh unchanged school clock after reading the open record',async()=>{
  for(const [requested,clock] of [
    [undefined,()=>cap('2026-11-28')],
    [today,()=>cap(today,recordZone)],
  ] as const){
    const f=await fixture(day=>{
      assert.equal(day,today);
      return Response.json({id:entry,day,timezone,state:'OPEN',checkedInAt:day+'T08:30:00Z',checkedOutAt:null});
    },{clock});
    const html=await f.render(requested);
    assert.match(html,/The school date or timezone changed/);
    assert.match(html,/This view is read-only/);
    assert.ok(html.includes('dateTime="'+today+'T08:30:00Z"'));
    assert.match(html,/Recorded timezone: Asia\/Kolkata/);
    assert.ok(html.includes('href="'+root+'"'));
    assert.doesNotMatch(html,/Synthetic review|School today is|2026-11-28|Europe\/London/);
    assert.deepEqual(f.calls,currentReviewReads);
  }
});

test('historical, closed and already blocked open records never require an extra school clock probe',async()=>{
  for(const [day,zone,state] of [
    [oldest,timezone,'OPEN'],
    [today,timezone,'CLOSED'],
    [today,recordZone,'OPEN'],
  ] as const){
    const f=await fixture(selected=>Response.json({id:entry,day:selected,timezone:zone,state,
      checkedInAt:selected+'T08:30:00Z',checkedOutAt:state==='CLOSED'?selected+'T09:30:00Z':null}),
    {clock:()=>assert.fail('Read-only records require no extra capability request.')});
    const html=await f.render(day);
    assert.match(html,/Recorded timezone/);
    assert.doesNotMatch(html,/Synthetic review/);
    assert.deepEqual(f.calls,dayRead(day));
  }
});

test('the extra capability check retains normal access and temporary-error handling',async()=>{
  for(const status of [401,403,404,503]){
    for(const point of [
      ()=>new Response(null,{status:404}),
      (day:string)=>Response.json({id:entry,day,timezone,state:'OPEN',checkedInAt:day+'T08:30:00Z',checkedOutAt:null}),
    ]){
      const f=await fixture(point,{clock:()=>new Response(null,{status})});
      if(status===503)await assert.rejects(f.render(today),{status});
      else await assert.rejects(f.render(today),err=>err===denied);
      assert.deepEqual(f.calls,currentReviewReads);
    }
  }
});

test('one verified fall-back day shows actual elapsed time between otherwise identical local clocks',async()=>{
  const fallback='2026-11-01';
  const f=await fixture(day=>Response.json({id:entry,day,timezone:'America/New_York',state:'CLOSED',
    checkedInAt:day+'T01:30:00-04:00',checkedOutAt:day+'T01:30:00-05:00'}));
  const html=await f.render(fallback);
  assert.match(html,/01:30:00 GMT-4/);
  assert.match(html,/01:30:00 GMT-5/);
  assert.match(html,/<dt>Between check-in and check-out<\/dt><dd>1 hour<\/dd>/);
  assert.doesNotMatch(html,/Synthetic review|overtime/i);
  assert.match(html,/This is not a calculation of hours worked/);
  assert.deepEqual(f.calls,dayRead(fallback));
});

test('only an authorized complete pair shows an interval; open records do not imply zero time worked',async()=>{
  const f=await fixture(day=>Response.json({id:entry,day,timezone,state:'OPEN',checkedInAt:day+'T08:30:00Z',checkedOutAt:null}));
  const html=await f.render(today);
  assert.match(html,/Not recorded/);
  assert.match(html,/Synthetic review: CHECK_OUT/);
  assert.doesNotMatch(html,/Between check-in and check-out|Less than 1 minute|hours worked/);
  assert.deepEqual(f.calls,currentReviewReads);
  const wrongDate=await fixture(()=>Response.json({id:entry,day:today,timezone,state:'CLOSED',
    checkedInAt:today+'T08:30:00Z',checkedOutAt:today+'T09:30:00Z'}));
  await assert.rejects(wrongDate.render(oldest),/Unexpected own time date/);
});

const listRead=[...reads,api+'/recorded-days',api+'/capabilities'];
const recordedQuery={view:'recorded'};
const exact=(day:string)=>Response.json({
  id:entry,day,timezone:recordZone,state:'OPEN',checkedInAt:day+'T08:30:00Z',checkedOutAt:null,
},{headers:privateHeaders});

test('only a deliberate recorded dates link reveals date keys without details or write controls',async()=>{
  const f=await fixture(day=>{
    assert.equal(day,today);
    return Response.json({id:entry,day,timezone,state:'OPEN',checkedInAt:day+'T08:30:00Z',checkedOutAt:null});
  },{recordedResponse:()=>recorded([today,oldest])});
  const normal=await f.render(today);
  assert.match(normal,/Find recorded school dates/);
  assert.match(normal,/Synthetic review: CHECK_OUT/);
  assert.deepEqual(f.calls,currentReviewReads);
  const html=await f.renderQuery(recordedQuery);
  assert.match(html,/Recorded school dates/);
  assert.match(html,/Only school dates with a recorded check-in/);
  assert.ok(html.includes(root+'?view=recorded&amp;day='+today));
  assert.ok(html.includes(root+'?view=recorded&amp;day='+oldest));
  assert.doesNotMatch(html,/Synthetic review|Recorded timezone|08:30:00|CHECK_IN/);
  assert.deepEqual(f.calls,listRead);
});

test('a listed today opens only the exact own record and stays read-only',async()=>{
  const f=await fixture(day=>{
    assert.equal(day,today);
    return exact(day);
  },{recordedResponse:()=>recorded([today,oldest])});
  const html=await f.renderQuery({...recordedQuery,day:today});
  assert.match(html,/Read-only entry/);
  assert.match(html,/Recorded timezone: Europe\/London/);
  assert.match(html,/Back to recorded dates/);
  assert.doesNotMatch(html,/Synthetic review|Check the current school date/);
  assert.deepEqual(f.calls,[...reads,api+'/recorded-days',api+'/days/'+today,api+'/capabilities']);
  const forged=await f.renderQuery({...recordedQuery,day:'2026-11-26'});
  assert.match(forged,/The recorded entry could not be verified/);
  assert.match(forged,/Retry the same read/);
  assert.doesNotMatch(forged,/Synthetic review|Recorded timezone|08:30:00|No check-in/);
  assert.deepEqual(f.calls,[...reads,api+'/recorded-days']);
  await assert.rejects(f.renderQuery({...recordedQuery,view:['recorded','other']}),err=>err===denied);
  assert.deepEqual(f.calls,[member]);
});

test('empty is explicit while invalid, public, partial or stale responses reveal no dates',async()=>{
  const noDetails=()=>assert.fail('Unverified list must not read detail.');
  const empty=await fixture(noDetails,{recordedResponse:()=>recorded()});
  assert.match(await empty.renderQuery(recordedQuery),/No check-in dates are recorded in this window/);
  assert.deepEqual(empty.calls,listRead);
  const sample=JSON.stringify({schoolToday:today,days:[oldest]});
  for(const make of [
    ()=>new Response(sample,{headers:{'content-type':'application/json'}}),
    ()=>new Response(sample,{headers:{'content-type':'application/json','cache-control':'public, no-store'}}),
    ()=>new Response(sample,{headers:{'content-type':'application/json, text/plain',...privateHeaders}}),
    ()=>new Response(sample,{headers:{'content-type':'application/json','content-range':'bytes 0-1/2',...privateHeaders}}),
    ()=>new Response(sample,{status:206,headers:{'content-type':'application/json',...privateHeaders}}),
    ()=>new Response(sample+' '.repeat(1024),{headers:{'content-type':'application/json',...privateHeaders}}),
    ()=>new Response('{"schoolToday":"'+today+'","days":[],"days":["'+oldest+'"]}',{
      headers:{'content-type':'application/json',...privateHeaders},
    }),
    ()=>recorded([oldest,today]),
    ()=>recorded([oldest,oldest]),
    ()=>recorded(['2026-10-27']),
    ()=>recorded([oldest],'2026-11-28'),
    ()=>new Response(null,{status:409}),
  ]){
    const f=await fixture(noDetails,{recordedResponse:make});
    const html=await f.renderQuery(recordedQuery);
    assert.match(html,/The recorded dates could not be verified/);
    assert.doesNotMatch(html,/No check-in|2026-10-28|Retry.*Review|Synthetic review|Recorded timezone/);
    assert.deepEqual(f.calls,[...reads,api+'/recorded-days']);
  }
});

test('no grant, native denial or a changed final clock never renders the previous date or entry',async()=>{
  const noDetails=()=>assert.fail('Denied list must not read detail.');
  const ungranted=await fixture(noDetails,{hasGrant:false,recordedResponse:()=>recorded([oldest])});
  await assert.rejects(ungranted.renderQuery(recordedQuery),err=>err===denied);
  assert.deepEqual(ungranted.calls,[member]);
  for(const status of [401,403,404]){
    const rejected=await fixture(noDetails,{recordedResponse:()=>new Response(null,{status})});
    await assert.rejects(rejected.renderQuery(recordedQuery),err=>err===denied);
    assert.deepEqual(rejected.calls,[...reads,api+'/recorded-days']);
    const late=await fixture(exact,{recordedResponse:()=>recorded([today]),clock:()=>new Response(null,{status})});
    await assert.rejects(late.renderQuery({...recordedQuery,day:today}),err=>err===denied);
    assert.deepEqual(late.calls,[...reads,api+'/recorded-days',api+'/days/'+today,api+'/capabilities']);
  }
  const changed=await fixture(exact,{recordedResponse:()=>recorded([today]),clock:()=>cap(today,recordZone)});
  const html=await changed.renderQuery({...recordedQuery,day:today});
  assert.match(html,/The recorded entry could not be verified/);
  assert.doesNotMatch(html,/Recorded timezone|08:30:00|Synthetic review|No check-in/);
  assert.deepEqual(changed.calls,[...reads,api+'/recorded-days',api+'/days/'+today,api+'/capabilities']);
});
