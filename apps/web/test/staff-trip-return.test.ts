import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

type Query=Record<string,string|string[]|undefined>;
const web=fileURLToPath(new URL('../',import.meta.url)),requireExternal=createRequire(import.meta.url);
const id=(n:number)=>'5e628abe-3a33-4eb0-9cef-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-school',displayName:'Synthetic school'};
const route={id:id(22),code:'BUS-A',label:'Synthetic route',state:'PUBLISHED'};
const exact={id:id(501),serviceOn:'2026-11-28',direction:'PICKUP',state:'STARTED',revision:1};
const routeAfter=id(11),tripAfter=id(500),riderAfter=id(800),riderNext=id(821);
const from='2026-11-22',to='2026-12-02',dateWindow={from,to};
const member='/api/v1/me/schools',base='/api/v1/schools/'+school.id+'/transport';
const list=base+'/routes/'+route.id+'/trips',detail=list+'/'+exact.id,riders=detail+'/riders';
const routeUrl='/workspace/'+school.id+'/transport-trips/'+route.id;
const origin='http://127.0.0.1:8080',unavailable=new Error('Synthetic unavailable');
const detailPage='app/workspace/[schoolId]/transport-trips/[routeId]/[tripId]/page.tsx';
const listPage='app/workspace/[schoolId]/transport-trips/[routeId]/page.tsx';

function fixture({missingRoute=false,canRead=true,permission='transport.trips.assigned',rosterFailures=[],membershipReads=[]}:{
  missingRoute?:boolean;canRead?:boolean;permission?:string;rosterFailures?:Array<number|'timeout'|'invalid'|Response>;membershipReads?:boolean[];
}={}){
  const calls:{path:string;query:Record<string,string>}[]=[];
  const modules=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer synthetic-only');
    const path=url.pathname,query=Object.fromEntries(url.searchParams);
    calls.push({path,query});
    if(path===member)return Response.json(membershipReads.shift()===false?[]:[{...school,permissions:[permission]}]);
    if(path===base+'/trip-capabilities')return Response.json({canRead,canPlan:false,schoolToday:exact.serviceOn,timezone:'Asia/Kolkata'});
    if(path===base+'/trip-routes')return Response.json(missingRoute?[]:[route]);
    if(path===list)return Response.json([exact]);
    if(path===detail)return Response.json(exact);
    assert.equal(path,riders);
    const failure=rosterFailures.shift();
    if(failure==='timeout')throw new DOMException('Synthetic timeout','TimeoutError');
    if(failure==='invalid')return Response.json({unexpected:true});
    if(failure instanceof Response)return failure;
    if(failure!==undefined)return new Response(null,{status:failure});
    return Response.json(Array.from({length:21},(_,index)=>({
      studentId:id(802+index),studentName:'Synthetic rider '+index,stopLabel:'Synthetic stop',mark:'UNMARKED',revision:0,
    })));
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw unavailable;},redirect:()=>{throw unavailable;}};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(name.endsWith('.module.css'))return {form:'form',items:'items',item:'item',panel:'panel'};
      if(!name.startsWith('.'))return requireExternal(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>'synthetic-only'};
      if(path===resolve(web,'app/workspace/[schoolId]/transport-trips/forms'))return {
        PlanTripForm:()=>assert.fail('Assigned operator should not see trip planning'),
        TripStateForm:({url}:{url:string})=>createElement('p',{'data-action-return':url},'Exact trip state control'),
        RiderMarkForm:({url,after}:{url:string;after?:string})=>createElement('p',{'data-action-return':url,'data-rider-after':after},'Exact rider mark control'),
      };
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  async function render(file:string,query:Query){
    const page=load(resolve(web,file)) as {default:(props:{
      params:Promise<{schoolId:string;routeId:string;tripId:string}>;searchParams:Promise<Query>;
    })=>Promise<ReactNode>};
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:school.id,routeId:route.id,tripId:exact.id}),
      searchParams:Promise.resolve(query)}));
  }
  return {calls,list:(query:Query)=>render(listPage,query),detail:(query:Query)=>render(detailPage,query)};
}

const detailUrl=routeUrl+'/'+exact.id;
function extractUrl(html:string,regex:RegExp){
  const match=html.match(regex);
  assert.ok(match?.[1],html);
  const url=new URL(match[1].replaceAll('&amp;','&'),origin);
  return {path:url.pathname,query:Object.fromEntries(url.searchParams)};
}
const exactLink=/<a href="([^"]+)">\s*2026-11-28 · Pickup<\/a>/;
const backLink=/<a [^>]*href="([^"]+)"[^>]*>Back to trips for this route<\/a>/;
const firstLink=/<a href="([^"]+)">First page<\/a>/;
const nextLink=/<a href="([^"]+)">Next page<\/a>/;

test('a trip opened on a later page returns to the exact authorized route, same dates and same trip-list cursor',async()=>{
  const f=fixture();
  const later={routeAfter,...dateWindow,after:tripAfter};
  const entry=extractUrl(await f.list(later),exactLink);
  assert.deepEqual(entry,{path:detailUrl,query:{routeAfter,...dateWindow,tripAfter}});
  assert.deepEqual(f.calls.at(-1),{path:list,query:{limit:'21',after:tripAfter,...dateWindow}});
  const page=await f.detail(entry.query);
  assert.deepEqual(extractUrl(page,backLink),{path:routeUrl,query:later});
  assert.deepEqual(f.calls.slice(-2),[{path:detail,query:{}},{path:riders,query:{limit:'21'}}]);
  await f.list(extractUrl(page,backLink).query);
  assert.deepEqual(f.calls.at(-1),{path:list,query:{limit:'21',after:tripAfter,...dateWindow}});
});

test('frozen-rider pagination and action permalinks preserve but never send the separate trip-list cursor to rider reads',async()=>{
  const f=fixture(),query={routeAfter,...dateWindow,tripAfter,riderAfter};
  const page=await f.detail(query);
  assert.deepEqual(extractUrl(page,firstLink),{path:detailUrl,query:{routeAfter,...dateWindow,tripAfter}});
  assert.deepEqual(extractUrl(page,nextLink),{path:detailUrl,query:{routeAfter,...dateWindow,tripAfter,riderAfter:riderNext}});
  assert.deepEqual(extractUrl(page,backLink),{path:routeUrl,query:{routeAfter,...dateWindow,after:tripAfter}});
  assert.deepEqual(extractUrl(page,/data-action-return="([^"]+)"/),{path:detailUrl,query});
  assert.match(page,new RegExp('data-rider-after="'+riderAfter+'"'));
  assert.deepEqual(f.calls.map(({path,query})=>({path,query})),[
    {path:member,query:{}},
    {path:base+'/trip-capabilities',query:{}},
    {path:base+'/trip-routes',query:{limit:'21',after:routeAfter}},
    {path:detail,query:{}},
    {path:riders,query:{limit:'21',after:riderAfter}},
  ]);
});

test('first-page and exact old bookmarks still work without a trip-list cursor',async()=>{
  const f=fixture();
  assert.deepEqual(extractUrl(await f.list({routeAfter,...dateWindow}),exactLink),
    {path:detailUrl,query:{routeAfter,...dateWindow}});
  assert.deepEqual(extractUrl(await f.detail({}),backLink),{path:routeUrl,query:{}});
  assert.deepEqual(extractUrl(await f.detail({routeAfter,riderAfter,...dateWindow}),backLink),
    {path:routeUrl,query:{routeAfter,...dateWindow}});
});

test('bad cursor formats, bare cursors, invalid dates, and mixed list-only keys are rejected before any read',async()=>{
  const f=fixture();
  for(const query of [{tripAfter},{...dateWindow,tripAfter:'not-a-cursor'},{...dateWindow,tripAfter:[tripAfter,tripAfter]},
    {from:to,to:from,tripAfter},{...dateWindow,after:tripAfter}] satisfies Query[]){
    await assert.rejects(f.detail(query),unavailable);
  }
  assert.deepEqual(f.calls,[]);
});

test('return context supplies no new authorization when school capability, membership grant or exact route is missing',async()=>{
  for(const options of [{canRead:false},{permission:'transport.read'},{missingRoute:true}]){
    const f=fixture(options);
    await assert.rejects(f.detail({routeAfter,...dateWindow,tripAfter,riderAfter}),unavailable);
    assert.ok(!f.calls.some(({path})=>[list,detail,riders].includes(path)));
  }
});


for(const failure of [503,'timeout'] as const){
  test('frozen roster '+failure+' keeps exact manual retry and route-window return without actions or stale data',async()=>{
    const f=fixture({rosterFailures:[failure]});
    const query={routeAfter,...dateWindow,tripAfter,riderAfter};
    const reads=[
      {path:member,query:{}},
      {path:base+'/trip-capabilities',query:{}},
      {path:base+'/trip-routes',query:{limit:'21',after:routeAfter}},
      {path:detail,query:{}},
      {path:riders,query:{limit:'21',after:riderAfter}},
    ];
    const page=await f.detail(query);
    assert.deepEqual(f.calls,reads);
    assert.match(page,/<h2[^>]*>Frozen rider roster unavailable<\/h2>/);
    assert.doesNotMatch(page,/No frozen riders|Synthetic rider|Synthetic stop|Trip record|Synthetic route|data-action-return|Frozen rider pages/);
    assert.deepEqual(extractUrl(page,backLink),{path:routeUrl,query:{routeAfter,...dateWindow,after:tripAfter}});
    const retry=extractUrl(page,/<a [^>]*href="([^"]+)"[^>]*>Retry this frozen rider page<\/a>/);
    assert.deepEqual(retry,{path:detailUrl,query});
    assert.match(await f.detail(retry.query),/Synthetic rider 0/);
    assert.deepEqual(f.calls,[...reads,...reads]);
  });
}

test('manual frozen roster retry stops at fresh membership loss',async()=>{
  const f=fixture({rosterFailures:[503],membershipReads:[true,false]});
  const page=await f.detail({routeAfter,...dateWindow,tripAfter,riderAfter});
  const retry=extractUrl(page,/<a [^>]*href="([^"]+)"[^>]*>Retry this frozen rider page<\/a>/);
  await assert.rejects(f.detail(retry.query),unavailable);
  assert.equal(f.calls.length,6);
  assert.deepEqual(f.calls.at(-1),{path:member,query:{}});
});

test('frozen roster hard denial and malformed data do not render a recoverable trip record',async()=>{
  for(const failure of [401,403,404] as const){
    const f=fixture({rosterFailures:[failure]});
    await assert.rejects(f.detail({routeAfter,...dateWindow,tripAfter,riderAfter}),unavailable);
    assert.equal(f.calls.at(-1)?.path,riders);
  }
  const malformed=fixture({rosterFailures:['invalid']});
  await assert.rejects(malformed.detail({routeAfter,...dateWindow,tripAfter,riderAfter}),
    (failure:unknown)=>failure instanceof Error&&failure.name==='ZodError');
});

test('a provisional or ranged frozen roster never displays its rider, false emptiness or trip controls',async()=>{
  const one={studentId:id(802),studentName:'Synthetic partial rider',stopLabel:'Synthetic partial stop',mark:'UNMARKED',revision:0};
  const query={routeAfter,...dateWindow,tripAfter,riderAfter};
  for(const partial of [
    Response.json([one],{status:202}),
    Response.json([one],{status:206}),
    Response.json([],{headers:{'Content-Range':'items 0-0/2'}}),
    new Response(JSON.stringify([one]),{headers:{'Content-Type':'text/plain'}}),
  ]){
    const f=fixture({rosterFailures:[partial]});
    const html=await f.detail(query);
    assert.match(html,/Frozen rider roster unavailable/);
    assert.doesNotMatch(html,/Synthetic partial|No frozen riders|Trip record|Synthetic route|data-action-return|Frozen rider pages/);
    assert.deepEqual(extractUrl(html,backLink),{path:routeUrl,query:{routeAfter,...dateWindow,after:tripAfter}});
    const retry=extractUrl(html,/<a [^>]*href="([^"]+)"[^>]*>Retry this frozen rider page<\/a>/);
    assert.deepEqual(retry,{path:detailUrl,query});
    assert.deepEqual(f.calls.slice(-2),[{path:detail,query:{}},{path:riders,query:{limit:'21',after:riderAfter}}]);
    assert.match(await f.detail(retry.query),/Synthetic rider 0/);
    assert.deepEqual(f.calls.slice(5),f.calls.slice(0,5));
  }
});

test('a complete authorized empty frozen roster remains distinct from partial reads',async()=>{
  const empty=fixture({rosterFailures:[new Response('[]',{headers:{'Content-Type':'Application/JSON; charset=UTF-8'}})]});
  const html=await empty.detail({routeAfter,...dateWindow,tripAfter,riderAfter});
  assert.match(html,/No frozen riders on this page/);
  assert.doesNotMatch(html,/Frozen rider roster unavailable|Retry this frozen rider page/);
  assert.deepEqual(empty.calls.at(-1),{path:riders,query:{limit:'21',after:riderAfter}});
});
