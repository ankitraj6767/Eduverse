import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'d07f506d-cdd8-4364-8ee2-'+String(n).padStart(12,'0');
const school=id(1),year=id(2),cls=id(3),courseId=id(4),subject=id(5),after=id(0);
const origin='http://127.0.0.1:8080',token='synthetic-exact-course-reader',me='/api/v1/me/schools';
const api='/api/v1/schools/'+school,exactRoot=api+'/academic-years/'+year+'/classes/'+cls,exact=exactRoot+'/learning-courses/'+courseId;
const classPath='/workspace/'+school+'/learning-courses',coursePath=classPath+'/'+courseId,query='?year='+year+'&amp;class='+cls;
const list=exactRoot+'/learning-courses';
const cap=exact+'/quizzes/capabilities',checks=[me,api+'/learning-capabilities',exactRoot+'/learning-options',exact];
const course={id:courseId,subjectId:subject,subjectLabel:'Synthetic subject',title:'Synthetic staff course',
  summary:'Synthetic exact course content',state:'PUBLISHED',revision:1};
const audience={classLabel:'Synthetic class',yearLabel:'Synthetic year',section:'A'};
const quizContext={...audience,courseTitle:course.title,courseState:'PUBLISHED'};
const denied=new Error('Synthetic not found');

function fixture({quizGrant=true,archived=false}:{quizGrant?:boolean;archived?:boolean}={}){
  const modules=new Map<string,Record<string,unknown>>(),calls:string[]=[];
  let reply:()=>Response=()=>Response.json(quizContext),courseStatus=200;
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(url.search,url.pathname===list?'?limit=25&after='+after:'');
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname);
    if(url.pathname===me)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',
      permissions:[archived?'learning.courses.manage':'learning.courses.read',...(quizGrant?['learning.quizzes.manage']:[])]}]);
    if(url.pathname===api+'/learning-capabilities')return Response.json({canRead:true,canManage:archived});
    if(url.pathname===exactRoot+'/learning-options')return Response.json({...audience,subjects:[],canManage:archived});
    if(url.pathname===list)return Response.json([course]);
    if(url.pathname===exact)return courseStatus===200?Response.json({
      course:archived?{...course,state:'ARCHIVED',revision:2}:course,
      lessons:[{id:id(6),position:1,title:'Synthetic lesson',body:'Synthetic paragraph.'}],
    }):new Response(null,{status:courseStatus});
    assert.equal(url.pathname,cap);
    return reply();
  };
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file); if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}}; modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name==='next/link')return ({children,href}:{children:ReactNode;href:string})=>createElement('a',{href},children);
      if(name.endsWith('.module.css'))return {};
      if(!name.startsWith('.'))return external(name);
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',{},children)};
      if(name==='../forms'||name==='./edit-forms'||name==='./forms')return Object.fromEntries(['CourseLessonForm','CoursePublicationForm','DraftEditForm','CourseDraftForm']
        .map(field=>[field,()=>assert.fail('No authoring actions for the selected published reader or archived course')]));
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/learning-courses/[courseId]/page.tsx')) as
    typeof import('../app/workspace/[schoolId]/learning-courses/[courseId]/page.tsx');
  return {calls,setQuizReply(result:()=>Response){reply=result;},denyCourse(){courseStatus=403;},async render(hints:Record<string,string|string[]|undefined>={}){
    calls.length=0;
    return renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId:school,courseId}),searchParams:Promise.resolve({year,class:cls,...hints})}));
  },async renderList(search:Record<string,string>={year,class:cls,after}){
    calls.length=0;
    const listPage=load(resolve(web,'app/workspace/[schoolId]/learning-courses/page.tsx')) as
      typeof import('../app/workspace/[schoolId]/learning-courses/page.tsx');
    return renderToStaticMarkup(await listPage.default({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(search)}));
  }};
}

test('temporary exact quiz access trouble leaves the verified staff course usable and offers an exact manual recheck',async()=>{
  const f=fixture();
  const help=/Could not check quiz-authoring access for this course/;
  for(const failure of [502,503,504,'timeout'] as const){
    f.setQuizReply(()=>{
      if(failure==='timeout')throw new DOMException('Synthetic transport detail','TimeoutError');
      return new Response('Synthetic transport detail',{status:failure});
    });
    const html=await f.render();
    assert.match(html,/Synthetic exact course content/);
    assert.match(html,help);
    assert.ok(html.includes('href="'+coursePath+query+'">Check quiz access again</a>'));
    assert.doesNotMatch(html,/Author course quizzes|Synthetic transport detail/);
    assert.deepEqual(f.calls,[...checks,cap]);
  }
  f.setQuizReply(()=>Response.json(quizContext));
  const healthy=await f.render();
  assert.ok(healthy.includes('href="'+coursePath+'/quizzes'+query+'">Author course quizzes</a>'));
  assert.doesNotMatch(healthy,help);
  assert.deepEqual(f.calls,[...checks,cap]);
});

test('denied, malformed, archived or unauthorized quiz access never offers a handoff or recheck',async()=>{
  const noGrant=fixture({quizGrant:false}),archived=fixture({archived:true}),f=fixture();
  const hidden=/Author course quizzes|Check quiz access again|Could not check quiz-authoring access/;
  for(const noneligible of [noGrant,archived]){
    assert.doesNotMatch(await noneligible.render(),hidden);
    assert.deepEqual(noneligible.calls,checks);
  }
  for(const reply of [401,403,404,429].map(status=>()=>new Response(null,{status})).concat([()=>Response.json({courseTitle:'Incomplete'})])){
    f.setQuizReply(reply);
    assert.doesNotMatch(await f.render(),hidden);
    assert.deepEqual(f.calls,[...checks,cap]);
  }
  f.denyCourse();
  await assert.rejects(f.render(),error=>error===denied);
  assert.deepEqual(f.calls,checks);
});


test('an exact authorized course opens from and returns to its same class course-list page',async()=>{
  const f=fixture({quizGrant:false}),page=await f.renderList();
  const anchor=(html:string,name:string)=>{
    const href=[...html.matchAll(/<a[^>]*href="([^"]+)"[^>]*>([^<]+)<[/]a>/g)].find(link=>link[2]===name)?.[1];
    assert.ok(href,name);
    return new URL(href.replaceAll('&amp;','&'),origin);
  };
  const next=anchor(page,course.title);
  assert.equal(next.pathname,coursePath);
  assert.deepEqual([...next.searchParams],[['year',year],['class',cls],['fromAfter',after]]);
  assert.deepEqual(f.calls,[...checks.slice(0,3),list]);
  const detail=await f.render(Object.fromEntries(next.searchParams));
  assert.match(detail,/Synthetic exact course content/);
  assert.deepEqual(f.calls,checks,'navigation hint does not flow into exact course or role reads');
  const back=anchor(detail,'Back to class courses');
  assert.equal(back.pathname,classPath);
  assert.deepEqual([...back.searchParams],[['year',year],['class',cls],['after',after]]);
  assert.match(await f.renderList(Object.fromEntries(back.searchParams)),/Synthetic staff course/);
  assert.deepEqual(f.calls,[...checks.slice(0,3),list]);
});

test('legacy, malformed, duplicate or beyond-course origin cursors never block or widen the exact course',async()=>{
  const f=fixture({quizGrant:false});
  for(const fromAfter of [undefined,'malformed',[after,after],after.toUpperCase(),courseId,id(97)]){
    const html=await f.render({fromAfter});
    assert.match(html,/Synthetic exact course content/);
    assert.ok(html.includes('href="'+classPath+query+'">Back to class courses</a>'));
    assert.deepEqual(f.calls,checks);
  }
  f.denyCourse();
  await assert.rejects(f.render({fromAfter:after}),denied);
  assert.deepEqual(f.calls,checks);
});
