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

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'5c334a1a-6a81-4451-83ac-'+String(n).padStart(12,'0');
const school=id(1),after=id(2),course=id(9),exam=id(31),other=id(45),origin='https://exam-point.invalid',actor='synthetic-learner';
const member='/api/v1/me/schools', selectedApi='/api/v1/schools/'+school+'/my-learning/courses/'+course+'/published-exams';
const base='/workspace/'+school+'/my-learning',calendar=base+'/courses/'+course+'/published-exams';
const selection={after,exam};
const item={id:exam,title:'Original synthetic exam',subjectLabel:'Science',examOn:'2035-03-04',startsAt:'09:00',endsAt:'10:30'};
const different={...item,id:other,title:'Different synthetic session'};
const sameSlotReplacement={...item,id:other};
const schedule={courseId:course,fromSchoolDay:'2035-03-01',exams:[item,different],truncated:false};
const headers={'Cache-Control':'no-store','Content-Type':'application/json'};
const denied=new Error('Synthetic own-course denied'),redirect=new Error('Synthetic sign-in');
type Query=Record<string,string|string[]|undefined>;

function fixture(){
  const calls:string[]=[],modules=new Map<string,Record<string,unknown>>();
  let reply=()=>Response.json(schedule,{headers});
  const fetchFixture:typeof fetch=async(url,init)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,origin);
    assert.equal(init?.method,'GET');assert.equal(init?.cache,'no-store');
    assert.equal(init?.body,undefined);assert.equal(init?.redirect,'error');
    assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+actor);
    const path=url.pathname+url.search;calls.push(path);
    if(path===member)return Response.json([{id:school,slug:'synthetic',displayName:'Synthetic school',permissions:[]}]);
    assert.equal(path,selectedApi,'Only the existing exact own-course projection, without forwarded Web selectors, may be read');
    return reply();
  };
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file);if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}};modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(url:string)=>{assert.equal(url,'/workspace');throw redirect;}};
      if(!name.startsWith('.'))return external(name);
      if(name.endsWith('/my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',{},children)};
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>actor};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const view=load(resolve(web,'app/workspace/[schoolId]/my-learning/courses/[courseId]/published-exams/page.tsx')).default as
    typeof import('../app/workspace/[schoolId]/my-learning/courses/[courseId]/published-exams/page').default;
  return {calls,set(next:()=>Response){reply=next;},async render(query:Query=selection,requestedCourse:string=course,requestedSchool:string=school){
    calls.length=0;
    return renderToStaticMarkup(await view({params:Promise.resolve({schoolId:requestedSchool,courseId:requestedCourse}),
      searchParams:Promise.resolve(query)}));
  }};
}
function link(html:string,label:string){
  const href=[...html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<\/a>/g)].find(([, ,text])=>text.trim()===label)?.[1];
  assert.ok(href,'Missing '+label);
  return new URL(href.replaceAll('&amp;','&'),origin);
}
const calls=[member,selectedApi];

test('ordinary owned course exam list offers explicit row selection without prefetching a second read',async()=>{
  const f=fixture(),html=await f.render({after});
  assert.match(html,/Original synthetic exam/);
  assert.match(html,/Different synthetic session/);
  const target=link(html,'Check this published exam');
  assert.equal(target.pathname,calendar);
  assert.deepEqual(Object.fromEntries(target.searchParams),selection);
  assert.deepEqual(f.calls,calls);
  const selected=await f.render(Object.fromEntries(target.searchParams));
  assert.match(selected,/Original synthetic exam/);
  assert.match(selected,/This exam is shown in the current published schedule/);
  assert.match(selected,/2035-03-04/);assert.match(selected,/09:00/);assert.match(selected,/10:30/);
  assert.doesNotMatch(selected,/Different synthetic session/);
  assert.deepEqual(f.calls,calls);
  const back=link(selected,'Back to this course’s published exams');
  assert.equal(back.pathname,calendar);
  assert.deepEqual(Object.fromEntries(back.searchParams),{after});
  const courseBack=link(selected,'Back to my course');
  assert.equal(courseBack.pathname,base);
  assert.deepEqual(Object.fromEntries(courseBack.searchParams),{view:'self',after,course});
});

test('cancel-removal-shaped empty schedule and different ID in the same slot do not show a cancellation or replacement',async()=>{
  const f=fixture();
  for(const exams of [[],[sameSlotReplacement],[different]]){
    f.set(()=>Response.json({...schedule,exams},{headers}));
    const html=await f.render();
    assert.match(html,/This exact exam is not shown in the current published schedule for this course/);
    assert.match(html,/Not finding this exam does not confirm cancellation/);
    assert.doesNotMatch(html,/Original synthetic exam|Different synthetic session|09:00|10:30|No published exams are listed/);
    const retry=link(html,'Check this exact exam again');
    assert.equal(retry.pathname,calendar);
    assert.deepEqual(Object.fromEntries(retry.searchParams),selection);
    assert.deepEqual(f.calls,calls);
  }
});

test('an exact selected exam outside the returned first 30 results is not called cancelled',async()=>{
  const f=fixture();
  const shown=Array.from({length:30},(_,i)=>({...item,id:id(i+100),title:'Different bounded row '+i}));
  f.set(()=>Response.json({...schedule,truncated:true,exams:shown},{headers}));
  const html=await f.render();
  assert.match(html,/This exact exam is not shown among the first 30 published exams returned/);
  assert.match(html,/does not confirm cancellation/);
  assert.doesNotMatch(html,/Different bounded row|Original synthetic exam|09:00/);
  assert.deepEqual(f.calls,calls);
});

test('an unverified schedule hides prior fields and keeps the exact point on explicit retry',async()=>{
  const f=fixture();
  for(const fault of [
    ()=>Response.json(schedule,{status:206,headers}),
    ()=>Response.json(schedule,{headers:{...headers,'Content-Range':'bytes 0-100/121'}}),
    ()=>Response.json({...schedule,courseId:id(99)},{headers}),
    ()=>Response.json({...schedule,exams:[item,item]},{headers}),
    ()=>new Response(null,{status:503}),
  ]){
    f.set(fault);
    const html=await f.render();
    assert.match(html,/The selected exam could not be verified/);
    assert.doesNotMatch(html,/Original synthetic exam|Different synthetic session|does not confirm cancellation|09:00/);
    const retry=link(html,'Check this exact exam again');
    assert.deepEqual(Object.fromEntries(retry.searchParams),selection);
    assert.deepEqual(f.calls,calls);

    f.set(()=>Response.json({...schedule,exams:[{...item,startsAt:'09:15'}]},{headers}));
    const recovered=await f.render(Object.fromEntries(retry.searchParams));
    assert.match(recovered,/Original synthetic exam/);
    assert.match(recovered,/09:15/);
    assert.doesNotMatch(recovered,/09:00/);
    assert.deepEqual(f.calls,calls);
  }
});

test('invalid selectors and a denied exact own course do not reveal rows or reach a broader endpoint',async()=>{
  const f=fixture();
  for(const query of [
    {exam:'not-an-exam'},{exam:exam+'\n'},{exam:[exam,exam]},{after:course,exam},{exam,child:id(81)},{exam,view:'guardian'},
  ]){
    await assert.rejects(f.render(query),denied);
    assert.deepEqual(f.calls,[]);
  }
  for(const status of [401,403,404]){
    f.set(()=>new Response(null,{status}));
    await assert.rejects(f.render(),status===401?redirect:denied);
    assert.deepEqual(f.calls,calls);
  }
});
