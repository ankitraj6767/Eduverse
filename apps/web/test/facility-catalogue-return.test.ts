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
import {sealFacility} from '../lib/facility-ticket.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'e558f882-dde7-4c5d-ad36-'+String(n).padStart(12,'0');
const school=id(1),categoryAfter=id(24),category=id(25),after=id(124),facility=id(125),wrong=id(126);
const first=Array.from({length:24},(_,i)=>({id:id(i+1),code:'C'+(i+1),label:'Earlier category '+(i+1),enabled:true,revision:0}));
const categories=[...first,{id:category,code:'ROOMS',label:'Synthetic rooms',enabled:true,revision:0}];
const earlierRooms=Array.from({length:24},(_,i)=>({id:id(101+i),categoryId:category,code:'R'+(i+1),
  label:'Earlier room '+(i+1),capacity:20,state:'AVAILABLE',revision:0}));
const exactRoom={id:facility,categoryId:category,code:'ROOM25',label:'Synthetic selected room',capacity:20,state:'AVAILABLE',revision:0};
const rooms=[...earlierRooms,exactRoom];
const token='synthetic-private-facility-reader',sessionKey=new Uint8Array(32).fill(110);
const origin='http://127.0.0.1:8080',app='/workspace/'+school+'/facilities';
const base='/api/v1/schools/'+school+'/facilities',caps=base+'/capabilities',items=base+'/categories/'+category+'/items';
const denied=new Error('Synthetic private not found');

function fixture({scheduler=false}:{scheduler?:boolean}={}){
  const modules=new Map<string,Record<string,unknown>>();
  const calls:string[]=[];
  let authorised=true,misdirected=false,actor=token;
  let exactReply:(()=>Response)|undefined;
  const request:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+actor);
    calls.push(url.pathname+url.search);
    if(url.pathname==='/api/v1/me/schools')return Response.json([{id:school,displayName:'Synthetic school',slug:'synthetic-school',permissions:[]}]);
    if(url.pathname===caps)return Response.json({canReadCatalogue:authorised,canManageCatalogue:false,canReadReservations:scheduler,
      canBook:scheduler,canManageReservations:false,schoolToday:'2026-11-21',timezone:'Asia/Kolkata'});
    if(url.pathname===base+'/maintenance/capabilities')return new Response(null,{status:404});
    if(url.pathname===items+'/'+facility)return exactReply?.()??Response.json({...exactRoom,id:misdirected?wrong:facility});
    assert.ok(url.pathname===base+'/categories'||url.pathname===items);
    assert.equal(url.searchParams.get('limit'),'25');
    const anchor=url.searchParams.get('after')??'';
    return Response.json((url.pathname===items?rooms:categories).filter(({id})=>id>anchor).slice(0,25));
  };
  function load(file:string):Record<string,unknown>{
    const previous=modules.get(file); if(previous)return previous;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}}; modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name.endsWith('.module.css'))return {};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>actor,key:()=>sessionKey};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',{},children)};
      if(name.endsWith('/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(name==='./controls')return Object.fromEntries(['BookingControls','CancellationControls','CatalogueControls','ScheduleControls']
        .map(key=>[key,()=>assert.fail('A catalogue reader cannot use controls')]));
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,request,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/facilities/page.tsx')) as typeof import('../app/workspace/[schoolId]/facilities/page.tsx');
  return {calls,dropCatalogue(){authorised=false;},switchActor(){actor='different-synthetic-staff';},wrongExact(){misdirected=true;},
    useReply(reply:()=>Response){exactReply=reply;},
    async render(selection?:string){
      calls.length=0;
      return renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve({selection})}));
    }};
}
function selection(html:string,label:string){
  const href=Array.from(html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]*)<[/]a>/g)).find(match=>match[2]===label)?.[1];
  assert.ok(href,'Missing '+label);
  const url=new URL(href,'https://eduverse.example');
  assert.equal(url.pathname,app);
  const value=url.searchParams.get('selection');
  assert.ok(value);
  assert.deepEqual([...url.searchParams.keys()],['selection']);
  for(const scope of [categoryAfter,after,category,facility])assert.ok(!href.includes(scope));
  return value;
}

test('exact private room Back restores both catalogue page anchors via the existing encrypted route',async()=>{
  const f=fixture();
  const categoriesFirst=await f.render(await sealFacility(sessionKey,token,school,{kind:'categories'}));
  const categoriesSecond=await f.render(selection(categoriesFirst,'Next page'));
  const firstRooms=await f.render(selection(categoriesSecond,'Synthetic rooms (ROOMS)'));
  const second=await f.render(selection(firstRooms,'Next page'));
  const detailTicket=selection(second,'Synthetic selected room (ROOM25)');
  const detail=await f.render(detailTicket);
  assert.match(detail,/Facility details/);
  assert.doesNotMatch(detail,/Book this facility|Choose dates for this facility/);
  assert.deepEqual(f.calls,['/api/v1/me/schools',caps,items+'/'+facility,base+'/maintenance/capabilities']);
  const backTicket=selection(detail,'Back to facility catalogue');
  const back=await f.render(backTicket);
  assert.match(back,/Synthetic selected room/);
  assert.doesNotMatch(back,/Earlier room/);
  assert.deepEqual(f.calls,['/api/v1/me/schools',caps,
    base+'/categories?limit=25&after='+categoryAfter,items+'?limit=25&after='+after]);
  f.dropCatalogue();
  for(const target of [detailTicket,backTicket]){
    await assert.rejects(f.render(target),denied);
    assert.deepEqual(f.calls,['/api/v1/me/schools',caps]);
  }
});

test('legacy and mismatched private detail tickets cannot gain a catalogue continuation',async()=>{
  const legacy=await sealFacility(sessionKey,token,school,{kind:'detail',category,facility});
  const f=fixture(),before=await f.render(legacy);
  assert.match(before,/Synthetic selected room/);
  assert.doesNotMatch(before,/Back to facility catalogue/);
  f.dropCatalogue();
  await assert.rejects(f.render(legacy),denied);
  assert.deepEqual(f.calls,['/api/v1/me/schools',caps]);
  const other=fixture();other.switchActor();
  await assert.rejects(other.render(legacy),denied);
  assert.deepEqual(other.calls,['/api/v1/me/schools',caps]);
  const misdirected=fixture();misdirected.wrongExact();
  await assert.rejects(misdirected.render(legacy),/Unexpected exact facility/);
  assert.deepEqual(misdirected.calls,['/api/v1/me/schools',caps,items+'/'+facility]);
});

test('an incomplete exact room withholds private details and derived links until the same selection is retried',async()=>{
  const issued=await sealFacility(sessionKey,token,school,{kind:'detail',category,facility,catalogueReturn:{categoryAfter,after}});
  const path=[ '/api/v1/me/schools',caps,items+'/'+facility ];
  for(const reply of [
    ()=>Response.json(exactRoom,{headers:{'Content-Range':'bytes 0-50/300'}}),
    ()=>Response.json(exactRoom,{status:206}), ()=>Response.json(exactRoom,{status:202}),
    ()=>Response.json({...exactRoom,revision:null}), ()=>new Response('{',{headers:{'Content-Type':'application/json'}}),
    ()=>new Response(null,{status:503}),
  ]){
    const f=fixture({scheduler:true});
    f.useReply(reply);
    const partial=await f.render(issued);
    assert.match(partial,/The details for this facility could not be verified/);
    assert.doesNotMatch(partial,/Synthetic selected room|ROOM25|Revision|Book this facility|Choose dates for this facility|Back to facility catalogue/);
    assert.deepEqual(f.calls,path);
    assert.equal(selection(partial,'Retry this exact facility'),issued);

    f.useReply(()=>Response.json({...exactRoom,label:'Synthetic renamed room',revision:1}));
    const recovered=await f.render(issued);
    assert.match(recovered,/Synthetic renamed room/);
    assert.match(recovered,/Revision<[\/]dt><dd>1<[\/]dd>/);
    assert.match(recovered,/Book this facility/);
    assert.match(recovered,/Choose dates for this facility/);
    selection(recovered,'Back to facility catalogue');
    assert.deepEqual(f.calls,[...path,base+'/maintenance/capabilities']);
  }
});

test('exact facility access denials do not become neutral retry pages or trigger follow-up reads',async()=>{
  const issued=await sealFacility(sessionKey,token,school,{kind:'detail',category,facility});
  for(const status of [401,403,404]){
    const f=fixture({scheduler:true});
    f.useReply(()=>new Response(null,{status}));
    await assert.rejects(f.render(issued),denied);
    assert.deepEqual(f.calls,['/api/v1/me/schools',caps,items+'/'+facility]);
  }
});
