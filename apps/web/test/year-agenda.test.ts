import assert from 'node:assert/strict';
import {existsSync, readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {yearAgendaWindow} from '../lib/year-agenda-contracts.ts';

type Query=Record<string,string|string[]|undefined>;
type Page=(props:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
const root=fileURLToPath(new URL('../',import.meta.url)), requireExternal=createRequire(import.meta.url);
const id=(n:number)=>'836fe27e-a88d-4222-9ecf-'+String(n).padStart(12,'0');
const school={id:id(900),slug:'fictional-school',displayName:'Fictional school'};
const year={id:id(901),label:'Selected academic year',startsOn:'2027-01-01',endsOn:'2029-12-31'};
const other={...year,id:id(902),label:'Sibling academic year'};
const tokenDefault='synthetic-only-token';
const path='/api/v1/schools/'+school.id, yearsPath=path+'/academic-years', calendarPath=path+'/calendar-events';
const unavailable=new Error('synthetic denied');
const route=resolve(root,'app/workspace/[schoolId]/curriculum/year-agenda/page.tsx');
const curriculum=resolve(root,'app/workspace/[schoolId]/curriculum/page.tsx');
const headers={'cache-control':'no-store'};
const event=(n:number,fields:Record<string,unknown>={})=>({id:id(n),yearId:year.id,classId:null,
  title:'Fictional event '+n,kind:'EVENT',state:'PUBLISHED',revision:1,startsOn:'2027-07-02',endsOn:'2027-07-02',...fields});
function fixture({
  permissions=['academics.read','calendar.read'],token=tokenDefault,
  years=()=>Response.json([year,other]),calendar=(_query:Record<string,string>)=>Response.json([event(70)],{headers}),
}:{
  permissions?:string[];token?:string;years?:()=>Response;calendar?:(query:Record<string,string>)=>Response;
}={}){
  const modules=new Map<string,Record<string,unknown>>(), seen:{path:string;query:Record<string,string>}[]=[];
  const auth={sessionToken:async()=>token||null,key:()=>new Uint8Array(32).fill(13)};
  const fetched:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,'http://127.0.0.1:8080');
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const entry={path:url.pathname,query:Object.fromEntries(url.searchParams)};
    seen.push(entry);
    if(entry.path==='/api/v1/me/schools')return Response.json([{...school,permissions}]);
    if(entry.path===yearsPath)return years();
    assert.equal(entry.path,calendarPath,'No term, staff/class or unrelated source reads from this fixture');
    return calendar(entry.query);
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const result=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,compilerOptions:{
      module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0',
    }});
    assert.deepEqual(result.diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    const importPath=(name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw unavailable;},redirect:()=>{throw unavailable;}};
      if(name==='next/link')return ({children,href,prefetch,...rest}:{children?:ReactNode;href:string;prefetch?:boolean})=>
        createElement('a',{href,'data-prefetch':String(prefetch),...rest},children);
      if(!name.startsWith('.'))return requireExternal(name);
      const target=resolve(dirname(file),name);
      if(target===resolve(root,'lib/auth'))return auth;
      if(target===resolve(root,'app/workspace/[schoolId]/curriculum/form'))return {CurriculumForm:()=>null};
      return load([target,target+'.ts',target+'.tsx'].find(existsSync)??target);
    };
    compileFunction(result.outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetched,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return module.exports;
  }
  const render=async(file:string,query:Query={year:year.id},schoolId=school.id)=>
    renderToStaticMarkup(await (load(file).default as Page)({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(query)}));
  return {seen,page:(query:Query={year:year.id},schoolId=school.id)=>render(route,query,schoolId),
    curriculum:()=>render(curriculum,{}),events:()=>seen.filter(entry=>entry.path===calendarPath)};
}
function nextFrom(html:string){
  const href=/href="([^"]+)"[^>]*>Next page<\/a>/.exec(html)?.[1];
  assert.ok(href);
  return {href,query:Object.fromEntries(new URL(href.replaceAll('&amp;','&'),'https://example.test').searchParams)};
}
test('authorized year chooser links without prefetch or term reads',async()=>{
  const f=fixture();
  const html=await f.curriculum();
  assert.match(html,/data-prefetch="false"[^>]*aria-label="Academic-year agenda for Selected academic year"/);
  assert.deepEqual(f.events(),[]);
  assert.doesNotMatch(await fixture({permissions:['academics.read']}).curriculum(),/Academic-year agenda for/);
});

test('exact configured year reads only one bounded calendar page, with no term and no raw class/source identity',async()=>{
  const f=fixture({permissions:['academics.read','calendar.manage'],calendar:()=>Response.json([
    event(70,{title:'Year closure without a term',kind:'CLOSURE'}),
    event(71,{title:'Do not show sibling event',yearId:other.id}),
    event(72,{title:'Known class event',classId:id(77),classLabel:'Private class label',section:'Private section',state:'DRAFT'}),
  ],{headers})});
  const html=await f.page();
  assert.match(html,/Year closure without a term/);
  assert.match(html,/Class-specific/);
  assert.match(html,/Known class event/);
  assert.doesNotMatch(html,/Do not show sibling event|Private class label|Private section/);
  assert.ok(!html.includes(id(77)));
  assert.deepEqual(f.seen.map(r=>r.path),['/api/v1/me/schools',yearsPath,calendarPath]);
  assert.deepEqual(f.events(),[{path:calendarPath,query:{from:'2027-01-01',to:'2028-01-02',limit:'25'}}]);
});

test('empty filtered page continues from last scanned raw row; sealed token cannot switch actor, year, or window',async()=>{
  const f=fixture({calendar:q=>Response.json(q.after?[event(25),event(26)]:[
    ...Array.from({length:24},(_,i)=>event(i+1,{yearId:other.id})),event(25),
  ],{headers})});
  const html=await f.page();
  const {href,query}=nextFrom(html);
  assert.match(html,/No records for this academic year on this page/);
  assert.doesNotMatch(html,/Fictional event /);
  assert.ok(!href.includes(id(24))&&!href.includes(id(25)));
  const earlier=fixture({token:'other-session'});
  await assert.rejects(earlier.page(query),error=>error===unavailable);
  assert.equal(earlier.events().length,0);
  for(const bad of [{...query,year:other.id},{...query,window:'1'},{...query,page:[query.page,query.page]}]){
    const denied=fixture();
    await assert.rejects(denied.page(bad),error=>error===unavailable);
    assert.equal(denied.events().length,0);
  }
  const next=await f.page(query);
  assert.match(next,/Fictional event 25/);
  assert.equal(f.events().length,2);
  assert.equal(f.events()[1].query.after,id(24));
});

test('missing grants/year, partial or contradictory source, and hard native denial do not become empty agendas',async()=>{
  for(const permissions of [['academics.read'],['calendar.read'],['academics.manage','calendar.read']]){
    const f=fixture({permissions});
    await assert.rejects(f.page(),error=>error===unavailable);
    assert.deepEqual(f.seen.map(c=>c.path),['/api/v1/me/schools']);
  }
  const absent=fixture();
  await assert.rejects(absent.page({year:id(999)}),error=>error===unavailable);
  assert.equal(absent.events().length,0);
  const brokenYears=fixture({years:()=>Response.json([year,year])});
  assert.match(await brokenYears.page(),/configured academic year could not be verified/);
  assert.equal(brokenYears.events().length,0);
  for(const calendar of [
    ()=>Response.json([event(70)],{status:206,headers}),
    ()=>Response.json([event(70)]),
    ()=>Response.json([event(70),event(70)],{headers}),
    ()=>Response.json([event(70,{startsOn:'2026-12-31',endsOn:'2027-01-01'})],{headers}),
    ()=>Response.json([event(70,{startsOn:'2028-02-01',endsOn:'2028-02-01'})],{headers}),
  ]){
    const f=fixture({calendar});
    const html=await f.page();
    assert.match(html,/calendar page could not be verified/);
    assert.doesNotMatch(html,/Fictional event 70|No records for this academic year|Next page/);
    assert.equal(f.events().length,1);
  }
  const forbidden=fixture({calendar:()=>new Response(null,{status:403})});
  await assert.rejects(forbidden.page(),error=>error===unavailable);
});

test('native maximum windows are inclusive, leap-safe and never leave the configured year',()=>{
  assert.deepEqual(yearAgendaWindow(year,0),{from:'2027-01-01',to:'2028-01-02',previous:false,next:true});
  assert.deepEqual(yearAgendaWindow(year,1),{from:'2028-01-03',to:'2029-01-03',previous:true,next:true});
  assert.deepEqual(yearAgendaWindow(year,2),{from:'2029-01-04',to:'2029-12-31',previous:true,next:false});
  assert.deepEqual(yearAgendaWindow({startsOn:'2028-02-29',endsOn:'2028-02-29'},0),
    {from:'2028-02-29',to:'2028-02-29',previous:false,next:false});
  for(const [dates,index] of [[year,3],[year,-1],[year,1.5],[{...year,startsOn:'2027-02-29'},0],
    [{...year,endsOn:'2026-12-31'},0],[{startsOn:'1899-01-01',endsOn:'1900-01-02'},0]] as const)
    assert.equal(yearAgendaWindow(dates,index),null);
});
