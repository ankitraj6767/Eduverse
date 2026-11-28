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
const id=(n:number)=>'3ea0df86-4970-42d8-8ddb-'+String(n).padStart(12,'0');
const school=id(1), child=id(2), actor='synthetic-family';
const selection={mode:'children',child,from:'2025-09-01',to:'2025-09-30'};
const cursor='2025-09-05~'+id(3);
const next={...selection,after:cursor};
const scope='/api/v1/schools/'+school+'/my-attendance/children/'+child;
const pagePath='/workspace/'+school+'/my-attendance';
const noAccess=new Error('Synthetic not-found'), signIn=new Error('Synthetic sign-in');
const historic={cursor:'2025-09-04~'+id(4),date:'2025-09-04',status:'PRESENT',classLabel:'Grade 4',section:'A',yearLabel:'2025–26'};
type Query=Record<string,string|string[]|undefined>;

function fixture({status=200,rows=[historic] as unknown[],linked=true}: {status?:number;rows?:unknown[];linked?:boolean}={}){
  const calls:string[]=[];
  const g=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(input,init)=>{
    assert.ok(input instanceof URL);assert.equal(input.origin,'http://127.0.0.1:8080');
    assert.equal(init?.cache,'no-store');assert.equal(init?.method,'GET');
    assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+actor);
    calls.push(input.pathname+input.search);
    if(input.pathname==='/api/v1/me/schools')return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions:[]}]);
    assert.equal(input.pathname,scope);
    return status===200?Response.json(rows):new Response(null,{status});
  };
  function load(file:string):Record<string,unknown>{
    const prior=g.get(file);if(prior)return prior;
    const compiled=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(compiled.diagnostics,[]);
    const mod={exports:{}};g.set(file,mod.exports);
    const importer=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw noAccess;},redirect:(value:string)=>{assert.equal(value,'/workspace');throw signIn;}};
      if(name==='next/link')return ({children,href,className}:{children?:ReactNode;href:string;className?:string})=>createElement('a',{href,className},children);
      if(name.endsWith('.module.css'))return {form:'form',panel:'panel',results:'results',table:'table'};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>actor};
      if(path===resolve(web,'lib/guardian-api'))return {linkedChildren:async(token:string,selected:string)=>{
        assert.deepEqual([token,selected],[actor,school]);
        return linked?[{studentId:child,displayName:'Synthetic child'}]:[];
      }};
      if(path===resolve(web,'lib/student-homework-api'))return {ownStudent:()=>{throw Error('Guardian path must not query self records');}};
      if(path===resolve(web,'app/workspace/[schoolId]/my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(compiled.outputText,['require','module','exports','fetch','process'],{filename:file})(
      importer,mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return mod.exports;
  }
  const screen=load(resolve(web,'app/workspace/[schoolId]/my-attendance/page.tsx')) as {
    default:(props:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
  };
  return {calls,async render(query:Query=selection,schoolId=school){
    return renderToStaticMarkup(await screen.default({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(query)}));
  }};
}

test('typed attendance service 5xx preserves the exact linked-child date selection, without false empty history or retries',async()=>{
  const f=fixture({status:503});
  const html=await f.render(next);
  assert.match(html,/role="status">Recorded attendance for these dates could not be loaded right now/);
  assert.match(html,/name="child" value="/);
  assert.match(html,/value="2025-09-01"/);assert.match(html,/value="2025-09-30"/);
  assert.match(html,/Choose another linked child/);
  assert.doesNotMatch(html,/No attendance marks|No more attendance marks|Recorded attendance table|First page/);
  assert.deepEqual(f.calls,['/api/v1/me/schools',scope+'?'+new URLSearchParams({from:selection.from,to:selection.to,limit:'25',after:cursor})]);
});

test('later empty pages do not claim the entire range is empty and keep the exact first-page link',async()=>{
  const f=fixture({rows:[]});
  const first=await f.render();
  assert.match(first,/No attendance marks are recorded for this range/);
  assert.doesNotMatch(first,/No more attendance marks|First page/);
  const more=await f.render(next);
  assert.match(more,/No more attendance marks on this page/);
  assert.doesNotMatch(more,/No attendance marks are recorded for this range/);
  assert.ok(more.includes('href="'+pagePath+'?mode=children&amp;child='+child+'&amp;from=2025-09-01&amp;to=2025-09-30"'));
});

test('matching authorized rows and existing disabled attendance remain independent states',async()=>{
  const html=await fixture().render(next);
  assert.match(html,/Recorded attendance table/);
  assert.match(html,/Grade 4/);
  assert.match(html,/2025-09-04/);
  const off=await fixture({status:403}).render();
  assert.match(off,/Attendance is not available for this workspace/);
  assert.doesNotMatch(off,/No attendance marks|could not be loaded/);
});

test('revoked child, wrong school, auth, other rejections and malformed history never downgrade to partial success',async()=>{
  const unlinked=fixture({linked:false});
  await assert.rejects(unlinked.render(),(error)=>error===noAccess);
  assert.deepEqual(unlinked.calls,['/api/v1/me/schools']);
  const wrong=fixture();
  await assert.rejects(wrong.render(selection,id(99)),(error)=>error===noAccess);
  assert.deepEqual(wrong.calls,['/api/v1/me/schools']);
  for(const status of [401,404,429]){
    await assert.rejects(fixture({status}).render(),
      (error)=>status===401?error===signIn:status===404?error===noAccess:(error as {status?:number}).status===status);
  }
  await assert.rejects(fixture({rows:[{...historic,status:'UNKNOWN'}]}).render(),{name:'ZodError'});
});
