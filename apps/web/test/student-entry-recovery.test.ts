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

const root=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const id=(n:number)=>'15feb373-0e9e-46a8-bae9-'+String(n).padStart(12,'0');
const cedar=id(1),willow=id(2),foreigner=id(3),cursor=id(4),work=id(5);
const scope='app/workspace/[schoolId]/student', origin='http://127.0.0.1:8080';
const member='/api/v1/me/schools',api=(school:string)=>'/api/v1/schools/'+school;
const student=(school:string)=>api(school)+'/my-student',assignments=(school:string)=>api(school)+'/my-student-homework';
const url=(school:string)=>'/workspace/'+school+'/student';
const denied=new Error('Neutral unavailable'), redirect=new Error('Sign-in redirect');
const label='Fictional linked identity', title='Fictional assignment', form='TEST: existing assignment form';

function fixture() {
  const calls:{path:string;query:Record<string,string>}[]=[];
  const state=new Map<string,number|Error>();
  const modules=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(input,options)=>{
    assert.ok(input instanceof URL);
    assert.equal(input.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.body,undefined);
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer synthetic-student');
    const path=input.pathname;
    calls.push({path,query:Object.fromEntries(input.searchParams)});
    if(path===member)return Response.json([
      {id:cedar,displayName:'Synthetic Cedar',slug:'cedar',permissions:[]},
      {id:willow,displayName:'Synthetic Willow',slug:'willow',permissions:[]},
    ]);
    for(const school of [cedar,willow]){
      if(path===student(school)){
        const reply=state.get(school)??200;
        if(reply instanceof Error)throw reply;
        return reply===200?Response.json({displayName:school===cedar?label:'Other linked identity'}):
          new Response('Private upstream diagnostic',{status:reply});
      }
      if(path===assignments(school)){
        return Response.json(school===willow?[]:[{
          id:work,title,instructions:'Fictional assignment instructions',classLabel:'Historical source class',section:'A',
          subjectLabel:'English',dueOn:'2027-01-01',submissionRevision:null,
        }]);
      }
    }
    return assert.fail('Unexpected exact read '+path);
  };
  function load(file:string):Record<string,unknown>{
    const previous=modules.get(file);
    if(previous)return previous;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
      fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'},
    });
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(path:string)=>{
        assert.equal(path,'/workspace');throw redirect;
      }};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(name.endsWith('.module.css'))return {};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(root,'lib/auth'))return {sessionToken:async()=> 'synthetic-student'};
      if(path===resolve(root,scope,'form'))return {StudentAnswerForm:()=>createElement('span',null,form)};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const {default:page}=load(resolve(root,scope,'page.tsx')) as typeof import('../app/workspace/[schoolId]/student/page');
  return {calls,state,async render(schoolId:string,query:{after?:string|string[];work?:string|string[]}={}){
    return renderToStaticMarkup(await page({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(query)}));
  }};
}

const paths=(values:{path:string}[])=>values.map(({path})=>path);

test('student entry outage keeps only the exact read-only school, assignment and page retry until current link returns',async()=>{
  for(const trouble of [503,new DOMException('Private timeout diagnostic','TimeoutError')]){
    const f=fixture();
    f.state.set(cedar,trouble);
    const unavailable=await f.render(cedar,{after:cursor,work});
    assert.match(unavailable,/Student access temporarily unavailable/);
    assert.doesNotMatch(unavailable,/Signed in as|No published homework|Fictional linked identity|Fictional assignment|TEST: existing assignment form|Private (?:upstream|timeout)|not enrolled|unplaced/);
    const href=unavailable.match(/href="([^"]+)"[^>]*>Check student access again<[/]a>/)?.[1];
    assert.ok(href);
    const fresh=new URL(href.replaceAll('&amp;','&'),origin);
    assert.equal(fresh.pathname,url(cedar));
    assert.deepEqual(Object.fromEntries(fresh.searchParams),{after:cursor,work});
    assert.deepEqual(paths(f.calls.splice(0)),[member,student(cedar)]);
    f.state.delete(cedar);
    const reopened=await f.render(fresh.pathname.split('/')[2]!,Object.fromEntries(fresh.searchParams));
    assert.match(reopened,/Signed in as Fictional linked identity/);
    assert.match(reopened,/Fictional assignment/);
    assert.match(reopened,/TEST: existing assignment form/);
    assert.deepEqual(paths(f.calls),[member,student(cedar),assignments(cedar)]);
    assert.equal(f.calls.at(-1)?.query.after,cursor);
  }
});

test('school switch never renders earlier identity or guesses enrollment from empty assignments',async()=>{
  const f=fixture();
  assert.match(await f.render(cedar),/Fictional linked identity/);
  f.calls.splice(0);
  f.state.set(willow,502);
  const unavailable=await f.render(willow);
  assert.equal(unavailable.match(/href="([^"]+)"[^>]*>Check student access again<[/]a>/)?.[1],url(willow));
  assert.doesNotMatch(unavailable,/Fictional linked identity|Other linked identity|Fictional assignment|No published homework/);
  assert.deepEqual(paths(f.calls.splice(0)),[member,student(willow)]);
  f.state.delete(willow);
  const noWork=await f.render(willow);
  assert.match(noWork,/No published homework is available/);
  assert.doesNotMatch(noWork,/Fictional linked identity|not enrolled|unplaced|Historical source class/);
  assert.deepEqual(paths(f.calls.splice(0)),[member,student(willow),assignments(willow)]);
  await assert.rejects(f.render(willow,{work}),denied);
  assert.deepEqual(paths(f.calls.splice(0)),[member,student(willow),assignments(willow)]);
  await assert.rejects(f.render(foreigner),denied);
  assert.deepEqual(paths(f.calls),[member]);
});

test('session, scope, malformed navigation and non-transient transport failures preserve original refusal',async()=>{
  for(const [status,expected] of [[401,redirect],[403,denied],[404,denied]] as const){
    const f=fixture();
    f.state.set(cedar,status);
    await assert.rejects(f.render(cedar,{after:cursor,work}),expected);
    assert.deepEqual(paths(f.calls),[member,student(cedar)]);
  }
  const f=fixture(),unexpected=new TypeError('Generic programming failure');
  f.state.set(cedar,unexpected);
  await assert.rejects(f.render(cedar,{work:[work,work]}),denied);
  assert.deepEqual(f.calls,[]);
  await assert.rejects(f.render(cedar),unexpected);
  assert.deepEqual(paths(f.calls),[member,student(cedar)]);
});
