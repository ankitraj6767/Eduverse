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
const school=id(1), after=id(2), child=id(3), exam=id(4);
const origin='http://127.0.0.1:8080', token='synthetic-exam-family';
const api='/api/v1/schools/'+school, base='/workspace/'+school+'/my-exams', denied=new Error('Synthetic refusal');
const session={id:exam,classLabel:'Synthetic Class',section:'B',subjectLabel:'Science',title:'Synthetic exam',
  examOn:'2027-02-01',startsAt:'09:00',endsAt:'09:30',room:'Synthetic room'};
type Reply=number|object|Error;

function fixture({ own=404, guardian=503, member=true, examStatus=200 }:{
  own?:Reply;guardian?:Reply;member?:boolean;examStatus?:number;
}={}) {
  const calls:string[]=[], loaded=new Map<string,Record<string,unknown>>();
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
    assert.equal(url.pathname,api+'/my-exams');
    assert.equal(url.searchParams.get('limit'),'31');
    return examStatus===200?Response.json([session]):repr(examStatus);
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
  return {calls, setGuardian:(value:Reply)=>{guardian=value;},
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
