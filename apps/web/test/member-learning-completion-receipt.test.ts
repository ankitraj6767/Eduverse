import assert from 'node:assert/strict';
import { existsSync,readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname,resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const id=(n:number)=>'b7ead93f-2a7a-44d1-bfab-'+String(n).padStart(12,'0');
const target={schoolId:id(1),courseId:id(2),lessonId:id(3)};
const item={lessonId:target.lessonId,completedOn:'2026-11-29'};
const origin='http://127.0.0.1:8080',session='synthetic-learner-completion';
const member='/api/v1/me/schools',root='/api/v1/schools/'+target.schoolId,own=root+'/my-student';
const course=root+'/my-learning/courses/'+target.courseId,completion=course+'/lessons/'+target.lessonId+'/completion';
const callsForAction=[['GET',member],['GET',own],['PUT',completion]];

function fixture(reply:()=>Response,{linked=true,committed=false}:{linked?:boolean;committed?:boolean}={}){
  const modules=new Map<string,Record<string,unknown>>(),calls:string[][]=[];
  const fetchFixture:typeof fetch=async(input,options)=>{
    assert.ok(input instanceof URL);
    assert.equal(input.origin,origin);
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+session);
    const path=input.pathname+input.search, method=options?.method??'';
    calls.push([method,path]);
    if(path===member&&method==='GET')return Response.json([{id:target.schoolId,slug:'fictional',displayName:'Fictional School'}]);
    if(path===own&&method==='GET')return linked ? Response.json({displayName:'Fictional learner'}) : new Response(null,{status:403});
    if(path===course+'/progress'&&method==='GET')return Response.json({lessonCount:2,completed:committed?[item]:[]});
    assert.equal(path,completion);
    assert.equal(method,'PUT');
    return reply();
  };
  function load(file:string):Record<string,unknown>{
    const previous=modules.get(file);
    if(previous)return previous;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/headers')return {headers:async()=>new Headers({Origin:origin})};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {appOrigin:()=>origin,sessionToken:async()=>session};
      return load([path,path+'.ts'].find(existsSync)??path);
    },module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const {saveOwnCompletion}=load(resolve(web,'app/workspace/[schoolId]/my-learning/completion-actions.ts')) as
    typeof import('../app/workspace/[schoolId]/my-learning/completion-actions');
  const {readLearningProgress}=load(resolve(web,'lib/member-learning-progress-api.ts')) as typeof import('../lib/member-learning-progress-api');
  return {calls,save:(input:unknown=target)=>saveOwnCompletion(input),
    progress:()=>readLearningProgress(session,target.schoolId,target.courseId)};
}

test('matching lesson JSON on a nonfinal or ranged response does not mark the lesson complete',async()=>{
  for(const response of [
    ()=>Response.json(item,{status:202}),
    ()=>Response.json(item,{status:206}),
    ()=>Response.json(item,{headers:{'Content-Range':'bytes 0-99/200'}}),
  ]){
    const f=fixture(response);
    const outcome=await f.save();
    assert.equal(outcome.kind,'failed');
    assert.equal(outcome.denied,false);
    assert.match(outcome.message,/could not be confirmed/);
    assert.deepEqual(f.calls.splice(0),callsForAction);
    // The original action does not read, repeat or infer a completion; an ordinary
    // later exact course read can still independently see the verified progress.
    assert.deepEqual(await f.progress(),{lessonCount:2,completed:[]});
    assert.deepEqual(f.calls,[['GET',course+'/progress']]);
  }
});

test('a complete 200 confirms exactly this lesson and an unchanged replay retains the original school-local day',async()=>{
  const f=fixture(()=>Response.json(item),{committed:true});
  assert.deepEqual(await f.save(),{kind:'saved',item});
  assert.deepEqual(f.calls.splice(0),callsForAction);
  assert.deepEqual(await f.progress(),{lessonCount:2,completed:[item]});
  assert.deepEqual(f.calls.splice(0),[['GET',course+'/progress']]);
  assert.deepEqual(await f.save(),{kind:'saved',item});
  assert.deepEqual(f.calls,callsForAction);
});

test('wrong lesson, denied access and invalid learner target retain their ordinary failure paths',async()=>{
  const mismatch=fixture(()=>Response.json({...item,lessonId:id(4)}));
  assert.equal((await mismatch.save()).kind,'failed');
  assert.deepEqual(mismatch.calls,callsForAction);
  const denied=fixture(()=>assert.fail('unlinked users cannot save'),{linked:false});
  const outcome=await denied.save();
  assert.equal(outcome.kind,'failed');
  assert.equal(outcome.denied,true);
  assert.deepEqual(denied.calls,[['GET',member],['GET',own]]);
  const extra=fixture(()=>assert.fail('child selectors do not reach a learner mutation'));
  assert.equal((await extra.save({...target,child:id(5)})).kind,'failed');
  assert.deepEqual(extra.calls,[]);
});
