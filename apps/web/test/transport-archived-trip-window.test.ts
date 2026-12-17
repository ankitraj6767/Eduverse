import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {test} from 'node:test';
import {compileFunction} from 'node:vm';
import {renderToStaticMarkup} from 'react-dom/server';
import type {ReactNode} from 'react';
import ts from 'typescript';
import * as staff from '../lib/transport-staff-contracts.ts';
import * as trips from '../lib/transport-trip-contracts.ts';
import * as windowNavigation from '../lib/staff-transport-trip-window.ts';
import * as policy from '../lib/transport-service-day-policy.ts';

const ids=(n:number)=>'836fe27e-a88d-4222-9ecf-'+String(n).padStart(12,'0');
const schoolId=ids(1), routeId=ids(3), routeAfter=ids(2), after=ids(4);
const from='2026-11-21', to='2026-11-26';
const query={routeAfter,from,to,after};
const trip={id:ids(5),serviceOn:from,direction:'PICKUP',state:'ENDED',revision:2};
const denied=new Error('fixture not found');
const link=trips.staffTripPath(schoolId,routeId,undefined,query).replace(/&/g,'&amp;');
const privateHeaders={'cache-control':'no-store'};
const requireLive=createRequire(import.meta.url);
class FixtureApiError extends Error {
  readonly status:number;
  constructor(status:number){super('fixture native error');this.status=status;}
}

function compiled(relative:string,mocks:Record<string,unknown>){
  const file=new URL(relative,import.meta.url);
  const result=ts.transpileModule(readFileSync(file,'utf8'),{
    fileName:file.pathname,reportDiagnostics:true,compilerOptions:{
      module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,ignoreDeprecations:'6.0',
    },
  });
  assert.deepEqual(result.diagnostics,[]);
  const out:Record<string,unknown>={};
  compileFunction(result.outputText,['require','exports'],{filename:file.pathname})((name:string)=>{
    if(name in mocks)return mocks[name];
    if(name==='zod'||name==='react/jsx-runtime')return requireLive(name);
    throw Error('Unexpected import '+name);
  },out);
  return out;
}

function fixture(reply:()=>Response|Promise<Response>,opts:{archived?:boolean;grant?:boolean}={}){
  const seen:Array<{path:string;token:string}>=[];
  const routeChecks:trips.TripScope[]=[];
  const api=compiled('../lib/transport-trip-api.ts',{
    'server-only':{},'./api':{response:async(path:string, token:string)=>{
      seen.push({path,token});
      const result=await reply();
      if(!result.ok)throw new FixtureApiError(result.status);
      return result;
    }},
    './transport-staff-contracts':staff,'./transport-trip-contracts':trips,'./transport-service-day-policy':policy,
  });
  const page=compiled('../app/workspace/[schoolId]/transport-trips/[routeId]/page.tsx',{
    'next/navigation':{notFound:()=>{throw denied;}},
    '../../../../../lib/academic-view':{academicView:async(p:Promise<unknown>)=>{
      try{return await p;}catch(cause){if(cause instanceof FixtureApiError&&[403,404].includes(cause.status))throw denied;throw cause;}
    }},
    '../../../../../lib/staff-transport-trip-window':windowNavigation,
    '../../../../../lib/transport-staff-contracts':staff,'../../../../../lib/transport-trip-api':api,
    '../../../../../lib/transport-trip-contracts':trips,'../../homework/frame':{HomeworkFrame:({children}:{children:ReactNode})=>children},
    '../../homework/homework.module.css':{},'../access':{exactTripRouteAccess:async(scope:trips.TripScope)=>{
      routeChecks.push(scope);
      if(opts.grant===false||scope.school!==schoolId||scope.route!==routeId||scope.routeAfter!==routeAfter)throw denied;
      return {school:{id:schoolId,displayName:'Fictional school'},token:'approved-staff',
        route:{id:routeId,code:'FICTIONAL',label:'Fictional route',state:opts.archived===false?'PUBLISHED':'ARCHIVED'},
        canPlan:true,schoolToday:to,timezone:'Asia/Kolkata'};
    }},'../forms':{PlanTripForm:()=> 'Fixture existing planning control'},
  });
  const render=page.default as (input:{params:Promise<{schoolId:string;routeId:string}>;
    searchParams:Promise<Record<string,string>>})=>Promise<ReactNode>;
  return {seen,routeChecks,page:async(filters:Record<string,string>=query)=>renderToStaticMarkup(await render({
    params:Promise.resolve({schoolId,routeId}),searchParams:Promise.resolve(filters),
  }))};
}

function exactRequest(seen:Array<{path:string;token:string}>){
  assert.equal(seen.length,1);
  assert.equal(seen[0].token,'approved-staff');
  const target=new URL(seen[0].path,'https://synthetic.example.test');
  assert.equal(target.pathname,'/api/v1/schools/'+schoolId+'/transport/routes/'+routeId+'/trips');
  assert.deepEqual(Object.fromEntries(target.searchParams.entries()),{limit:'21',after,from,to});
}

test('partial archived trip status cannot establish an empty window or offer partial trip links',async()=>{
  for(const output of [
    ()=>Response.json([],{status:206,headers:privateHeaders}),
    ()=>Response.json([],{headers:{...privateHeaders,'content-range':'bytes 0-1/40'}}),
    ()=>Response.json([trip],{status:206,headers:privateHeaders}),
  ]){
    const {seen,routeChecks,page}=fixture(output);
    const html=await page();
    assert.match(html,/Trip records for this page could not be verified\. No trip states are shown\./);
    assert.match(html,/Check this exact trip page again/);
    assert.ok(html.includes('href="'+link+'"'));
    assert.doesNotMatch(html,/No trips in this window|Ended|Exact route trip pages|Adjacent route trip date windows|Fixture existing planning control/);
    assert.ok(!html.includes(trip.id));
    assert.deepEqual(routeChecks,[{school:schoolId,route:routeId,routeAfter}]);
    exactRequest(seen);
  }
});

test('private archived history keeps a genuine complete empty and one exact authorized recorded trip',async()=>{
  const valid=fixture(()=>Response.json([],{headers:privateHeaders}));
  assert.match(await valid.page(),/No trips in this window/);
  exactRequest(valid.seen);
  const exact=fixture(()=>new Response(JSON.stringify([trip]),{
    headers:{'cache-control':'private, no-store','content-type':'Application/JSON; charset=UTF-8'},
  }));
  const html=await exact.page();
  assert.match(html,/Ended/);
  assert.ok(html.includes(trip.id));
  assert.doesNotMatch(html,/Fixture existing planning control|Check this exact trip page again/);
  exactRequest(exact.seen);
});

test('incomplete archive media, cache, body, ordering, date and cursor produce only neutral exact recovery',async()=>{
  for(const invalid of [
    ()=>Response.json([trip]),
    ()=>Response.json([trip],{headers:{'cache-control':'public,no-store'}}),
    ()=>new Response(JSON.stringify([trip]),{headers:{...privateHeaders,'content-type':'application/json, text/html'}}),
    ()=>new Response('[' ,{headers:{...privateHeaders,'content-type':'application/json'}}),
    ()=>new Response('[]',{headers:{...privateHeaders,'content-type':'application/json','content-length':'50'}}),
    ()=>new Response(' '.repeat(8192)+'[]',{headers:{...privateHeaders,'content-type':'application/json'}}),
    ()=>Response.json([{...trip,id:after}],{headers:privateHeaders}),
    ()=>Response.json([{...trip,serviceOn:'2026-12-01'}],{headers:privateHeaders}),
    ()=>Response.json([trip,{...trip,id:ids(6)}],{headers:privateHeaders}),
  ]){
    const {page,seen}=fixture(invalid);
    const html=await page();
    assert.match(html,/Check this exact trip page again/);
    assert.ok(html.includes('href="'+link+'"'));
    assert.doesNotMatch(html,/No trips in this window|Ended|Exact route trip pages/);
    exactRequest(seen);
  }
});

test('archived exact route gate and hard native denial stay ahead of UI recovery; published path remains normal',async()=>{
  const without=fixture(()=>assert.fail('No native history read follows denied route scope'),{grant:false});
  await assert.rejects(without.page(),denied);
  assert.equal(without.seen.length,0);
  const forged=fixture(()=>assert.fail('No native history read follows forged origin cursor'));
  await assert.rejects(forged.page({...query,routeAfter:ids(10)}),denied);
  assert.equal(forged.seen.length,0);
  for(const status of [403,404]){
    const revoked=fixture(()=>Response.json({}, {status,headers:privateHeaders}));
    await assert.rejects(revoked.page(),denied);
    exactRequest(revoked.seen);
  }
  const published=fixture(()=>Response.json([trip],{headers:privateHeaders}),{archived:false});
  const html=await published.page();
  assert.match(html,/Fixture existing planning control/);
  assert.match(html,/Ended/);
  assert.doesNotMatch(html,/Check this exact trip page again|Archived route history/);
  exactRequest(published.seen);
});

test('adjacent date navigation keeps the exact route and return cursor but starts a fresh trip page',async()=>{
  const archived=fixture(()=>Response.json([],{headers:privateHeaders}));
  const html=await archived.page();
  assert.match(html,/Adjacent route trip date windows/);
  const expected=[
    {routeAfter,from:'2026-11-15',to:'2026-11-20'},
    {routeAfter,from:'2026-11-27',to:'2026-12-02'},
  ];
  for(const filters of expected){
    const href=trips.staffTripPath(schoolId,routeId,undefined,filters).replace(/&/g,'&amp;');
    assert.ok(html.includes('href="'+href+'"'));
  }
  exactRequest(archived.seen); // Rendering either link issues no adjacent request.
  const clicked=fixture(()=>Response.json([],{headers:privateHeaders}));
  await clicked.page(expected[1]);
  assert.equal(clicked.seen.length,1);
  const native=new URL(clicked.seen[0].path,'https://synthetic.example.test');
  assert.equal(native.pathname,'/api/v1/schools/'+schoolId+'/transport/routes/'+routeId+'/trips');
  assert.deepEqual(Object.fromEntries(native.searchParams.entries()),{limit:'21',from:'2026-11-27',to:'2026-12-02'});
  assert.deepEqual(clicked.routeChecks,[{school:schoolId,route:routeId,routeAfter}]);
  const invalid=fixture(()=>assert.fail('No native route trip read follows an invalid window'));
  const invalidHtml=await invalid.page({routeAfter,from:to,to:from});
  assert.doesNotMatch(invalidHtml,/Adjacent route trip date windows/);
  assert.equal(invalid.seen.length,0);
});
