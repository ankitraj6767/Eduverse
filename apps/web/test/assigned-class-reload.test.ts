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

const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const id=(n:number)=>'ac0fd6ec-6edc-4f79-a87b-'+String(n).padStart(12,'0');
const [school,year,first,second,student]=[1,2,3,4,5].map(id);
const schoolPath='/api/v1/schools/'+school;
const membership='/api/v1/me/schools', assignments=schoolPath+'/my-classes';
const roster=schoolPath+'/academic-years/'+year+'/classes/'+first+'/students';
const origin='http://127.0.0.1:8080',token='synthetic-assigned-staff';
const absent=new Error('synthetic scope not found');
const metadata={yearId:year,yearLabel:'Synthetic year',startsOn:'2025-08-01',endsOn:'2026-06-30',
  attendanceAvailable:true,canMarkAttendance:false};
const selected={...metadata,classId:first,label:'Previously assigned class',section:'A'};
const retained={...metadata,classId:second,label:'Still assigned class',section:'B'};

test('a fresh My classes response removes one previously visible class without fetching its old roster or attendance',async()=>{
  const calls:string[]=[];
  let listed=[selected,retained];
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');assert.equal(options?.cache,'no-store');assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname);
    if(url.pathname===membership)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions:[]}]);
    if(url.pathname===assignments)return Response.json(listed);
    assert.equal(url.pathname,roster);
    assert.deepEqual([...url.searchParams],[['after',''],['limit','25']]);
    return Response.json([{id:student,studentNumber:'SYNTH-11',displayName:'Synthetic roster row'}]);
  };

  // Exercise the actual route and server-only adapter: only Next request
  // hooks and the local HTTP fixture stand in for the real session/API.
  const modules=new Map<string,Record<string,unknown>>();
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file);if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}};modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw absent;}};
      if(name==='next/link')return ({children,prefetch:_prefetch, ...props}:{children?:ReactNode;href:string;prefetch?:boolean})=>
        createElement('a',props,children);
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      if(name==='./mark-form')return {AssignedMarkForm:()=>assert.fail('unexpected edit control')};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const page=load(resolve(web,'app/workspace/[schoolId]/my-classes/page.tsx')) as typeof import('../app/workspace/[schoolId]/my-classes/page.tsx');
  const render=async(query:{year?:string;class?:string;date?:string}={})=>{
    calls.length=0;
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(query)}));
  };
  const oldList=await render();
  assert.match(oldList,/Previously assigned class/);
  assert.match(oldList,/Still assigned class/);
  assert.deepEqual(calls,[membership,assignments]);
  const exact={year,class:first};
  assert.match(await render(exact),/Synthetic roster row/);
  assert.deepEqual(calls,[membership,assignments,roster]);

  // This changes read fixture data only. No permission or assignment is
  // created/revoked by this test, and the same staff session stays active.
  listed=[retained];
  const newList=await render();
  assert.match(newList,/Still assigned class/);assert.ok(newList.includes(second));
  assert.doesNotMatch(newList,/Previously assigned class|Synthetic roster row|No classes are assigned/);
  assert.ok(!newList.includes(first));
  assert.deepEqual(calls,[membership,assignments]);
  for(const previousLink of [exact,{...exact,date:'2025-09-05'}]){
    await assert.rejects(render(previousLink),absent);
    assert.deepEqual(calls,[membership,assignments]);
  }
});
