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
import {admissionStageAnchor} from '../lib/admission-contracts.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'52966702-0fbd-4b86-a534-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-school',displayName:'Synthetic school'};
const origin='http://127.0.0.1:8080',token='synthetic-session';
const createdAt='2026-11-20T12:00:00Z',pipelineA={id:id(11),label:'Synthetic transfer',createdAt},
  pipelineB={id:id(12),label:'Synthetic first intake',createdAt};
const row=(n:number,pipelineId:string,stageKey:string)=>({id:id(n),reference:'REF-'+n,pipelineId,stageKey,
  stageLabel:'Review',applicantName:'Synthetic applicant '+n,outcome:'OPEN',revision:0});
const first=row(21,pipelineA.id,'transfer-review'),second=row(200,pipelineB.id,'intake-review'),unlisted=row(23,id(13),'unknown-review');
const stages=(current:string)=>[
  {key:current,label:'Review',entryPoint:true,outcome:'OPEN'},
  {key:'approved',label:'Approved',entryPoint:false,outcome:'ADMITTED'},
];
const summaryApi='/api/v1/schools/'+school.id+'/admission-pipelines';
const caseApi='/api/v1/schools/'+school.id+'/admission-cases',member='/api/v1/me/schools';
const root='/workspace/'+school.id+'/admissions',stagePath=(pipeline:string,stage:string)=>root+'/pipelines/'+pipeline+'#admission-stage-'+stage;
const queuePage='app/workspace/[schoolId]/admissions/page.tsx',
  casePage='app/workspace/[schoolId]/admissions/[caseId]/page.tsx',
  pipelinePage='app/workspace/[schoolId]/admissions/pipelines/[pipelineId]/page.tsx';
type Query=Record<string,string|string[]>;
const firstBatch=Array.from({length:24},(_,index)=>row(100+index,pipelineB.id,second.stageKey));
const priorCursor=firstBatch.at(-1)!.id;
const missing=new Error('Synthetic not found');
const placementKey=new Uint8Array(32).fill(14);

type HistoryEvent={revision:number;previousStage:string|null;nextStage:string;occurredAt:string};
function fixture({permissions=['admissions.read'],caseError=0,wrongPipeline=false,stageUnlisted=false,approved=false,enrollmentResult=404,showEnrollmentForm=false,paged=false,historyRows,allowMove=false,answersResult=404}:{
  permissions?:string[];caseError?:number;wrongPipeline?:boolean;stageUnlisted?:boolean;
  approved?:boolean;enrollmentResult?:number|object;showEnrollmentForm?:boolean;paged?:boolean;
  historyRows?:HistoryEvent[];allowMove?:boolean;answersResult?:number|object|Error;
}={}){
  let currentEnrollment = enrollmentResult, currentAnswers = answersResult;
  let queueResponse: Response | undefined;
  let currentPipelineResponse: Response | Error | undefined;
  let currentHistoryFailure: number | Error | Response | undefined;
  let currentCase=approved?{...second,stageKey:'approved',stageLabel:'Approved',outcome:'ADMITTED',revision:paged?24:2}
    :paged?{...second,revision:24}:second;
  const calls:{path:string;query:Record<string,string>}[]=[];
  const cache=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname;
    calls.push({path,query:Object.fromEntries(url.searchParams)});
    if(path===member)return Response.json([{...school,permissions}]);
    if(path===summaryApi)return Response.json([pipelineB,pipelineA]);
    if(path===caseApi)return queueResponse??Response.json(paged
      ? url.searchParams.get('after')===priorCursor ? [second] : [...firstBatch,second]
      : [first,unlisted,second]);
    if(path===caseApi+'/'+second.id)return caseError?new Response(null,{status:caseError}):
      Response.json(currentCase);
    if(path===caseApi+'/'+second.id+'/enrollment'){
      if(currentEnrollment instanceof Error) throw currentEnrollment;
      if(currentEnrollment instanceof Response) return currentEnrollment;
      return typeof currentEnrollment==='number'?new Response(null,{status:currentEnrollment}):Response.json(currentEnrollment);
    }
    if(path===caseApi+'/'+second.id+'/form-answers'){
      if(currentAnswers instanceof Error)throw currentAnswers;
      if(currentAnswers instanceof Response)return currentAnswers;
      return typeof currentAnswers==='number'?new Response('Private synthetic answer failure',{status:currentAnswers}):Response.json(currentAnswers);
    }
    if(path===caseApi+'/'+second.id+'/history') {
      if(currentHistoryFailure instanceof Response)return currentHistoryFailure;
      if(currentHistoryFailure instanceof Error)throw currentHistoryFailure;
      if(currentHistoryFailure!==undefined)return new Response('Private synthetic history failure',{status:currentHistoryFailure});
      const events=historyRows??(paged
        ?Array.from({length:25},(_,revision)=>approved&&revision===24
          ?{revision,previousStage:second.stageKey,nextStage:'approved',occurredAt:createdAt}
          :{revision,previousStage:null,nextStage:second.stageKey,occurredAt:createdAt})
        :[{revision:currentCase.revision,previousStage:currentCase.revision ? second.stageKey : null,
          nextStage:currentCase.stageKey,occurredAt:createdAt}]);
      return Response.json(events.filter(event=>event.revision>Number(url.searchParams.get('after'))));
    }
    const workflow=path===summaryApi+'/'+pipelineA.id?pipelineA:path===summaryApi+'/'+pipelineB.id?pipelineB:null;
    assert.ok(workflow,path);
    if (workflow===pipelineB&&currentPipelineResponse) {
      if (currentPipelineResponse instanceof Error) throw currentPipelineResponse;
      return currentPipelineResponse;
    }
    const key=stageUnlisted?'different-stage':workflow===pipelineA?first.stageKey:second.stageKey;
    return Response.json({...workflow,id:wrongPipeline?pipelineA.id:workflow.id,stages:stages(key),
      transitions:[{fromStage:key,toStage:'approved'}]});
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    cache.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw missing;},redirect:()=>{throw missing;}};
      if(name==='next/link')return ({children,prefetch,...props}:{children?:ReactNode;prefetch?:boolean;href:string})=>
        createElement('a',{...props,'data-prefetch':prefetch===false?'off':undefined},children);
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,key:()=>placementKey};
      if(path===resolve(web,'app/workspace/[schoolId]/admissions/reviewed-intake-form'))return {
        ReviewedStaffIntakeForm:()=>assert.fail('Reviewer must not see reviewed intake'),
      };
      if(path===resolve(web,'app/workspace/[schoolId]/admissions/forms'))return {
        AdmissionIntakeForm:()=>assert.fail('Reviewer must not see intake'),
        AdmissionUpdateForm:({operation,stages}:{operation:string;stages?:{key:string;outcome:string}[]})=>{
          if(allowMove&&operation==='move')return createElement('span',{'data-stage-keys':stages?.map(stage=>stage.key).join(',')},'Synthetic move form');
          assert.ok(showEnrollmentForm&&operation==='enroll','Reviewer must not see mutations');
          return createElement('span',null,'Synthetic enrollment form');
        },
      };
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const page=async(file:string,params:Record<string,string>,query:Query={})=>{
    const entry=load(resolve(web,file)) as {default:(request:{
      params:Promise<Record<string,string>>;searchParams:Promise<Query>;
    })=>Promise<ReactNode>};
    return renderToStaticMarkup(await entry.default({params:Promise.resolve({schoolId:school.id,...params}),searchParams:Promise.resolve(query)}));
  };
  return {calls,setQueueResponse:(response?:Response)=>{queueResponse=response;},setCase:(record:typeof second)=>{currentCase=record;},
    setPipelineResponse:(result?:Response|Error)=>{currentPipelineResponse=result;},
    setEnrollmentResult:(result:number|object)=>{currentEnrollment=result;},
    setAnswers:(result:number|object)=>{currentAnswers=result;},
    setHistoryFailure:(result?:number|Error|Response)=>{currentHistoryFailure=result;},
    async openPlacement(selection:unknown,actor=token){
      const placement=load(resolve(web,'lib/academic-placement-entry.ts')) as typeof import('../lib/academic-placement-entry.ts');
      return placement.openAcademicPlacement(placementKey,selection,actor,school.id);
    },paths:()=>calls.map(({path})=>path),queue:(query?:Query)=>page(queuePage,{},query),
    detail:(query?:Query)=>page(casePage,{caseId:second.id},query),pipeline:(pipelineId:string,query?:Query)=>page(pipelinePage,{pipelineId},query)};
}

test('admissions queue disambiguates identical stages with exact authorized pipeline links on the same page',async()=>{
  const f=fixture(),after=id(20),html=await f.queue({after});
  assert.match(html,/<th scope="col">Pipeline<\/th>/);
  for(const [item,workflow] of [[first,pipelineA],[second,pipelineB]] as const){
    const rowHtml=html.match(new RegExp('<tr>(?:(?!<\\/tr>).)*>'+item.reference+'<(?:(?!<\\/tr>).)*<\\/tr>'))?.[0];
    assert.ok(rowHtml,html);
    assert.ok(rowHtml.includes('href="'+stagePath(workflow.id,item.stageKey).replace('#','?caseListAfter='+after+'#')+'"'),rowHtml);
    assert.ok(rowHtml.includes('aria-label="'+workflow.label+' pipeline, stage: Review"'),rowHtml);
    assert.ok(rowHtml.includes('data-prefetch="off"'),rowHtml);
  }
  assert.doesNotMatch(html,new RegExp('/pipelines/'+unlisted.pipelineId));
  assert.match(html,/<td>Pipeline not listed<\/td>/);
  assert.deepEqual(f.calls,[{path:member,query:{}},{path:summaryApi,query:{}},{path:caseApi,query:{limit:'25',after}}]);
});

test('following a known pipeline points to the matching exact stage in the authorized definition, not another pipeline',async()=>{
  const f=fixture(),html=await f.pipeline(pipelineB.id);
  assert.match(html,/<h1>Synthetic first intake<\/h1>/);
  assert.match(html,/<li id="admission-stage-intake-review" tabindex="-1"><strong>Review<\/strong>/);
  assert.doesNotMatch(html,/admission-stage-transfer-review/);
  assert.deepEqual(f.paths(),[member,summaryApi+'/'+pipelineB.id]);
  assert.throws(()=>admissionStageAnchor('a#fragment'));
  const mismatched=fixture({wrongPipeline:true});
  await assert.rejects(mismatched.pipeline(pipelineB.id),/Unexpected admission pipeline/);
});

test('case detail reuses its already-loaded exact pipeline and falls back to the definition without a guessed stage',async()=>{
  const f=fixture(),html=await f.detail();
  assert.ok(html.includes('href="'+stagePath(pipelineB.id,second.stageKey)+'" data-prefetch="off">Synthetic first intake</a>'));
  assert.deepEqual(f.paths(),[member,caseApi+'/'+second.id,summaryApi+'/'+pipelineB.id,caseApi+'/'+second.id+'/history',caseApi+'/'+second.id+'/form-answers']);
  const unknown=await fixture({stageUnlisted:true}).detail();
  assert.ok(unknown.includes('href="'+root+'/pipelines/'+pipelineB.id+'" data-prefetch="off">Synthetic first intake</a>'));
  assert.doesNotMatch(unknown,/#admission-stage-intake-review/);
});

test('definition-only and denied viewers do not gain access to cases from navigation changes',async()=>{
  const definitions=fixture({permissions:['admissions.configure']});
  const html=await definitions.queue();
  assert.match(html,/Admission pipelines/);
  assert.doesNotMatch(html,/Admission cases|Synthetic applicant/);
  assert.deepEqual(definitions.paths(),[member,summaryApi]);
  await assert.rejects(definitions.detail(),missing);
  const denied=fixture({permissions:['students.read']});
  await assert.rejects(denied.queue(),missing);
  await assert.rejects(denied.pipeline(pipelineB.id),missing);
  await assert.rejects(denied.detail(),missing);
  assert.ok(denied.paths().every(path=>path===member));
  const forbidden=fixture({caseError:403});
  await assert.rejects(forbidden.detail(),missing);
  assert.deepEqual(forbidden.paths(),[member,caseApi+'/'+second.id]);
});

test('a refreshed staff case shows only the exact authorized enrolled student, not a second enrollment form',async()=>{
  const studentId=id(31);
  const enrollmentResult={caseId:second.id,studentId,studentNumber:'ENR.401',enrolledAt:createdAt};
  const permissions=['admissions.read','students.read','admissions.enroll','students.create'];
  const exact=fixture({permissions,approved:true,enrollmentResult});
  const html=await exact.detail();
  assert.match(html,new RegExp('href="/workspace/'+school.id+'/students/'+studentId+'">ENR.401<'));
  assert.doesNotMatch(html,/Synthetic enrollment form/);
  assert.equal(exact.paths().filter(path=>path.endsWith('/enrollment')).length,1);
  const denied=fixture({permissions:permissions.filter(permission=>permission!=='students.read'),approved:true,enrollmentResult});
  const deniedHtml=await denied.detail();
  assert.doesNotMatch(deniedHtml,/ENR.401|Synthetic enrollment form/);
  assert.ok(!denied.paths().some(path=>path.endsWith('/enrollment')));
  const wrong=fixture({permissions,approved:true,enrollmentResult:{...enrollmentResult,caseId:first.id}});
  await assert.rejects(wrong.detail(),/Unexpected enrollment/);
  const prior=fixture({permissions,approved:true,showEnrollmentForm:true});
  assert.match(await prior.detail(),/Synthetic enrollment form/);
});


function renderedLink(html:string,label:string){
  const rendered=Array.from(html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]*)<[/]a>/g));
  const href=rendered.find(match=>match[2]===label)?.[1];
  assert.ok(href,'Missing link '+label);
  const url=new URL(href.replaceAll('&amp;','&'),origin);
  return {path:url.pathname,query:Object.fromEntries(url.searchParams)};
}

test('staff can return from either pipeline link to the exact case queue page without reading cases in the definition',async()=>{
  const f=fixture({paged:true});
  const next=renderedLink(await f.queue(),'Next case page');
  const queue=await f.queue(next.query);
  const destinations=Array.from(queue.matchAll(new RegExp('href="([^"]*/pipelines/'+pipelineB.id+'[^"]*)"', 'g')),
    match=>new URL(match[1],origin));
  assert.equal(destinations.length,2);
  assert.deepEqual(destinations.map(url=>url.hash),['#admission-stage-'+second.stageKey,'']);
  for(const destination of destinations){
    const query=Object.fromEntries(destination.searchParams);
    assert.deepEqual(query,{caseListAfter:priorCursor});
    const before=f.calls.length;
    const definition=await f.pipeline(pipelineB.id,query);
    assert.deepEqual(f.calls.slice(before),[{path:member,query:{}},{path:summaryApi+'/'+pipelineB.id,query:{}}]);
    const back=renderedLink(definition,'Admissions');
    assert.deepEqual(back,next);
    assert.ok(definition.includes('href="'+root+'?after='+priorCursor+'" data-prefetch="off"'));
    const returned=await f.queue(back.query);
    assert.doesNotMatch(returned,/REF-100/);
    assert.deepEqual(renderedLink(returned,second.reference),{path:root+'/'+second.id,query:{caseListAfter:priorCursor}});
  }
});

test('pipeline return hints are ignored for malformed inputs and configuration-only staff',async()=>{
  for(const query of [{},{caseListAfter:[priorCursor,priorCursor]},{caseListAfter:'https://foreign.invalid/a'},
    {caseListAfter:''},{after:priorCursor}] as Query[]){
    const f=fixture({paged:true});
    const html=await f.pipeline(pipelineB.id,query);
    assert.deepEqual(renderedLink(html,'Admissions'),{path:root,query:{}});
    assert.deepEqual(f.paths(),[member,summaryApi+'/'+pipelineB.id]);
  }
  const configure=fixture({permissions:['admissions.configure']});
  const fromConfigQueue=renderedLink(await configure.queue({after:priorCursor}),pipelineB.label);
  assert.deepEqual(fromConfigQueue,{path:root+'/pipelines/'+pipelineB.id,query:{}});
  const config=await configure.pipeline(pipelineB.id,{caseListAfter:priorCursor});
  assert.deepEqual(renderedLink(config,'Admissions'),{path:root,query:{}});
  assert.deepEqual(configure.paths(),[member,summaryApi,member,summaryApi+'/'+pipelineB.id]);
  await assert.rejects(fixture({permissions:['students.read']}).pipeline(pipelineB.id,{caseListAfter:priorCursor}),missing);
});

test('a genuine second queue page survives exact case review and both history directions',async()=>{
  const f=fixture({paged:true});
  const firstPage=await f.queue();
  const next=renderedLink(firstPage,'Next case page');
  assert.deepEqual(next,{path:root,query:{after:priorCursor}});
  const queuePage=await f.queue(next.query);
  assert.doesNotMatch(queuePage,/REF-100/);
  const opened=renderedLink(queuePage,second.reference);
  assert.deepEqual(opened,{path:root+'/'+second.id,query:{caseListAfter:priorCursor}});

  const detail=await f.detail(opened.query);
  const nextHistory=renderedLink(detail,'Next history page');
  assert.deepEqual(nextHistory,{path:opened.path,query:{caseListAfter:priorCursor,revisionAfter:'23'}});
  const later=await f.detail(nextHistory.query);
  assert.deepEqual(renderedLink(later,'First history page'),opened);
  const back=renderedLink(later,'Admissions');
  assert.deepEqual(back,next);
  assert.deepEqual(renderedLink(await f.queue(back.query),second.reference),opened);
  const authorizedReads=f.calls.filter(({path})=>path===caseApi||path.endsWith('/history'));
  assert.deepEqual(authorizedReads,[
    {path:caseApi,query:{limit:'25'}},
    {path:caseApi,query:{limit:'25',after:priorCursor}},
    {path:caseApi+'/'+second.id+'/history',query:{limit:'25',after:'-1'}},
    {path:caseApi+'/'+second.id+'/history',query:{limit:'25',after:'23'}},
    {path:caseApi,query:{limit:'25',after:priorCursor}},
  ]);
});

test('direct and malformed return hints never redirect or control case, history or admission permissions',async()=>{
  for(const query of [{},{caseListAfter:['dev.invalid',priorCursor]},{caseListAfter:'https://foreign.invalid/a'}] as Query[]){
    const f=fixture({paged:true}),html=await f.detail(query);
    assert.deepEqual(renderedLink(html,'Admissions'),{path:root,query:{}});
    assert.deepEqual(renderedLink(html,'Next history page'),{path:root+'/'+second.id,query:{revisionAfter:'23'}});
    assert.deepEqual(f.paths(),[member,caseApi+'/'+second.id,summaryApi+'/'+pipelineB.id,caseApi+'/'+second.id+'/history',caseApi+'/'+second.id+'/form-answers']);
  }
  const forbidden=fixture({caseError:403});
  await assert.rejects(forbidden.detail({caseListAfter:priorCursor}),missing);
  assert.deepEqual(forbidden.paths(),[member,caseApi+'/'+second.id]);
});


test('an approved case stays safely read-only during receipt outages and can recheck the exact case',async()=>{
  const permissions=['admissions.read','students.read','admissions.enroll','students.create'];
  const query={caseListAfter:id(201),revisionAfter:'23'};
  for(const enrollmentResult of [503,new DOMException('Private timeout','TimeoutError')]){
    const f=fixture({permissions,approved:true,enrollmentResult,paged:true,showEnrollmentForm:true});
    const html=await f.detail(query);
    assert.match(html,/<strong>Approved<[/]strong> · Approved/);
    assert.match(html,/Stage history/);
    assert.match(html,/role="status">Enrollment status could not be checked/);
    assert.doesNotMatch(html,/Synthetic enrollment form|to create their student record|not yet enrolled|Enrolled as|Continue to class placement|Private timeout/);
    assert.deepEqual(renderedLink(html,'Admissions'),{path:root,query:{after:query.caseListAfter}});
    const retry=renderedLink(html,'Check enrollment status');
    assert.deepEqual(retry,{path:root+'/'+second.id,query});
    assert.equal(f.calls.filter(({path})=>path===caseApi+'/'+second.id+'/enrollment').length,1);
    f.setEnrollmentResult({caseId:second.id,studentId:id(301),studentNumber:'ENR.901',enrolledAt:createdAt});
    const recovered=await f.detail(retry.query);
    assert.match(recovered,/Enrolled as/);
    assert.match(recovered,/ENR.901/);
    assert.doesNotMatch(recovered,/Check enrollment status|Synthetic enrollment form/);
    assert.equal(f.calls.filter(({path})=>path===caseApi+'/'+second.id+'/enrollment').length,2);
  }
});

test('a complete exact 200 is required to verify enrollment or open its learner and placement links',async()=>{
  const permissions=['admissions.read','students.read','admissions.enroll','students.create','academics.read','academics.manage'];
  const query={caseListAfter:id(201),revisionAfter:'23'};
  const record={caseId:second.id,studentId:id(301),studentNumber:'ENR.901',enrolledAt:createdAt};
  for (const response of [
    Response.json(record,{status:202}),
    Response.json(record,{status:206,headers:{'Content-Range':'bytes 0-20/500'}}),
    Response.json(record,{status:200,headers:{'Content-Range':'bytes 0-20/500'}}),
  ]) {
    // A deliberately parseable exact body must still be refused when not a complete receipt.
    let parsed=false;
    const parse=response.json.bind(response);
    response.json=async()=>{parsed=true;return parse();};
    const f=fixture({permissions,approved:true,enrollmentResult:response,paged:true,showEnrollmentForm:true});
    const html=await f.detail(query);
    assert.equal(parsed,false);
    assert.match(html,/Enrollment status could not be checked/);
    assert.doesNotMatch(html,/ENR\.901|Enrolled as|Synthetic enrollment form|Synthetic move form|not yet enrolled|Continue to class placement/);
    const retry=renderedLink(html,'Check enrollment status');
    assert.deepEqual(retry,{path:root+'/'+second.id,query});
    assert.equal(f.calls.filter(({path})=>path===caseApi+'/'+second.id+'/enrollment').length,1);
    f.setEnrollmentResult(record);
    const verified=await f.detail(retry.query);
    assert.match(verified,/ENR\.901/);
    assert.match(verified,/Continue to class placement/);
    assert.doesNotMatch(verified,/Check enrollment status|Synthetic enrollment form/);
    assert.equal(f.calls.filter(({path})=>path===caseApi+'/'+second.id+'/enrollment').length,2);
  }
});

test('authorization and unrelated malformed results keep their existing fail-closed behavior',async()=>{
  const permissions=['admissions.read','students.read','admissions.enroll','students.create'];
  for(const code of [401,403]){
    const denied=fixture({permissions,approved:true,enrollmentResult:code});
    await assert.rejects(denied.detail(),missing);
  }
  const generic=new TypeError('Unknown fetch exception');
  await assert.rejects(fixture({permissions,approved:true,enrollmentResult:generic}).detail(),generic);
  await assert.rejects(fixture({permissions,approved:true,enrollmentResult:{caseId:second.id,studentId:'wrong'}}).detail(),{name:'ZodError'});
  const absent=await fixture({permissions,approved:true,enrollmentResult:404,showEnrollmentForm:true}).detail();
  assert.match(absent,/Synthetic enrollment form/);
  assert.doesNotMatch(absent,/Check enrollment status/);
});

test('authorized registrar view records enrollment timing only from the exact enrolled receipt',async()=>{
  const enrolledAt='2026-11-28T00:15:09+05:30';
  const enrollmentResult={caseId:second.id,studentId:id(301),studentNumber:'ENR.901',enrolledAt};
  const permissions=['admissions.read','students.read'];
  const visible=fixture({permissions,approved:true,enrollmentResult});
  const html=await visible.detail();
  assert.ok(html.includes('Enrollment recorded at <time dateTime="'+enrolledAt+'">27 Nov 2026, 6:45:09 pm UTC</time>'));
  assert.match(html,/ENR.901/);
  assert.equal(visible.calls.filter(({path})=>path===caseApi+'/'+second.id+'/enrollment').length,1);
  for(const f of [
    fixture({permissions:['admissions.read'],approved:true,enrollmentResult}),
    fixture({permissions,approved:false,enrollmentResult}),
    fixture({permissions,approved:true,enrollmentResult:404}),
    fixture({permissions,approved:true,enrollmentResult:503}),
  ]){
    assert.doesNotMatch(await f.detail(),/Enrollment recorded at|ENR\.901|2026-11-28/);
  }
});


test('an exact stage move observed during a case read suppresses stale status/actions and keeps both reload cursors',async()=>{
  const query={caseListAfter:priorCursor,revisionAfter:'0'};
  const historyRows=[{revision:1,previousStage:second.stageKey,nextStage:'approved',occurredAt:createdAt}];
  const f=fixture({permissions:['admissions.read','admissions.transition','admissions.decide'],historyRows,allowMove:true});
  const stale=await f.detail(query);
  assert.match(stale,/role="alert">The case and its stage history were read at different revisions/);
  assert.doesNotMatch(stale,/Current stage|Synthetic move form|Synthetic enrollment form|Continue to class placement|Stage history|Application form answers/);
  const retry=renderedLink(stale,'Reload this case');
  assert.deepEqual(retry,{path:root+'/'+second.id,query});
  assert.deepEqual(renderedLink(stale,'Admissions'),{path:root,query:{after:priorCursor}});
  assert.deepEqual(f.paths(),[member,caseApi+'/'+second.id,summaryApi+'/'+pipelineB.id,caseApi+'/'+second.id+'/history',caseApi+'/'+second.id+'/form-answers']);
  f.setCase({...second,stageKey:'approved',stageLabel:'Approved',outcome:'ADMITTED',revision:1});
  const recovered=await f.detail(retry.query);
  assert.match(recovered,/<strong>Approved<[/]strong> · Approved/);
  assert.match(recovered,/Stage history/);
  assert.doesNotMatch(recovered,/Case status could not be verified|Synthetic move form/);
});

test('an incomplete history response hides case evidence and retries the identical permitted page',async()=>{
  const path=caseApi+'/'+second.id+'/history';
  const permissions=['admissions.read','admissions.transition','admissions.decide'];
  for(const [receipt,init] of [
    ['accepted',{status:202}],['partial',{status:206}],['ranged',{headers:{'Content-Range':'items 0-0/2'}}],
  ] as const){
    for(const revisionAfter of [undefined,'23']){
      const query:Query={caseListAfter:priorCursor};
      if(revisionAfter!==undefined)query.revisionAfter=revisionAfter;
      const f=fixture({permissions,allowMove:true,paged:revisionAfter!==undefined});
      f.setHistoryFailure(Response.json([],init));
      const blocked=await f.detail(query);
      assert.match(blocked,/History page temporarily unavailable/,receipt);
      assert.doesNotMatch(blocked,/Current stage|Synthetic move form|Synthetic enrollment form|Stage history|Open case document status|guardian access|issued invoices|Application form answers/);
      for(const value of [second.applicantName,second.reference])assert.ok(!blocked.includes(value));
      const retry=renderedLink(blocked,'Retry this history page');
      assert.deepEqual(retry,{path:root+'/'+second.id,query});
      assert.deepEqual(renderedLink(blocked,'Admissions'),{path:root,query:{after:priorCursor}});
      const requested={path,query:{limit:'25',after:revisionAfter??'-1'}};
      assert.deepEqual(f.calls.filter(x=>x.path===path),[requested]);
      f.setHistoryFailure();
      const recovered=await f.detail(retry.query);
      assert.match(recovered,/Current stage/);
      assert.match(recovered,/Stage history/);
      assert.match(recovered,/Synthetic move form/);
      assert.doesNotMatch(recovered,/History page temporarily unavailable/);
      assert.deepEqual(f.calls.filter(x=>x.path===path),[requested,requested]);
    }
  }
});

test('a complete short history page that misses the current event cannot unlock the selected case',async()=>{
  const permissions=['admissions.read','admissions.transition','admissions.decide'];
  const query={caseListAfter:priorCursor,revisionAfter:'22',documentAfter:id(302)};
  const previous={revision:23,previousStage:second.stageKey,nextStage:second.stageKey,occurredAt:createdAt};
  for(const events of [[],[previous]]){
    const f=fixture({permissions,allowMove:true,paged:true});
    f.setHistoryFailure(Response.json(events));
    const blocked=await f.detail(query);
    assert.match(blocked,/Current case snapshot: <strong>Review<[/]strong> · In progress/);
    assert.match(blocked,/history page did not confirm this case’s recorded stage revision/);
    assert.doesNotMatch(blocked,/Synthetic move form|Synthetic enrollment form|Continue to class placement|guardian access|issued invoices|Stage history|Application form answers/);
    const retry=renderedLink(blocked,'Reload this case');
    // This reviewer has no separate document grant; do not retain that hint.
    assert.deepEqual(retry,{path:root+'/'+second.id,query:{caseListAfter:priorCursor,revisionAfter:'22'}});
    assert.deepEqual(renderedLink(blocked,'Admissions'),{path:root,query:{after:priorCursor}});
    f.setHistoryFailure();
    const recovered=await f.detail(retry.query);
    assert.match(recovered,/Current stage/);
    assert.match(recovered,/Synthetic move form/);
    const path=caseApi+'/'+second.id+'/history';
    assert.deepEqual(f.calls.filter(read=>read.path===path),[
      {path,query:{limit:'25',after:'22'}},{path,query:{limit:'25',after:'22'}},
    ]);
  }
});

test('initial rev zero requires its event but an older full page and an exclusive current cursor remain valid',async()=>{
  const bad=fixture({allowMove:true,permissions:['admissions.read','admissions.transition']});
  bad.setHistoryFailure(Response.json([]));
  assert.match(await bad.detail(),/history page did not confirm this case’s recorded stage revision/);
  bad.setHistoryFailure();
  assert.match(await bad.detail(),/Current stage/);

  const paged=fixture({paged:true});
  paged.setCase({...second,revision:25});
  assert.match(await paged.detail(),/Next history page/);
  const past=await paged.detail({revisionAfter:'25'});
  assert.match(past,/Current stage/);
  assert.match(past,/There are no events on this page/);
});

test('already authorized enrollment does not start a downstream handoff from missing terminal stage evidence',async()=>{
  const permissions=['admissions.read','admissions.enroll','students.read','students.create','academics.read','academics.manage'];
  const enrollmentResult={caseId:second.id,studentId:id(340),studentNumber:'EXACT-ENROLLED',enrolledAt:createdAt};
  const f=fixture({permissions,approved:true,enrollmentResult});
  f.setHistoryFailure(Response.json([], {status:200}));
  const blocked=await f.detail({caseListAfter:priorCursor,revisionAfter:'0'});
  assert.match(blocked,/Current case snapshot: <strong>Approved<[/]strong> · Approved/);
  assert.match(blocked,/history page did not confirm this case’s recorded stage revision/);
  assert.doesNotMatch(blocked,/EXACT-ENROLLED|Enrollment recorded|Continue to class placement|Synthetic enrollment form|issued invoices|guardian access/);
  f.setHistoryFailure();
  const recovered=await f.detail({caseListAfter:priorCursor,revisionAfter:'0'});
  assert.match(recovered,/EXACT-ENROLLED|Continue to class placement/);
  assert.match(recovered,/Continue to class placement/);
  assert.doesNotMatch(recovered,/Synthetic enrollment form/);
});

test('definitive denial of a selected history page is not turned into a neutral retry',async()=>{
  const f=fixture({paged:true});
  f.setHistoryFailure(403);
  await assert.rejects(f.detail({caseListAfter:priorCursor,revisionAfter:'23'}),(error:unknown)=>error===missing);
});

test('a newer lookahead event invalidates an earlier case snapshot without rendering that event',async()=>{
  const historyRows=Array.from({length:25},(_,revision)=>({revision,previousStage:revision?second.stageKey:null,
    nextStage:revision===24?'approved':second.stageKey,occurredAt:createdAt}));
  const f=fixture({historyRows,paged:true});
  f.setCase({...second,revision:23});
  const html=await f.detail({caseListAfter:priorCursor});
  assert.match(html,/Case status could not be verified/);
  assert.doesNotMatch(html,/Current stage|Next history page|Approved/);
  assert.deepEqual(renderedLink(html,'Reload this case'),{path:root+'/'+second.id,query:{caseListAfter:priorCursor}});
});


test('a transient answers outage cannot hide the already verified exact enrolled learner or placement handoff',async()=>{
  const permissions=['admissions.read','students.read','admissions.enroll','students.create','academics.read','academics.manage'];
  const studentId=id(301);
  const enrollmentResult={caseId:second.id,studentId,studentNumber:'ENR.901',enrolledAt:createdAt};
  const query={caseListAfter:priorCursor,revisionAfter:'23'};
  const item=caseApi+'/'+second.id;
  const expectedPaths=[member,item,summaryApi+'/'+pipelineB.id,item+'/history',item+'/enrollment',item+'/form-answers'];
  for(const answersResult of [503,new DOMException('Private synthetic answer timeout','TimeoutError')]){
    const f=fixture({permissions,approved:true,enrollmentResult,paged:true,answersResult});
    const page=await f.detail(query);
    assert.match(page,/role="status">Application form answers could not be checked/);
    assert.doesNotMatch(page,/No public form submission|No multiple-choice answers|Private synthetic answer|Synthetic enrollment form|Synthetic move form/);
    const learner=renderedLink(page,'ENR.901');
    assert.equal(learner.path,'/workspace/'+school.id+'/students/'+studentId);
    const placement=renderedLink(page,'Continue to class placement');
    assert.equal(placement.path,'/workspace/'+school.id+'/academics');
    assert.equal(placement.query.placement,learner.query.placement);
    assert.deepEqual(await f.openPlacement(placement.query.placement),{
      student:studentId,target:undefined,admissionReturn:{caseId:second.id,caseListAfter:priorCursor,revisionAfter:23},
    });
    assert.equal(await f.openPlacement(placement.query.placement,'wrong synthetic session'),null);
    const retry=renderedLink(page,'Reload application form answers');
    assert.deepEqual(retry,{path:root+'/'+second.id,query});
    assert.deepEqual(f.paths(),expectedPaths);
    f.setAnswers([{label:'Preferred path',selected:'Synthetic route A'}]);
    const refreshed=await f.detail(retry.query);
    assert.match(refreshed,/Preferred path|Synthetic route A/);
    assert.doesNotMatch(refreshed,/Application form answers could not be checked|Synthetic enrollment form/);
    assert.deepEqual(f.paths(),[...expectedPaths,...expectedPaths]);
  }
});

test('simultaneously unavailable enrollment and answers retain only the exact read-only enrollment retry',async()=>{
  const permissions=['admissions.read','students.read','admissions.enroll','students.create','academics.read','academics.manage'];
  const item=caseApi+'/'+second.id;
  const query={caseListAfter:priorCursor,revisionAfter:'23'};
  const enrollmentResult={caseId:second.id,studentId:id(301),studentNumber:'ENR.901',enrolledAt:createdAt};
  const paths=[member,item,summaryApi+'/'+pipelineB.id,item+'/history',item+'/enrollment',item+'/form-answers'];
  for(const unknown of [503,new DOMException('Private synthetic enrollment deadline','TimeoutError'),Response.json(enrollmentResult,{status:202})]){
    const f=fixture({permissions,approved:true,enrollmentResult:unknown,paged:true,showEnrollmentForm:true,answersResult:503});
    const pending=await f.detail(query);
    assert.match(pending,/Enrollment status could not be checked/);
    assert.match(pending,/Application form answers could not be checked/);
    assert.doesNotMatch(pending,/Private synthetic|ENR\.901|Enrolled as|Enrollment recorded at|Continue to class placement|not yet enrolled|Synthetic enrollment form|Synthetic move form|The recorded enrollment is verified|No public form submission|Reload application form answers/);
    const retry=renderedLink(pending,'Check enrollment status');
    assert.deepEqual(retry,{path:root+'/'+second.id,query});
    assert.deepEqual(f.paths(),paths);
    f.setEnrollmentResult(enrollmentResult);
    const recovered=await f.detail(retry.query);
    assert.match(recovered,/Enrolled as/);
    assert.match(recovered,/ENR\.901/);
    assert.doesNotMatch(recovered,/Check enrollment status|Synthetic enrollment form/);
    assert.deepEqual(f.paths(),[...paths,...paths]);
  }
  for(const [enrollment,answers] of [[403,503],[503,403]]){
    await assert.rejects(fixture({permissions,approved:true,enrollmentResult:enrollment,answersResult:answers}).detail(),missing);
  }
});

test('answer read degradation is not authority to show an unverified case or learner',async()=>{
  const permissions=['admissions.read','students.read','admissions.enroll','students.create'];
  const enrollmentResult={caseId:second.id,studentId:id(301),studentNumber:'ENR.901',enrolledAt:createdAt};
  for(const unavailable of [
    fixture({permissions,approved:true,enrollmentResult:404,answersResult:503}),
    fixture({permissions:['admissions.read'],approved:true,enrollmentResult,answersResult:503}),
    fixture({permissions,approved:false,enrollmentResult,answersResult:503}),
  ])await assert.rejects(unavailable.detail(),/Eduverse API request failed/);
  for(const answersResult of [401,403]){
    await assert.rejects(fixture({permissions,approved:true,enrollmentResult,answersResult}).detail(),missing);
  }
  await assert.rejects(fixture({permissions,approved:true,enrollmentResult,answersResult:[{label:'Invalid'}]}).detail(),{name:'ZodError'});
  const uncertain=fixture({permissions,approved:true,enrollmentResult,answersResult:503,
    historyRows:[{revision:3,previousStage:'approved',nextStage:'approved',occurredAt:createdAt}]});
  const changed=await uncertain.detail();
  assert.match(changed,/Case status could not be verified/);
  assert.doesNotMatch(changed,/ENR\.901|Continue to class placement|Application form answers could not be checked/);
});

for (const mode of ['HTTP 206','ranged 200','HTTP 503'] as const)
  test('an incomplete decision pipeline never looks like no configured next stage: '+mode,async()=>{
    const availableStages=[...stages(second.stageKey),{key:'verify',label:'Verify',entryPoint:false,outcome:'OPEN'}];
    const otherEdge={fromStage:'verify',toStage:'approved'};
    const incomplete={...pipelineB,stages:availableStages,transitions:[otherEdge]};
    const healthy={...incomplete,transitions:[{fromStage:second.stageKey,toStage:'verify'},{fromStage:second.stageKey,toStage:'approved'},otherEdge]};
    const item=caseApi+'/'+second.id, exactPipeline=summaryApi+'/'+pipelineB.id;
    const authorizedPaths=[member,item,exactPipeline,item+'/history',item+'/form-answers'];
    const page={caseListAfter:priorCursor,revisionAfter:'23'};
    const f=fixture({paged:true,allowMove:true,permissions:['admissions.read','admissions.transition','admissions.decide']});
    f.setPipelineResponse(mode==='HTTP 206'?Response.json(incomplete,{status:206})
      :mode==='ranged 200'?Response.json(incomplete,{headers:{'Content-Range':'items 0-0/3'}})
        :new Response('Private synthetic pipeline failure',{status:503}));
    const unavailable=await f.detail(page);
    assert.match(unavailable,/Could not verify this admission pipeline/);
    assert.doesNotMatch(unavailable,/No next stage is configured|Synthetic applicant|Private synthetic pipeline failure|Current stage|Synthetic move form|Synthetic enrollment form|Continue to class placement|guardian access|Open case document status|Stage history|Application form answers/);
    const retry=renderedLink(unavailable,'Check this case’s pipeline again');
    assert.deepEqual(retry,{path:root+'/'+second.id,query:page});
    assert.deepEqual(renderedLink(unavailable,'Admissions'),{path:root,query:{after:priorCursor}});
    assert.deepEqual(f.paths(),authorizedPaths);
    f.setPipelineResponse(Response.json(healthy,{headers:{'Content-Type':'Application/JSON; charset=utf-8'}}));
    const recovered=await f.detail(retry.query);
    assert.match(recovered,/data-stage-keys="approved,verify">Synthetic move form/);
    assert.doesNotMatch(recovered,/Could not verify this admission pipeline|No next stage is configured/);
    assert.deepEqual(f.paths(),[...authorizedPaths,...authorizedPaths]);
    assert.deepEqual(f.calls.filter(call=>call.path===item+'/history').map(call=>call.query.after),['23','23']);
  });

test('exact decision pipeline recovery preserves permission denial, unexpected failures and a verified terminal case',async()=>{
  for(const status of [401,403,404,500]){
    const f=fixture({allowMove:true,permissions:['admissions.read','admissions.transition','admissions.decide']});
    f.setPipelineResponse(new Response(null,{status}));
    await assert.rejects(f.detail(),status===500?{status}:missing);
  }
  const wrong=fixture({wrongPipeline:true});
  await assert.rejects(wrong.detail(),/Unexpected admission pipeline/);

  const terminal=fixture({approved:true,permissions:['admissions.read','admissions.transition','admissions.decide']});
  const recorded=await terminal.detail();
  assert.match(recorded,/<h2 id="case-stage">Current stage<\/h2><p><strong>Approved<\/strong>/);
  assert.doesNotMatch(recorded,/Could not verify this admission pipeline|Synthetic move form|Check this case’s pipeline again/);
});

test('a later history page outage preserves only the verified exact case and queue navigation',async()=>{
  const item=caseApi+'/'+second.id;
  for(const failure of [502,503,504,new DOMException('Private synthetic history timeout','TimeoutError')]){
    const f=fixture({paged:true,allowMove:true,permissions:['admissions.read','admissions.transition','admissions.decide']});
    const queue=renderedLink(await f.queue(),'Next case page');
    const opened=renderedLink(await f.queue(queue.query),second.reference);
    const current=await f.detail(opened.query);
    assert.match(current,/Synthetic move form/);
    const next=renderedLink(current,'Next history page');
    assert.deepEqual(next,{path:root+'/'+second.id,query:{caseListAfter:priorCursor,revisionAfter:'23'}});
    f.setHistoryFailure(failure);
    const start=f.calls.length;
    const unavailable=await f.detail(next.query);
    assert.match(unavailable,/<h1>Admission case<\/h1>/);
    assert.match(unavailable,/role="alert">The selected page of stage history could not be checked/);
    assert.doesNotMatch(unavailable,/Private synthetic history|Synthetic applicant|Current stage|Synthetic move form|Continue to class placement|Application form answers|<h2[^>]*>Stage history|No events|Next history page/);
    assert.deepEqual(renderedLink(unavailable,'Admissions'),queue);
    assert.deepEqual(renderedLink(unavailable,'Retry this history page'),next);
    assert.deepEqual(f.paths().slice(start),[member,item,summaryApi+'/'+pipelineB.id,item+'/history',item+'/form-answers']);
    assert.deepEqual(f.calls.slice(start).find(({path})=>path===item+'/history')?.query,{limit:'25',after:'23'});
    f.setHistoryFailure();
    const recovered=await f.detail(renderedLink(unavailable,'Retry this history page').query);
    assert.match(recovered,/Stage history/);
    assert.deepEqual(renderedLink(recovered,'First history page'),opened);
    assert.doesNotMatch(recovered,/could not be checked/);
  }
});

test('history recovery does not override first-page failures, bad inputs, or newly denied authorization',async()=>{
  const item=caseApi+'/'+second.id;
  const query={caseListAfter:priorCursor,revisionAfter:'23'};
  for(const failure of [401,403,404]){
    const f=fixture({paged:true});
    f.setHistoryFailure(failure);
    await assert.rejects(f.detail(query),missing);
    assert.deepEqual(f.paths(),[member,item,summaryApi+'/'+pipelineB.id,item+'/history',item+'/form-answers']);
  }
  const nonrecoverable: Query[] = [{}, {revisionAfter:'24'}, {revisionAfter:'500'}];
  for(const alternate of nonrecoverable){
    const f=fixture({paged:true});
    f.setHistoryFailure(503);
    await assert.rejects(f.detail(alternate),{status:503});
  }
  const denied=fixture({paged:true,caseError:404});
  denied.setHistoryFailure(503);
  await assert.rejects(denied.detail(query),missing);
  assert.deepEqual(denied.paths(),[member,item]);
  const unexpected=fixture({paged:true});
  unexpected.setHistoryFailure(500);
  await assert.rejects(unexpected.detail(query),{status:500});
  const invalid=fixture({paged:true});
  invalid.setHistoryFailure(503);
  await assert.rejects(invalid.detail({...query,revisionAfter:['23','23']}),missing);
  assert.deepEqual(invalid.paths(),[]);
});

test('opening the exact pipeline from a later case history page preserves the original queue page',async()=>{
  const f=fixture({paged:true});
  const queue=await f.queue(renderedLink(await f.queue(),'Next case page').query);
  const caseLink=renderedLink(queue,second.reference);
  const firstHistory=await f.detail(caseLink.query);
  const laterLink=renderedLink(firstHistory,'Next history page');
  assert.deepEqual(laterLink.query,{caseListAfter:priorCursor,revisionAfter:'23'});
  const later=await f.detail(laterLink.query);
  const destination=renderedLink(later,pipelineB.label);
  assert.deepEqual(destination,{path:root+'/pipelines/'+pipelineB.id,query:{caseListAfter:priorCursor}});
  assert.ok(later.includes('href="'+stagePath(pipelineB.id,second.stageKey).replace('#','?caseListAfter='+priorCursor+'#')+
    '" data-prefetch="off">'+pipelineB.label+'</a>'));

  const beforeDefinition=f.calls.length;
  const definition=await f.pipeline(pipelineB.id,destination.query);
  assert.deepEqual(f.calls.slice(beforeDefinition),[{path:member,query:{}},{path:summaryApi+'/'+pipelineB.id,query:{}}]);
  const back=renderedLink(definition,'Admissions');
  assert.deepEqual(back,{path:root,query:{after:priorCursor}});
  const returned=await f.queue(back.query);
  assert.equal(renderedLink(returned,second.reference).path,caseLink.path);
  assert.doesNotMatch(returned,/REF-100/);
});

test('the case pipeline does not inherit malformed return hints or expose a stage from unverified history',async()=>{
  const f=fixture({paged:true});
  const invalid=await f.detail({caseListAfter:[priorCursor,priorCursor],revisionAfter:'23'});
  assert.deepEqual(renderedLink(invalid,pipelineB.label),{path:root+'/pipelines/'+pipelineB.id,query:{}});
  f.setHistoryFailure(503);
  const unavailable=await f.detail({caseListAfter:priorCursor,revisionAfter:'23'});
  assert.match(unavailable,/History page temporarily unavailable/);
  assert.doesNotMatch(unavailable,/Synthetic first intake|admission-stage-intake-review|Synthetic applicant/);
  assert.deepEqual(renderedLink(unavailable,'Retry this history page'),{
    path:root+'/'+second.id,query:{caseListAfter:priorCursor,revisionAfter:'23'},
  });
});

test('only complete 200 reads can establish submitted form choices or verified empty answers',async()=>{
  const answers=[{label:'Preferred program',selected:'Day'}];
  const item=caseApi+'/'+second.id;
  const expected=[member,item,summaryApi+'/'+pipelineB.id,item+'/history',item+'/form-answers'];
  for(const response of [
    Response.json([],{status:202}),
    Response.json(answers,{status:206}),
    Response.json(answers,{status:206,headers:{'Content-Range':'bytes 0-54/90'}}),
    Response.json([],{status:200,headers:{'Content-Range':'bytes 0-1/90'}}),
  ]){
    let parsed=false;
    const original=response.json.bind(response);
    response.json=async()=>{parsed=true;return original();};
    const f=fixture({answersResult:response});
    await assert.rejects(f.detail(),/Incomplete application form answers/);
    assert.equal(parsed,false);
    assert.deepEqual(f.paths(),expected);
  }

  const answered=fixture({answersResult:Response.json(answers)});
  assert.match(await answered.detail(),/<dt><strong>Preferred program<\/strong><\/dt><dd>Day<\/dd>/);
  assert.deepEqual(answered.paths(),expected);
  const empty=fixture({answersResult:Response.json([])});
  assert.match(await empty.detail(),/No multiple-choice answers were submitted/);
  assert.deepEqual(empty.paths(),expected);
  const absent=fixture({answersResult:404});
  assert.match(await absent.detail(),/No public form submission is linked to this case/);
  assert.deepEqual(absent.paths(),expected);
});


test('unverified admission queue pages keep the exact retry, never rows, false absence or a cursor loop',async context=>{
  const at=id(23);
  const firstPage=Array.from({length:24},(_,index)=>row(100+index,pipelineB.id,second.stageKey));
  const attempts=[
    ['before cursor',Response.json([row(22,pipelineB.id,second.stageKey)])],
    ['inclusive start',Response.json([row(23,pipelineB.id,second.stageKey)])],
    ['next link would repeat selected page',Response.json([...firstPage.slice(0,23),row(23,pipelineB.id,second.stageKey),second])],
    ['duplicate lookahead',Response.json([...firstPage,firstPage[23]])],
    ['out-of-order lookahead',Response.json([...firstPage,row(50,pipelineB.id,second.stageKey)])],
    ['accepted but not complete',Response.json([],{status:202})],
    ['partial without range metadata',Response.json([second],{status:206})],
    ['partial with range metadata',Response.json([second],{status:206,headers:{'Content-Range':'bytes 0-5/999'}})],
    ['range metadata on 200',Response.json([second],{headers:{'Content-Range':'bytes 0-5/999'}})],
  ] as const;
  for(const [name,response] of attempts){
    await context.test(name,async()=>{
      const f=fixture({paged:true});
      f.setQueueResponse(response);
      const html=await f.queue({after:at});
      assert.match(html,/Admission cases could not be checked on this page/);
      assert.doesNotMatch(html,/Synthetic applicant|No admission cases are listed|Next case page/);
      assert.match(html,/Admission pipelines/);
      const retry=renderedLink(html,'Retry this case page');
      assert.deepEqual(retry,{path:root,query:{after:at}});
      assert.deepEqual(f.calls,[{path:member,query:{}},{path:summaryApi,query:{}},{path:caseApi,query:{limit:'25',after:at}}]);
      f.setQueueResponse(Response.json([second]));
      const checked=await f.queue(retry.query);
      assert.match(checked,/Synthetic applicant 200/);
      const back=renderedLink(checked,second.reference);
      assert.deepEqual(back,{path:root+'/'+second.id,query:{caseListAfter:at}});
      assert.equal(f.calls.length,6);
    });
  }
});

test('confirmed empty docket pages and hard scope denials are distinct',async()=>{
  const empty=fixture();
  empty.setQueueResponse(Response.json([]));
  const html=await empty.queue({after:priorCursor});
  assert.match(html,/No admission cases are listed on this page/);
  assert.doesNotMatch(html,/Retry this case page/);
  assert.deepEqual(renderedLink(html,'First case page'),{path:root,query:{}});
  const deniedQueue=fixture();
  deniedQueue.setQueueResponse(new Response(null,{status:403}));
  await assert.rejects(deniedQueue.queue({after:priorCursor}),missing);
  assert.deepEqual(deniedQueue.paths(),[member,summaryApi,caseApi]);
});
