import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToReadableStream} from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const a='f7110000-0000-4000-8000-000000000001',b='f7110000-0000-4000-8000-000000000002';
const schools=[{id:a,displayName:'Synthetic Cedar',slug:'synthetic-cedar',permissions:[]},
  {id:b,displayName:'Synthetic Willow',slug:'synthetic-willow',permissions:[]}];
const origin='http://127.0.0.1:8080',member='/api/v1/me/schools',token='synthetic-workspace-member';
const colors:Record<string,string>={[a]:'#293b64',[b]:'#904218'};
const appearance=(school:string)=>'/api/v1/schools/'+school+'/workspace-appearance';
const denied=new Error('Synthetic unavailable'),unauthenticated=new Error('Synthetic sign-in');
const documentFor=(school:string)=>({schoolId:school,schemaVersion:1,accent:colors[school]});
const privateJson=(body:unknown)=>Response.json(body,{headers:{'Cache-Control':'no-store, private'}});

function fixture({available=schools,reply=school=>privateJson(documentFor(school)),signed=true,childrenReply,ownStudent}:{
  available?:typeof schools;reply?:(school:string)=>Response;signed?:boolean;
  childrenReply?:(school:string)=>Response;ownStudent?:string;
}={}){
  const calls:string[]=[],modules=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.body,undefined);
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.redirect,'error');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname);
    if(url.pathname===member)return Response.json(available);
    const selected=schools.find(({id})=>url.pathname.startsWith('/api/v1/schools/'+id+'/'));
    assert.ok(selected,'Unexpected public or cross-scope fetch');
    assert.doesNotMatch(url.pathname,/\/branding$/);
    if(url.pathname===appearance(selected.id)){
      assert.equal(url.search,'');
      return reply(selected.id);
    }
    if(childrenReply&&url.pathname==='/api/v1/schools/'+selected.id+'/my-children'){
      assert.equal(url.search,'?limit=1');
      return childrenReply(selected.id);
    }
    if(ownStudent===selected.id&&url.pathname==='/api/v1/schools/'+selected.id+'/my-student'){
      assert.equal(url.search,'');
      return privateJson({displayName:'Synthetic own learner'});
    }
    // Other optional existing baseline routes are disabled in this small fixture.
    return new Response(null,{status:404});
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw unauthenticated;}};
      if(name==='next/link')return ({children,href,className}:{children?:ReactNode;href:string;className?:string})=>
        createElement('a',{href,className},children);
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>signed?token:null};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/page.tsx')) as typeof import('../app/workspace/[schoolId]/page.tsx');
  return {calls,async render(schoolId:string){
    const result=await route.default({params:Promise.resolve({schoolId}),searchParams:Promise.resolve({})});
    const stream=await renderToReadableStream(result);
    await stream.allReady;
    return new Response(stream).text();
  }};
}
const appearanceCalls=(calls:string[])=>calls.filter(path=>path.endsWith('/workspace-appearance'));
const accent=(html:string)=>html.match(/data-workspace-accent=""[^>]*>\s*<circle[^>]*fill="([^"]+)"/)?.[1];

test('an existing ordinary exact-school member sees only this workspace’s committed decorative accent',async()=>{
  const f=fixture();
  for(const school of [a,b,a]){
    const html=await f.render(school);
    assert.equal(accent(html),colors[school]);
    assert.match(html,/<h1>School workspace<\/h1>/);
    assert.match(html,/My school calendar/);
    assert.ok(html.includes('aria-hidden="true" data-workspace-accent=""'));
    assert.ok(!html.includes(colors[school===a?b:a]));
  }
  assert.deepEqual(appearanceCalls(f.calls),[appearance(a),appearance(b),appearance(a)]);
});

test('unverified appearance uses the same neutral workspace, and denied membership never probes for appearance',async()=>{
  const cases=[
    ()=>new Response(null,{status:404}), ()=>new Response(null,{status:503}),
    ()=>privateJson(documentFor(b)), ()=>privateJson({...documentFor(a),schemaVersion:2}),
    ()=>privateJson({...documentFor(a),accent:'not-a-hex-accent'}),
    ()=>privateJson({...documentFor(a),displayName:'not-an-appearance-field'}),
    ()=>Response.json(documentFor(a)),
    ()=>Response.json(documentFor(a),{status:206,headers:{'Cache-Control':'private, no-store'}}),
    ()=>new Response(' '.repeat(513)+JSON.stringify(documentFor(a)),{headers:{'Cache-Control':'private, no-store','Content-Type':'application/json'}}),
    ()=>new Response('{"schoolId":"'+b+'","schoolId":"'+a+'","schemaVersion":1,"accent":"#293b64"}',
      {headers:{'Cache-Control':'private, no-store','Content-Type':'application/json'}}),
  ];
  for(const reply of cases){
    const f=fixture({reply}),html=await f.render(a);
    assert.doesNotMatch(html,/data-workspace-accent|#293b64|#904218/);
    assert.match(html,/<h1>School workspace<\/h1>/);
    assert.match(html,/My school calendar/);
    assert.deepEqual(appearanceCalls(f.calls),[appearance(a)]);
  }
  const noSchool=fixture({available:[schools[1]]});
  await assert.rejects(noSchool.render(a),denied);
  assert.deepEqual(noSchool.calls,[member]);
  const publicCaller=fixture({signed:false});
  await assert.rejects(publicCaller.render(a),unauthenticated);
  assert.deepEqual(publicCaller.calls,[]);
});


test('family shortcuts wait for complete linked-child evidence in this authorized workspace',async()=>{
  const row={studentId:'f7110000-0000-4000-8000-000000000011',displayName:'Synthetic linked learner'};
  const response=(mode:'empty'|'partial'|'ranged'|'complete')=>{
    const init=mode==='partial'?{status:206}:mode==='ranged'?{headers:{'Content-Range':'items 0-0/2'}}:{};
    return Response.json(mode==='empty'?[]:[row],init);
  };
  const seen:Array<'empty'|'partial'|'ranged'|'complete'>=['empty','partial','ranged','complete'];
  const childRead=(school:string)=>'/api/v1/schools/'+school+'/my-children';
  let mode:typeof seen[number]='empty';
  const f=fixture({childrenReply(school){
    assert.equal(school,a);
    return response(mode);
  }});
  for(mode of seen){
    const html=await f.render(a);
    assert.match(html,/<h1>School workspace<\/h1>/);
    assert.match(html,/My school calendar/);
    const base='/workspace/'+a;
    for(const target of ['/my-children','/my-report-cards','/my-invoices']){
      assert.equal(html.includes('href="'+base+target+'"'),mode==='complete');
    }
    assert.doesNotMatch(html,/Synthetic linked learner|f7110000-0000-4000-8000-000000000011/);
  }
  assert.deepEqual(f.calls.filter(call=>call.endsWith('/my-children')),Array(seen.length).fill(childRead(a)));
  assert.ok(!f.calls.some(call=>call.includes('/my-report-cards')),'no eager report fetch');

  const learner=fixture({childrenReply:()=>response('partial'),ownStudent:a});
  const own=await learner.render(a);
  assert.ok(own.includes('href="/workspace/'+a+'/my-report-cards"'),'independent learner access is unchanged');
  assert.ok(!own.includes('href="/workspace/'+a+'/my-children"'),'partial link does not manufacture guardian access');

  const noSchool=fixture({available:[schools[1]],childrenReply:()=>assert.fail('must not read children without this membership')});
  await assert.rejects(noSchool.render(a),denied);
  assert.deepEqual(noSchool.calls,[member]);
});
