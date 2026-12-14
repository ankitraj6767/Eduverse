import { test } from 'node:test';
import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {Fragment,createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as contracts from '../lib/contracts.ts';
import * as resultContracts from '../lib/personal-exam-result-contracts.ts';
import * as ownPrintResponse from '../lib/personal-exam-print-response.ts';
import * as examContracts from '../lib/personal-exam-contracts.ts';
import * as guardianContracts from '../lib/guardian-contracts.ts';
import { personalExamResultUrl, pointsText, releasedExamResultSchema, resultQuerySchema } from '../lib/personal-exam-result-contracts.ts';

const scored = { version: 2, status: 'SCORED', points: 8.1, maximumPoints: 10 };
const id = '34f5f2c8-2150-4499-ac5d-13715ae96e2f';
const child = '1d7defc2-9b5b-4008-8c1f-d41deea0db93';

test('released result validation preserves exact decimals and exposes no drafts or learner IDs', () => {
  assert.deepEqual(releasedExamResultSchema.parse({ ...scored, studentId: id, draft: true, revision: 3 }), scored);
  assert.equal(releasedExamResultSchema.parse({ ...scored, gradeLabel: ' A1 ' }).gradeLabel, 'A1');
  assert.equal(pointsText(8.1), '8.10');
  assert.equal(pointsText(0), '0.00');
  assert.equal(pointsText(999999.99), '999999.99');
  for (const data of [{ points: 8.101 }, { points: 11 }, { points: null }, { maximumPoints: 0 }, { status: 'UNKNOWN' }])
    assert.equal(releasedExamResultSchema.safeParse({ ...scored, ...data }).success, false);
  assert.equal(releasedExamResultSchema.safeParse({ ...scored, status: 'ABSENT' }).success, false);
  for (const status of ['ABSENT', 'EXEMPT'])
    assert.equal(releasedExamResultSchema.parse({ ...scored, status, points: null }).points, null);
});

test('result URLs use explicit scoped modes and validate both paging cursors', () => {
  assert.equal(resultQuerySchema.safeParse({ view: 'self', child }).success, false);
  assert.equal(resultQuerySchema.safeParse({ view: 'self', childAfter: child }).success, false);
  assert.equal(resultQuerySchema.safeParse({ view: 'family', child: [child] }).success, false);
  assert.equal(resultQuerySchema.safeParse({ view: 'family', childAfter: '../private' }).success, false);
  const query = resultQuerySchema.parse({ view: 'family', after: id, child });
  assert.equal(personalExamResultUrl(id, id, query), '/workspace/' + id + '/my-exams/' + id + '/result?view=family&after=' + id + '&child=' + child);
});

const after='983aed1a-cc15-42e8-975d-c3cadcbd6b2d';
const childAfter='f71ba0d3-2085-4b68-b873-3c22dd87c623';
const examTitle='Synthetic exact exam title';
const learnerName='Synthetic selected child';
const examDate='2027-05-03';
const lib='../../../../../../lib/';
const token='synthetic-linked-result';
const requireModule=createRequire(import.meta.url);
function load<T>(path:string,dependencies:Record<string,unknown>,globals:{view?:unknown;document?:unknown}={}):T {
  const file=new URL(path,import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
    fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX},
  });
  assert.deepEqual(diagnostics,[]);
  const exports={} as T;
  compileFunction(outputText,['require','exports','window','document'])((name:string)=>{
    if(Object.hasOwn(dependencies,name))return dependencies[name];
    return requireModule(name);
  },exports,globals.view,globals.document);
  return exports;
}
class FixtureApiError extends Error {
  readonly status:number;
  constructor(status:number){super('Synthetic endpoint result');this.status=status;}
}
const missingPage = new Error('Synthetic unavailable fixture route');
function examHistory() {
  type Listener=(event:Pick<PageTransitionEvent,'persisted'>)=>void;
  const listeners=new Map<string,Listener>(), effects:(()=>void|(()=>void))[]=[];
  const style=new Map<string,[string,string]>();
  const content={hidden:false,inert:false,style:{setProperty:(name:string,value:string,priority:string)=>style.set(name,[value,priority])}};
  const status={hidden:true};
  let reloads=0;
  const assertConcealed=()=>{
    assert.equal(content.hidden,true);
    assert.equal(content.inert,true);
    assert.deepEqual(style.get('display'),['none','important']);
    assert.equal(status.hidden,false);
  };
  return {effects,listeners,content,status,reloads:()=>reloads,assertConcealed,
    event:(type:string,persisted:boolean)=>listeners.get(type)?.({persisted}),
    document:{getElementById:(name:string)=>name==='content'?content:name==='checking-current-exam-result-access'?status:null},
    view:{addEventListener:(name:string,fn:Listener)=>listeners.set(name,fn),
      removeEventListener:(name:string,fn:Listener)=>{if(listeners.get(name)===fn)listeners.delete(name);},
      location:{reload(){assertConcealed();reloads++;}}},
  };
}
async function renderResult(view:'family'|'self',selected:boolean,available:boolean,options:{
  laterEmpty?:boolean;firstEmpty?:boolean;examUnavailable?:boolean;startOnFirstPage?:boolean;calls?:unknown[][];
  resultFailure?:Error; resultEnvelope?:ResponseInit; route?:Record<string,string>; payload?:unknown;
  childProofFailure?:Error; calendarProofFailure?:Error;
  childRows?:{studentId:string;displayName:string}[]; history?:ReturnType<typeof examHistory>;
}={}){
  const calls=options.calls??[];
  const source='../app/workspace/[schoolId]/my-exams/[examId]/result/page.tsx';
  const resultApi=load<typeof import('../lib/personal-exam-result-api.ts')>('../lib/personal-exam-result-api.ts',{
    'server-only':{},'./personal-exam-result-contracts':resultContracts,
    './personal-exam-print-response':ownPrintResponse,
    './api':{ApiError:FixtureApiError,response:async(path:string,key:string)=>{
      calls.push(['result',path,key]);
      if(options.resultFailure)throw options.resultFailure;
      if(!available)throw new FixtureApiError(404);
      return Response.json(options.payload??{...scored,gradeLabel:'Fixture grade'},options.resultEnvelope);
    }},
  });
  const guardSource='../app/workspace/[schoolId]/my-exams/[examId]/result/history-guard.tsx';
  const history=options.history;
  const guard=existsSync(new URL(guardSource,import.meta.url))?load<Record<string,unknown>>(guardSource,{
    react:{useLayoutEffect:(effect:()=>void|(()=>void))=>history?.effects.push(effect)},
    '../../../private-history':load('../app/workspace/[schoolId]/private-history.ts',{}),
  },history):{};
  const page=load<typeof import('../app/workspace/[schoolId]/my-exams/[examId]/result/page.tsx')>(source,{
    './history-guard':guard,
    'next/navigation':{notFound:()=>{throw missingPage;}},
    [lib+'academic-view']:{academicView:(r:Promise<unknown>)=>r,signedSchool:async(school:string)=>{
      assert.equal(school,id);return {school:{id,displayName:'Fixture school'},token};
    }},
    [lib+'api']:{ApiError:FixtureApiError},
    [lib+'contracts']:contracts,
    [lib+'guardian-api']:{linkedChildren:async(key:string,school:string,cursor?:string,limit?:number)=>{
      calls.push(['children',key,school,cursor,...(limit===undefined?[]:[limit])]);
      if(options.childProofFailure)throw options.childProofFailure;
      if(cursor ? options.laterEmpty : options.firstEmpty)return [];
      return options.childRows??[{studentId:child,displayName:learnerName}];
    }},
    [lib+'guardian-contracts']:guardianContracts,
    [lib+'personal-exam-api']:{personalExams:async(key:string,school:string,cursor:string)=>{
      calls.push(['calendar',key,school,cursor]);
      if(options.calendarProofFailure)throw options.calendarProofFailure;
      return options.examUnavailable?[]:[{id,title:examTitle,subjectLabel:'Synthetic exam subject',examOn:examDate}];
    }},
    [lib+'personal-exam-contracts']:examContracts,
    [lib+'personal-exam-result-api']:resultApi,
    [lib+'personal-exam-result-contracts']:resultContracts,
    [lib+'student-homework-api']:{ownStudent:async(key:string,school:string)=>{
      calls.push(['student',key,school]);return {studentId:child,displayName:'Synthetic own learner'};
    }},
    '../../../homework/frame':{HomeworkFrame:({children,beforeMain}:{children:ReactNode;beforeMain?:ReactNode})=>
      createElement(Fragment,null,beforeMain,createElement('main',{id:'content'},children))},
    '../../../homework/homework.module.css':{},
  });
  const rendered=await page.default({
    params:Promise.resolve({schoolId:id,examId:id}),
    searchParams:Promise.resolve(options.route??{view,after,...(view==='family'?{
      ...(!options.startOnFirstPage?{childAfter}:{}),...(selected?{child}:{}),
    }: {})}),
  });
  return {html:renderToStaticMarkup(rendered),calls};
}
const resultBase='/api/v1/schools/'+id+'/my-exams/'+id;
test('a retained released guardian exam result is concealed before ordinary same-URL authority is checked',async()=>{
  const history=examHistory();
  const {html,calls}=await renderResult('family',true,true,{history});
  assert.match(html,/<p id="checking-current-exam-result-access"[^>]*hidden=""[^>]*>Checking current exam result access…<[/]p><main id="content"/);
  assert.ok(html.includes(learnerName));
  assert.match(html,/Fixture grade/);
  assert.equal(history.effects.length,1);
  const remove=history.effects[0]!();
  assert.deepEqual(calls.map(([kind])=>kind),['children','calendar','result']);
  for(const type of ['pagehide','pageshow'])history.event(type,false);
  assert.equal(history.content.hidden,false);
  assert.equal(history.reloads(),0);
  history.event('pagehide',true);
  history.assertConcealed();
  assert.equal(history.reloads(),0);
  history.event('pageshow',true);
  history.event('pageshow',true);
  assert.equal(history.reloads(),1);
  assert.deepEqual(calls.map(([kind])=>kind),['children','calendar','result']);
  const fresh:unknown[][]=[];
  await assert.rejects(renderResult('family',true,true,{history,childRows:[],calls:fresh}),missingPage);
  assert.deepEqual(fresh,[['children',token,id,childAfter]]);
  if(typeof remove==='function')remove();
  assert.equal(history.listeners.size,0);
});

test('the existing own released result and print link stay available; a chooser or missing result is not a retained score',async()=>{
  const own=await renderResult('self',true,true);
  assert.match(own.html,/checking-current-exam-result-access/);
  assert.match(own.html,/Open print view for my result/);
  assert.deepEqual(own.calls.map(([kind])=>kind),['student','calendar','result']);
  const choice=await renderResult('family',false,true);
  const denied=await renderResult('family',true,false);
  for(const state of [choice,denied]){
    assert.doesNotMatch(state.html,/checking-current-exam-result-access|Fixture grade/);
  }
  assert.deepEqual(choice.calls.map(([kind])=>kind),['children','calendar']);
});

test('an unavailable selected guardian result renders no prior learner or exam context and keeps exact recovery links',async()=>{
  const unavailable=await renderResult('family',true,false);
  assert.deepEqual(unavailable.calls,[['children',token,id,childAfter],['calendar',token,id,after],
    ['result',resultBase+'/children/'+child+'/result',token]]);
  assert.match(unavailable.html,/No released result is available/);
  for(const prior of [learnerName,examTitle,examDate,'Synthetic exam subject','Fixture grade'])
    assert.ok(!unavailable.html.includes(prior),'Unexpected earlier context in unavailable result: '+prior);
  const choice=personalExamResultUrl(id,id,{view:'family',after,childAfter}).replaceAll('&','&amp;');
  assert.ok(unavailable.html.includes('href="'+choice+'">Choose a different child</a>'));
  assert.ok(unavailable.html.includes('href="/workspace/'+id+'/my-exams?after='+after+'">Back to exam calendar</a>'));
});
test('available selected guardian results and the exact chooser and own-result views are unchanged',async()=>{
  const available=await renderResult('family',true,true);
  for(const expected of [learnerName,examTitle,examDate,'8.10 out of 10.00','Fixture grade'])assert.ok(available.html.includes(expected));
  assert.deepEqual(available.calls,[['children',token,id,childAfter],['calendar',token,id,after],
    ['result',resultBase+'/children/'+child+'/result',token]]);
  const chooser=await renderResult('family',false,false);
  assert.ok(chooser.html.includes('View result for '+learnerName));
  assert.ok(chooser.html.includes(examTitle));
  assert.deepEqual(chooser.calls,[['children',token,id,childAfter],['calendar',token,id,after]]);
  const own=await renderResult('self',false,true);
  for(const expected of ['Synthetic own learner',examTitle,examDate,'8.10 out of 10.00','Fixture grade'])
    assert.ok(own.html.includes(expected));
  assert.match(own.html,/Open print view for my result/);
  assert.deepEqual(own.calls,[['student',token,id],['calendar',token,id,after],['result',resultBase+'/result',token]]);
});

test('the exact guardian exam chooser gives same-name linked children distinct visible link names', async()=>{
  const first='f887b719-fc1c-40d7-a14d-6ccb16d3c8bf';
  const second='f987b719-fc1c-40d7-a14d-6ccb16d3c8bf';
  const unique='fa1485a0-eb41-4d3b-bc41-346c03ab9f26';
  const childRows=[
    {studentId:first,displayName:'Synthetic Sam'},
    {studentId:second,displayName:'Synthetic   Sam'},
    {studentId:unique,displayName:'Synthetic Alex'},
  ];
  const picks=(html:string)=>[...html.matchAll(/<a class="text-link" href="([^"]+)">(View result for [^<]+)<[/]a>/g)]
    .map(([, href, label])=>({label, url:new URL(href!.replaceAll('&amp;','&'),'https://eduverse.test')}));
  const offered=await renderResult('family',false,false,{childRows});
  const links=picks(offered.html);
  assert.deepEqual(links.map(({label})=>label),[
    'View result for Synthetic Sam, linked student 1 on this page',
    'View result for Synthetic Sam, linked student 2 on this page',
    'View result for Synthetic Alex',
  ]);
  assert.deepEqual(picks((await renderResult('family',false,false,{childRows})).html),links);
  assert.deepEqual(offered.calls,[['children',token,id,childAfter],['calendar',token,id,after]]);
  for(const [i,{url}] of links.entries()){
    const boundChild=childRows[i]!.studentId;
    assert.equal(url.pathname,'/workspace/'+id+'/my-exams/'+id+'/result');
    const route=Object.fromEntries(url.searchParams);
    assert.deepEqual(route,{view:'family',after,child:boundChild,childAfter});
    const selected=await renderResult('family',true,true,{childRows,route});
    assert.match(selected.html,/Fixture grade/);
    assert.deepEqual(selected.calls,[['children',token,id,childAfter],['calendar',token,id,after],
      ['result',resultBase+'/children/'+boundChild+'/result',token]]);
  }
  const calls:unknown[][]=[];
  const route=Object.fromEntries(links[1]!.url.searchParams);
  await assert.rejects(renderResult('family',true,true,{childRows:[childRows[0]!,childRows[2]!],route,calls}),missingPage);
  assert.deepEqual(calls,[['children',token,id,childAfter]]);
});

test('an unavailable exact learner result does not reuse the earlier own profile or calendar data', async () => {
  // A native 404 cannot distinguish a withdrawn mark from a revoked own-student scope.
  const stale=await renderResult('self',false,false);
  assert.deepEqual(stale.calls,[['student',token,id],['calendar',token,id,after],['result',resultBase+'/result',token]]);
  assert.match(stale.html,/<h2 id="released-exam-title">Result unavailable<[/]h2>/);
  assert.match(stale.html,/No released result is available for this exam/);
  for(const prior of ['Synthetic own learner',examTitle,examDate,'Synthetic exam subject','Fixture grade','8.10','Open print view'])
    assert.ok(!stale.html.includes(prior),'Earlier context was shown following an unavailable own read: '+prior);
  assert.ok(stale.html.includes('href="/workspace/'+id+'/my-exams?after='+after+'">Back to exam calendar</a>'));
});

test('an empty later guardian chooser page recovers exact first-page navigation without old exam or learner text or result fetch',async()=>{
  const recovered=await renderResult('family',false,false,{laterEmpty:true});
  assert.deepEqual(recovered.calls,[['children',token,id,childAfter],['children',token,id,undefined,1],
    ['calendar',token,id,after]]);
  const first=personalExamResultUrl(id,id,{view:'family',after}).replaceAll('&','&amp;');
  assert.match(recovered.html,/<h2 id="released-exam-title">No linked children on this page<[/]h2>/);
  assert.ok(recovered.html.includes('href="'+first+'">First linked-child page</a>'));
  assert.ok(recovered.html.includes('href="/workspace/'+id+'/my-exams?after='+after+'">Back to exam calendar</a>'));
  assert.doesNotMatch(recovered.html,/Synthetic selected child|Synthetic exact exam title|Synthetic exam subject|Fixture grade|View result for/);
});

test('an empty family chooser never recovers a selected, fully revoked, unlisted or first-page scope',async()=>{
  for(const [selected,options,expected] of [
    [true,{laterEmpty:true},[['children',token,id,childAfter]]],
    [false,{laterEmpty:true,firstEmpty:true},[['children',token,id,childAfter],['children',token,id,undefined,1]]],
    [false,{laterEmpty:true,examUnavailable:true},[['children',token,id,childAfter],['children',token,id,undefined,1],['calendar',token,id,after]]],
    [false,{startOnFirstPage:true,firstEmpty:true},[['children',token,id,undefined]]],
  ] as const){
    const calls:unknown[][]=[];
    await assert.rejects(renderResult('family',selected,false,{...options,calls}),missingPage);
    assert.deepEqual(calls,expected);
  }
});


for(const [view,reason,failure] of [
  ['self','503',new FixtureApiError(503)],
  ['family','timeout',new DOMException('Synthetic private timeout','TimeoutError')],
  ...(['self','family'] as const).flatMap(view=>[
    [view,'accepted without a synchronous result',{status:202}],
    [view,'partial content',{status:206}],
    [view,'ranged 200',{status:200,headers:{'Content-Range':'bytes 0-40/81'}}],
  ] as const),
] as const){
  test('exact '+view+' result '+reason+' has a neutral manual retry on the same authorized published exam selection',async()=>{
    const selected=view==='family';
    const unavailable=await renderResult(view,selected,true,
      failure instanceof Error?{resultFailure:failure}:{resultEnvelope:failure});
    assert.match(unavailable.html,/<h2 id="released-exam-title">Could not check this released result<[/]h2>/);
    assert.doesNotMatch(unavailable.html,/Synthetic exact exam title|Synthetic selected child|Synthetic own learner|Synthetic exam subject|Synthetic private timeout|Fixture grade|No released result is available/);
    assert.ok(!unavailable.html.includes(examDate));
    assert.doesNotMatch(unavailable.html,/8\.10|Percentage of exam points|Open print view/);
    assert.ok(unavailable.html.includes('href="/workspace/'+id+'/my-exams?after='+after+'">Back to exam calendar</a>'));
    const href=unavailable.html.match(/href="([^"]+)">Retry this result<[/]a>/)?.[1];
    assert.ok(href);
    const target=new URL(href.replaceAll('&amp;','&'),'https://eduverse.example');
    assert.equal(target.pathname,'/workspace/'+id+'/my-exams/'+id+'/result');
    const route=Object.fromEntries(target.searchParams);
    assert.deepEqual(route,{view,after,...(selected?{child,childAfter}:{})});
    const expected=[
      selected?['children',token,id,childAfter]:['student',token,id],['calendar',token,id,after],
      ['result',resultBase+(selected?'/children/'+child:'')+'/result',token],
    ];
    assert.deepEqual(unavailable.calls,expected);
    if(selected){
      const chooser=personalExamResultUrl(id,id,{view:'family',after,childAfter}).replaceAll('&','&amp;');
      assert.ok(unavailable.html.includes('href="'+chooser+'">Choose a different child</a>'));
    }else assert.doesNotMatch(unavailable.html,/Choose a different child/);

    const recovered=await renderResult(view,selected,true,{route});
    assert.match(recovered.html,/8\.10 out of 10\.00|Fixture grade/);
    assert.doesNotMatch(recovered.html,/Could not check this released result/);
    assert.deepEqual(recovered.calls,expected);
    const changed:unknown[][]=[];
    await assert.rejects(renderResult(view,selected,true,{route,calls:changed,laterEmpty:true,examUnavailable:true}),missingPage);
    assert.deepEqual(changed,selected?[['children',token,id,childAfter]]:[['student',token,id],['calendar',token,id,after]]);
  });
}

for(const [proof,error,expectedProofs] of [
  ['childProofFailure',new FixtureApiError(503),[['children',token,id,childAfter]]],
  ['calendarProofFailure',new DOMException('Synthetic proof deadline','TimeoutError'),
    [['children',token,id,childAfter],['calendar',token,id,after]]],
] as const){
  test('selected linked exam initial '+proof+' can retry only the same proof selection',async()=>{
    const result=await renderResult('family',true,true,{[proof]:error});
    assert.match(result.html,/<h2 id="released-exam-title">Could not check this released result<[/]h2>/);
    assert.match(result.html,/No result was shown/);
    assert.doesNotMatch(result.html,/Synthetic exact exam title|Synthetic selected child|Synthetic exam subject|Synthetic proof deadline|Fixture grade|8\.10|Open print view|Choose a different child|No released result is available/);
    assert.ok(!result.html.includes(examDate));
    assert.deepEqual(result.calls,expectedProofs);
    const href=result.html.match(/href="([^"]+)">Retry this result<[/]a>/)?.[1];
    assert.ok(href);
    const retry=new URL(href.replaceAll('&amp;','&'),'https://eduverse.example');
    assert.equal(retry.pathname,'/workspace/'+id+'/my-exams/'+id+'/result');
    const selection=Object.fromEntries(retry.searchParams);
    assert.deepEqual(selection,{view:'family',after,child,childAfter});
    const recovered=await renderResult('family',true,true,{route:selection});
    assert.match(recovered.html,/8\.10 out of 10\.00/);
    assert.deepEqual(recovered.calls,[
      ['children',token,id,childAfter],['calendar',token,id,after],
      ['result',resultBase+'/children/'+child+'/result',token],
    ]);
  });
}

test('invalid or denied initial linked exam proof never offers a retry or reads the score',async()=>{
  for(const proof of ['childProofFailure','calendarProofFailure'] as const){
    for(const error of [new FixtureApiError(401),new FixtureApiError(403),new FixtureApiError(404),
      new FixtureApiError(429),new FixtureApiError(502),new DOMException('Interrupted','AbortError')]){
      const calls:unknown[][]=[];
      await assert.rejects(renderResult('family',true,true,{[proof]:error,calls}),error);
      assert.deepEqual(calls,proof==='childProofFailure'?[['children',token,id,childAfter]]:
        [['children',token,id,childAfter],['calendar',token,id,after]]);
    }
  }
  const outage=new FixtureApiError(503);
  await assert.rejects(renderResult('family',false,true,{childProofFailure:outage}),outage);
  await assert.rejects(renderResult('self',true,true,{calendarProofFailure:outage}),outage);
});

test('denied, invalid and unexpected exact result failures do not become a temporary read recovery',async()=>{
  for(const error of [new FixtureApiError(401),new FixtureApiError(403),new FixtureApiError(429),
    new TypeError('Unexpected synthetic result error'),new DOMException('Synthetic interruption','AbortError')]){
    const calls:unknown[][]=[];
    await assert.rejects(renderResult('family',true,true,{resultFailure:error,calls}),error);
    assert.deepEqual(calls,[['children',token,id,childAfter],['calendar',token,id,after],
      ['result',resultBase+'/children/'+child+'/result',token]]);
  }
});

test('reading a released result returns to the exact session heading on the same exam calendar page',async()=>{
  const cursor='12e8267a-be35-4db9-a9a6-55a710048e4f';
  const childCursor='15c2977a-ce45-4de9-9964-10db12229d05';
  const result=await renderResult('family',true,true,{route:{view:'family',after:cursor,child,childAfter:childCursor}});
  const href=result.html.match(/href="([^"]+)">Back to exam calendar<\/a>/)?.[1];
  assert.ok(href);
  const back=new URL(href.replaceAll('&amp;','&'),'https://fixture.example');
  assert.equal(back.pathname,'/workspace/'+id+'/my-exams');
  assert.deepEqual(Object.fromEntries(back.searchParams),{after:cursor});
  assert.ok(back.hash.startsWith('#exam-'), 'The calendar return must retain the exact verified session');
  assert.ok(!href.includes(child) && !href.includes(childCursor));

  const page='../app/workspace/[schoolId]/my-exams/page.tsx';
  const calendarLib='../../../../lib/';
  const exact={id,title:examTitle,subjectLabel:'Mathematics',classLabel:'Grade 7',section:'A',
    examOn:examDate,startsAt:'10:00',endsAt:'11:00',room:null};
  const other={...exact,id:'23a28e9a-5591-4dc9-9bc4-bc67cde84660',section:'B',startsAt:'09:00',endsAt:'10:00'};
  const calendarReads:Array<string|undefined>=[];
  const {default:Calendar}=load<typeof import('../app/workspace/[schoolId]/my-exams/page.tsx')>(page,{
    'next/link':({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children),
    'next/navigation':{notFound:()=>{throw missingPage;}},
    [calendarLib+'academic-view']:{academicView:(r:Promise<unknown>)=>r,signedSchool:async(school:string)=>{
      assert.equal(school,id);return {school:{id,displayName:'Fixture school'},token};
    }},
    [calendarLib+'api']:{ApiError:FixtureApiError},
    [calendarLib+'guardian-api']:{linkedChildren:async()=>[{studentId:child}]},
    [calendarLib+'personal-exam-api']:{personalExams:async(key:string,school:string,cursor?:string)=>{
      assert.equal(key,token);assert.equal(school,id);calendarReads.push(cursor);return [other,exact];
    }},
    [calendarLib+'personal-exam-contracts']:examContracts,
    [calendarLib+'personal-exam-result-contracts']:resultContracts,
    [calendarLib+'student-homework-api']:{ownStudent:async()=>{throw new FixtureApiError(404);}},
    '../homework/frame':{HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',{},children)},
    '../homework/homework.module.css':{},
  });
  const html=renderToStaticMarkup(await Calendar({params:Promise.resolve({schoolId:id}),
    searchParams:Promise.resolve(Object.fromEntries(back.searchParams))}));
  const headings=[...html.matchAll(/<h4 id="(exam-[^"]+)" tabindex="-1">Synthetic exact exam title<\/h4>/g)];
  assert.equal(headings.length,2);
  assert.notEqual(headings[0]![1],back.hash.slice(1));
  assert.equal(headings[1]![1],back.hash.slice(1));
  assert.deepEqual(calendarReads,[cursor]);
  assert.deepEqual(result.calls,[['children',token,id,childCursor],['calendar',token,id,cursor],
    ['result',resultBase+'/children/'+child+'/result',token]]);
});

test('a learner’s exact released scored result displays only its own points percentage, including zero and exact rounding', async () => {
  const cases = [
    [8.1,10,'81.00%'], [0,0.01,'0.00%'], [0.01,0.01,'100.00%'], [0.01,0.32,'3.13%'],
    [1,3,'33.33%'], [2,3,'66.67%'], [0.01,999999.99,'&lt;0.01%'],
    [999999.98,999999.99,'&gt;99.99%'], [999999.99,999999.99,'100.00%'],
  ] as const;
  for (const [points, maximumPoints, percentage] of cases) {
    const own = await renderResult('self',false,true,{payload:{...scored,points,maximumPoints,gradeLabel:'Fixture grade'}});
    assert.ok(own.html.includes('>Percentage of exam points</dt><dd>'+percentage+'</dd>'));
    assert.ok(own.html.includes(pointsText(points)+' out of '+pointsText(maximumPoints)));
    assert.match(own.html,/>Fixture grade</);
    assert.deepEqual(own.calls,[['student',token,id],['calendar',token,id,after],['result',resultBase+'/result',token]]);
  }
});

test('unscored, missing, denied or guardian views do not receive a percentage', async () => {
  for (const status of ['ABSENT','EXEMPT']) {
    const own = await renderResult('self',false,true,{payload:{...scored,status,points:null}});
    assert.doesNotMatch(own.html,/Percentage of exam points/);
  }
  assert.doesNotMatch((await renderResult('self',false,false)).html,/Percentage of exam points/);
  assert.doesNotMatch((await renderResult('family',true,true)).html,/Percentage of exam points/);
  await assert.rejects(renderResult('self',false,true,{examUnavailable:true}),missingPage);
});

type PrintFixture = {
  version?: number; available?: boolean; deny?: boolean; visible?: boolean;
  wire?: (body: object) => Response; calls?: unknown[][];
};
async function renderPrint(input: Record<string,string|string[]|undefined>,opts:PrintFixture={}) {
  const calls=opts.calls??[];
  const scopeApi=load<typeof import('../lib/personal-exam-result-api.ts')>('../lib/personal-exam-result-api.ts',{
    'server-only':{},'./personal-exam-result-contracts':resultContracts,
    './personal-exam-print-response':ownPrintResponse,
    './api':{ApiError:FixtureApiError,response:async(path:string,key:string,_body?:unknown,method='GET')=>{
      assert.equal(method,'GET');
      assert.equal(_body,undefined);
      calls.push(['result',path,key]);
      if(opts.available===false)throw new FixtureApiError(404);
      const body={...scored,version:opts.version??2,gradeLabel:opts.version===3?'Replacement grade':'Reviewed grade'};
      return opts.wire?.(body)??Response.json(body,{headers:{'Cache-Control':'private, no-store'}});
    }},
  });
  const l='../../../../../../../lib/';
  const route=load<typeof import('../app/workspace/[schoolId]/my-exams/[examId]/result/print/page.tsx')>(
    '../app/workspace/[schoolId]/my-exams/[examId]/result/print/page.tsx',{
      'next/navigation':{notFound:()=>{throw missingPage;}},
      [l+'academic-view']:{academicView:(r:Promise<unknown>)=>r,signedSchool:async (school:string)=>{
        assert.equal(school,id);return {school:{id,displayName:'Fixture school'},token};
      }},
      [l+'api']:{ApiError:FixtureApiError},
      [l+'contracts']:contracts,[l+'personal-exam-contracts']:examContracts,
      [l+'personal-exam-result-api']:scopeApi,[l+'personal-exam-result-contracts']:resultContracts,
      [l+'personal-exam-print-response']:ownPrintResponse,
      [l+'student-homework-api']:{ownStudent:async(key:string,school:string)=>{
        calls.push(['student',key,school]);if(opts.deny)throw missingPage;
        return {displayName:'Synthetic own learner'};
      }},
      [l+'personal-exam-api']:{personalExams:async(key:string,school:string,cursor?:string)=>{
        calls.push(['calendar',key,school,cursor]);return opts.visible===false?[]:[
          {id,title:examTitle,subjectLabel:'Synthetic exam subject',examOn:examDate},
        ];
      }},
      './controls':{PrintOwnExamResult:()=>createElement('button',null,'Print this released result')},
      './own-exam-print.module.css':{},
    });
  const html=renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId:id,examId:id}),searchParams:Promise.resolve(input)}));
  return {html,calls};
}

const ownReviewPath=(cursor?:string)=>personalExamResultUrl(id,id,{view:'self',after:cursor}).replaceAll('&','&amp;');
function expectNoPrintContent(html:string) {
  assert.match(html,/No result was opened/);
  assert.doesNotMatch(html,/<article|Print this released result|Synthetic exact exam title|Synthetic exam subject|Reviewed grade|Replacement grade|8\.10/);
}
test('own result print link carries the released version already shown and the exact calendar cursor',async()=>{
  const reviewed=await renderResult('self',false,true);
  const href=reviewed.html.match(/href="([^"]+)">Open print view for my result<\/a>/)?.[1];
  assert.ok(href);
  const next=new URL(href.replaceAll('&amp;','&'),'http://127.0.0.1');
  assert.equal(next.pathname,'/workspace/'+id+'/my-exams/'+id+'/result/print');
  assert.deepEqual(Object.fromEntries(next.searchParams),{version:'2',after});
  const matched=await renderPrint(Object.fromEntries(next.searchParams));
  assert.match(matched.html,/<article/);
  assert.match(matched.html,/>Released version<\/dt><dd>2<\/dd>/);
  assert.match(matched.html,/8\.10 out of 10\.00|Reviewed grade/);
  assert.match(matched.html,/Print this released result/);
  assert.deepEqual(matched.calls,[['student',token,id],['calendar',token,id,after],['result',resultBase+'/result',token]]);
});
test('the selected print version cannot be silently replaced, nor fetched historically',async()=>{
  const reviewed=await renderResult('self',false,true);
  const href=reviewed.html.match(/href="([^"]+)">Open print view for my result<\/a>/)?.[1];
  assert.ok(href);
  const selected=Object.fromEntries(new URL(href.replaceAll('&amp;','&'),'http://127.0.0.1').searchParams);
  for(const version of [1,3]){
    const f=await renderPrint(selected,{version});
    assert.match(f.html,/does not match the result currently released/);
    assert.ok(f.html.includes('href="'+ownReviewPath(after)+'"'));
    expectNoPrintContent(f.html);
    assert.deepEqual(f.calls,[['student',token,id],['calendar',token,id,after],['result',resultBase+'/result',token]]);
  }
  const withdrawn=await renderPrint({version:'2',after},{available:false});
  assert.match(withdrawn.html,/No released result is available to print/);
  expectNoPrintContent(withdrawn.html);
});
test('legacy unpinned print URL reopens same learner review without reading or printing a mark',async()=>{
  const legacy=await renderPrint({after});
  assert.match(legacy.html,/Review your current released result/);
  assert.ok(legacy.html.includes('href="'+ownReviewPath(after)+'"'));
  expectNoPrintContent(legacy.html);
  assert.deepEqual(legacy.calls,[['student',token,id],['calendar',token,id,after]]);
  for(const query of [{version:'02'}, {version:['2','2']}, {version:'9007199254740992'}, {version:'2',child},{version:'2',view:'family'}]) {
    const calls:unknown[][]=[];
    await assert.rejects(renderPrint(query,{calls}),missingPage);
    assert.deepEqual(calls,[]);
  }
  for(const opts of [{deny:true},{visible:false}]){
    const calls:unknown[][]=[];
    await assert.rejects(renderPrint({},{...opts,calls}),missingPage);
    assert.equal(calls.some(([kind])=>kind==='result'),false);
  }
});
test('manual retry of an incomplete current result preserves the pinned version instead of defaulting to whichever is current',async()=>{
  const f=await renderPrint({version:'2',after},{wire:body=>Response.json(body,{status:206,headers:{'Cache-Control':'no-store'}})});
  expectNoPrintContent(f.html);
  assert.match(f.html,/could not be verified/);
  const href=f.html.match(/href="([^"]+)">Check this exact result again<\/a>/)?.[1];
  assert.ok(href);
  const link=new URL(href.replaceAll('&amp;','&'),'http://127.0.0.1');
  assert.deepEqual(Object.fromEntries(link.searchParams),{version:'2',after});
});
