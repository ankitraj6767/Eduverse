import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import type { JoinState } from '../app/join-school/actions.ts';

const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const school='c924c358-da6a-47ec-a02e-15ef456f610a', other='c924c358-da6a-47ec-a02e-15ef456f610b';
const origin='https://eduverse.test', apiOrigin='http://127.0.0.1:8080', scope='app/join-school';
const code='a'.repeat(43), syntheticSession='synthetic-session';
const exact='/api/v1/schools/'+school+'/member-invites/redeem';
const ready={kind:'ready',message:''} as JoinState;

function fixture(reply:Response|Error, options:{origin?:string; noSession?:boolean}={}) {
  const fetches:string[]=[], landings:string[]=[];
  const redirected=new Error('Ordinary workspace handoff');
  let rendered=ready;
  const modules=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,request)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,apiOrigin);
    assert.equal(url.pathname,exact);
    assert.equal(url.search,'');
    assert.equal(request?.method,'POST');
    assert.equal(request?.cache,'no-store');
    assert.equal(new Headers(request?.headers).get('authorization'),'Bearer '+syntheticSession);
    assert.deepEqual(JSON.parse(String(request?.body)),{token:code});
    fetches.push(url.pathname);
    if(reply instanceof Error)throw reply;
    return reply;
  };
  function load(file:string):Record<string,unknown>{
    const existing=modules.get(file);
    if(existing)return existing;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
      fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'},
    });
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/headers')return {headers:async()=>new Headers({Origin:options.origin??origin})};
      if(name==='next/navigation')return {redirect:(path:string)=>{landings.push(path);throw redirected;}};
      if(name==='react')return {useActionState:()=>[rendered,()=>{},false]};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {appOrigin:()=>origin,sessionToken:async()=> options.noSession?null:syntheticSession};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:apiOrigin}});
    return module.exports;
  }
  const {joinSchool}=load(resolve(web,scope,'actions.ts')) as typeof import('../app/join-school/actions');
  const {JoinForm}=load(resolve(web,scope,'form.tsx')) as typeof import('../app/join-school/form');
  return {fetches,landings,redirected,async submit(previous=ready,schoolId=school){
    const fields=new FormData();
    fields.set('school',schoolId);
    fields.set('token',code);
    return joinSchool(previous,fields);
  },render(state:JoinState){
    rendered=state;
    return renderToStaticMarkup(JoinForm());
  }};
}

test('only the synchronous exact 204 hands off to the ordinary authenticated workspace chooser',async()=>{
  const f=fixture(new Response(null,{status:204}));
  await assert.rejects(f.submit(),f.redirected);
  assert.deepEqual(f.fetches,[exact]);
  assert.deepEqual(f.landings,['/workspace?joined=1']);
  assert.doesNotMatch(f.landings[0]!,/guardian|child|token/);
});

test('unexpected or lost redeem response preserves uncertainty, with a read-only tokenless exact-school link and no repeated POST',async()=>{
  for(const reply of [new Response('Private upstream diagnostic',{status:200}), new Response(null,{status:202}),
    new Response(null,{status:204,headers:{'Content-Range':'items 0-0/2'}}),
    new Response('Private upstream diagnostic',{status:503}), new DOMException('Private timeout diagnostic','TimeoutError')]){
    const f=fixture(reply);
    const unresolved=await f.submit();
    assert.equal(unresolved.kind,'unconfirmed');
    assert.deepEqual(f.landings,[]);
    const html=f.render(unresolved);
    assert.match(html,/could not confirm/);
    assert.equal(html.match(/href="([^"]+)"[^>]*>Check school access<[/]a>/)?.[1],'/workspace/'+school);
    assert.doesNotMatch(html,/name="token"|Join school|Private (?:upstream|timeout)|linked guardian|relationship confirmed|https?:\/\//);
    assert.ok(!html.includes(code));
    assert.deepEqual(await f.submit(unresolved,other),unresolved);
    assert.deepEqual(f.fetches,[exact]);
    assert.deepEqual(f.landings,[]);
  }
});

test('401, 403 and 404 preserve definite refusal and never claim guardian access',async()=>{
  for(const [status,message] of [[401,/Sign in again/],[403,/verified email/],[404,/can’t be used/]] as const){
    const f=fixture(new Response(null,{status}));
    const result=await f.submit();
    assert.match(result.message,message);
    assert.match(f.render(result),/Join school/);
    assert.doesNotMatch(f.render(result),/Check school access/);
    assert.deepEqual(f.landings,[]);
    assert.deepEqual(f.fetches,[exact]);
  }
  const noSession=fixture(new Response(null,{status:204}),{noSession:true});
  assert.match((await noSession.submit()).message,/Sign in again/);
  const badOrigin=fixture(new Response(null,{status:204}),{origin:'https://another.test'});
  assert.match((await badOrigin.submit()).message,/Request not allowed/);
  const badRoute=fixture(new Response(null,{status:204}));
  assert.match((await badRoute.submit(ready,'https://another.test')).message,/Check the school ID/);
  for(const f of [noSession,badOrigin,badRoute])assert.deepEqual(f.fetches,[]);
});

test('a tampered previous UI state cannot inject a destination into the retry or make a write',async()=>{
  const f=fixture(new Response(null,{status:204}));
  const value=await f.submit({kind:'unconfirmed',message:'Forger string',schoolId:'//another.test'} as JoinState);
  const html=f.render(value);
  assert.doesNotMatch(html,/Forger string|another.test/);
  assert.deepEqual(f.landings,[]);
  assert.deepEqual(f.fetches,[]);
});

test('a valid mixed-case school UUID still uses the canonical exact workspace scope after an unknown result',async()=>{
  const f=fixture(new Response(null,{status:503}));
  const unresolved=await f.submit(ready,school.toUpperCase());
  assert.deepEqual(f.fetches,[exact]);
  assert.doesNotMatch(f.render(unresolved),new RegExp(school.toUpperCase()));
  assert.equal(f.render(unresolved).match(/href="([^"]+)"[^>]*>Check school access<[/]a>/)?.[1],'/workspace/'+school);
});
