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
import {HOSTEL_ATTENDANCE_PAGE,HOSTEL_ATTENDANCE_READ,HOSTEL_ATTENDANCE_MANAGE,roomRollCallPath} from '../lib/hostel-attendance-contracts.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'f7150000-0000-4000-8000-'+String(n).padStart(12,'0');
const scope={school:id(1),building:id(2),room:id(3)},day='2026-11-24';
const member='/api/v1/me/schools',api='/api/v1/schools/'+scope.school+'/hostel/buildings/'+scope.building+'/rooms/'+scope.room+'/attendance';
const origin='http://127.0.0.1:8080',denied=new Error('Synthetic scope unavailable');
const historyRows=Array.from({length:HOSTEL_ATTENDANCE_PAGE+1},(_,i)=>({
  id:id(50+i),allocationId:id(100+i),bedCode:'BED-'+(i+1),attendanceDay:day,recordedAt:'2026-11-24T11:00:00Z',status:'PRESENT',
}));
const readQuery=(on:string,after?:string)=>({limit:String(HOSTEL_ATTENDANCE_PAGE+1),...(after?{after}:{}),day:on});
const rosterRows=historyRows.map(({allocationId,bedCode})=>({allocationId,bedCode,status:'UNMARKED'}));
const privateJson=(payload:unknown)=>Response.json(payload,{headers:{'Cache-Control':'private, no-store','Content-Type':'application/json; charset=utf-8'}});

function fixture(permissions=[HOSTEL_ATTENDANCE_READ],
  historyResponse:(body:typeof historyRows)=>Response=body=>Response.json(body,{headers:{'Cache-Control':'no-store'}}),
  rosterResponse?:(rows:typeof rosterRows)=>Response) {
  const calls:{path:string;query:Record<string,string>}[]=[],modules=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.body,undefined);
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer synthetic-hostel-reader');
    calls.push({path:url.pathname,query:Object.fromEntries(url.searchParams)});
    if(url.pathname===member)return Response.json([{id:scope.school,slug:'synthetic-school',displayName:'Synthetic school',permissions}]);
    if(url.pathname===api+'/capabilities')return Response.json({canRead:true,canManage:true,
      schoolToday:'2026-11-27',earliestDay:'2026-10-28',timezone:'Asia/Kolkata'});
    if(url.pathname===api+'/roster'&&rosterResponse){
      return rosterResponse(rosterRows.filter(row=>row.allocationId>(url.searchParams.get('after')??'')));
    }
    assert.equal(url.pathname,api);
    return historyResponse(historyRows.filter(row=>row.attendanceDay===url.searchParams.get('day')&&
      row.allocationId>(url.searchParams.get('after')??'')));
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,
        ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>'synthetic-hostel-reader'};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',null,children)};
      if(name==='./form')return {MarkHostelAttendanceForm:({guided}:{guided:{bedCode:string}|null})=>{
        if(!rosterResponse)assert.fail('Exact recorded history must remain read-only');
        return createElement('form',{'aria-label':guided?'Mark attendance for bed '+guided.bedCode:'Mark a known exact allocation'});
      }};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/hostel-attendance/[buildingId]/[roomId]/page.tsx')) as
    typeof import('../app/workspace/[schoolId]/hostel-attendance/[buildingId]/[roomId]/page.tsx');
  return {calls,async render(query:Record<string,string>){
    calls.length=0;
    const params=Promise.resolve({schoolId:scope.school,buildingId:scope.building,roomId:scope.room});
    return renderToStaticMarkup(await route.default({params,searchParams:Promise.resolve(query)}));
  }};
}
function link(html:string,label:string){
  const found=html.match(new RegExp('href="([^"]+)"[^>]*>'+label+'</a>'))?.[1];
  assert.ok(found);
  return new URL(found.replaceAll('&amp;','&'),origin);
}

test('an empty historical continuation never claims the exact room and school day had no marks',async()=>{
  const f=fixture(),first=await f.render({mode:'history',day});
  assert.equal([...first.matchAll(/<h3>Bed BED-/g)].length,HOSTEL_ATTENDANCE_PAGE);
  const next=link(first,'Next page');
  const previous=historyRows[HOSTEL_ATTENDANCE_PAGE-1].allocationId;
  assert.deepEqual(Object.fromEntries(next.searchParams),{mode:'history',day,after:previous});
  const last=await f.render(Object.fromEntries(next.searchParams));
  assert.match(last,new RegExp('Bed BED-'+(HOSTEL_ATTENDANCE_PAGE+1)));
  const after=historyRows.at(-1)!.allocationId;
  const empty=await f.render({mode:'history',day,after});
  assert.doesNotMatch(empty,/No marks were recorded for this room on/);
  assert.match(empty,/No further recorded marks appear on this page/);
  assert.deepEqual(f.calls,[{path:member,query:{}},{path:api+'/capabilities',query:{}},{path:api,query:readQuery(day,after)}]);
  const firstLink=link(empty,'First page');
  assert.equal(firstLink.pathname+firstLink.search,roomRollCallPath(scope,{mode:'history',day}));
  assert.match(await f.render(Object.fromEntries(firstLink.searchParams)),/<h3>Bed BED-1/);
});

test('an empty first history page or denied history retains the existing behavior',async()=>{
  const f=fixture();
  assert.match(await f.render({mode:'history',day:'2026-11-25'}),/No marks were recorded for this room on 2026-11-25/);
  assert.deepEqual(f.calls,[{path:member,query:{}},{path:api+'/capabilities',query:{}},{path:api,query:readQuery('2026-11-25')}]);
  const writer=fixture([HOSTEL_ATTENDANCE_MANAGE]);
  await assert.rejects(writer.render({mode:'history',day}),denied);
  assert.deepEqual(writer.calls,[{path:member,query:{}},{path:api+'/capabilities',query:{}}]);
});

test('unverified history never shows marks, absence, or pagination and retries the exact day and cursor',async()=>{
  const after=historyRows[0].allocationId;
  const incomplete=[
    (rows:typeof historyRows)=>Response.json(rows,{status:206,headers:{'Cache-Control':'no-store'}}),
    (rows:typeof historyRows)=>Response.json(rows,{headers:{'Content-Range':'items 0-0/*','Cache-Control':'no-store'}}),
    ()=>Response.json([],{status:202,headers:{'Cache-Control':'no-store'}}),
    (rows:typeof historyRows)=>Response.json(rows),
    (rows:typeof historyRows)=>Response.json(rows.map(row=>({...row,attendanceDay:'2026-11-25'})),
      {headers:{'Cache-Control':'no-store'}}),
    ()=>new Response('{',{headers:{'Cache-Control':'no-store'}}),
  ];
  for(const reply of incomplete){
    let available=false;
    const f=fixture([HOSTEL_ATTENDANCE_READ,HOSTEL_ATTENDANCE_MANAGE],
      rows=>available?Response.json(rows,{headers:{'Cache-Control':'private, no-store'}}):reply(rows));
    const partial=await f.render({mode:'history',day,after});
    assert.match(partial,/Could not verify the recorded marks for this room and date/);
    assert.doesNotMatch(partial,/<h3>Bed|No marks were recorded|No further recorded marks|First page|Next page/);
    assert.deepEqual(f.calls,[{path:member,query:{}},{path:api+'/capabilities',query:{}},{path:api,query:readQuery(day,after)}]);
    const retry=link(partial,'Retry this history page');
    assert.equal(retry.pathname+retry.search,roomRollCallPath(scope,{mode:'history',day,after}));
    available=true;
    const fresh=await f.render(Object.fromEntries(retry.searchParams));
    assert.match(fresh,/<h3>Bed BED-2<\/h3>/);
    assert.doesNotMatch(fresh,/<h3>Bed BED-1<\/h3>|Retry this history page/);
    assert.deepEqual(f.calls,[{path:member,query:{}},{path:api+'/capabilities',query:{}},{path:api,query:readQuery(day,after)}]);
  }
});

test('historical room endpoint denial is not converted to a read retry',async()=>{
  for(const status of [401,403,404]){
    const f=fixture([HOSTEL_ATTENDANCE_READ],()=>Response.json({},{status}));
    await assert.rejects(f.render({mode:'history',day}),denied);
    assert.deepEqual(f.calls,[{path:member,query:{}},{path:api+'/capabilities',query:{}},{path:api,query:readQuery(day)}]);
  }
  const invalidNativeDay=fixture([HOSTEL_ATTENDANCE_READ],()=>Response.json({},{status:400}));
  const html=await invalidNativeDay.render({mode:'history',day});
  assert.match(html,/Choose a school-local date/);
  assert.doesNotMatch(html,/Retry this history page|No marks were recorded/);
});

for(const media of ['text/plain',null]){
  test('history with '+(media??'missing media')+' cannot imply verified marks or zero',async()=>{
    const after=historyRows[0].allocationId;
    let complete=false;
    const f=fixture([HOSTEL_ATTENDANCE_READ],rows=>{
      if(complete)return Response.json(rows,{headers:{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store'}});
      const headers=new Headers({'Cache-Control':'no-store'});
      if(media)headers.set('Content-Type',media);
      return new Response(Buffer.from(JSON.stringify(rows)),{headers});
    });
    const partial=await f.render({mode:'history',day,after});
    assert.match(partial,/Could not verify the recorded marks for this room and date/);
    assert.doesNotMatch(partial,/<h3>Bed|No marks were recorded|No further recorded marks|First page|Next page/);
    assert.deepEqual(f.calls,[{path:member,query:{}},{path:api+'/capabilities',query:{}},{path:api,query:readQuery(day,after)}]);
    const retry=link(partial,'Retry this history page');
    assert.equal(retry.pathname+retry.search,roomRollCallPath(scope,{mode:'history',day,after}));
    complete=true;
    const verified=await f.render(Object.fromEntries(retry.searchParams));
    assert.match(verified,/<h3>Bed BED-2<\/h3>/);
    assert.doesNotMatch(verified,/Retry this history page/);
    assert.deepEqual(f.calls,[{path:member,query:{}},{path:api+'/capabilities',query:{}},{path:api,query:readQuery(day,after)}]);
    complete=false;
    const unknown=await f.render({mode:'history',day:'2026-11-25'});
    assert.match(unknown,/Could not verify the recorded marks for this room and date/);
    assert.doesNotMatch(unknown,/No marks were recorded/);
  });
}

test('current room roll call with a partial or over-bound native body requires the same-page manual retry',async()=>{
  const after=rosterRows[0]!.allocationId;
  const replies:Array<(rows:typeof rosterRows)=>Response>=[
    ()=>Response.json([],{status:206,headers:{'Cache-Control':'no-store'}}),
    rows=>Response.json(rows,{headers:{'Content-Range':'items 0-0/*','Cache-Control':'no-store'}}),
    rows=>Response.json(rows,{headers:{'Cache-Control':'public, no-store'}}),
    rows=>privateJson([...rows].reverse()),
    ()=>privateJson([...rosterRows,rosterRows[0]!]),
    ()=>new Response(' '.repeat(16*1024)+'[]',{headers:{'Content-Type':'application/json','Cache-Control':'no-store'}}),
    ()=>Response.json({},{status:503}),
  ];
  const expected=[{path:member,query:{}},{path:api+'/capabilities',query:{}},
    {path:api+'/roster',query:{limit:String(HOSTEL_ATTENDANCE_PAGE+1),after}}];
  for(const reply of replies){
    let complete=false;
    const f=fixture([HOSTEL_ATTENDANCE_READ,HOSTEL_ATTENDANCE_MANAGE],undefined,
      rows=>complete?privateJson(rows):reply(rows));
    const unavailable=await f.render({after});
    assert.match(unavailable,/Could not verify the current roll call for this room/);
    assert.doesNotMatch(unavailable,/<h3>Bed|No current allocations|Mark attendance for bed|First page|Next page/);
    assert.deepEqual(f.calls,expected);
    const retry=link(unavailable,'Retry this roll-call page');
    assert.equal(retry.pathname+retry.search,roomRollCallPath(scope,{after}));
    complete=true;
    const verified=await f.render(Object.fromEntries(retry.searchParams));
    assert.match(verified,/<h3>Bed BED-2<\/h3>/);
    assert.match(verified,/Mark attendance for bed BED-2/);
    assert.doesNotMatch(verified,/<h3>Bed BED-1<\/h3>|Retry this roll-call page/);
    assert.equal(link(verified,'First page').pathname,roomRollCallPath(scope));
    assert.deepEqual(f.calls,expected);
  }
});

test('complete current room pages and native authorization refusals retain existing role separation',async()=>{
  const reader=fixture([HOSTEL_ATTENDANCE_READ],undefined,
    rows=>Response.json(rows,{headers:{'Cache-Control':'no-store'}}));
  const first=await reader.render({});
  const next=link(first,'Next page');
  assert.equal(next.pathname+next.search,roomRollCallPath(scope,{after:rosterRows[HOSTEL_ATTENDANCE_PAGE-1]!.allocationId}));
  assert.doesNotMatch(first,/Retry this roll-call page|Mark attendance for bed/);
  assert.match(await reader.render(Object.fromEntries(next.searchParams)),new RegExp('Bed BED-'+(HOSTEL_ATTENDANCE_PAGE+1)));
  const empty=fixture([HOSTEL_ATTENDANCE_READ],undefined,()=>privateJson([]));
  assert.match(await empty.render({}),/No current allocations on this page/);
  assert.deepEqual(empty.calls,[{path:member,query:{}},{path:api+'/capabilities',query:{}},
    {path:api+'/roster',query:{limit:String(HOSTEL_ATTENDANCE_PAGE+1)}}]);
  for(const status of [401,403,404]){
    const refused=fixture([HOSTEL_ATTENDANCE_READ],undefined,()=>Response.json({},{status}));
    await assert.rejects(refused.render({}),denied);
    assert.deepEqual(refused.calls,empty.calls);
  }
  const writer=fixture([HOSTEL_ATTENDANCE_MANAGE],undefined,()=>assert.fail('Known-only writer must not request the roster'));
  const knownOnly=await writer.render({});
  assert.match(knownOnly,/Mark a known exact allocation/);
  assert.doesNotMatch(knownOnly,/Current roll call by bed|Retry this roll-call page/);
  assert.deepEqual(writer.calls,[{path:member,query:{}},{path:api+'/capabilities',query:{}}]);
});
