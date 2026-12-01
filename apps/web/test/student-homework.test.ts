import { test } from 'node:test';
import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import * as React from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import type {AnswerState} from '../app/workspace/[schoolId]/student/actions.ts';
import { ownHomeworkAnswerInput, ownHomeworkAnswerSchema, ownHomeworkQuery, ownHomeworkSchema, ownStudentSchema } from '../lib/student-homework-contracts.ts';

const work = '34f5f2c8-2150-4499-ac5d-13715ae96e2f';
test('student homework and answer payloads expose only listed private fields', () => {
  assert.deepEqual(ownStudentSchema.parse({ displayName: 'Learner', subject: 'not-needed', studentId: work }), { displayName: 'Learner' });
  const assignment = { id: work, title: 'Written assignment', instructions: '<b>Read as plain text</b>', dueOn: '2028-02-29',
    classLabel: 'Science', section: 'A', subjectLabel: 'Chemistry', submissionRevision: null };
  assert.deepEqual(ownHomeworkSchema.parse({ ...assignment, studentId: work, published: true }), assignment);
  assert.equal(ownHomeworkSchema.safeParse({ ...assignment, submissionRevision: 0 }).success, false);
  const answer = { answer: '<img src=x onerror=alert(1)>', revision: 1, submittedAt: '2026-11-26T10:00:00+05:30' };
  assert.deepEqual(ownHomeworkAnswerSchema.parse({ ...answer, studentId: work }), answer);
});

test('written answers validate plain text and exact bounded revision, including initial zero', () => {
  assert.deepEqual(ownHomeworkAnswerInput.parse({ answer: '  Line 1\nLine 2  ', expectedRevision: '0' }), { answer: 'Line 1\nLine 2', expectedRevision: 0 });
  assert.equal(ownHomeworkAnswerInput.safeParse({ answer: ' ', expectedRevision: '0' }).success, false);
  assert.equal(ownHomeworkAnswerInput.safeParse({ answer: 'a'.repeat(4001), expectedRevision: '0' }).success, false);
  for (const expectedRevision of ['00', '1.1', ' 1', '9007199254740991', '1e3', '-1', 1]) {
    assert.equal(ownHomeworkAnswerInput.safeParse({ answer: 'valid answer', expectedRevision }).success, false);
  }
  assert.equal(ownHomeworkQuery.safeParse({ work: ['x', work] }).success, false);
  assert.equal(ownHomeworkQuery.safeParse({ work, after: '../admin' }).success, false);
});

const web=fileURLToPath(new URL('../',import.meta.url));
const school='746b6252-eaf0-4740-9840-8830250a62b8';
const origin='http://127.0.0.1:8080',session='synthetic-linked-learner';
const ownAnswerApi='/api/v1/schools/'+school+'/my-student-homework/'+work+'/submission';
const studentPath='/workspace/'+school+'/student';
const originalAnswer="Original student's answer";
const receipt=(answer:string,revision=1)=>({answer,revision,submittedAt:'2026-11-26T10:00:00+05:30'});

function actionFixture(reply:()=>Response, options:{browserLoss?:boolean;origin?:string}={}){
  const external=createRequire(import.meta.url),cache=new Map<string,Record<string,unknown>>();
  const requests:unknown[]=[],invalidations:string[]=[],edits:unknown[]=[];
  let viewState:AnswerState={kind:'idle'},draft='Learner draft',readState=0,browserCalls=0;
  let reducer:((previous:AnswerState,form:FormData)=>Promise<AnswerState>)|undefined;
  let serverSubmit:((schoolId:string,workId:string,form:FormData)=>Promise<AnswerState>)|undefined;
  const runtime=resolve(web,'app/workspace/[schoolId]/student/form.tsx');
  const actions=resolve(web,'app/workspace/[schoolId]/student/actions.ts');
  const expectWrite:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.href,origin+ownAnswerApi);
    assert.equal(options?.method,'PUT');
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+session);
    requests.push(JSON.parse(options?.body as string));
    return reply();
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,compilerOptions:{
      module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,ignoreDeprecations:'6.0',
    }});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    cache.set(file,module.exports);
    const read=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/cache')return {revalidatePath:(route:string)=>invalidations.push(route)};
      if(name==='next/headers')return {headers:async()=>new Headers({Origin:options.origin??origin})};
      if(name==='react'&&file===runtime)return {...React,
        useState:(initial:unknown)=>[readState++===0?draft:initial,(value:unknown)=>edits.push(value)],
        useActionState:(action:typeof reducer)=>{reducer=action;return [viewState,()=>{},false];},
      };
      if(!name.startsWith('.'))return external(name);
      const target=resolve(dirname(file),name);
      if(target===resolve(web,'lib/auth'))return {sessionToken:async()=>session,appOrigin:()=>origin};
      if(target+'.ts'===actions&&file===runtime)return {submitAnswer:(...args:[string,string,FormData])=>{
        browserCalls++;
        if(options.browserLoss)return Promise.reject(new TypeError('synthetic browser transport loss'));
        return serverSubmit!(...args);
      }};
      return load([target,target+'.ts',target+'.tsx'].find(existsSync)??target);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(read,module,module.exports,expectWrite,
      {env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  serverSubmit=(load(actions) as typeof import('../app/workspace/[schoolId]/student/actions.ts')).submitAnswer;
  const {StudentAnswerForm}=load(runtime) as typeof import('../app/workspace/[schoolId]/student/form.tsx');
  function fields(answer:string,expectedRevision='0'){
    const form=new FormData();
    form.set('answer',answer);form.set('expectedRevision',expectedRevision);
    return form;
  }
  return {requests,invalidations,edits,calls:()=>browserCalls,submit:(answer:string,revision?:string)=>serverSubmit!(school,work,fields(answer,revision)),
    reduce:(prev:AnswerState,typed:string,revision?:string)=>reducer!(prev,fields(typed,revision)),
    render(state:AnswerState,typed='Learner draft',wasSaved=false){
      viewState=state;draft=typed;readState=0;
      return renderToStaticMarkup(React.createElement(StudentAnswerForm,{
        schoolId:school,workId:work,assignmentFingerprint:'a'.repeat(64),feedbackBase:studentPath,
        ...(wasSaved?{initial:receipt(originalAnswer)}:{}),
      }));
    },
  };
}

test('exact saved text and next revision must bind to a complete 200 before student homework success',async()=>{
  const text='Learner used the original classroom assignment.';
  for(const actual of [
    ()=>Response.json(receipt('A different answer.')),
    ()=>Response.json(receipt(text,2)),
    ()=>Response.json(receipt(text),{status:202}),
    ()=>Response.json(receipt(text),{status:206}),
    ()=>new Response('{'),
    ()=>{throw new DOMException('Lost response','TimeoutError');},
  ]){
    const f=actionFixture(actual);
    const result=await f.submit(text);
    assert.equal(result.kind,'unconfirmed');
    assert.equal(result.saved,undefined);
    assert.deepEqual(f.requests,[{answer:text,expectedRevision:0}]);
    assert.deepEqual(f.invalidations,[]);
  }
  const ok=actionFixture(()=>Response.json(receipt(text)));
  assert.deepEqual(await ok.submit(' '+text+'  '),{kind:'success',message:'Your answer was submitted.',saved:receipt(text)});
  assert.deepEqual(ok.requests,[{answer:text,expectedRevision:0}]);
  assert.deepEqual(ok.invalidations,[studentPath]);
  // Java strips edge controls that JS trim leaves; internal plain text stays exact.
  const canonical='one  two';
  const controls=actionFixture(()=>Response.json(receipt(canonical)));
  assert.equal((await controls.submit('\u001c '+canonical+' \u001e')).kind,'success');
  assert.deepEqual(controls.requests,[{answer:'\u001c '+canonical+' \u001e',expectedRevision:0}]);
});

test('definite conflict, class access loss and school-local deadline retain their existing distinct outcomes',async()=>{
  for(const [status,kind,message] of [[409,'conflict',/newer answer/],[403,'error',/no longer available/],
    [404,'unavailable',/no longer available/],[422,'closed',/deadline has passed/]] as const){
    const f=actionFixture(()=>new Response(null,{status}));
    const result=await f.submit('Synthetic answer.');
    assert.equal(result.kind,kind);
    assert.match(result.message??'',message);
    assert.deepEqual(f.invalidations,[]);
    assert.equal(f.requests.length,1);
  }
  const denied=actionFixture(()=>assert.fail('must not call the API'),{origin:'https://not-the-app.example.test'});
  assert.equal((await denied.submit('Synthetic answer')).message,'Request not permitted.');
  assert.deepEqual(denied.requests,[]);
});

test('unconfirmed answer preserves the draft, blocks queued repeats and offers exact manual reload',async()=>{
  for(const browserLoss of [false,true]){
    const f=actionFixture(()=>Response.json(receipt('Wrong receipt value.')),{browserLoss});
    const text='Exact draft from the retained source assignment.';
    f.render({kind:'idle'},text);
    const outcome=await f.reduce({kind:'idle'},text);
    assert.equal(outcome.kind,'unconfirmed');
    assert.deepEqual(f.edits,[]);
    assert.equal(f.calls(),1);
    assert.equal(await f.reduce(outcome,'Prohibited queued repeat.'),outcome);
    assert.equal(f.calls(),1);
    assert.equal(f.requests.length,browserLoss?0:1);
    const markup=f.render(outcome,text,true);
    assert.match(markup,/role="alert"[^>]*>We could not confirm the submission/);
    assert.match(markup,/<textarea[^>]* readOnly=""[^>]*>Exact draft from the retained source assignment/);
    assert.match(markup,/<button[^>]* disabled="">Submit revised answer<\/button>/);
    assert.match(markup,/>Reload latest answer<\/button>/);
    assert.doesNotMatch(markup,/View feedback|Wrong receipt value/);
  }
});

test('an assignment that becomes unavailable leaves the local draft readable but stops repeat submissions and feedback links',async()=>{
  const first='Draft written before the assignment stopped being available.';
  let status=404;
  const f=actionFixture(()=>status===404?new Response(null,{status}):Response.json(receipt(first,2)));
  assert.match(f.render({kind:'idle'},first,true),/>View feedback<\/a>/);
  const result=await f.reduce({kind:'idle'},first,'1');
  assert.equal(result.kind,'unavailable');
  assert.match(result.message??'',/no longer available/);
  const unavailable=f.render(result,first,true);
  assert.match(unavailable,/<textarea[^>]* readOnly=""[^>]*>Draft written before the assignment stopped being available\./);
  assert.match(unavailable,/<button[^>]* disabled="">Submit revised answer<\/button>/);
  assert.doesNotMatch(unavailable,/View feedback|Reload latest answer|Your answer was submitted|Last submitted/);
  assert.equal(await f.reduce(result,first,'1'),result);
  assert.deepEqual(f.requests,[{answer:first,expectedRevision:1}]);
  assert.equal(f.calls(),1);
  assert.deepEqual(f.edits,[]);
  assert.deepEqual(f.invalidations,[]);

  // A fresh, independently authorized editor starts idle; it does not inherit the refusal.
  status=200;
  assert.match(f.render({kind:'idle'},first,true),/>View feedback<\/a>/);
  assert.equal((await f.reduce({kind:'idle'},first,'1')).kind,'success');
  assert.deepEqual(f.requests,[{answer:first,expectedRevision:1},{answer:first,expectedRevision:1}]);
  assert.deepEqual(f.invalidations,[studentPath]);
});

test('a queued identical old submission cannot replace its own already-confirmed homework receipt',async()=>{
  const draft='Fictional exact first answer.';
  const revised='Fictional deliberate new version.';
  let nextStatus=200, nextReceipt=receipt(draft);
  const f=actionFixture(()=>nextStatus===200?Response.json(nextReceipt):new Response(null,{status:nextStatus}));
  f.render({kind:'idle'},draft);
  const confirmed=await f.reduce({kind:'idle'},' '+draft+' ','0');
  assert.equal(confirmed.kind,'success');
  assert.deepEqual(confirmed.saved,receipt(draft));
  assert.deepEqual(f.requests,[{answer:draft,expectedRevision:0}]);

  // This is the normal server response if React dispatches the queued copy
  // after the first request has already incremented the exact revision.
  nextStatus=409;
  assert.equal(await f.reduce(confirmed,' '+draft+' ','0'),confirmed);
  assert.deepEqual(f.requests,[{answer:draft,expectedRevision:0}]);
  assert.equal(f.calls(),1);
  assert.deepEqual(f.invalidations,[studentPath]);
  assert.match(f.render(confirmed,draft,true),/role="status"[^>]*>Your answer was submitted/);

  nextReceipt=receipt(revised,2);
  nextStatus=200;
  const fresh=await f.reduce(confirmed,revised,'1');
  assert.equal(fresh.kind,'success');
  assert.deepEqual(fresh.saved,receipt(revised,2));
  assert.deepEqual(f.requests,[{answer:draft,expectedRevision:0},{answer:revised,expectedRevision:1}]);
});

test('a different draft from an old revision still receives the ordinary conflict rather than claiming it was saved',async()=>{
  const first='Fictional original written answer.', other='Fictional changed draft.';
  let nextStatus=200;
  const f=actionFixture(()=>nextStatus===200?Response.json(receipt(first)):new Response(null,{status:nextStatus}));
  f.render({kind:'idle'},first);
  const saved=await f.reduce({kind:'idle'},first);
  assert.equal(saved.kind,'success');
  nextStatus=409;
  const conflict=await f.reduce(saved,other,'0');
  assert.equal(conflict.kind,'conflict');
  assert.deepEqual(f.requests,[{answer:first,expectedRevision:0},{answer:other,expectedRevision:0}]);
  assert.deepEqual(f.invalidations,[studentPath]);
  assert.match(f.render(conflict,other,true),/Fictional changed draft/);
});
