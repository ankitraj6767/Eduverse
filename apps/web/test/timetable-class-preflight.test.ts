import assert from 'node:assert/strict';
import test from 'node:test';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url),origin='http://127.0.0.1:8080';
const id=(n:number)=>'8cc2ab42-8857-42cd-bd1b-'+n.toString(16).padStart(12,'0');
const school=id(1),year=id(2),cls=id(3),term=id(4),overlapTerm=id(5),noMonday=id(6),subject=id(7),otherYear=id(8);
const token='synthetic-timetable-staff',missing=new Error('not-found'),member='/api/v1/me/schools';
const yearPath='/api/v1/schools/'+school+'/academic-years/'+year,clsPath=yearPath+'/classes',termPath=clsPath+'/'+cls+'/timetable-terms';
const periodPath=(termId:string)=>clsPath+'/'+cls+'/terms/'+termId+'/timetable';
const selected={id:term,label:'Selected term',startsOn:'2026-12-07',endsOn:'2026-12-25'};
const parallel={id:overlapTerm,label:'Overlapping term',startsOn:'2026-12-12',endsOn:'2026-12-14'};
const onlyTuesday={id:noMonday,label:'Tuesday only',startsOn:'2026-12-08',endsOn:'2026-12-08'};
const proposal={weekday:'1',startsAt:'09:20',endsAt:'09:45'};
const selection={year,class:cls,term};
const row={id:id(11),subjectId:subject,subjectCode:'MATH',subjectLabel:'Mathematics',weekday:1,startsAt:'09:00',endsAt:'09:20',room:null};
const permissions=['academics.read','academics.manage'];
const data:Record<string,unknown>={
  ['/api/v1/schools/'+school+'/academic-years']:[{id:year,label:'School year',startsOn:'2026-01-01',endsOn:'2026-12-31'}],
  [clsPath]:[{id:cls,yearId:year,label:'Grade Seven',section:'B'}],[termPath]:[selected,parallel,onlyTuesday],
  [periodPath(term)]:[row], [periodPath(overlapTerm)]:[],[yearPath+'/subjects']:[{id:subject,code:'MATH',label:'Mathematics'}],
};

function fixture({payload={},grants=permissions}:{
  payload?:Record<string,unknown>;grants?:string[];
}={}){
  const trace:string[]=[],cache=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');assert.equal(options.body,undefined);assert.equal(options.cache,'no-store');
    assert.equal(new Headers(options.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname+url.search;trace.push(path);
    if(path===member)return Response.json([{id:school,slug:'synthetic-timetable',displayName:'Synthetic School',permissions:grants}]);
    if(payload[path] instanceof Error)throw payload[path];
    if(payload[path] instanceof Response)return payload[path];
    assert.ok(path in payload||path in data,'unexpected '+path);
    return Response.json(payload[path]??data[path]);
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};cache.set(file,module.exports);
    const resolveImport=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw missing;},redirect:()=>{throw new Error('signed-out');}};
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(name==='next/cache')return {revalidatePath:()=>{}};
      if(name==='next/link')return ({children,href}:{children:ReactNode;href:string})=>createElement('a',{href},children);
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,appOrigin:()=>origin,key:()=>new Uint8Array(32).fill(91)};
      return load([path+'.ts',path+'.tsx',path].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      resolveImport,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const route=resolve(web,'app/workspace/[schoolId]/timetable');
  const {default:Check}=load(resolve(route,'preflight/page.tsx')) as typeof import('../app/workspace/[schoolId]/timetable/preflight/page');
  const {default:Timetable}=load(resolve(route,'page.tsx')) as typeof import('../app/workspace/[schoolId]/timetable/page');
  return {trace,reset:()=>{trace.length=0;},
    async check(query:Record<string,string|string[]>={...selection,...proposal}){
      return renderToStaticMarkup(await Check({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(query)}));
    },
    async timetable(query:Record<string,string>){
      return renderToStaticMarkup(await Timetable({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(query)}));
    },
  };
}
const common=[member,clsPath,termPath], periodReads=[...common,periodPath(term),periodPath(overlapTerm)];

test('timetable opens deliberate class preflight and a clear complete result fills only reviewed times on the existing form',async()=>{
  const f=fixture();
  const ordinary=await f.timetable(selection);
  assert.match(ordinary,/Check proposed class time/);
  f.reset();
  const empty=await f.check(selection);
  assert.match(empty,/Grade Seven · Section B/);
  assert.match(empty,/Check this time/);
  assert.doesNotMatch(empty,/Use these times|No overlap/);
  assert.deepEqual(f.trace,common);
  f.reset();
  const result=await f.check();
  assert.match(result,/No overlap with a saved period for this class was found/);
  assert.match(result,/not a reservation or full availability check/);
  assert.deepEqual(f.trace,periodReads);
  const link=result.match(/href="([^"]+)"[^>]*>Use these times in the timetable form/)?.[1];
  assert.ok(link);
  const reviewed=Object.fromEntries(new URL(link.replaceAll('&amp;','&'),origin).searchParams);
  const existing=await f.timetable(reviewed);
  assert.match(existing,/Proposed times are filled in for review/);
  assert.match(existing,/<input[^>]*id="period-start"[^>]*value="09:20"/);
  assert.match(existing,/<input[^>]*id="period-end"[^>]*value="09:45"/);
  assert.doesNotMatch(existing,/Weekly period scheduled/);
});
test('a collision in another term is only considered if the intersection has that weekday and is not adjacent',async()=>{
  const block={...row,id:id(12),startsAt:'09:35',endsAt:'10:00',subjectLabel:'Physics',teacherSubject:'private-teacher-subject'};
  const f=fixture({payload:{[periodPath(overlapTerm)]:[block]}});
  const html=await f.check();
  assert.match(html,/At least one saved period for this class overlaps/);
  assert.match(html,/Overlapping term · MATH · Physics/);
  assert.doesNotMatch(html,/private-teacher-subject|No overlap|Use these times|Tuesday only/);
  assert.deepEqual(f.trace,periodReads);
});
test('unknown, partial, duplicate or capped results never certify a clear time',async()=>{
  for(const payload of [
    {[periodPath(overlapTerm)]:new Response('[]',{status:206})},
    {[periodPath(overlapTerm)]:new Response('[]',{headers:{'Content-Range':'items 0-0/2'}})},
    {[periodPath(overlapTerm)]:new Response(null,{status:503})},
    {[periodPath(overlapTerm)]:[row,row]},
    {[periodPath(overlapTerm)]:Array.from({length:500},(_,i)=>({...row,id:id(100+i),weekday:2}))},
  ]){
    const f=fixture({payload});
    const html=await f.check();
    assert.match(html,/No class availability was established/);
    assert.doesNotMatch(html,/No overlap with a saved period|Use these times/);
    assert.deepEqual(f.trace,periodReads);
  }
  const more=Array.from({length:7},(_,i)=>({...parallel,id:id(100+i),label:'Other '+i}));
  const f=fixture({payload:{[termPath]:[selected,...more],...Object.fromEntries(more.map(row=>[periodPath(row.id),[]]))}});
  assert.match(await f.check(),/No class availability was established/);
  assert.equal(f.trace.length,common.length+6);
});
test('denied scope, spoofed class metadata, and malformed input never show results or a write control',async()=>{
  for(const grants of [['academics.read'],['academics.manage']]){
    const f=fixture({grants});
    await assert.rejects(f.check(),missing);
    assert.deepEqual(f.trace,[member]);
  }
  const f=fixture({payload:{[clsPath]:[{id:cls,yearId:otherYear,label:'Private other year',section:'A'}]}});
  const html=await f.check();
  assert.match(html,/Could not verify the selected term/);
  assert.doesNotMatch(html,/Private other year|Periods for|Use these times/);
  assert.deepEqual(f.trace,common);
  const invalid=fixture();
  await assert.rejects(invalid.check({...selection,...proposal,term:[term,overlapTerm]}),missing);
  assert.deepEqual(invalid.trace,[]);
  const denied=fixture({payload:{[periodPath(overlapTerm)]:new Response(null,{status:403})}});
  await assert.rejects(denied.check(),missing);
});
test('invalid time order or weekday outside the exact term gives inline correction without requesting any periods',async()=>{
  const f=fixture();
  assert.match(await f.check({...selection,...proposal,endsAt:'08:00'}),/End time must be after start time/);
  assert.deepEqual(f.trace,common);
  f.reset();
  assert.match(await f.check({...selection,...proposal,term:noMonday}),/That weekday does not occur/);
  assert.deepEqual(f.trace,common);
});
