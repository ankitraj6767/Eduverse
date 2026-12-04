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
import {ACADEMIC_ROLLOVER_GRANTS} from '../lib/academic-rollover-contracts.ts';

type Query=Record<string,string|string[]|undefined>;
const web=fileURLToPath(new URL('../',import.meta.url)),requireExternal=createRequire(import.meta.url);
const id=(n:number)=>'96e0be19-f7e2-4bf8-bbb3-'+String(n).padStart(12,'0');
const school={id:id(100),slug:'synthetic-school',displayName:'Synthetic school'};
const choice={sourceYearId:id(20),sourceClassId:id(21),targetYearId:id(30),targetClassId:id(31)};
const {sourceYearId,sourceClassId,targetYearId,targetClassId}=choice;
const yearA={id:sourceYearId,label:'Source from catalog',startsOn:'2026-01-01',endsOn:'2026-12-31'};
const yearB={id:targetYearId,label:'Target from catalog',startsOn:'2027-01-01',endsOn:'2027-12-31'};
const classA={id:sourceClassId,yearId:sourceYearId,label:'Catalog Class A',section:'Section One'};
const classB={id:targetClassId,yearId:targetYearId,label:'Catalog Class B',section:'Section Two'};
const summary={
  source:{yearId:sourceYearId,classId:sourceClassId,yearLabel:'Source from exact preview',classLabel:'Exact Class A',section:'A',
    startsOn:yearA.startsOn,endsOn:yearA.endsOn},
  target:{yearId:targetYearId,classId:targetClassId,yearLabel:'Target from exact preview',classLabel:'Exact Class B',section:'B',
    startsOn:yearB.startsOn,endsOn:yearB.endsOn},
  schoolToday:'2026-11-28',policy:'manual-next-year-v1',targetIsNextYear:true,snapshot:'a'.repeat(64),
  counts:{total:1,readyNewPlacement:1,readyExistingTargetPlacement:0,alreadyPromoted:0,otherPromotion:0,targetClassConflict:0,targetNotNextYear:0},
};
const schoolApi='/api/v1/schools/'+school.id, memberApi='/api/v1/me/schools';
const cap=schoolApi+'/academic-rollover/capabilities',years=schoolApi+'/academic-years';
const sourceClasses=years+'/'+sourceYearId+'/classes',targetClasses=years+'/'+targetYearId+'/classes';
const preview=years+'/'+sourceYearId+'/classes/'+sourceClassId+'/rollover-preview';
const exactRequest={path:preview,query:{targetYearId,targetClassId}};
const learner=id(500), diagnosticPath=preview+'/students/'+learner;
const denied=new Error('Synthetic unavailable'),signedOut=new Error('Synthetic sign-in');
const statusError=(status:number)=>(error:unknown)=>
  error instanceof Error&&'status' in error&&error.status===status;
const pickerMessage=/Academic year or class options could not be loaded/;
const exactSection=/Exact class preview|Source cohort size|Check one known learner/;

function fixture({permissions=[...ACADEMIC_ROLLOVER_GRANTS,'academics.read'],statuses={},body={},wire={},signedIn=true,origin='https://synthetic.example.test'}:{
  permissions?:string[];statuses?:Record<string,number>;body?:Record<string,unknown>;wire?:Record<string,()=>Response>;signedIn?:boolean;origin?:string;
}={}){
  const modules=new Map<string,Record<string,unknown>>();
  const calls:{path:string;query:Record<string,string>}[]=[];
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,'http://127.0.0.1:8080');
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer synthetic-only');
    const path=url.pathname;
    calls.push({path,query:Object.fromEntries(url.searchParams)});
    if(path in wire) return wire[path]!();
    if(statuses[path]!==undefined) return new Response(null,{status:statuses[path]});
    if(path in body)return Response.json(body[path]);
    if(path===memberApi)return Response.json([{...school,permissions}]);
    if(path===cap)return Response.json({enabled:true});
    if(path===years)return Response.json([yearA,yearB]);
    if(path===sourceClasses)return Response.json([classA]);
    if(path===targetClasses)return Response.json([classB]);
    if(path===diagnosticPath)return Response.json({reason:'TARGET_CLASS_CONFLICT',canUseManualPromotion:false,snapshot:summary.snapshot});
    assert.equal(path,preview);
    assert.deepEqual(Object.fromEntries(url.searchParams),exactRequest.query);
    return Response.json(summary);
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(where:string)=>{assert.equal(where,'/workspace');throw signedOut;}};
      if(name==='next/link')return ({children,href,className}:{children?:ReactNode;href:string;className?:string})=>createElement('a',{href,className},children);
      if(name.endsWith('.module.css'))return {form:'form',layout:'layout',columns:'columns'};
      if(!name.startsWith('.'))return requireExternal(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>signedIn?'synthetic-only':null,appOrigin:()=>'https://synthetic.example.test'};
      const route=resolve(web,'app/workspace/[schoolId]/academic-rollover-preview');
      if(path===resolve(route,'diagnostic'))return {ExactRolloverDiagnostic:()=>createElement('p',null,'Exact learner diagnostic control')};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return module.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/academic-rollover-preview/page.tsx')) as {
    default:(args:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
  };
  const actions=load(resolve(web,'app/workspace/[schoolId]/academic-rollover-preview/actions.ts')) as {
    runRolloverDiagnostic:(scope:unknown,snapshot:unknown,day:unknown,
      prior:{kind:'idle'},form:FormData)=>Promise<{kind:string;message?:string;reason?:string}>;
    checkRolloverReview:(scope:unknown,snapshot:unknown,day:unknown,prior:string,form:FormData)=>Promise<string>;
  };
  return {async diagnose(day=summary.schoolToday){
    const form=new FormData();
    form.append('confirmed','yes'); form.append('learner',learner);
    return actions.runRolloverDiagnostic({school:school.id,...choice},summary.snapshot,day,{kind:'idle'},form);
  },async review({prior='individual-review',scope={school:school.id,...choice},snapshot=summary.snapshot,day=summary.schoolToday,
      confirms=['yes']}:{prior?:string;scope?:unknown;snapshot?:string;day?:string;confirms?:string[]}={}) {
    const form=new FormData();
    for(const value of confirms)form.append('confirmCohortReview',value);
    return actions.checkRolloverReview(scope,snapshot,day,prior,form);
  },calls,paths:()=>calls.map(call=>call.path), async render(query:Query=choice,schoolId=school.id){
    return renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(query)}));
  }};
}

test('working picker still discovers authorized years/classes, then loads exactly one authoritative preview',async()=>{
  const f=fixture();
  const html=await f.render();
  assert.match(html,/Choose exact academic years/);
  assert.match(html,/Preview two exact classes/);
  assert.match(html,/Catalog Class A/);
  assert.match(html,/Catalog Class B/);
  assert.match(html,/Source from exact preview/);
  assert.match(html,/Exact learner diagnostic control/);
  assert.doesNotMatch(html,pickerMessage);
  assert.deepEqual(f.paths(),[memberApi,cap,years,sourceClasses,targetClasses,preview]);
  assert.deepEqual(f.calls.at(-1),exactRequest);
});

test('year catalog 5xx keeps known exact IDs usable without discovery or automatic retries',async()=>{
  const f=fixture({statuses:{[years]:503}});
  const initial=await f.render({sourceYearId:'not-a-class-id'});
  assert.match(initial,pickerMessage);
  assert.match(initial,/Preview known exact class IDs/);
  assert.doesNotMatch(initial,/not-a-class-id|No academic years were available|Exact class preview|Preview two exact classes/);
  assert.deepEqual(f.paths(),[memberApi,cap,years]);
  f.calls.length=0;
  const exact=await f.render({...choice,sourceLabel:'Untrusted label',learnerId:id(300)});
  assert.match(exact,pickerMessage);
  assert.match(exact,/Source from exact preview/);
  assert.match(exact,/Exact Class B/);
  assert.doesNotMatch(exact,/Catalog Class|Source from catalog|Untrusted label/);
  assert.ok(!exact.includes(id(300)));
  assert.deepEqual(f.paths(),[memberApi,cap,years,preview]);
  assert.deepEqual(f.calls.at(-1),exactRequest);
});

test('one class catalog 5xx hides an incomplete selector but not the scoped known-ID preview',async()=>{
  const f=fixture({statuses:{[sourceClasses]:502}});
  const html=await f.render();
  assert.match(html,/Choose exact academic years/);
  assert.match(html,pickerMessage);
  assert.match(html,/Target from exact preview/);
  assert.doesNotMatch(html,/Both selected years must have an available class|Preview two exact classes|Catalog Class B/);
  assert.deepEqual(f.paths(),[memberApi,cap,years,sourceClasses,targetClasses,preview]);
});

test('preview 5xx preserves exact IDs for a manual retry without counts or diagnostics; 422 remains distinct',async()=>{
  const unavailable=fixture({statuses:{[preview]:500}});
  const html=await unavailable.render();
  assert.match(html,/Preview temporarily unavailable/);
  assert.match(html,/Submit the same exact class IDs again to retry/);
  const knownForm=html.match(/<form\b[^>]*aria-label="Preview known exact class IDs"[^>]*>(.*?)<\/form>/s)?.[1];
  assert.ok(knownForm);
  for(const name of Object.keys(choice) as (keyof typeof choice)[])
    assert.match(knownForm,new RegExp('<input(?=[^>]*name="'+name+'")(?=[^>]*value="'+choice[name]+'")[^>]*/?>'));
  assert.doesNotMatch(html,new RegExp(exactSection.source+'|Exact learner diagnostic control|exceeds 1,000'));
  assert.deepEqual(unavailable.paths(),[memberApi,cap,years,sourceClasses,targetClasses,preview]);
  const tooLarge=await fixture({statuses:{[preview]:422}}).render();
  assert.match(tooLarge,/exceeds 1,000 learners/);
  assert.doesNotMatch(tooLarge,/temporarily unavailable|Exact class preview|Exact learner diagnostic control/);
});

test('an authorized known-ID-only account still has no academic catalog requests',async()=>{
  const f=fixture({permissions:[...ACADEMIC_ROLLOVER_GRANTS]});
  const html=await f.render();
  assert.match(html,/Preview known exact class IDs/);
  assert.match(html,/Exact Class A/);
  assert.doesNotMatch(html,/Choose exact academic years|Preview two exact classes|could not be loaded/);
  assert.deepEqual(f.paths(),[memberApi,cap,preview]);
  assert.deepEqual(f.calls.at(-1),exactRequest);
});

test('auth, capability, and simultaneous class denial still fail closed before any preview',async()=>{
  const noGrant=fixture({permissions:['academics.read']});
  await assert.rejects(noGrant.render(),(e)=>e===denied);
  assert.deepEqual(noGrant.paths(),[memberApi]);
  const foreign=fixture();
  await assert.rejects(foreign.render(choice,id(200)),(e)=>e===denied);
  assert.deepEqual(foreign.paths(),[memberApi]);
  const anonymous=fixture({signedIn:false});
  await assert.rejects(anonymous.render(),(e)=>e===signedOut);
  assert.deepEqual(anonymous.paths(),[]);
  for(const [status,error] of [[401,signedOut],[403,denied],[404,denied]] as const){
    for(const path of [cap,years,preview])
      await assert.rejects(fixture({statuses:{[path]:status}}).render(),(e)=>e===error);
    const mixed=fixture({statuses:{[sourceClasses]:503,[targetClasses]:status}});
    await assert.rejects(mixed.render(),(e)=>e===error);
    assert.deepEqual(mixed.paths(),[memberApi,cap,years,sourceClasses,targetClasses]);
  }
  const noCapability=fixture({statuses:{[cap]:503}});
  await assert.rejects(noCapability.render(),statusError(503));
  assert.deepEqual(noCapability.paths(),[memberApi,cap]);
});

test('malformed contracts or nonmatching exact IDs are never retryable outage fallbacks',async()=>{
  const badYears=fixture({body:{[years]:[{id:sourceYearId,label:'Malformed year'}]}});
  await assert.rejects(badYears.render(),{name:'ZodError'});
  assert.deepEqual(badYears.paths(),[memberApi,cap,years]);
  const mixed=fixture({statuses:{[sourceClasses]:503},body:{[targetClasses]:[{id:targetClassId}]}});
  await assert.rejects(mixed.render(),{name:'ZodError'});
  assert.deepEqual(mixed.paths(),[memberApi,cap,years,sourceClasses,targetClasses]);
  await assert.rejects(fixture({body:{[preview]:{...summary,snapshot:'invalid'}}}).render(),{name:'ZodError'});
  await assert.rejects(fixture({statuses:{[years]:503},body:{[preview]:{...summary,target:{...summary.target,classId:id(42)}}}})
    .render(),/Unexpected exact source and target combinations/);
});

test('exact rollover rejects affirmative next-year replies for overlapping or equal boundary dates',async()=>{
  for(const startsOn of ['2026-12-30','2026-12-31']){
    const f=fixture({body:{[preview]:{...summary,target:{...summary.target,startsOn}}}});
    await assert.rejects(f.render(),{name:'ZodError'});
    assert.deepEqual(f.paths(),[memberApi,cap,years,sourceClasses,targetClasses,preview]);
    assert.deepEqual(f.calls.at(-1),exactRequest);
  }
});

test('rollover accepts a strictly later positive reply and preserves server-negative early and late replies',async()=>{
  const good=fixture();
  assert.match(await good.render(),/The target starts at the earliest configured date after the source year ends/);
  assert.deepEqual(good.calls.at(-1),exactRequest);
  const negativeCounts={...summary.counts,readyNewPlacement:0,targetNotNextYear:1};
  for(const startsOn of ['2026-12-30','2026-12-31','2027-04-01']){
    const f=fixture({body:{[preview]:{...summary,target:{...summary.target,startsOn},
      targetIsNextYear:false,counts:negativeCounts}}});
    const html=await f.render();
    assert.match(html,/The target is not a configured next year/);
    assert.doesNotMatch(html,/The target starts at the earliest configured date/);
    assert.match(html,/<dt>Target year is not the next eligible year<\/dt><dd>1<\/dd>/);
    assert.deepEqual(f.paths(),[memberApi,cap,years,sourceClasses,targetClasses,preview]);
    assert.deepEqual(f.calls.at(-1),exactRequest);
  }
});

test('GET renders a deliberate closed cohort recheck without another HTTP read or approval',async()=>{
  const f=fixture();
  const html=await f.render();
  assert.match(html,/Review this cohort snapshot/);
  assert.match(html,/does not approve a rollover, reserve a place, or change any records/);
  assert.match(html,/name="confirmCohortReview"/);
  assert.doesNotMatch(html,/No blocking exceptions were found/);
  assert.ok(!html.includes(summary.snapshot));
  assert.deepEqual(f.paths(),[memberApi,cap,years,sourceClasses,targetClasses,preview]);
});

test('authorized review of unchanged scope reads only the established no-store aggregate',async()=>{
  for(const prior of ['idle','individual-review','exceptions']){
    const f=fixture();
    assert.equal(await f.review({prior}),'individual-review');
    assert.deepEqual(f.paths(),[memberApi,cap,preview]);
    assert.deepEqual(f.calls.at(-1),exactRequest);
  }
});

test('one exact intent and current origin, account, active school and module are required before review',async()=>{
  for(const confirms of [[],['no'],['yes','yes']]){
    const f=fixture();
    assert.equal(await f.review({confirms}),'invalid');
    assert.deepEqual(f.paths(),[]);
  }
  const otherOrigin=fixture({origin:'https://other.example.test'});
  assert.equal(await otherOrigin.review(),'invalid');
  assert.deepEqual(otherOrigin.paths(),[]);
  const foreign=fixture();
  await assert.rejects(foreign.review({scope:{school:id(200),...choice}}),(e)=>e===denied);
  assert.deepEqual(foreign.paths(),[memberApi]);
  const unsigned=fixture({signedIn:false});
  await assert.rejects(unsigned.review(),(e)=>e===signedOut);
  assert.deepEqual(unsigned.paths(),[]);
  for(const path of [cap,memberApi]){
    const deniedRequest=fixture({statuses:{[path]:403}});
    await assert.rejects(deniedRequest.review(),(e)=>e===denied);
    assert.ok(!deniedRequest.paths().includes(preview));
  }
});

test('new day, stale snapshot or replaced cohort never yields the previous review disposition',async()=>{
  for(const change of [{schoolToday:'2026-11-29'},{snapshot:'b'.repeat(64)}]){
    const f=fixture({body:{[preview]:{...summary,...change}}});
    assert.equal(await f.review(),'changed');
    assert.deepEqual(f.paths(),[memberApi,cap,preview]);
  }
  assert.equal(await fixture({statuses:{[preview]:422}}).review(),'changed');
  for(const status of [401,403,404,500])
    assert.equal(await fixture({statuses:{[preview]:status}}).review(),'unavailable');
  assert.equal(await fixture({body:{[preview]:{...summary,target:{...summary.target,classId:id(92)}}}}).review(),'unavailable');
  assert.equal(await fixture({body:{[preview]:{...summary,counts:{...summary.counts,total:2}}}}).review(),'unavailable');
});

test('blocking target and other-promotion exceptions are distinct from no pending promotions',async()=>{
  const settled={...summary.counts,readyNewPlacement:0,alreadyPromoted:1};
  const overrides:[
    Partial<typeof summary>, 'exceptions'|'target-not-next'|'no-pending'
  ][]=[
    [{counts:{...settled,alreadyPromoted:0,otherPromotion:1}},'exceptions'],
    [{counts:{...settled,alreadyPromoted:0,targetClassConflict:1}},'exceptions'],
    [{targetIsNextYear:false,counts:{...settled,alreadyPromoted:0,targetNotNextYear:1}},'target-not-next'],
    [{counts:settled},'no-pending'],
    [{counts:{...settled,total:0,alreadyPromoted:0}},'no-pending'],
  ];
  for(const [override,expect] of overrides)
    assert.equal(await fixture({body:{[preview]:{...summary,...override}}}).review(),expect);
});

test('the known learner check passes the displayed school day and does not reread the whole cohort separately',async()=>{
  const f=fixture();
  assert.deepEqual(await f.diagnose(),{kind:'shown',reason:'TARGET_CLASS_CONFLICT'});
  assert.deepEqual(f.paths(),[memberApi,cap,diagnosticPath]);
  assert.deepEqual(f.calls.at(-1),{path:diagnosticPath,query:{targetYearId,targetClassId,
    expectedSnapshot:summary.snapshot,expectedSchoolDay:summary.schoolToday}});
  const stale=fixture({statuses:{[diagnosticPath]:409}});
  const result=await stale.diagnose('2026-11-27');
  assert.equal(result.kind,'stale');
  assert.equal(result.reason,undefined);
  assert.match(result.message??'',/school date changed/);
  assert.deepEqual(stale.paths(),[memberApi,cap,diagnosticPath]);
  const malformed=fixture();
  assert.equal((await malformed.diagnose('not-a-date')).kind,'invalid');
  assert.deepEqual(malformed.paths(),[]);
});


test('an incomplete rollover capability stops the exact page and both deliberate actions before dependent reads',async()=>{
  for(const wire of incompleteReplies({enabled:true})){
    const page=fixture({wire:{[cap]:wire}});
    await assert.rejects(page.render(),statusError(502));
    assert.deepEqual(page.paths(),[memberApi,cap]);
    const diagnostic=fixture({wire:{[cap]:wire}});
    const result=await diagnostic.diagnose();
    assert.equal(result.kind,'invalid');
    assert.equal(result.reason,undefined);
    assert.deepEqual(diagnostic.paths(),[memberApi,cap]);
    const review=fixture({wire:{[cap]:wire}});
    assert.equal(await review.review(),'unavailable');
    assert.deepEqual(review.paths(),[memberApi,cap]);
  }
});

test('incomplete cohorts keep the exact manual retry without exposing counts or either composer',async()=>{
  for(const wire of incompleteReplies(summary)){
    let attempts=0;
    const f=fixture({wire:{[preview]:()=>++attempts===1?wire():Response.json(summary)}});
    const html=await f.render();
    assert.match(html,/Preview temporarily unavailable/);
    assert.match(html,/Submit the same exact class IDs again to retry/);
    const form=html.match(/<form\b[^>]*aria-label="Preview known exact class IDs"[^>]*>(.*?)<\/form>/s)?.[1];
    assert.ok(form);
    for(const key of Object.keys(choice) as (keyof typeof choice)[])
      assert.match(form,new RegExp('<input(?=[^>]*name="'+key+'")(?=[^>]*value="'+choice[key]+'")[^>]*/?>'));
    assert.doesNotMatch(html,/Exact class preview|Source cohort size|Source from exact preview|Review this cohort snapshot|Exact learner diagnostic control|exceeds 1,000/);
    assert.equal(attempts,1);
    assert.deepEqual(f.paths(),[memberApi,cap,years,sourceClasses,targetClasses,preview]);
    assert.deepEqual(f.calls.at(-1),exactRequest);
    f.calls.length=0;
    assert.match(await f.render(choice),/Source cohort size/);
    assert.equal(attempts,2);
    assert.deepEqual(f.paths(),[memberApi,cap,years,sourceClasses,targetClasses,preview]);
    assert.deepEqual(f.calls.at(-1),exactRequest);
  }
});

test('an incomplete deliberate cohort recheck or exact learner reason never renders an affirmative observation',async()=>{
  const reason={reason:'ALREADY_PROMOTED',canUseManualPromotion:true,snapshot:summary.snapshot};
  for(const wire of incompleteReplies(summary)){
    const f=fixture({wire:{[preview]:wire}});
    assert.equal(await f.review({prior:'individual-review'}),'unavailable');
    assert.deepEqual(f.paths(),[memberApi,cap,preview]);
    assert.deepEqual(f.calls.at(-1),exactRequest);
  }
  for(const wire of incompleteReplies(reason)){
    const f=fixture({wire:{[diagnosticPath]:wire}});
    const result=await f.diagnose();
    assert.equal(result.kind,'invalid');
    assert.equal(result.reason,undefined);
    assert.match(result.message??'',/could not be checked/);
    assert.deepEqual(f.paths(),[memberApi,cap,diagnosticPath]);
    assert.deepEqual(f.calls.at(-1),{path:diagnosticPath,query:{targetYearId,targetClassId,
      expectedSnapshot:summary.snapshot,expectedSchoolDay:summary.schoolToday}});
  }
});

function incompleteReplies(payload:unknown){
  return [
    ()=>Response.json(payload,{status:206}),
    ()=>Response.json(payload,{headers:{'Content-Range':'bytes 0-15/256'}}),
    ()=>Response.json(payload,{status:202}),
    ()=>new Response(JSON.stringify(payload),{headers:{'Content-Type':'text/plain'}}),
    ()=>new Response(new ReadableStream({start(controller){
      controller.error(new TypeError('Private synthetic partial stream'));
    }}),{headers:{'Content-Type':'application/json'}}),
  ];
}
