import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'dcdd67c1-dbf5-4e22-a254-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-school',displayName:'Synthetic school'};
const child={studentId:id(11),displayName:'Synthetic linked learner'};
const course={id:id(21),subjectLabel:'Synthetic maths',title:'Synthetic course',summary:'Synthetic summary',state:'PUBLISHED'};
const lessons=[{id:id(31),position:1,title:'First lesson',body:'Synthetic lesson one'},
  {id:id(32),position:2,title:'Second lesson',body:'Synthetic lesson two'}];
const completedOn='2026-11-27';
const item=(lessonId=lessons[0].id)=>({lessonId,completedOn});
const verifiedProgress={lessonCount:lessons.length,completed:[item()]};
const member='/api/v1/me/schools',schoolApi='/api/v1/schools/'+school.id,learning=schoolApi+'/my-learning';
const denied=new Error('Synthetic unavailable'),token='synthetic-portal-session',origin='http://127.0.0.1:8080';
const unavailable=/Lesson completion is unavailable right now/;
const absent='Not marked complete.';

function fixture({mode='children',progress=verifiedProgress,progressStatus=200,linked=true,content=course,
  providedLessons=lessons,progressReply,detailReply,ownerReply}:{
  mode?:'children'|'self';progress?:unknown;progressStatus?:number;linked?:boolean;content?:typeof course;providedLessons?:typeof lessons;progressReply?:Response;detailReply?:Response|Error;ownerReply?:Response;
}={}){
  const calls:{path:string;query:Record<string,string>}[]=[];
  const cache=new Map<string,Record<string,unknown>>();
  const coursePath=learning+(mode==='children'?'/children/'+child.studentId:'')+'/courses/'+course.id;
  const ownerPath=mode==='children'?schoolApi+'/my-children':schoolApi+'/my-student';
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname;
    calls.push({path,query:Object.fromEntries(url.searchParams)});
    if(path===member)return Response.json([{...school,permissions:[]}]);
    if(path===learning+'/capabilities')return Response.json({enabled:true});
    if(path===ownerPath)return ownerReply??(mode==='children'?Response.json(linked?[child]:[]):Response.json({displayName:'Synthetic learner'}));
    if(path===coursePath){
      if(detailReply instanceof Error)throw detailReply;
      return detailReply??Response.json({course:content,lessons:providedLessons});
    }
    assert.equal(path,coursePath+'/progress');
    return progressReply??(progressStatus!==200?new Response(null,{status:progressStatus}):Response.json(progress));
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,
        ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    cache.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(name.endsWith('.module.css'))return {lessons:'lessons',plain:'plain'};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      const folder='app/workspace/[schoolId]';
      if(path===resolve(web,folder,'my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(path===resolve(web,folder,'my-learning/quizzes/entry'))return {MemberQuizEntry:()=>null};
      if(path===resolve(web,folder,'my-learning/completion-actions'))return {saveOwnCompletion:()=>assert.fail('No completion action')};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const entry=load(resolve(web,'app/workspace/[schoolId]/my-learning/page.tsx')) as {
    default:(props:{params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string>>})=>Promise<ReactNode>;
  };
  return {calls,coursePath,ownerPath,paths:()=>calls.map(({path})=>path),async render(where?:Record<string,string>){
    const query=where??(mode==='children'?{view:mode,child:child.studentId,course:course.id}:{view:mode,course:course.id});
    return renderToStaticMarkup(await entry.default({params:Promise.resolve({schoolId:school.id}),searchParams:Promise.resolve(query as Record<string,string>)}));
  }};
}

test('verified guardian course shows unmarked and recorded lessons independently on the real course screen',async()=>{
  const f=fixture(),html=await f.render();
  assert.match(html,/1 of 2 lessons completed/);
  assert.match(html,/<h4>First lesson<\/h4>.*?Completed on <time dateTime="2026-11-27">2026-11-27<\/time> \(school local\).*?<\/li>/i);
  assert.match(html,/<h4>Second lesson<\/h4>.*?<p>Not marked complete\.<\/p><\/li>/);
  assert.equal(html.split(absent).length-1,1);
  assert.doesNotMatch(html,/aria-label="Mark .* complete"|Incomplete|Missing/);
  assert.deepEqual(f.calls,[{path:member,query:{}},{path:learning+'/capabilities',query:{}},
    {path:f.ownerPath,query:{limit:'25'}},{path:f.coursePath,query:{}},{path:f.coursePath+'/progress',query:{}}]);
});

test('a verified zero ledger supports per-lesson unmarked status, while unavailable and invalid ledgers never do',async()=>{
  const zero=await fixture({progress:{lessonCount:2,completed:[]}}).render();
  assert.match(zero,/0 of 2 lessons completed/);
  assert.equal(zero.split(absent).length-1,2);
  for(const options of [{progressStatus:503},{progress:{lessonCount:2,completed:[item(),item()]}},
    {progress:{lessonCount:2,completed:[item(id(99))]}},{progress:{lessonCount:3,completed:[item()]}},
    {progress:{lessonCount:2,completed:[item(lessons[1].id),item()]}}]){
    const html=await fixture(options).render();
    assert.match(html,unavailable);
    assert.ok(!html.includes(absent));
    assert.doesNotMatch(html,/Completed on|of 2 lessons completed|aria-label="Mark .* complete"/);
    assert.match(html,/Synthetic lesson two/);
  }
});

test('student self view keeps its existing recording button and no guardian-only status',async()=>{
  const f=fixture({mode:'self'}),html=await f.render();
  assert.match(html,/1 of 2 lessons completed/);
  assert.match(html,/aria-label="Mark Second lesson complete"/);
  assert.ok(!html.includes(absent));
  assert.deepEqual(f.calls,[{path:member,query:{}},{path:learning+'/capabilities',query:{}},{path:f.ownerPath,query:{}},
    {path:f.coursePath,query:{}},{path:f.coursePath+'/progress',query:{}}]);
});

test('absent link or non-published course cannot request progress; denied progress still fails closed',async()=>{
  const unlinked=fixture({linked:false});
  await assert.rejects(unlinked.render(),denied);
  assert.deepEqual(unlinked.paths(),[member,learning+'/capabilities',unlinked.ownerPath]);
  const draft=fixture({content:{...course,state:'DRAFT'}});
  await assert.rejects(draft.render(),/Invalid input/);
  assert.deepEqual(draft.paths(),[member,learning+'/capabilities',draft.ownerPath,draft.coursePath]);
  for(const progressStatus of [401,403,404]){
    const f=fixture({progressStatus});
    await assert.rejects(f.render(),denied);
  }
});


test('partial and pending successful progress replies cannot imply incomplete learning or offer the wrong next lesson',async()=>{
  for(const mode of ['children','self'] as const){
    for(const init of [{status:206},{status:202},{headers:{'Content-Range':'items 0-0/2'}}]){
      const f=fixture({mode,progressReply:Response.json({lessonCount:2,completed:[]},init)});
      const html=await f.render();
      assert.match(html,unavailable);
      assert.match(html,/First lesson/);
      assert.match(html,/Second lesson/);
      assert.doesNotMatch(html,/Not marked complete|Completed on|of 2 lessons completed|aria-label="Mark [^"]* complete"|first incomplete lesson/i);
      assert.deepEqual(f.calls,[{path:member,query:{}},{path:learning+'/capabilities',query:{}},
        {path:f.ownerPath,query:mode==='children'?{limit:'25'}:{}},{path:f.coursePath,query:{}},{path:f.coursePath+'/progress',query:{}}]);
    }
  }
});


test('partial linked-child proof cannot open the exact course or completion ledger',async()=>{
  const choice={view:'children',child:child.studentId,childAfter:id(10),after:id(20),course:course.id};
  for(const init of [{status:202},{status:206},{headers:{'Content-Range':'items 0-0/2'}}]){
    const ownerReply=Response.json([child],init);
    const f=fixture({ownerReply});
    await assert.rejects(f.render(choice),(cause:unknown)=>{
      assert.equal((cause as {status?:number}).status,502);
      return true;
    });
    assert.deepEqual(f.calls,[{path:member,query:{}},{path:learning+'/capabilities',query:{}},
      {path:f.ownerPath,query:{limit:'25',after:choice.childAfter}}]);
    assert.equal(ownerReply.bodyUsed,true);
  }
  const exact=fixture(),html=await exact.render(choice);
  assert.match(html,/First lesson/);
  assert.match(html,/1 of 2 lessons completed/);
  assert.doesNotMatch(html,/Mark .* complete/);
  assert.deepEqual(exact.paths(),[member,learning+'/capabilities',exact.ownerPath,exact.coursePath,exact.coursePath+'/progress']);
});

test('a temporary linked-course failure keeps exact course retry and origin pages without requesting progress',async()=>{
  const choice={view:'children',child:child.studentId,childAfter:id(10),after:id(20),course:course.id};
  const base='/workspace/'+school.id+'/my-learning';
  const retry=base+'?'+new URLSearchParams(choice);
  const {course:_exact,...back}=choice;
  const fn=(html:string,label:string)=>html.match(new RegExp('href="([^"]+)">'+label+'</a>'))?.[1]?.replaceAll('&amp;','&');
  for(const failure of [new Response(null,{status:429}),new Response(null,{status:503}),
    new DOMException('Synthetic wait expired','TimeoutError'),
    new TypeError('fetch failed',{cause:new Error('Synthetic socket closed')})]){
    const f=fixture({detailReply:failure});
    const pending=await f.render(choice);
    assert.match(pending,/role="status">We couldn’t check this course/);
    assert.doesNotMatch(pending,/Synthetic linked learner|Synthetic course|First lesson|Lessons|completion\. |Read course|No more courses|Mark .* complete/);
    assert.equal(fn(pending,'Retry this course'),retry);
    assert.equal(fn(pending,'Back to courses'),base+'?'+new URLSearchParams(back));
    assert.deepEqual(f.calls,[{path:member,query:{}},{path:learning+'/capabilities',query:{}},
      {path:f.ownerPath,query:{limit:'25',after:choice.childAfter}},{path:f.coursePath,query:{}}]);
  }
  for(const status of [401,403,404]){
    const f=fixture({detailReply:new Response(null,{status})});
    await assert.rejects(f.render(choice),denied);
    assert.deepEqual(f.paths(),[member,learning+'/capabilities',f.ownerPath,f.coursePath]);
  }
  const impl=fixture({detailReply:new TypeError('Synthetic implementation error')});
  await assert.rejects(impl.render(choice),/Synthetic implementation error/);
  const healthy=fixture();
  const html=await healthy.render(Object.fromEntries(new URL(retry,origin).searchParams));
  assert.match(html,/Synthetic course/);
  assert.match(html,/1 of 2 lessons completed/);
  assert.doesNotMatch(html,/Retry this course|Mark .* complete/);
  assert.equal(fn(html,'Back to courses'),base+'?'+new URLSearchParams(back));
  assert.deepEqual(healthy.paths(),[member,learning+'/capabilities',healthy.ownerPath,healthy.coursePath,healthy.coursePath+'/progress']);
});
