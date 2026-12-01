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

type Query=Record<string,string|string[]>;
const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const school='7f570ebd-28a6-4515-9e46-1349de366801',student='7f570ebd-28a6-4515-9e46-1349de366802';
const origin='http://127.0.0.1:8080', workspace='/workspace/'+school, profile=workspace+'/students/'+student;
const access=profile+'/guardians', member='/api/v1/me/schools', allocation='/api/v1/schools/'+school+'/students/'+student;
const guardianApi=allocation+'/guardians', view='app/workspace/[schoolId]/students/[studentId]';
const cursor='SYNTH.024';
const links=Array.from({length:25},(_,i)=>({subject:'synthetic-guardian-'+String(i+1).padStart(2,'0'),verifiedAt:'2026-11-21T11:20:00Z'}));
const notFound=new Error('Synthetic not found'), signIn=new Error('Synthetic sign-in');
const teacher=['students.read','students.guardians.manage'];

function fixture({permissions=teacher, status=200, signed=true, studentStatus=200}: {
  permissions?:string[];status?:number|DOMException;signed?:boolean;studentStatus?:number;
}={}) {
  const calls:{path:string;query:Record<string,string>}[]=[];
  const modules=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,request)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(request?.method,'GET');
    assert.equal(request?.cache,'no-store');
    assert.equal(request?.body,undefined);
    assert.equal(new Headers(request?.headers).get('Authorization'),'Bearer synthetic-teacher');
    const path=url.pathname,query=Object.fromEntries(url.searchParams);
    calls.push({path,query});
    if(path===member)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions}]);
    if(path===allocation){
      assert.deepEqual(query,{});
      if(studentStatus!==200){
        // Use a real asynchronous completion so the list can fail first.
        await new Promise<void>((resolve)=>setImmediate(resolve));
        return new Response(null,{status:studentStatus});
      }
      return Response.json({id:student,studentNumber:'SYNTH.025',displayName:'Synthetic current learner',revision:0});
    }
    assert.equal(path,guardianApi);
    assert.equal(query.limit,'25');
    assert.deepEqual(Object.keys(query).sort(),query.after?['after','limit']:['limit']);
    if(status instanceof DOMException)throw status;
    return status===200?Response.json(links.filter(row=>row.subject>(query.after??''))):new Response(null,{status});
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
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>signed?'synthetic-teacher':null};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importer,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  async function render(path:string,query:Query={}){
    assert.ok([profile,access].includes(path));
    const page=load(resolve(web,view,path===profile?'page.tsx':'guardians/page.tsx')) as {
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

test('verified guardian access and its pages keep the originating student directory and exact student',async()=>{
  const f=fixture();
  // The directory's existing page-2 record link passes its accepted cursor using "from".
  const studentPage=await f.render(profile,{from:cursor});
  assert.deepEqual(click(studentPage,'Student directory'),{path:workspace,query:{after:cursor}});
  const detail=click(studentPage,'Guardian access');
  assert.deepEqual(detail,{path:access,query:{from:cursor}});
  const linked=await f.render(detail.path,detail.query);
  assert.deepEqual(click(linked,'Student directory'),{path:workspace,query:{after:cursor}});
  assert.deepEqual(click(linked,'Student record'),{path:profile,query:{from:cursor}});
  const more=click(linked,'Next page');
  assert.deepEqual(more,{path:access,query:{from:cursor,after:'synthetic-guardian-24'}});
  const next=await f.render(more.path,more.query);
  assert.match(next,/synthetic-guardian-25/);
  assert.deepEqual(click(next,'First page'),detail);
  assert.deepEqual(click(next,'Student directory'),{path:workspace,query:{after:cursor}});
  const returnStudent=click(next,'Student record');
  assert.deepEqual(returnStudent,{path:profile,query:{from:cursor}});
  assert.deepEqual(click(await f.render(returnStudent.path,returnStudent.query),'Student directory'),{path:workspace,query:{after:cursor}});
  assert.deepEqual(f.calls.filter(({path})=>path===guardianApi),[
    {path:guardianApi,query:{limit:'25'}},{path:guardianApi,query:{limit:'25',after:'synthetic-guardian-24'}},
  ]);
});

test('direct navigation stays unchanged and directory return cannot replace a permission or guardian cursor',async()=>{
  const f=fixture();
  const direct=await f.render(profile);
  assert.deepEqual(click(direct,'Guardian access'),{path:access,query:{}});
  const guardian=await f.render(access);
  assert.deepEqual(click(guardian,'Student directory'),{path:workspace,query:{}});
  assert.deepEqual(click(guardian,'Student record'),{path:profile,query:{}});
  assert.deepEqual(click(guardian,'Next page'),{path:access,query:{after:'synthetic-guardian-24'}});
  for(const invalid of [[cursor,cursor],'//foreign.example','x'.repeat(41)]){
    const closed=fixture();
    await assert.rejects(closed.render(access,{from:invalid}),notFound);
    assert.deepEqual(closed.calls,[]);
  }
  const missing=fixture({permissions:['students.read']});
  assert.doesNotMatch(await missing.render(profile,{from:cursor}),/>Guardian access/);
  await assert.rejects(missing.render(access,{from:cursor}),notFound);
  assert.equal(missing.calls.some(({path})=>path===guardianApi),false);
  const stale=fixture({status:403});
  await assert.rejects(stale.render(access,{from:cursor}),notFound);
  const anon=fixture({signed:false});
  await assert.rejects(anon.render(access,{from:cursor}),signIn);
  assert.deepEqual(anon.calls,[]);
});

test('a temporary later guardian-list failure preserves both cursors after fresh exact student proof',async()=>{
  const after='synthetic-guardian-24';
  const query={from:cursor,after};
  const expected=[
    {path:member,query:{}},{path:allocation,query:{}},{path:guardianApi,query:{limit:'25',after}},
  ];
  for(const status of [502,503,504,new DOMException('Synthetic upstream timeout','TimeoutError')]){
    const f=fixture({status});
    const html=await f.render(access,query);
    assert.match(html,/Linked guardian accounts could not be checked right now/);
    assert.doesNotMatch(html,/Synthetic current learner|synthetic-guardian-25|No active guardian accounts|First page|Next page|Revoke|Create guardian invitation/);
    assert.deepEqual(click(html,'Student directory'),{path:workspace,query:{after:cursor}});
    assert.deepEqual(click(html,'Student record'),{path:profile,query:{from:cursor}});
    const retry=click(html,'Retry this guardian page');
    assert.deepEqual(retry,{path:access,query});
    assert.deepEqual(f.calls,expected);

    const restored=fixture();
    const verified=await restored.render(retry.path,retry.query);
    assert.match(verified,/synthetic-guardian-25/);
    assert.doesNotMatch(verified,/Retry this guardian page|synthetic-guardian-24/);
    assert.deepEqual(restored.calls,expected);
  }
  for(const studentStatus of [401,403,404]){
    const f=fixture({status:503,studentStatus});
    await assert.rejects(f.render(access,query),studentStatus===401?signIn:notFound);
    assert.deepEqual(f.calls,expected);
  }
  const aborted=new DOMException('Synthetic cancellation','AbortError');
  await assert.rejects(fixture({status:aborted}).render(access,query),aborted);
  await assert.rejects(fixture({status:429}).render(access,query),{status:429});
});
