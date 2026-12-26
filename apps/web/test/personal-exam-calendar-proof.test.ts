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

const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const id=(n:number)=>'334419f8-0633-487a-a464-'+String(n).padStart(12,'0');
const school=id(1), after=id(2), child=id(3), exam=id(4), nextYearExam=id(8);
const origin='http://127.0.0.1:8080', token='synthetic-exam-family';
const api='/api/v1/schools/'+school, base='/workspace/'+school+'/my-exams', denied=new Error('Synthetic refusal');
const session={id:exam,classLabel:'Synthetic Class',section:'B',subjectLabel:'Science',title:'Synthetic exam',
  examOn:'2027-02-01',startsAt:'09:00',endsAt:'09:30',room:'Synthetic room'};
const nextYear={...session,id:nextYearExam,classLabel:'New synthetic class',title:'New academic year exam',examOn:'2028-02-04'};
const oldResult={version:2,status:'SCORED',points:8.1,maximumPoints:10,gradeLabel:'Historic released grade'};
const nextResult={version:1,status:'SCORED',points:9.2,maximumPoints:10,gradeLabel:'New-year released grade'};
type Reply=number|object|Error;

function fixture({ own=404, guardian=503, member=true, examStatus=200 }:{
  own?:Reply;guardian?:Reply;member?:boolean;examStatus?:number;
}={}) {
  const calls:string[]=[], loaded=new Map<string,Record<string,unknown>>();
  let examRead: undefined | (()=>Response);
  const http:typeof fetch=async(url, options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname+url.search);
    const repr=(value:Reply)=>{
      if(value instanceof Error)throw value;
      return typeof value==='number'?new Response(null,{status:value}):Response.json(value);
    };
    if(url.pathname==='/api/v1/me/schools')return Response.json(member?[{id:school,slug:'synthetic-school',displayName:'Fixture school'}]:[]);
    if(url.pathname===api+'/my-student')return repr(own);
    if(url.pathname===api+'/my-children'){
      assert.equal(url.search,'?limit=1');
      return repr(guardian);
    }
    if (url.pathname === api+'/my-exams/'+exam+'/result') return Response.json(oldResult);
    if (url.pathname === api+'/my-exams/'+nextYearExam+'/result') return Response.json(nextResult);
    assert.equal(url.pathname,api+'/my-exams');
    assert.equal(url.searchParams.get('limit'),'31');
    return examRead ? examRead() : examStatus===200?Response.json([session]):repr(examStatus);
  };
  function load(file:string):Record<string,unknown>{
    const cached=loaded.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};
    loaded.set(file,mod.exports);
    const source=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound(){throw denied;},redirect(){throw denied;}};
      if(name==='next/link')return ({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children);
      if(!name.startsWith('.'))return external(name);
      const resolved=resolve(dirname(file),name);
      if(resolved===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      return load([resolved,resolved+'.ts',resolved+'.tsx'].find(existsSync)??resolved);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      source,mod,mod.exports,http,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const {default:Page}=load(resolve(web,'app/workspace/[schoolId]/my-exams/page.tsx')) as typeof import('../app/workspace/[schoolId]/my-exams/page.tsx');
  const {default:Result}=load(resolve(web,'app/workspace/[schoolId]/my-exams/[examId]/result/page.tsx')) as typeof import('../app/workspace/[schoolId]/my-exams/[examId]/result/page.tsx');
  return {calls, setGuardian:(value:Reply)=>{guardian=value;},setExam:(read:()=>Response)=>{examRead=read;},
    result:(examId:string,query:Record<string,string|string[]>)=>Result({params:Promise.resolve({schoolId:school,examId}),
      searchParams:Promise.resolve(query)}).then(renderToStaticMarkup),
    render:(query:Record<string,string|string[]>)=>Page({params:Promise.resolve({schoolId:school}),
      searchParams:Promise.resolve(query)}).then(renderToStaticMarkup)};
}
const roleReads=['/api/v1/me/schools',api+'/my-student',api+'/my-children?limit=1'];
const exactRead=api+'/my-exams?limit=31&after='+after;
const verifiedChild=[{studentId:child,displayName:'Sensitive fixture child name'}];

test('unavailable guardian proof shows a neutral retry on the same exam calendar page before any exam access',async()=>{
  for(const guardian of [503,new DOMException('Synthetic private timeout','TimeoutError')]){
    const f=fixture({guardian});
    const initial=await f.render({after});
    assert.match(initial,/Exam calendar temporarily unavailable/);
    assert.doesNotMatch(initial,/Synthetic exam|Sensitive fixture child name|Published exam sessions|Choose a child’s result|View my result/);
    assert.deepEqual(f.calls.splice(0),roleReads);
    const href=initial.match(/href="([^"]+)">Check this exam calendar again<[/]a>/)?.[1];
    assert.ok(href);
    const retry=new URL(href,origin);
    assert.equal(retry.origin+retry.pathname,origin+base);
    assert.deepEqual(Object.fromEntries(retry.searchParams),{after});

    f.setGuardian(verifiedChild);
    assert.match(await f.render(Object.fromEntries(retry.searchParams)),/Synthetic exam.*Choose a child’s result/);
    assert.deepEqual(f.calls.splice(0),[...roleReads,exactRead]);
    f.setGuardian([]);
    await assert.rejects(f.render(Object.fromEntries(retry.searchParams)),denied);
    assert.deepEqual(f.calls.splice(0),roleReads);
  }
});

test('existing verified own and guardian roles still open only their respective actions, while hard or unknown failures cannot recover',async()=>{
  const own=fixture({own:{displayName:'Synthetic actual learner'}});
  const ownView=await own.render({after});
  assert.match(ownView,/View my result/);
  assert.doesNotMatch(ownView,/Choose a child’s result|Exam calendar temporarily unavailable/);
  assert.deepEqual(own.calls,[...roleReads,exactRead]);
  const guardian=fixture({guardian:verifiedChild,own:504,examStatus:403});
  await assert.rejects(guardian.render({after}),denied);
  assert.deepEqual(guardian.calls,[...roleReads,exactRead]);
  for(const own of [401,new Error('Not a typed transport timeout'),{unproven:true}]){
    const refusing=fixture({own});
    await assert.rejects(refusing.render({after}),denied);
    assert.deepEqual(refusing.calls,roleReads);
  }
  const unlinked=fixture({member:false});
  await assert.rejects(unlinked.render({after}),denied);
  assert.deepEqual(unlinked.calls,[roleReads[0]]);
  const invalid=fixture();
  await assert.rejects(invalid.render({after:[after,after]}),denied);
  assert.deepEqual(invalid.calls,[]);
});

test('one signed learner retains the original dated result after a next-year exam appears on the same exact calendar page',async()=>{
  const f=fixture({own:{displayName:'Synthetic same learner'},guardian:404});
  const original=await f.result(exam,{view:'self',after});
  assert.match(original,/2027-02-01.*Historic released grade/);
  assert.doesNotMatch(original,/New-year released grade|2028-02-04/);
  assert.deepEqual(f.calls.splice(0),[roleReads[0],roleReads[1],exactRead,api+'/my-exams/'+exam+'/result']);
  f.setExam(()=>Response.json([session,nextYear]));
  const combined=await f.render({after});
  assert.match(combined,/2027-02-01.*2028-02-04/);
  assert.match(combined,/Synthetic exam.*New academic year exam/);
  for(const selected of [exam,nextYearExam])
    assert.ok(combined.includes(base+'/'+selected+'/result?view=self&amp;after='+after));
  assert.deepEqual(f.calls.splice(0),[...roleReads,exactRead]);
  const historical=await f.result(exam,{view:'self',after});
  assert.match(historical,/2027-02-01.*Historic released grade/);
  assert.doesNotMatch(historical,/New-year released grade|2028-02-04/);
  assert.ok(historical.includes('href="'+base+'?after='+after+'#exam-'+exam+'"'));
  assert.deepEqual(f.calls.splice(0),[roleReads[0],roleReads[1],exactRead,api+'/my-exams/'+exam+'/result']);
  const newer=await f.result(nextYearExam,{view:'self',after});
  assert.match(newer,/2028-02-04.*New-year released grade/);
  assert.doesNotMatch(newer,/Historic released grade|2027-02-01/);
  assert.deepEqual(f.calls,[roleReads[0],roleReads[1],exactRead,api+'/my-exams/'+nextYearExam+'/result']);
});

test('an incomplete or replayed calendar cannot expose either historical or new exam metadata or authorize a result fetch',async()=>{
  const f=fixture({own:{displayName:'Synthetic same learner'},guardian:404});
  const oldCursorRow={...session,id:after,title:'Retained term snapshot returned on wrong page'};
  const lookahead=Array.from({length:29},(_,i)=>({...nextYear,id:id(40+i)}));
  for(const reply of [
    ()=>Response.json([session,nextYear],{status:202}),
    ()=>Response.json([session,nextYear],{status:206}),
    ()=>Response.json([session,nextYear],{headers:{'Content-Range':'items 0-1/32'}}),
    ()=>new Response(JSON.stringify([session,nextYear]),{headers:{'Content-Type':'text/html'}}),
    ()=>new Response('{"truncated":[',{headers:{'Content-Type':'application/json'}}),
    ()=>Response.json([oldCursorRow,session,nextYear]),
    ()=>Response.json([{...oldCursorRow,id:id(1)},session,nextYear]),
    ()=>Response.json([nextYear,session]),
    ()=>Response.json([session,...lookahead,{...session,id:exam.toUpperCase()}]),
  ]){
    f.setExam(reply);
    await assert.rejects(f.render({after}),{status:502});
    assert.deepEqual(f.calls.splice(0),[...roleReads,exactRead]);
    await assert.rejects(f.result(exam,{view:'self',after}),{status:502});
    assert.deepEqual(f.calls.splice(0),[roleReads[0],roleReads[1],exactRead]);
  }
  f.setExam(()=>Response.json([session,nextYear]));
  assert.match(await f.result(exam,{view:'self',after}),/Historic released grade/);
  assert.deepEqual(f.calls,[roleReads[0],roleReads[1],exactRead,api+'/my-exams/'+exam+'/result']);
});

test('duplicate exam titles have distinct accessible result actions using only visible schedule context and rendered ordinals', async()=>{
  const f=fixture({own:{displayName:'Synthetic actual learner'},guardian:verifiedChild});
  const duplicate={...session,id:id(5)};
  const different={...session,id:id(6),classLabel:'Other synthetic class',examOn:'2027-02-02'};
  const unique={...session,id:id(7),title:'Unique exam title'};
  const other=Array.from({length:26},(_,i)=>({...session,id:id(40+i),title:'Other exam '+i}));
  const lookahead={...unique,id:id(99),subjectLabel:'Lookahead-only sensitive subject'};
  f.setExam(()=>Response.json([session,duplicate,different,unique,...other,lookahead]));
  const html=await f.render({after});
  const links=[...html.matchAll(/<a\b[^>]*aria-label="([^"]+)"[^>]*href="([^"]+)"[^>]*>/g)]
    .map(([,label,href])=>({label,href}));
  assert.equal(links.length,60);
  assert.equal(new Set(links.map(({label})=>label)).size,60);
  assert.doesNotMatch(html,/Lookahead-only sensitive subject/);
  const sameContext='Synthetic exam, Science, Synthetic Class, Section B, 2027-02-01, 09:00 to 09:30';
  const otherContext='Synthetic exam, Science, Other synthetic class, Section B, 2027-02-02, 09:00 to 09:30';
  // Verify the exact action links, preserving role separation and cursor.
  for(const view of ['self','family']){
    const prefix=view==='self'?'View my result for ':'Choose a child’s result for ';
    const matching=links.filter(({label})=>label.startsWith(prefix+sameContext));
    assert.equal(matching.length,2);
    assert.match(matching[0]!.label,/, exam \d+ on this page$/);
    assert.match(matching[1]!.label,/, exam \d+ on this page$/);
    for(const examId of [exam,duplicate.id])
      assert.equal(matching.filter(({href})=>href===base+'/'+examId+'/result?view='+view+'&amp;after='+after).length,1);
    assert.ok(links.some(({label,href})=>label===prefix+otherContext && href===base+'/'+different.id+'/result?view='+view+'&amp;after='+after));
    assert.ok(links.some(({label,href})=>label===prefix+unique.title && href===base+'/'+unique.id+'/result?view='+view+'&amp;after='+after));
  }
  for(const {label} of links) assert.doesNotMatch(label,/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/i);
  assert.deepEqual(f.calls,[...roleReads,exactRead]);
});

test('crafted titles cannot impersonate normalized contextual or ordinal result names', async()=>{
  const normalize=(value:string)=>value.normalize('NFC').trim().replace(/\s+/gu,' ').toLowerCase();
  const first={...session,title:'Café exam'};
  const duplicate={...session,id:id(5),title:'CAFE\u0301   EXAM'};
  const different={...session,id:id(6),title:'Café exam',classLabel:'Other synthetic class',examOn:'2027-02-02'};
  const firstContext='Café exam, Science, Synthetic Class, Section B, 2027-02-01, 09:00 to 09:30';
  const otherContext='Café exam, Science, Other synthetic class, Section B, 2027-02-02, 09:00 to 09:30';
  const ordinalCollision={...session,id:id(7),examOn:'2027-02-03',title:firstContext+', exam 1 on this page'};
  const contextCollision={...session,id:id(8),examOn:'2027-02-04',title:otherContext};
  const unique={...session,id:id(9),examOn:'2027-02-05',title:'Unique exam title'};
  for(const impersonators of [[ordinalCollision],[contextCollision],[ordinalCollision,contextCollision]]){
    const f=fixture({own:{displayName:'Synthetic actual learner'},guardian:verifiedChild});
    const rows=[first,duplicate,different,...impersonators,unique];
    f.setExam(()=>Response.json(rows));
    const renderedRows=[...[first,duplicate].sort((a,b)=>a.title.localeCompare(b.title)),different,...impersonators,unique];
    const html=await f.render({after});
    const links=[...html.matchAll(/<a\b[^>]*aria-label="([^"]+)"[^>]*href="([^"]+)"[^>]*>/g)]
      .map(([,label,href])=>({label,href}));
    assert.equal(links.length,rows.length*2);
    assert.equal(new Set(links.map(({label})=>normalize(label))).size,links.length);
    for(const view of ['self','family']){
      const prefix=view==='self'?'View my result for ':'Choose a child’s result for ';
      const selected=links.filter(({label})=>label.startsWith(prefix));
      assert.equal(selected.length,rows.length);
      for(const [index,{label,href}] of selected.entries()){
        assert.ok(label.startsWith(prefix+'Exam '+(index+1)+' on this page: '));
        assert.doesNotMatch(label,/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/i);
        const expected=renderedRows[index]!;
        assert.equal(href,base+'/'+expected.id+'/result?view='+view+'&amp;after='+after);
        assert.ok(normalize(label).includes(normalize(expected.title)));
      }
      assert.equal(new Set(selected.map(({href})=>href)).size,rows.length);
      assert.ok(selected.some(({label,href})=>normalize(label).includes(normalize(otherContext)) && href===base+'/'+different.id+'/result?view='+view+'&amp;after='+after));
    }
    assert.deepEqual(f.calls,[...roleReads,exactRead]);
  }
});
