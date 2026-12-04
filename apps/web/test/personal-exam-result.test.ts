import { test } from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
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
function load<T>(path:string,dependencies:Record<string,unknown>):T {
  const file=new URL(path,import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
    fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX},
  });
  assert.deepEqual(diagnostics,[]);
  const exports={} as T;
  compileFunction(outputText,['require','exports'])((name:string)=>{
    if(Object.hasOwn(dependencies,name))return dependencies[name];
    return requireModule(name);
  },exports);
  return exports;
}
class FixtureApiError extends Error {
  readonly status:number;
  constructor(status:number){super('Synthetic endpoint result');this.status=status;}
}
const missingPage = new Error('Synthetic unavailable fixture route');
async function renderResult(view:'family'|'self',selected:boolean,available:boolean,options:{
  laterEmpty?:boolean;firstEmpty?:boolean;examUnavailable?:boolean;startOnFirstPage?:boolean;calls?:unknown[][];
  resultFailure?:Error; resultEnvelope?:ResponseInit; route?:Record<string,string>; payload?:unknown;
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
  const page=load<typeof import('../app/workspace/[schoolId]/my-exams/[examId]/result/page.tsx')>(source,{
    'next/navigation':{notFound:()=>{throw missingPage;}},
    [lib+'academic-view']:{academicView:(r:Promise<unknown>)=>r,signedSchool:async(school:string)=>{
      assert.equal(school,id);return {school:{id,displayName:'Fixture school'},token};
    }},
    [lib+'api']:{ApiError:FixtureApiError},
    [lib+'contracts']:contracts,
    [lib+'guardian-api']:{linkedChildren:async(key:string,school:string,cursor?:string,limit?:number)=>{
      calls.push(['children',key,school,cursor,...(limit===undefined?[]:[limit])]);
      if(cursor ? options.laterEmpty : options.firstEmpty)return [];
      return [{studentId:child,displayName:learnerName}];
    }},
    [lib+'guardian-contracts']:guardianContracts,
    [lib+'personal-exam-api']:{personalExams:async(key:string,school:string,cursor:string)=>{
      calls.push(['calendar',key,school,cursor]);
      return options.examUnavailable?[]:[{id,title:examTitle,subjectLabel:'Synthetic exam subject',examOn:examDate}];
    }},
    [lib+'personal-exam-contracts']:examContracts,
    [lib+'personal-exam-result-api']:resultApi,
    [lib+'personal-exam-result-contracts']:resultContracts,
    [lib+'student-homework-api']:{ownStudent:async(key:string,school:string)=>{
      calls.push(['student',key,school]);return {studentId:child,displayName:'Synthetic own learner'};
    }},
    '../../../homework/frame':{HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',{},children)},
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
  const own=await renderResult('self',false,false);
  assert.ok(own.html.includes('Synthetic own learner'));
  assert.ok(own.html.includes(examTitle));
  assert.deepEqual(own.calls,[['student',token,id],['calendar',token,id,after],['result',resultBase+'/result',token]]);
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
