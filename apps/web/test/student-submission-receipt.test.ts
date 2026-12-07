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
const id=(n:number)=>'b51a8ca0-a255-4cda-8f9a-'+String(n).padStart(12,'0');
const school=id(1), after=id(50), work=id(53), origin='https://student-receipt.invalid', actor='synthetic-student';
const schoolApi='/api/v1/schools/'+school, member='/api/v1/me/schools', own=schoolApi+'/my-student';
const list=schoolApi+'/my-student-homework?limit=31&after='+after;
const exact=schoolApi+'/my-student-homework/'+work+'/submission';
const base='/workspace/'+school+'/student', receiptPath=base+'/'+work+'/submission-receipt';
const assignment={id:work,title:'Synthetic submitted assignment',instructions:'Synthetic assignment instructions',
  dueOn:'2026-12-03',subjectLabel:'Mathematics',classLabel:'Synthetic class',section:'B',submissionRevision:2};
const answer={answer:'Fictional saved response\n<script>NOT A SCRIPT</script>',revision:2,submittedAt:'2026-12-02T15:00:00+05:30'};
const denied=new Error('Synthetic not-found'),redirect=new Error('Synthetic sign-in');
type Query=Record<string,string|string[]|undefined>;

function fixture() {
  const calls:string[]=[],modules=new Map<string,Record<string,unknown>>();
  const state={list:()=>Response.json([assignment]),answer:()=>Response.json(answer),
    profile:()=>Response.json({displayName:'Fictional learner'})};
  const fetchFixture:typeof fetch=async(url,init)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,origin);
    assert.equal(init?.method,'GET','Opening or retrying a receipt must never submit');
    assert.equal(init?.cache,'no-store');assert.equal(init?.body,undefined);
    assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+actor);
    const target=url.pathname+url.search;
    calls.push(target);
    if(target===member)return Response.json([{id:school,slug:'synthetic',displayName:'Synthetic school',permissions:[]}]);
    if(target===own)return state.profile();
    if(target===list)return state.list();
    assert.equal(target,exact,'Only the selected own receipt may be read (not a sibling or feedback)');
    return state.answer();
  };
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file);if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}};
    modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(path:string)=>{assert.equal(path,'/workspace');throw redirect;}};
      if(!name.startsWith('.'))return external(name);
      if(name.endsWith('/my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',{},children)};
      if(file.endsWith('/student/form.tsx')&&name==='./actions')
        return {submitAnswer:()=>assert.fail('read-only receipt must not submit')};
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>actor};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const folder=resolve(web,'app/workspace/[schoolId]/student');
  const {StudentAnswerForm}=load(resolve(folder,'form.tsx')) as typeof import('../app/workspace/[schoolId]/student/form');
  const {studentAssignmentFingerprint}=load(resolve(web,'lib/student-feedback-api.ts')) as typeof import('../lib/student-feedback-api');
  const proof=studentAssignmentFingerprint(assignment);
  const show=load(resolve(folder,'[workId]/submission-receipt/page.tsx')).default as
    typeof import('../app/workspace/[schoolId]/student/[workId]/submission-receipt/page').default;
  const query={assignment:proof,revision:'2',after};
  return {calls,state,query,form(submitted=true){
    return renderToStaticMarkup(createElement(StudentAnswerForm,{schoolId:school,workId:work,
      initial:submitted?answer:undefined,feedbackBase:base,assignmentFingerprint:proof,after}));
  },async render(input:Query=query,params={schoolId:school,workId:work}){
    calls.length=0;
    return renderToStaticMarkup(await show({params:Promise.resolve(params),searchParams:Promise.resolve(input)}));
  }};
}

function href(html:string,label:string){
  const target=[...html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<\/a>/g)].find(([, ,text])=>text===label)?.[1];
  assert.ok(target,'Missing '+label);
  return new URL(target.replaceAll('&amp;','&'),origin);
}

test('ordinary saved answer form opens a read-only receipt for just this version; a draft does not',async()=>{
  const f=fixture();
  const link=href(f.form(),'View submission receipt');
  assert.equal(link.pathname,receiptPath);
  assert.deepEqual(Object.fromEntries(link.searchParams),f.query);
  assert.doesNotMatch(link.href,/Fictional|learner|script|response/);
  assert.match(f.form(),/View feedback/);
  assert.doesNotMatch(f.form(false),/View submission receipt/);
  assert.deepEqual(f.calls,[],'The existing editor does not prefetch a receipt');

  const page=await f.render(Object.fromEntries(link.searchParams));
  assert.match(page,/Synthetic submitted assignment/);
  assert.match(page,/2026-12-02T09:30:00.000Z.*UTC\) · Version 2/);
  assert.match(page,/Fictional saved response\s+&lt;script&gt;NOT A SCRIPT&lt;\/script&gt;/);
  assert.match(page,/not an unsaved draft or a record of teacher review/);
  assert.doesNotMatch(page,/<form|textarea|Submit revised answer|<script>/);
  assert.deepEqual(f.calls,[member,own,list,exact]);
  const back=href(page,'Back to this assignment');
  assert.equal(back.pathname,base);
  assert.deepEqual(Object.fromEntries(back.searchParams),{after,work});
  assert.equal(back.hash,'#written-answer');
});

test('an assignment or list revision change never bypasses proof to show a newer answer',async()=>{
  const f=fixture();
  for(const other of [{...assignment,submissionRevision:3},{...assignment,title:'Changed assignment'},
    {...assignment,submissionRevision:null}]){
    f.state.list=()=>Response.json([other]);
    const stale=await f.render();
    assert.match(stale,/no longer matches the current assignment and saved version/);
    assert.doesNotMatch(stale,/Fictional saved response|Synthetic submitted assignment|Changed assignment/);
    assert.deepEqual(f.calls,[member,own,list]);
  }
});

test('a race between the listed and exact revision never shows the newer saved text',async()=>{
  const f=fixture();
  f.state.answer=()=>Response.json({...answer,answer:'Private later-version text',revision:3});
  const stale=await f.render();
  assert.match(stale,/no longer matches the current assignment and saved version/);
  assert.doesNotMatch(stale,/Private later-version text|Fictional saved response|Version 3/);
  assert.deepEqual(f.calls,[member,own,list,exact]);
});

test('an unavailable or partial exact receipt has same-version retry and no answer, editor, or mark',async()=>{
  const f=fixture();
  for(const reply of [
    ()=>Response.json(answer,{status:202}),
    ()=>Response.json(answer,{status:206}),
    ()=>Response.json(answer,{headers:{'Content-Range':'bytes 0-50/200'}}),
    ()=>new Response('{'),
    ()=>new Response(null,{status:503}),
  ]){
    f.state.answer=reply;
    const page=await f.render();
    assert.match(page,/role="status">Could not verify this saved submission/);
    assert.doesNotMatch(page,/Version 2|Fictional saved response|Synthetic submitted assignment|<form|textarea/);
    const retry=href(page,'Retry this exact receipt');
    assert.equal(retry.pathname,receiptPath);
    assert.deepEqual(Object.fromEntries(retry.searchParams),f.query);
    assert.deepEqual(f.calls,[member,own,list,exact]);
    f.state.answer=()=>Response.json(answer);
    assert.match(await f.render(Object.fromEntries(retry.searchParams)),/Fictional saved response/);
    assert.deepEqual(f.calls,[member,own,list,exact]);
  }
});

test('a revoked own account or selected final endpoint stays denied; invalid URLs cannot fetch',async()=>{
  const f=fixture();
  await assert.rejects(f.render({...f.query,revision:['2','2']}),denied);
  assert.deepEqual(f.calls,[]);
  f.state.profile=()=>new Response(null,{status:403});
  await assert.rejects(f.render(),denied);
  assert.deepEqual(f.calls,[member,own]);
  f.state.profile=()=>Response.json({displayName:'Fictional learner'});
  for(const status of [401,403,404]){
    f.state.answer=()=>new Response(null,{status});
    await assert.rejects(f.render(),status===401?redirect:denied);
    assert.deepEqual(f.calls,[member,own,list,exact]);
  }
  f.state.list=()=>Response.json([{...assignment,id:id(54)}]);
  await assert.rejects(f.render(),denied);
  assert.deepEqual(f.calls,[member,own,list]);
});


test('interrupted owner, assignment and saved-answer GETs offer only a same-version manual receipt retry',async()=>{
  for(const [stage,reads] of [
    ['profile',[member,own]],['list',[member,own,list]],['answer',[member,own,list,exact]],
  ] as const){
    for(const lost of [new DOMException('Private fixture abort','AbortError'),
      new TypeError('fetch failed',{cause:Object.assign(new Error('Private fixture disconnect'),{code:'UND_ERR_SOCKET'})})]){
      const f=fixture();
      const good=f.state[stage];
      f.state[stage]=()=>{throw lost;};
      const waiting=await f.render();
      assert.match(waiting,/role="status">Could not verify this saved submission/);
      assert.doesNotMatch(waiting,/Private fixture|Synthetic submitted assignment|Fictional saved response|Version 2|View feedback|<form|textarea/);
      const retry=href(waiting,'Retry this exact receipt');
      assert.equal(retry.pathname,receiptPath);
      assert.deepEqual(Object.fromEntries(retry.searchParams),f.query);
      assert.deepEqual(f.calls,reads);

      f.state[stage]=good;
      const ready=await f.render(Object.fromEntries(retry.searchParams));
      assert.match(ready,/Fictional saved response/);
      assert.doesNotMatch(ready,/Retry this exact receipt|View feedback|<form|textarea/);
      assert.deepEqual(f.calls,[member,own,list,exact]);
    }
  }
  for(const error of [new TypeError('Synthetic implementation failure'),new TypeError('fetch failed')]){
    const f=fixture();
    f.state.answer=()=>{throw error;};
    await assert.rejects(f.render(),(cause:unknown)=>cause===error);
    assert.deepEqual(f.calls,[member,own,list,exact]);
  }
});

test('an exact receipt waits for a complete ordered assignment page and retries the same version', async () => {
  for (const source of [
    () => Response.json([assignment], { status: 202 }),
    () => Response.json([assignment], { status: 206 }),
    () => Response.json([assignment], { headers: { 'Content-Range': 'items 0-0/31' } }),
    () => Response.json([{ ...assignment, id: after }, assignment]),
    () => Response.json([{ ...assignment, id: id(90) }, assignment]),
  ]) {
    const f = fixture();
    f.state.list = source;
    const waiting = await f.render();
    assert.match(waiting, /Could not verify this saved submission/);
    assert.doesNotMatch(waiting, /Synthetic submitted assignment|Fictional saved response|Version 2|textarea/);
    const retry = href(waiting, 'Retry this exact receipt');
    assert.equal(retry.pathname, receiptPath);
    assert.deepEqual(Object.fromEntries(retry.searchParams), f.query);
    assert.deepEqual(f.calls, [member, own, list]);
    f.state.list = () => Response.json([assignment]);
    assert.match(await f.render(Object.fromEntries(retry.searchParams)), /Fictional saved response/);
    assert.deepEqual(f.calls, [member, own, list, exact]);
  }
});
