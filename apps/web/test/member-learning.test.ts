import assert from 'node:assert/strict';
import test from 'node:test';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import { memberLearningCourse, memberLearningCoursePage, memberLearningDetail, memberLearningQuery,
  memberLearningUrl, orderedMemberCourses } from '../lib/member-learning-contracts.ts';

const id = (n: number) => '3aac953d-f0d0-4d26-b7f4-' + String(n).padStart(12, '0');
const course = (n: number) => ({ id: id(n), subjectLabel: 'Local subject', title: 'Synthetic Course', summary: '<em>Literal</em>\nNext line',
  state: 'PUBLISHED', revision: 1, subjectId: id(9), internalNotes: 'ignored' });
const lesson = (n: number) => ({ id: id(n + 10), position: n, title: 'Synthetic lesson ' + n,
  body: 'Line 1\n\t<script>Displayed as text</script>', privateStaffEmail: 'ignored' });

test('member learning URLs only allow exact student or linked child selections and scoped list cursor', () => {
  assert.equal(memberLearningQuery.safeParse({}).success, true);
  assert.equal(memberLearningQuery.safeParse({ view: 'children', childAfter: id(9) }).success, true);
  assert.equal(memberLearningQuery.safeParse({ view: 'self', course: id(1) }).success, true);
  assert.equal(memberLearningQuery.safeParse({ view: 'children', child: id(3), after: id(4), course: id(1) }).success, true);
  for (const invalid of [{ course: id(1) }, { view: 'children', course: id(1) }, { view: 'staff' },
    { view: 'children', after: id(1) }, { view: 'self', child: id(1) }, { view: ['self'] }, { view: 'self', course: id(1).toUpperCase() }]) {
    assert.equal(memberLearningQuery.safeParse(invalid).success, false);
  }
  assert.equal(memberLearningUrl(id(2), { view: 'children', child: id(3), after: id(4), course: id(1) }),
    '/workspace/' + id(2) + '/my-learning?view=children&child=' + id(3) + '&after=' + id(4) + '&course=' + id(1));
});
test('only published summaries and ordered, bounded plain-text lesson bodies enter the member view', () => {
  assert.equal(memberLearningCourse.safeParse({ ...course(1), state: 'DRAFT' }).success, false);
  assert.equal(memberLearningCourse.safeParse({ ...course(1), state: 'ARCHIVED' }).success, false);
  const model = memberLearningDetail.parse({ course: course(1), lessons: [lesson(1), lesson(2)] });
  assert.deepEqual(model.course, { id: id(1), subjectLabel: 'Local subject', title: 'Synthetic Course', summary: '<em>Literal</em>\nNext line' });
  assert.equal(model.lessons[0].body, lesson(1).body);
  assert.ok(!Object.hasOwn(model.lessons[0], 'privateStaffEmail'));
  for (const invalid of [[lesson(2), lesson(1)], [lesson(1), lesson(1)], [lesson(1), { ...lesson(2), id: lesson(1).id }],
    [{ ...lesson(1), position: 0 }], [{ ...lesson(1), body: 'Invisible\u0000' }], [{ ...lesson(1), body: 'a'.repeat(18001) }]]) {
    assert.equal(memberLearningDetail.safeParse({ course: course(1), lessons: invalid }).success, false);
  }
  const page = memberLearningCoursePage.parse([course(1), course(2)]);
  assert.ok(orderedMemberCourses(page)); assert.ok(!orderedMemberCourses(page, id(1))); assert.ok(!orderedMemberCourses(page.toReversed()));
});

const web = fileURLToPath(new URL('../', import.meta.url)), external = createRequire(import.meta.url);
const school=id(50), child=id(30), childAfter=id(29), exactId=id(25), previous=id(24);
const owner={view:'children',child,childAfter} as const;
const token='fictional-member-learning-session', selectorDenied=new Error('fictional not found'), signIn=new Error('fictional sign in');
const membership='/api/v1/me/schools', root='/api/v1/schools/'+school;
const capability=root+'/my-learning/capabilities', linked=root+'/my-children?limit=25&after='+childAfter;
const listing=root+'/my-learning/children/'+child+'/courses', exact=listing+'/'+exactId;
const requestsForDetail=[membership,capability,linked,exact,exact+'/progress'];
const own=root+'/my-student', ownExact=root+'/my-learning/courses/'+exactId;
const ownReads=[membership,capability,own,ownExact,ownExact+'/progress'];
const positions=[1,2,4];

const privateHeaders = { 'cache-control': 'no-store' };
const nextPath = ownExact + '/first-unmarked-lesson';
const continueRoute = 'app/workspace/[schoolId]/my-learning/courses/[courseId]/continue/page.tsx';
function fixture({allowed=true,enabled=true,status=200,realCompletion=false,completed=[],progressStatus=200,courseResponse,
    listingResponse,continuationResponse}:
  {allowed?:boolean;enabled?:boolean;status?:number;realCompletion?:boolean;completed?:number[];progressStatus?:number;
    courseResponse?:()=>Response;listingResponse?:()=>Response;continuationResponse?:()=>Response}={}) {
  const reads:string[]=[];
  const cache=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,opts)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,'http://127.0.0.1:8080');
    assert.equal(opts?.method,'GET'); assert.equal(opts?.cache,'no-store');
    assert.equal(new Headers(opts?.headers).get('authorization'),'Bearer '+token);
    const request=url.pathname+url.search;
    reads.push(request);
    if(request===membership)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school'}]);
    if(request===capability)return Response.json({enabled});
    if(request===linked)return Response.json(allowed?[{studentId:child,displayName:'Fictional linked learner'}]:[]);
    if(request===own)return Response.json({displayName:'Fictional verified learner'});
    const lessons=realCompletion?positions.map(lesson):[lesson(1)];
    if(request===nextPath){
      assert.ok(continuationResponse,'No eager continuation lookup on the ordinary course page.');
      return continuationResponse();
    }
    if(request===exact||request===ownExact)return courseResponse?.() ??
      (status===200?Response.json({course:course(25),lessons},{headers:privateHeaders}):new Response(null,{status}));
    if(request===exact+'/progress'||request===ownExact+'/progress')return progressStatus===200?Response.json({
      lessonCount:lessons.length,completed:completed.map((position)=>({lessonId:lesson(position).id,completedOn:'2026-11-28'})),
    },{headers:privateHeaders}):new Response(null,{status:progressStatus});
    assert.equal(url.pathname,listing);
    assert.equal(url.searchParams.get('limit'),'25');
    const after=url.searchParams.get('after');
    return listingResponse?.() ?? Response.json(!after||exactId>after?[course(25)]:[]);
  };
  function load(file: string): Record<string, unknown> {
    const prior = cache.get(file);
    if (prior) return prior;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true, compilerOptions: { module: ts.ModuleKind.CommonJS,
        jsx: ts.JsxEmit.ReactJSX, esModuleInterop: true, target: ts.ScriptTarget.ES2022, ignoreDeprecations: '6.0' },
    });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    cache.set(file, module.exports);
    const from = (name: string): unknown => {
      if (name === 'server-only' || name.endsWith('.module.css')) return {};
      if (name === 'next/navigation') return { notFound: () => { throw selectorDenied; }, redirect: () => { throw signIn; } };
      if (name === 'next/link') return ({ children, href }: { children?: ReactNode; href: string }) => createElement('a', { href }, children);
      if (!name.startsWith('.')) return external(name);
      const target = resolve(dirname(file), name);
      if (target === resolve(web, 'lib/auth')) return { sessionToken: async () => token };
      if (target.endsWith('/quizzes/entry')) return { MemberQuizEntry: () => null };
      if (target.endsWith('/completion-actions')) return { saveOwnCompletion: () => assert.fail('jump must not submit completion') };
      if (target.endsWith('/completion-view') && !realCompletion) return {
        CourseCompletion: ({ children, editable }: { children: ReactNode; editable: boolean }) => {
          assert.equal(editable, false);
          return children;
        },
        LessonCompletion: () => null,
      };
      return load([target, target + '.ts', target + '.tsx'].find(existsSync) ?? target);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      from, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: 'http://127.0.0.1:8080' } });
    return module.exports;
  }

  const {default:Page}=load(resolve(web,'app/workspace/[schoolId]/my-learning/page.tsx')) as {
    default:(props:{params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string>>})=>Promise<ReactNode>;
  };
  const {default:Focused}=load(resolve(web,'app/workspace/[schoolId]/my-learning/courses/[courseId]/lessons/[lessonId]/page.tsx')) as {
    default:(props:{params:Promise<{schoolId:string;courseId:string;lessonId:string}>;searchParams:Promise<Record<string,string>>})=>Promise<ReactNode>;
  };
  return {reads,render:(query:Record<string,string>)=>Page({
    params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(query),
  }).then(renderToStaticMarkup),
  renderFocused:(position:number,query:Record<string,string>={})=>Focused({
    params:Promise.resolve({schoolId:school,courseId:exactId,lessonId:lesson(position).id}),searchParams:Promise.resolve(query),
  }).then(renderToStaticMarkup),
  async renderContinue(query:Record<string,string>={}){
    const {default:Continue}=load(resolve(web,continueRoute)) as {
      default:(props:{params:Promise<{schoolId:string;courseId:string}>;searchParams:Promise<Record<string,string>>})=>Promise<ReactNode>;
    };
    return renderToStaticMarkup(await Continue({
      params:Promise.resolve({schoolId:school,courseId:exactId}),searchParams:Promise.resolve(query),
    }));
  }};
}

for(const [label,reply] of [
  ['deferred empty',()=>Response.json([],{status:202})],
  ['partial empty',()=>Response.json([],{status:206})],
  ['ranged course',()=>Response.json([course(25)],{headers:{'Content-Range':'items 0-0/24'}})],
  ['mixed-media course',()=>Response.json([course(25)],{headers:{'Content-Type':'application/json; charset=utf-8, text/plain'}})],
] as const){
  test('linked current-class list never confirms an incomplete page: '+label,async()=>{
    const selection={...owner,after:previous};
    const f=fixture({listingResponse:reply});
    const body=await f.render(selection);
    assert.match(body,/Published courses unavailable/);
    assert.doesNotMatch(body,/Synthetic Course|No published courses|No more courses|First page|Next page|Read course/);
    const retry=body.match(/href="([^"]+)"[^>]*>Retry this course list<[/]a>/)?.[1]?.replaceAll('&amp;','&');
    assert.ok(retry);
    const url=new URL(retry,'https://fixture.example');
    assert.equal(url.pathname,'/workspace/'+school+'/my-learning');
    assert.deepEqual(Object.fromEntries(url.searchParams),selection);
    const expected=[membership,capability,linked,listing+'?limit=25&after='+previous];
    assert.deepEqual(f.reads,expected);
    const ready=fixture({listingResponse:()=>Response.json([course(25)],{headers:{'Content-Type':'Application/JSON; charset=UTF-8'}})});
    assert.match(await ready.render(Object.fromEntries(url.searchParams)),/Read course Synthetic Course/);
    assert.deepEqual(ready.reads,expected);
  });
}

test('a genuine unplaced learner is confirmed empty, while a revoked family link never reads courses',async()=>{
  const unplaced=fixture({listingResponse:()=>Response.json([])});
  const body=await unplaced.render(owner);
  assert.match(body,/No published courses are available for the current class placement/);
  assert.doesNotMatch(body,/Published courses unavailable|Retry this course list/);
  assert.deepEqual(unplaced.reads,[membership,capability,linked,listing+'?limit=25']);
  const revoked=fixture({allowed:false,listingResponse:()=>assert.fail('Revoked child course query')});
  await assert.rejects(revoked.render(owner),selectorDenied);
  assert.deepEqual(revoked.reads,[membership,capability,linked]);
});

test('an impossible course-list return cursor does not strand an otherwise verified guardian lesson detail',async()=>{
  for(const after of [exactId,id(26),previous,undefined]){
    const f=fixture();
    const detail=await f.render({...owner,course:exactId,...(after?{after}:{})});
    assert.match(detail,/Synthetic lesson 1/);
    assert.deepEqual(f.reads.splice(0),requestsForDetail);
    const href=detail.match(/href="([^"]+)"[^>]*>Back to courses<[/]a>/)![1]!.replaceAll('&amp;','&');
    const back=new URL(href,'https://fixture.example');
    assert.equal(back.pathname,'/workspace/'+school+'/my-learning');
    const expected={...owner,...(after===previous?{after:previous}:{})};
    assert.deepEqual(Object.fromEntries(back.searchParams),expected);
    const listingPage=await f.render(Object.fromEntries(back.searchParams));
    assert.match(listingPage,/Courses for Fictional linked learner/);
    assert.match(listingPage,/Read course Synthetic Course/);
    assert.doesNotMatch(listingPage,/No more courses/);
    assert.deepEqual(f.reads,[membership,capability,linked,listing+'?limit=25'+(after===previous?'&after='+previous:'')]);
  }
});

test('an optional course return anchor cannot alter independently guarded reads',async()=>{
  const input={...owner,course:exactId,after:exactId};
  for(const opts of [{allowed:false},{enabled:false},{status:401},{status:403},{status:404}]){
    const f=fixture(opts);
    await assert.rejects(f.render(input),opts.status===401?signIn:selectorDenied);
    assert.deepEqual(f.reads,opts.enabled===false?requestsForDetail.slice(0,2):
      opts.allowed===false?requestsForDetail.slice(0,3):requestsForDetail.slice(0,4));
  }
});

const originPath = '/workspace/'+school+'/my-learning';
const fullContinuationReads = [membership,nextPath,ownExact,ownExact+'/progress'];
const nativeChoice = (position?:number)=>Response.json(position===undefined ?
  {state:'ALL_MARKED_COMPLETE',lessonId:null,position:null} :
  {state:'FIRST_NOT_MARKED',lessonId:lesson(position).id,position},{headers:privateHeaders});

test('the normal learner view checks on deliberate navigation, then preserves both focused and inline continuation',async()=>{
  for(const [completed,position] of [[[],1],[[1,4],2],[[1,2],4]] as const){
    const f=fixture({realCompletion:true,completed:[...completed],continuationResponse:()=>nativeChoice(position)});
    const html=await f.render({view:'self',course:exactId,after:previous});
    const href=html.match(/href="([^"]+)">Check first lesson not marked complete<[/]a>/)?.[1]?.replaceAll('&amp;','&');
    assert.ok(href);
    const url=new URL(href,'https://fixture.example');
    assert.equal(url.pathname,originPath+'/courses/'+exactId+'/continue');
    assert.deepEqual([...url.searchParams], [['after',previous]]);
    assert.ok(!href.includes(lesson(position).id));
    assert.deepEqual(f.reads.splice(0),ownReads);
    const continuation=await f.renderContinue(Object.fromEntries(url.searchParams));
    assert.match(continuation,new RegExp('Lesson '+position+': Synthetic lesson '+position));
    assert.ok(continuation.includes(awaitedHref(originPath+'/courses/'+exactId+'/lessons/'+lesson(position).id+'?after='+previous)));
    const target='course-lesson-'+position;
    assert.match(html,new RegExp('<h4 id="'+target+'" tabindex="-1">Synthetic lesson '+position+'<[/]h4>'));
    assert.equal([...html.matchAll(new RegExp('id="'+target+'"','g'))].length,1);
    assert.ok(continuation.includes('#'+target));
    assert.doesNotMatch(continuation,/Mark Synthetic lesson|timeseries|Every currently published lesson/);
    assert.deepEqual(f.reads,fullContinuationReads);
  }
});
function awaitedHref(url:string){
  return 'href="'+url.replaceAll('&','&amp;')+'"';
}

test('a now-marked lesson cannot be suggested from stale native or display evidence; all is not unknown',async()=>{
  const current=fixture({realCompletion:true,completed:[1],continuationResponse:()=>nativeChoice(2)});
  assert.match(await current.renderContinue(),/Lesson 2: Synthetic lesson 2/);
  const stale=fixture({realCompletion:true,completed:[1],continuationResponse:()=>nativeChoice(1)});
  const staleHtml=await stale.renderContinue();
  assert.match(staleHtml,/The next lesson could not be verified/);
  assert.doesNotMatch(staleHtml,/Open this focused lesson|Synthetic lesson|Every currently published lesson/);
  const genuine=fixture({realCompletion:true,completed:[1,2,4],continuationResponse:()=>nativeChoice()});
  assert.match(await genuine.renderContinue(),/Every currently published lesson in this course is marked complete/);
  const wrong=fixture({realCompletion:true,completed:[1],continuationResponse:()=>nativeChoice()});
  assert.match(await wrong.renderContinue(),/The next lesson could not be verified/);
  for(const f of [current,stale,genuine,wrong])assert.deepEqual(f.reads,fullContinuationReads);
});

test('noncanonical continuation has no fallback read and does not disclose a route or lesson; hard native denials persist',async()=>{
  for(const result of [
    ()=>Response.json({state:'FIRST_NOT_MARKED',lessonId:lesson(1).id,position:1}),
    ()=>Response.json({state:'FIRST_NOT_MARKED',lessonId:lesson(1).id,position:1},{status:206,headers:privateHeaders}),
    ()=>new Response('{"state":"ALL_MARKED_COMPLETE","lessonId":null,"position":null,"position":null}',{
      headers:{'content-type':'application/json',...privateHeaders},
    }),
  ]){
    const f=fixture({realCompletion:true,continuationResponse:result});
    const html=await f.renderContinue();
    assert.match(html,/The next lesson could not be verified/);
    assert.doesNotMatch(html,/Open this focused lesson|Go to this lesson in my course|Every currently published lesson/);
    assert.deepEqual(f.reads,[membership,nextPath]);
  }
  for(const [status,result] of [[401,signIn],[403,selectorDenied],[404,selectorDenied]] as const){
    const f=fixture({realCompletion:true,continuationResponse:()=>new Response(null,{status})});
    await assert.rejects(f.renderContinue(),result);
    assert.deepEqual(f.reads,[membership,nextPath]);
    const late=fixture({realCompletion:true,progressStatus:status,continuationResponse:()=>nativeChoice(1)});
    await assert.rejects(late.renderContinue(),result);
    assert.deepEqual(late.reads,fullContinuationReads);
  }
  const invalid=fixture({realCompletion:true,continuationResponse:()=>nativeChoice(1)});
  await assert.rejects(invalid.renderContinue({child}),selectorDenied);
  await assert.rejects(invalid.renderContinue({after:exactId}),selectorDenied);
  assert.deepEqual(invalid.reads,[]);
});

test('no learner jump is suggested for completed, unverified, unavailable, guardian or denied progress',async()=>{
  for(const [opts,input,reads] of [
    [{completed:[1,2,4]},{view:'self',course:exactId},ownReads],
    [{completed:[3]},{view:'self',course:exactId},ownReads],
    [{progressStatus:503},{view:'self',course:exactId},ownReads],
    [{completed:[1]},{...owner,course:exactId},requestsForDetail],
  ] as const){
    const f=fixture({realCompletion:true,...opts,completed:'completed' in opts?[...opts.completed]:[]});
    const html=await f.render(input);
    assert.match(html,/Synthetic lesson 4/);
    assert.doesNotMatch(html,/Check first lesson not marked complete/);
    assert.deepEqual(f.reads,reads);
  }
  const denied=fixture({realCompletion:true,progressStatus:403});
  await assert.rejects(denied.render({view:'self',course:exactId}),selectorDenied);
  assert.deepEqual(denied.reads,ownReads);
});

test('incomplete exact course replies cannot confirm no lessons or trigger progress before explicit retry',async context=>{
  const bad: Record<string,ResponseInit>={
    'queued':{status:202},
    'partial':{status:206},
    'ranged':{headers:{'Content-Range':'items 0-0/2'}},
    'mixed media':{headers:{'Content-Type':'application/json; charset=utf-8, text/plain'}},
  };
  const projection={course:course(25),lessons:[]};
  for(const [mode,input,paths] of [
    ['self',{view:'self',course:exactId,after:previous},ownReads],
    ['guardian',{...owner,course:exactId,after:previous},requestsForDetail],
  ] as const) {
    for(const [name,init] of Object.entries(bad))await context.test(mode+' '+name,async()=>{
      let cancelled=false, count=0;
      const f=fixture({realCompletion:true,courseResponse:()=>++count>1?
        Response.json(projection,{headers:{'Content-Type':'application/json; charset=utf-8'}}):
        new Response(new ReadableStream({
          start(controller){controller.enqueue(new TextEncoder().encode(JSON.stringify(projection)));},
          pull(controller){controller.close();},
          cancel(){cancelled=true;},
        }),{...init,headers:{'Content-Type':'application/json',...init.headers}})});
      const unavailable=await f.render(input);
      assert.match(unavailable,/Published course unavailable/);
      assert.doesNotMatch(unavailable,/Synthetic Course|Synthetic lesson|No lessons are available|Check first lesson not marked complete/);
      assert.equal(cancelled,true);
      assert.deepEqual(f.reads.splice(0),paths.slice(0,4));
      const href=unavailable.match(/href="([^"]+)">Retry this course<[/]a>/)?.[1];
      assert.ok(href);
      const retry=new URL(href.replaceAll('&amp;','&'),'https://fixture.example');
      assert.equal(retry.pathname,'/workspace/'+school+'/my-learning');
      assert.deepEqual(Object.fromEntries(retry.searchParams),input);
      const recovered=await f.render(Object.fromEntries(retry.searchParams));
      assert.match(recovered,/Synthetic Course/);
      assert.match(recovered,/No lessons are available for this course/);
      assert.doesNotMatch(recovered,/Published course unavailable/);
      assert.deepEqual(f.reads,paths);
    });
  }
});

test('the focused reader returns to the same verified lesson on the original course page, without fetching progress',async()=>{
  const f=fixture({realCompletion:true});
  const base={view:'self',after:previous,course:exactId};
  const opened=await f.render(base);
  const focusHref=opened.match(/href="([^"]+)" aria-label="Open focused lesson 4: Synthetic lesson 4"/)?.[1];
  assert.ok(focusHref);
  const focus=new URL(focusHref.replaceAll('&amp;','&'),'https://fixture.example');
  assert.ok(focus.pathname.endsWith('/lessons/'+lesson(4).id));
  assert.deepEqual(f.reads.splice(0),ownReads);

  const read=await f.renderFocused(4,Object.fromEntries(focus.searchParams));
  assert.match(read,/Synthetic lesson 4/);
  assert.doesNotMatch(read,/Synthetic lesson 1|Synthetic lesson 2|Mark complete/);
  const backHref=read.match(/href="([^"]+)"[^>]*>Back to my course<[/]a>/)?.[1];
  assert.ok(backHref);
  const back=new URL(backHref.replaceAll('&amp;','&'),'https://fixture.example');
  assert.equal(back.pathname,'/workspace/'+school+'/my-learning');
  assert.deepEqual(Object.fromEntries(back.searchParams),base);
  assert.equal(back.hash,'#course-lesson-4');
  assert.deepEqual(f.reads.splice(0),ownReads.slice(0,4));
  const resumed=await f.render(Object.fromEntries(back.searchParams));
  assert.match(resumed,/<h4 id="course-lesson-4" tabindex="-1">Synthetic lesson 4<[/]h4>/);
  assert.equal(resumed.match(/id="course-lesson-4"/g)?.length,1);
  assert.deepEqual(f.reads.splice(0),ownReads);
});
test('an unverified or missing focused lesson never advertises a lesson anchor or substitutes another lesson',async()=>{
  const incomplete=fixture({realCompletion:true,courseResponse:()=>Response.json([],{status:206})});
  const body=await incomplete.renderFocused(4,{after:previous});
  assert.match(body,/Lesson unavailable/);
  assert.doesNotMatch(body,/#course-lesson-|Synthetic lesson [124]/);
  assert.deepEqual(incomplete.reads,ownReads.slice(0,4));
  const missing=fixture({realCompletion:true});
  await assert.rejects(missing.renderFocused(3,{after:previous}),selectorDenied);
  assert.deepEqual(missing.reads,ownReads.slice(0,4));
  const revoked=fixture({realCompletion:true,status:403});
  await assert.rejects(revoked.renderFocused(4),selectorDenied);
  assert.deepEqual(revoked.reads,ownReads.slice(0,4));
});
