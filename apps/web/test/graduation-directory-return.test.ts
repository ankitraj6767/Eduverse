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

import {openGraduation,sealGraduation} from '../lib/graduation-ticket.ts';

type Query=Record<string,string|string[]>;
const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const school='7f570ebd-28a6-4515-9e46-1349de366801',student='7f570ebd-28a6-4515-9e46-1349de366802';
const origin='http://127.0.0.1:8080', workspace='/workspace/'+school, profile=workspace+'/students/'+student;
const graduation=profile+'/graduation', member='/api/v1/me/schools', allocation='/api/v1/schools/'+school+'/students/'+student;
const schoolRoot='/api/v1/schools/'+school, capability=schoolRoot+'/graduation/capabilities', records=allocation+'/graduation';
const view='app/workspace/[schoolId]/students/[studentId]';
const key=Buffer.alloc(32, 21), actor='synthetic-registrar', date='2026-12-01';
const cursor='SYNTH.024';
const released={
  id:'7f570ebd-28a6-4515-9e46-1349de366810',academicYearId:'7f570ebd-28a6-4515-9e46-1349de366811',
  classId:'7f570ebd-28a6-4515-9e46-1349de366812',academicYearLabel:'Fictional academic year',
  classLabel:'Fictional class',section:'A',draftedOn:'2026-11-29',releasedOn:date,state:'RELEASED',revision:2,
};
const notFound=new Error('Synthetic not found'), signIn=new Error('Synthetic sign-in');
const registrar=['students.read','graduation.read'];

function fixture({permissions=registrar, status=200, signed=true, available=true}: {permissions?:string[];status?:number;signed?:boolean;available?:boolean}={}) {
  const calls:{path:string;query:Record<string,string>}[]=[];
  const modules=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,request)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(request?.method,'GET');
    assert.equal(request?.cache,'no-store');
    assert.equal(request?.body,undefined);
    assert.equal(new Headers(request?.headers).get('Authorization'),'Bearer '+actor);
    const path=url.pathname,query=Object.fromEntries(url.searchParams);
    calls.push({path,query});
    if(path===member)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions}]);
    if(path===allocation){
      assert.deepEqual(query,{});
      return Response.json({id:student,studentNumber:'SYNTH.025',displayName:'Synthetic current learner',revision:0});
    }
    assert.deepEqual(query,{});
    if(path===capability)return Response.json({canRead:available,canDraft:false,canRelease:false,schoolToday:date});
    assert.ok([records,records+'/'+released.id].includes(path),'no action or extra data request');
    return status===200?Response.json(released):new Response(null,{status});
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};modules.set(file,module.exports);
    const importer=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw notFound;},redirect:(dest:string)=>{assert.equal(dest,'/workspace');throw signIn;}};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>signed?actor:null,key:()=>key};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importer,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  async function render(path:string,query:Query={}){
    assert.ok([profile,graduation].includes(path));
    const page=load(resolve(web,view,path===profile?'page.tsx':'graduation/page.tsx')) as {
      default:(props:{params:Promise<{schoolId:string;studentId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
    };
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:school,studentId:student}),
      searchParams:Promise.resolve(query)}));
  }
  return {calls,render};
}

function click(html:string,text:string){
  const href=Array.from(html.matchAll(/<a ([^>]*)>([^<]*)/g)).find(([, ,label])=>label.trim()===text)?.[1]
    .match(/href="([^"]+)"/)?.[1];
  assert.ok(href,'Missing '+text);
  const url=new URL(href.replaceAll('&amp;','&'),origin);
  assert.equal(url.origin,origin);
  return {path:url.pathname,query:Object.fromEntries(url.searchParams)};
}


test('a read-only released graduation visit returns to the exact student and original directory page',async()=>{
  const f=fixture();
  const studentPage=await f.render(profile,{from:cursor});
  const priorDirectory=click(studentPage,'Student directory');
  assert.deepEqual(priorDirectory,{path:workspace,query:{after:cursor}});
  const overviewEntry=click(studentPage,'Graduation record');
  const overview=await f.render(overviewEntry.path,overviewEntry.query);
  assert.match(overview,/Current graduation record/);
  const exactEntry=click(overview,'Review exact graduation record');
  const exact=await f.render(exactEntry.path,exactEntry.query);
  assert.match(exact,/Released internally/);
  assert.match(exact,/This record is terminal and read-only/);
  assert.doesNotMatch(exact,/Confirm private graduation change|Synthetic current learner/);
  const backToStudent=click(exact,'Back to student record');
  assert.deepEqual(backToStudent,{path:profile,query:{from:cursor}});
  assert.deepEqual(click(await f.render(backToStudent.path,backToStudent.query),'Student directory'),priorDirectory);
  assert.deepEqual(overviewEntry,{path:graduation,query:{from:cursor}});
  assert.equal(exactEntry.query.from,cursor);
  assert.deepEqual(await openGraduation(key,actor,{schoolId:school,studentId:student},exactEntry.query.selection!),
    {kind:'record',id:released.id});
  assert.deepEqual(click(exact,'Graduation overview'),overviewEntry);
  assert.deepEqual(f.calls.map(({path})=>path),[
    member,allocation,capability, member,capability,allocation,records,
    member,capability,allocation,records+'/'+released.id, member,allocation,capability,
  ]);
  assert.ok(f.calls.every(({query})=>Object.keys(query).length===0));
});

test('optional invalid graduation directory hints fall back without replacing exact read authority',async()=>{
  const selection=await sealGraduation(key,actor,{schoolId:school,studentId:student},{kind:'record',id:released.id});
  for(const from of [undefined,[cursor,cursor],'//foreign.example','x'.repeat(41)]){
    const f=fixture();
    const exact=await f.render(graduation,{selection,...(from?{from}:{})});
    assert.match(exact,/Released internally/);
    assert.deepEqual(click(exact,'Back to student record'),{path:profile,query:{}});
    assert.deepEqual(click(exact,'Graduation overview'),{path:graduation,query:{}});
    assert.deepEqual(f.calls.map(({path})=>path),[member,capability,allocation,records+'/'+released.id]);
    assert.ok(f.calls.every(({query})=>Object.keys(query).length===0));
  }
  for(const options of [{permissions:['students.read']},{available:false},{status:403},{status:404}]){
    const f=fixture(options);
    await assert.rejects(f.render(graduation,{from:cursor,selection}),notFound);
    assert.deepEqual(f.calls.map(({path})=>path),options.permissions?[member]:
      options.available===false?[member,capability]:[member,capability,allocation,records+'/'+released.id]);
  }
  const anonymous=fixture({signed:false});
  await assert.rejects(anonymous.render(graduation,{from:cursor,selection}),signIn);
  assert.deepEqual(anonymous.calls,[]);
});
