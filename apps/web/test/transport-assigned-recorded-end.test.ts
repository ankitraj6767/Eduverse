import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {transportReadSearch,type TransportReadScope} from '../lib/transport-staff-contracts.ts';
import {recordedServiceDayTripPath,type TripRecord} from '../lib/transport-trip-contracts.ts';
import {permitsRouteDayHandoff} from '../lib/transport-service-day-policy.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const school='ba98fb51-9c32-4068-b035-f54c87f52011',route='ba98fb51-9c32-4068-b035-f54c87f52012';
const trip='ba98fb51-9c32-4068-b035-f54c87f52013',day='2026-12-05',zone='Asia/Kolkata',token='synthetic-assigned-reader';
const grant='transport.trips.assigned',manage='transport.trips.manage',routeGrant='transport.routes.assigned';
const source='app/workspace/[schoolId]/transport-routes/[routeId]/service-day';
const path='/workspace/'+school+'/transport-routes/'+route+'/service-day';
const exact=path+'/recorded-end';
const api='/api/v1/schools/'+school+'/transport';
const capabilities=api+'/assigned-trip-capabilities',item=api+'/assigned-routes/'+route+'/trips/'+trip;
const ended={id:trip,serviceOn:day,direction:'PICKUP',state:'ENDED',revision:2} satisfies TripRecord;
const scopeInfo={id:school,displayName:'Synthetic school',permissions:[grant]};
const routeRow={id:route,state:'PUBLISHED',label:'Synthetic route',revision:1};
const selection={trip,day,direction:'PICKUP',revision:'2'};
const denied=new Error('Synthetic hard denial');
const json=(value:unknown,extra:ResponseInit={})=>new Response(JSON.stringify(value),
  {...extra,headers:{'Content-Type':'application/json','Cache-Control':'no-store',...extra.headers}});
const proof=(patch={})=>json({canRead:true,canPlan:false,schoolToday:day,timezone:zone,...patch});
class ApiError extends Error { readonly status:number; constructor(status:number){super('Synthetic API boundary');this.status=status;} }

function harness(opts:{
  reply?:(position:number)=>Response; cap?:(position:number)=>Response; routes?:Array<typeof routeRow>;
  permissions?:string[][]; selectedScope?:TransportReadScope; summaryRow?:TripRecord; reject?:number;
  statusPermissions?:string[][]; duplicateMember?:boolean; rotateAt?:number; statusRecord?:TripRecord; revokeSelectedAt?:number;
}={}){
  const reads:string[]=[],modules=new Map<string,{exports:Record<string,unknown>}>();
  let rights=0,routeReads=0,capReads=0,memberReads=0,sessionReads=0,pointReads=0;
  const routeServiceDayPath=(school:string,route:string,scope:TransportReadScope)=>
    '/workspace/'+school+'/transport-routes/'+route+'/service-day'+transportReadSearch(scope);
  const bindings:Record<string,unknown>={
    'server-only':{},'next/navigation':{notFound:()=>{throw denied;},redirect:()=>{throw denied;}},
    'auth':{sessionToken:async()=>++sessionReads===(opts.rotateAt??-1)?'rotated':token},
    'academic-view':{academicView:async (promise:Promise<unknown>)=>{
      try{return await promise;}catch(cause){if(cause instanceof ApiError&&[401,403,404].includes(cause.status))throw denied;throw cause;}
    }},
    'api':{ApiError,memberships:async (bearer:string,options:unknown)=>{
      assert.equal(bearer,token);assert.deepEqual(options,{requireCompleteResponse:true});reads.push('membership');
      const row={...scopeInfo,permissions:opts.statusPermissions?.[memberReads++]??[routeGrant,grant]};
      return opts.duplicateMember?[row,row]:[row];
    },response:async (request:string,bearer:string,body?:unknown,method='GET')=>{
      assert.equal(bearer,token);assert.equal(body,undefined);assert.equal(method,'GET');reads.push(request);
      if(request===capabilities)return opts.cap?.(++capReads)??proof();
      assert.equal(request,item);
      pointReads++;
      if(opts.reject||(opts.revokeSelectedAt!==undefined&&pointReads>=opts.revokeSelectedAt))throw new ApiError(opts.reject??404);
      return opts.reply?.(pointReads)??json(opts.statusRecord??ended);
    }},
    'access':{transportStaffAccess:async (id:string,write:boolean,assignedOnly:boolean)=>{
      assert.equal(id,school);assert(!write);reads.push('scope:'+assignedOnly);
      const index=rights++;
      return {school:{...scopeInfo,permissions:opts.permissions?.[index]??[grant]},token,
        scope:opts.selectedScope??'assigned',timezone:zone};
    }},
    'transport-staff-api':{staffTransportDetail:async (bearer:string,id:string,selectedRoute:string,scope:TransportReadScope)=>{
      assert.equal(bearer,token);assert.equal(id,school);assert.equal(selectedRoute,route);
      reads.push('route:'+scope);
      return {route:opts.routes?.[routeReads++]??routeRow};
    }},
    'transport-trip-api':{staffTripCapability:async()=>({canRead:true,canPlan:false,schoolToday:day,timezone:zone})},
    'transport-service-day-api':{mayOpenRouteServiceDay:(permissions:string[],scope:TransportReadScope)=>
      permitsRouteDayHandoff(scope,permissions.includes(grant),permissions.includes(manage)),
      readRouteServiceDay:async ()=>({pickup:opts.summaryRow??ended,dropOff:null}),routeServiceDayPath},
    'frame':{HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',null,children)},
  };
  const load=(path:string):Record<string,unknown>=>{
    path=resolve(path);
    const existing=modules.get(path);
    if(existing)return existing.exports;
    const holder={exports:{}};
    modules.set(path,holder);
    const raw=readFileSync(path,'utf8');
    const compiled=ts.transpileModule(raw,{compilerOptions:{module:ts.ModuleKind.CommonJS,
      target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX}}).outputText;
    const loadModule=(specifier:string)=>{
      const leaf=specifier.split('/').at(-1)!;
      if(specifier in bindings)return bindings[specifier];
      if(leaf in bindings)return bindings[leaf];
      if(!specifier.startsWith('.'))return external(specifier);
      const candidate=resolve(dirname(path),specifier);
      if(/\.tsx?$/.test(candidate))return load(candidate);
      if(leaf==='page')return load(candidate+'.tsx');
      return load(candidate+'.ts');
    };
    compileFunction(compiled,['require','module','exports'],{filename:path})(loadModule,holder,holder.exports);
    return holder.exports;
  };
  const render=async (page:string,query:Record<string,unknown>)=>{
    const component=load(resolve(web,source,page)).default as (p:unknown)=>Promise<ReactNode>;
    return renderToStaticMarkup(await component({params:Promise.resolve({schoolId:school,routeId:route}),searchParams:Promise.resolve(query)}));
  };
  return {render,reads};
}

test('exact assigned route summary can open only an already-ended recorded trip through the private read-only route',async()=>{
  const assigned=harness();
  const html=await assigned.render('page.tsx',{assignedOnly:'true'});
  assert(html.includes(exact+'?trip='+trip+'&amp;day='+day+'&amp;direction=PICKUP&amp;revision=2'));
  assert.match(html,/Check recorded end for pickup trip/);
  assert(!html.includes('/transport-trips/'));
  assert.deepEqual(assigned.reads,['scope:true','route:assigned','route:assigned']);
  for(const state of ['READY','STARTED','CANCELLED'] as const){
    const nonEnd=await harness({summaryRow:{...ended,state}}).render('page.tsx',{assignedOnly:'true'});
    assert(!nonEnd.includes(exact));
  }
  const ordinary=await harness({selectedScope:'ordinary'}).render('page.tsx',{});
  assert(!ordinary.includes(exact));
  assert(ordinary.includes(recordedServiceDayTripPath(school,route,'ordinary',day,ended)!.split('?')[0]));
});

test('actual staff page corroborates the exact ended revision using only the assigned lane and preserves marked navigation',async()=>{
  const h=harness();
  const html=await h.render('recorded-end/page.tsx',selection);
  assert.match(html,/Ended is recorded for this trip/);
  assert.match(html,/Synthetic route/);
  assert(html.includes(path+'?assignedOnly=true'));
  assert.doesNotMatch(html,/<form|<button|trip ended successfully/i);
  assert.deepEqual(h.reads,['scope:true','route:assigned',capabilities,item,capabilities,'scope:true','route:assigned']);
});

test('invalid, incomplete, mismatched and changed day evidence never shows a recorded end',async()=>{
  const responses=[
    ()=>json(ended,{status:206}),()=>json(ended,{headers:{'Content-Range':'bytes 0-4/10'}}),
    ()=>json(ended,{headers:{'Content-Type':'text/plain'}}),()=>json(ended,{headers:{'Cache-Control':'public'}}),
    ()=>json({...ended,rider:'not a transport trip field'}),()=>json({...ended,revision:3}),
    ()=>json({...ended,id:route}),()=>json({...ended,serviceOn:'2026-12-06'}),
    ()=>json({...ended,direction:'DROP_OFF'}),()=>json({...ended,state:'STARTED'}),
    ()=>new Response('{',{headers:{'content-type':'application/json','cache-control':'no-store'}}),
  ];
  for(const reply of responses){
    const h=harness({reply});
    const html=await h.render('recorded-end/page.tsx',selection);
    assert.match(html,/could not be verified/);
    assert(!html.includes('Synthetic route'));
    assert(!html.includes('Ended is recorded'));
    assert(html.includes(exact+'?trip='+trip));
    assert.deepEqual(h.reads,['scope:true','route:assigned',capabilities,item]);
  }
  for(const cap of [(i:number)=>proof(i===1?{schoolToday:'2026-12-06'}:{}),
    (i:number)=>proof(i===2?{schoolToday:'2026-12-06'}:{}),(i:number)=>proof(i===2?{canPlan:true}:{}),
    (i:number)=>proof(i===2?{timezone:'Europe/London'}:{})]){
    const h=harness({cap});
    assert.match(await h.render('recorded-end/page.tsx',selection),/could not be verified/);
    assert(h.reads.at(-1)===capabilities);
  }
  const routeChanged=harness({routes:[routeRow,{...routeRow,revision:2}]});
  assert.match(await routeChanged.render('recorded-end/page.tsx',selection),/could not be verified/);
});

test('direct or revoked or newly broad access never falls back to ordinary trip or rider pages',async()=>{
  for(const query of [{...selection,revision:'02'},{...selection,revision:['2','2']},{...selection,rider:route},
    {...selection,day:'2026-02-30'},{...selection,direction:'BOARD'}]){
    const h=harness();
    await assert.rejects(h.render('recorded-end/page.tsx',query),denied);
    assert.deepEqual(h.reads,[]);
  }
  for(const permissions of [[[manage]],[[grant,manage]],[[grant],[grant,manage]],[[],[]]]){
    const h=harness({permissions});
    await assert.rejects(h.render('recorded-end/page.tsx',selection),denied);
    assert.deepEqual(h.reads,permissions[0].includes(grant)&&!permissions[0].includes(manage)
      ?['scope:true','route:assigned',capabilities,item,capabilities,'scope:true']:['scope:true']);
  }
  const revoked=harness({reject:403});
  await assert.rejects(revoked.render('recorded-end/page.tsx',selection),denied);
  assert.deepEqual(revoked.reads,['scope:true','route:assigned',capabilities,item]);
});

const statusPage='trip-status/page.tsx',statusHref=path+'/trip-status';
const statusSelection={...selection,state:'STARTED',revision:'1'};
const started={...ended,state:'STARTED',revision:1} satisfies TripRecord;

test('assigned service-day summary offers explicit metadata-only links for all states without broad roster navigation',async()=>{
  for(const state of ['READY','STARTED','CANCELLED','ENDED'] as const){
    const h=harness({permissions:[[routeGrant,grant]],summaryRow:{...started,state}});
    const html=await h.render('page.tsx',{assignedOnly:'true'});
    assert(html.includes(statusHref+'?trip='+trip+'&amp;day='+day+'&amp;direction=PICKUP&amp;revision=1&amp;state='+state));
    assert.match(html,/Check recorded pickup trip status/);
    assert(!html.includes('/transport-trips/'));
  }
  for(const permissions of [[routeGrant],[routeGrant,grant,'transport.routes.manage']]){
    const h=harness({permissions:[permissions],summaryRow:started});
    if(!permissions.includes(grant))await assert.rejects(h.render('page.tsx',{assignedOnly:'true'}),denied);
    else assert(!((await h.render('page.tsx',{assignedOnly:'true'})).includes(statusHref)));
  }
  const ordinary=await harness({selectedScope:'ordinary',permissions:[[routeGrant,grant]],summaryRow:started}).render('page.tsx',{});
  assert(!ordinary.includes(statusHref));
});

test('assigned exact trip status page shows only private matching metadata and exact-back navigation',async()=>{
  const h=harness({statusRecord:started});
  const html=await h.render(statusPage,statusSelection);
  assert.match(html,/<dt>Recorded state<\/dt><dd>Started<\/dd>/);
  assert.match(html,/<dt>Recorded revision<\/dt><dd>1<\/dd>/);
  assert.match(html,/No trip was changed by this check/);
  assert(html.includes(path+'?assignedOnly=true'));
  assert.doesNotMatch(html,/<form|<button|trip ended successfully|Synthetic route/);
  assert.deepEqual(h.reads,['membership',capabilities,item,'membership',capabilities,item]);
});

test('assigned metadata refuses wrong exact record, malformed wire, date rollover, late authority and bearer change',async()=>{
  const unavailable=/The selected trip record could not be verified/;
  const noData=(html:string)=>{assert.match(html,unavailable);assert.doesNotMatch(html,/<dt>Recorded state|<dt>Recorded revision|Synthetic school/);};
  for(const reply of [
    ()=>json({...started,id:route}),()=>json({...started,state:'ENDED'}),()=>json({...started,direction:'DROP_OFF'}),
    ()=>json({...started,revision:2}),()=>json({...started,serviceOn:'2026-12-06'}),
    ()=>json({...started,rider:'private'}),()=>json(started,{headers:{'Cache-Control':'public'}}),
    ()=>json(started,{headers:{'Content-Type':'application/json; charset=latin1'}}),
    ()=>json(started,{status:206}),()=>new Response(JSON.stringify(started).replace('}',',"revision":1}'),
      {headers:{'Content-Type':'application/json','Cache-Control':'no-store'}}),
    ()=>new Response(JSON.stringify(started).replace('"revision":1','"revision":1.0'),
      {headers:{'Content-Type':'application/json','Cache-Control':'no-store'}}),
  ]){
    const h=harness({reply});noData(await h.render(statusPage,statusSelection));
    assert.deepEqual(h.reads,['membership',capabilities,item]);
  }
  for(const opts of [
    {statusPermissions:[[routeGrant,grant],[routeGrant]]},
    {statusPermissions:[[routeGrant,grant],[routeGrant,grant,manage]]},
    {statusPermissions:[[routeGrant,grant],[routeGrant,grant,'transport.routes.manage']]},
    {cap:(i:number)=>proof(i===2?{schoolToday:'2026-12-06'}:{})},
    {cap:(i:number)=>proof(i===2?{timezone:'Europe/London'}:{})},
    {cap:(i:number)=>proof(i===2?{canPlan:true}:{})},
    {rotateAt:4},{rotateAt:5},{rotateAt:6},{rotateAt:7},{reject:403},
  ]){
    const h=harness({statusRecord:started,...opts});noData(await h.render(statusPage,statusSelection));
    assert(h.reads.includes(item));
  }
  for(const opts of [{statusPermissions:[[routeGrant]]},{statusPermissions:[[routeGrant,grant,manage]]},{duplicateMember:true},
    {cap:()=>proof({schoolToday:'2026-12-06'})},{rotateAt:2}]){
    const h=harness({statusRecord:started,...opts});noData(await h.render(statusPage,statusSelection));assert(!h.reads.includes(item));
  }
  for(const raw of [{...statusSelection,revision:'01'},{...statusSelection,revision:'1\n'}, {...statusSelection,rider:'private'},
    {...statusSelection,day:'2026-02-30'},{...statusSelection,state:'UNKNOWN'}]){
    const h=harness();await assert.rejects(h.render(statusPage,raw),denied);assert.deepEqual(h.reads,[]);
  }
});

test('selected route is rechecked after generic proof; peer assignment cannot sustain revoked selection',async()=>{
  const h=harness({statusRecord:started,revokeSelectedAt:2});
  const deniedHtml=await h.render(statusPage,statusSelection);
  assert.match(deniedHtml,/The selected trip record could not be verified/);
  assert.doesNotMatch(deniedHtml,/<dt>Recorded state|<dt>Recorded revision|Synthetic school/);
  assert.deepEqual(h.reads,['membership',capabilities,item,'membership',capabilities,item]);
  // The generic capability remains true because a peer route stays assigned.
  // A subsequent explicit check cannot infer visibility of this old STARTED
  // trip from generic capability or a previously successful point.
  const fresh=await h.render(statusPage,statusSelection);
  assert.match(fresh,/The selected trip record could not be verified/);
  assert.doesNotMatch(fresh,/<dt>Recorded state|<dt>Recorded revision|Synthetic school/);
  assert.deepEqual(h.reads.slice(6),['membership',capabilities,item]);
  const changed=harness({reply:(n)=>json(n===2?{...started,revision:2}:started)});
  assert.match(await changed.render(statusPage,statusSelection),/could not be verified/);
  assert.deepEqual(changed.reads,['membership',capabilities,item,'membership',capabilities,item]);
});
