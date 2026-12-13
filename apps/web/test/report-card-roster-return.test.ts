import assert from 'node:assert/strict';
import { readFileSync, existsSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';

const web = fileURLToPath(new URL('../', import.meta.url));
const external = createRequire(import.meta.url);
type Query = Record<string, string | string[] | undefined>;
const id=(n:number)=>'aa43172d-39c6-46bc-843c-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-school',displayName:'Synthetic school'};
const term=id(25), year=id(2), classroom=id(31), learner=id(50);
const cohort=term+'~'+classroom, cohortAfter=id(23)+'~'+id(30), after=id(47);
const origin='http://127.0.0.1:8080',token='synthetic-report-registrar';
const base='/workspace/'+school.id+'/report-cards';
const draft=base+'/'+year+'/'+term+'/'+learner;
const schoolApi='/api/v1/schools/'+school.id;
const cohortApi=schoolApi+'/report-card-cohorts', termApi=schoolApi+'/academic-years/'+year+'/terms/'+term;
const rosterApi=termApi+'/classes/'+classroom+'/report-card-roster', draftApi=termApi+'/students/'+learner+'/report-card';
const templateApi=schoolApi+'/report-card-templates';
const discovered={cohort,cohortAfter,after};
const fromDiscovery={roster:cohort,rosterCohortAfter:cohortAfter,rosterAfter:after};
const denied=new Error('Synthetic notFound');
const releasedVersion=2,latestVersion=3;
const historicalClass='Synthetic original class';
const sourceGrants=['reports.cards.publish','academics.manage'];
const redirect=new Error('Synthetic requires session');
const templates=Array.from({length:25},(_,i)=>({id:id(i+61),key:'template-'+i,label:'Template '+i,version:1}));
const currentTemplate={...templates[0],sections:[{kind:'TEACHER_REMARKS',heading:'Teacher remarks'}]};
const target={classId:classroom,classLabel:'Grade 5',section:'A',studentName:'Synthetic learner',termLabel:'Term one',
  startsOn:'2026-01-01',endsOn:'2026-12-31'};

const defaultCohort={cursor:cohort,yearId:year,yearLabel:'2026',termId:term,termLabel:'Term one',
  classId:classroom,classLabel:'Grade 5',section:'A'};

function fixture({permissions=['reports.cards.draft'], context=target, contextStatus=200,readContext,reviewStatus=200,reviewRange=false,membership=true,released=false,sourceStatus=200,wrongSnapshot=false,scheduleContext,scheduleStatus=200,session=token,reviewOutcome,cohorts=[defaultCohort],templateChoices=templates,templateTail=[],readTemplate,templateSectionsById={},hasDraft=true}:{
  permissions?:string[];context?:typeof target;contextStatus?:number;readContext?:()=>Response;reviewStatus?:number|Error;reviewRange?:boolean;membership?:boolean;released?:boolean;sourceStatus?:number|Error|Response;wrongSnapshot?:boolean;
  cohorts?:typeof defaultCohort[]; templateChoices?:typeof templates; templateTail?:typeof templates;
  readTemplate?:(item:(typeof templates)[number])=>Response|Error|undefined; templateSectionsById?:Record<string,typeof currentTemplate.sections>; hasDraft?:boolean; session?:string; reviewOutcome?:'conflict'|'unconfirmed'; scheduleContext?:{version:number;reviewRevision:number;releasedVersion?:number}; scheduleStatus?:number|Error;
}={}) {
  const received:Array<{path:string; query:Record<string,string>}>=[];
  const modules=new Map<string,Record<string,unknown>>();
  let sourceReply=sourceStatus, scheduleReply=scheduleStatus;
  let cohortReply:(()=>Response)|undefined, rosterReply:(()=>Response)|undefined;
  const fetchFixture:typeof fetch=async(input, init)=>{
    assert.ok(input instanceof URL);
    assert.equal(input.origin,origin);
    assert.equal(init?.method,'GET');
    assert.equal(init?.cache,'no-store');
    assert.equal(init?.body,undefined);
    assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+session);
    const path=input.pathname, query=Object.fromEntries(input.searchParams);
    received.push({path,query});
    if(path==='/api/v1/me/schools')return Response.json(membership?[{...school,permissions}]:[]);
    if(path===cohortApi)return cohortReply?.()??Response.json(cohorts);
    if(path===rosterApi)return rosterReply?.()??Response.json([{studentId:learner,studentName:target.studentName}]);
    if(path===draftApi+'/context')return readContext?.()??(contextStatus===200?Response.json(context):new Response('Private error',{status:contextStatus}));
    const version=query.version&&!wrongSnapshot?Number(query.version):scheduleContext?.version??latestVersion;
    const current={id:id(58),templateId:currentTemplate.id,version,cardRevision:scheduleContext?.version??latestVersion,
      content:{...target,...(version===releasedVersion?{classLabel:historicalClass}:{}),
        templateLabel:currentTemplate.label,sections:currentTemplate.sections,exams:[],attendance:[]}};
    if(path===draftApi+'/source-review'){
      if(sourceReply instanceof Error)throw sourceReply;
      if(sourceReply instanceof Response)return sourceReply;
      return sourceReply===200
        ? Response.json({version:releasedVersion,examSources:'NOT_INCLUDED',attendanceSources:query.compareAttendance?'CAPTURED_ROWS_MATCH':'NOT_VERSIONED'})
        : new Response('Private source error',{status:sourceReply});
    }
    if(path===draftApi+'/schedule/availability')return scheduleContext?Response.json({enabled:true}):new Response(null,{status:404});
    if(path===draftApi+'/schedule'&&scheduleContext){
      if(scheduleReply instanceof Error)throw scheduleReply;
      if(scheduleReply!==200)return new Response(null,{status:scheduleReply});
      return Response.json({publishAt:'2027-01-01T00:00:00Z',
        scheduleRevision:4,cardVersion:scheduleContext.version,state:'PENDING',processedAt:null});
    }
    if(path===draftApi)return hasDraft?Response.json(current):new Response(null,{status:404});
    if(path===draftApi+'/review'){
      if(reviewStatus instanceof Error)throw reviewStatus;
      return reviewStatus>=200&&reviewStatus<300
        ? Response.json({current,review:scheduleContext?{reviewRevision:scheduleContext.reviewRevision,approvedVersion:scheduleContext.version,
            releasedVersion:scheduleContext.releasedVersion??null}:released?{reviewRevision:2,approvedVersion:releasedVersion,releasedVersion}:
            {reviewRevision:0,approvedVersion:null,releasedVersion:null}},
            {status:reviewStatus,headers:reviewRange?{'Content-Range':'bytes 0-99/1024'}:{}})
        : new Response('Private review error',{status:reviewStatus});
    }
    if(path===templateApi)return Response.json(query.after?templateTail:templateChoices);
    if(path.startsWith(templateApi+'/')){
      const found=templateChoices.find(({id:template})=>path.endsWith('/'+template));
      const reply=found&&readTemplate?.(found);
      if(reply instanceof Error)throw reply;
      return reply??(found?Response.json({...found,sections:templateSectionsById[found.id]??currentTemplate.sections}):new Response(null,{status:404}));
    }
    return assert.fail('Unexpected API path: '+path);
  };
  function load(file:string):Record<string,unknown>{
    const existing=modules.get(file);
    if(existing)return existing;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,
        ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    const from=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw redirect;}};
      if(name==='next/link')return ({children,href,prefetch,'aria-label':ariaLabel}:{children?:ReactNode;href:string;prefetch?:boolean;'aria-label'?:string})=>
        createElement('a',{href,'aria-label':ariaLabel,'data-prefetch':prefetch===false?'off':undefined},children);
      if(name.endsWith('.module.css'))return {};
      if(reviewOutcome&&file.endsWith('/review/form.tsx')){
        if(name==='react')return {
          ...external('react'),
          useActionState:()=>[{kind:reviewOutcome,message:'Safe terminal review result'},()=>assert.fail('No submission during reload'),false],
          useState:(initial?:unknown)=>[initial,()=>assert.fail('No edit during reload')],
          useSyncExternalStore:()=>true,
        };
        if(name==='./actions')return {saveReportReview:()=>assert.fail('Reload must not save a report')};
      }
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>session,key:()=>new Uint8Array(32).fill(21)};
      if(path.endsWith('/report-cards/[yearId]/[termId]/[studentId]/review/schedule/forms'))return {ReleaseScheduleForms:()=>createElement('p',null,'Synthetic schedule controls')};
      if(path.endsWith('/report-cards/[yearId]/[termId]/[studentId]/review/form')&&!reviewOutcome)
        return {ReportReviewForm:()=>createElement('span',null,'Synthetic review form')};
      if(path.endsWith('/report-cards/[yearId]/[termId]/[studentId]/form'))return {
        ReportDraftForm:({template}:{template:typeof currentTemplate})=>
          createElement('span',{'data-template-heading':template.sections[0].heading},'Synthetic draft form'),
      };
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      from,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const render=async(part:string,query:Query)=>{
    const entry=load(resolve(web,'app/workspace/[schoolId]/report-cards',part,'page.tsx')) as {
      default:(props:{params:Promise<Record<string,string>>;searchParams:Promise<Query>})=>Promise<ReactNode>;
    };
    return renderToStaticMarkup(await entry.default({params:Promise.resolve({schoolId:school.id,yearId:year,termId:term,studentId:learner}),
      searchParams:Promise.resolve(query)}));
  };
  const inspectReturn=(ticket:string, scope:{schoolId:string;yearId:string;termId:string;studentId:string})=>{
    const proof=load(resolve(web,'lib/report-card-review-return-ticket.ts')) as {
      openReportReviewReturn:(key:Uint8Array,token:string,scope:{schoolId:string;yearId:string;termId:string;studentId:string},value:string)=>Promise<unknown>;
    };
    return proof.openReportReviewReturn(new Uint8Array(32).fill(21),session,scope,ticket);
  };
  return {received,inspectReturn,setCohortReply:(reply?:()=>Response)=>{cohortReply=reply;},setRosterReply:(reply?:()=>Response)=>{rosterReply=reply;},
    setScheduleStatus:(status:number)=>{scheduleReply=status;},setSourceStatus:(status:number)=>{sourceReply=status;},paths:()=>received.map(({path})=>path),list:(query:Query=discovered)=>render('',query),
    compose:(query:Query)=>render('[yearId]/[termId]/[studentId]',query),review:(query:Query)=>render('[yearId]/[termId]/[studentId]/review',query),
    sources:(query:Query)=>render('[yearId]/[termId]/[studentId]/review/released-sources',query),
    schedule:(query:Query={})=>render('[yearId]/[termId]/[studentId]/review/schedule',query)};
}
function link(html:string, label:string){
  const row=Array.from(html.matchAll(/<a [^>]*?href="([^"]+)"[^>]*>([^<]+)<\/a>/g)).find(([, ,text])=>text===label);
  assert.ok(row,'Missing link: '+label);
  const url=new URL(row[1].replaceAll('&amp;','&'),origin);
  return {path:url.pathname,query:Object.fromEntries(url.searchParams)};
}
test('from the exact paged roster, open a draft and return to the same matching cohort and page',async()=>{
  const f=fixture();
  const open=link(await f.list(),'Open private report draft');
  assert.deepEqual(open,{path:draft,query:fromDiscovery});
  const html=await f.compose(open.query);
  const back=link(html,'Back to class report roster');
  assert.deepEqual(back,{path:base,query:discovered});
  assert.match(await f.list(back.query),/Open private report draft/);
  assert.deepEqual(f.received.filter(({path})=>path===rosterApi),[
    {path:rosterApi,query:{limit:'25',after}},{path:rosterApi,query:{limit:'25',after}}]);
  assert.equal(f.paths().filter((path)=>path===draftApi+'/context').length,1);
  assert.deepEqual(f.paths(),['/api/v1/me/schools',cohortApi,rosterApi,'/api/v1/me/schools',draftApi+'/context',
    draftApi,templateApi,templateApi+'/'+currentTemplate.id,'/api/v1/me/schools',cohortApi,rosterApi]);
});
test('template selection, template next page and exact draft history preserve return independently',async()=>{
  const f=fixture(), latest=await f.compose(fromDiscovery);
  const selected=link(latest,'Choose this version');
  assert.deepEqual(selected,{path:draft,query:{template:templates[1].id,...fromDiscovery}});
  assert.deepEqual(link(await f.compose(selected.query),'Back to class report roster'),{path:base,query:discovered});
  const next=link(latest,'Next page');
  assert.deepEqual(next,{path:draft,query:{after:templates[23].id,...fromDiscovery}});
  assert.deepEqual(link(await f.compose(next.query),'First page'),{path:draft,query:fromDiscovery});
  const exact=link(latest,'Open exact draft version 3');
  assert.deepEqual(exact,{path:draft,query:{version:'3',...fromDiscovery}});
  const version=await f.compose(exact.query);
  assert.deepEqual(link(version,'Back to latest draft'),{path:draft,query:fromDiscovery});
  assert.deepEqual(link(version,'Earlier draft version'),{path:draft,query:{version:'2',...fromDiscovery}});
  assert.deepEqual(link(version,'Back to class report roster'),{path:base,query:discovered});
  assert.deepEqual(link(latest,'Review saved report card'),{path:draft+'/review',query:fromDiscovery});
});
test('a first-draft chooser exposes the exact template key only for indistinguishable visible label and version options',async()=>{
  const sameName=[
    {...templates[0],label:'Café progress',key:'academic-progress'},
    {...templates[1],label:'Café progress',key:'attendance-progress'},
    {...templates[2],label:'CAFE\u0301  PROGRESS',key:'pastoral-progress'},
    {...templates[3],label:'Café progress',version:2,key:'other-version'},
  ];
  const choices=[...sameName,...templates.slice(4,24),{...templates[24],label:templates[23].label}];
  const templateSectionsById={
    [sameName[0].id]:[{kind:'EXAM_RESULTS',heading:'Verified course results'}],
    [sameName[1].id]:[{kind:'ATTENDANCE_SUMMARY',heading:'Recorded class days'}],
    [sameName[2].id]:[{kind:'TEACHER_REMARKS',heading:'Pastoral comments'}],
  };
  const f=fixture({templateChoices:choices,templateSectionsById,hasDraft:false});
  const open=link(await f.list(),'Open private report draft');
  assert.deepEqual(open,{path:draft,query:fromDiscovery});
  const html=await f.compose(open.query);
  assert.match(html,/No private draft yet/);
  const links=Array.from(html.matchAll(/<a href="([^"]+)" aria-label="([^"]+)" data-prefetch="off">Choose this version<\/a>/g));
  assert.equal(links.length,24);
  for(const item of sameName.slice(0,3)){
    assert.match(html,new RegExp('Template key: <code>'+item.key+'</code>'));
    const row=links.find(([, ,label])=>label.endsWith(', template key '+item.key));
    assert.ok(row,'Missing distinguishable template choice: '+item.key);
    const url=new URL(row[1].replaceAll('&amp;','&'),origin);
    assert.equal(url.pathname,draft);
    const chosenQuery=Object.fromEntries(url.searchParams);
    assert.deepEqual(chosenQuery,{template:item.id,...fromDiscovery});
    assert.ok((await f.compose(chosenQuery)).includes('data-template-heading="'+templateSectionsById[item.id][0].heading+'">Synthetic draft form'));
    assert.equal(f.paths().at(-1),templateApi+'/'+item.id);
  }
  assert.equal(new Set(links.map(([, ,name])=>name)).size,24);
  assert.ok(links.some(([, ,name])=>name==='Choose Café progress version 2'));
  assert.ok(links.some(([, ,name])=>name==='Choose Template 23 version 1'));
  assert.doesNotMatch(html,/Template key: <code>(?:other-version|template-23|template-24)<\/code>/);
  assert.doesNotMatch(html,/Synthetic draft form/);
  assert.deepEqual(f.paths().slice(0,7),['/api/v1/me/schools',cohortApi,rosterApi,'/api/v1/me/schools',
    draftApi+'/context',draftApi,templateApi]);
});

test('exact selected template outage keeps draft and roster pages, and a deliberate retry opens the same verified template',async()=>{
  const picked=templates[24],templateAfter=templates[23].id;
  let issue:Response|Error|undefined;
  const f=fixture({hasDraft:false,templateTail:[picked],
    readTemplate:(item)=>item.id===picked.id?issue:undefined,
    templateSectionsById:{[picked.id]:[{kind:'ATTENDANCE_SUMMARY',heading:'Later exact template section'}]}});
  const entry=link(await f.list(),'Open private report draft');
  const next=link(await f.compose(entry.query),'Next page');
  assert.deepEqual(next,{path:draft,query:{after:templateAfter,...fromDiscovery}});
  const selection=link(await f.compose(next.query),'Choose this version');
  assert.deepEqual(selection,{path:draft,query:{template:picked.id,after:templateAfter,...fromDiscovery}});
  const reads=['/api/v1/me/schools',draftApi+'/context',draftApi,templateApi,templateApi+'/'+picked.id];
  let retry:ReturnType<typeof link>|undefined;
  for(const failure of [new Response('Private upstream detail',{status:502}),new Response('Private upstream detail',{status:503}),
    new Response('Private upstream detail',{status:504}),new DOMException('Private timeout detail','TimeoutError')]){
    issue=failure;
    const offset=f.received.length, html=await f.compose(selection.query);
    assert.match(html,/Selected template preview unavailable/);
    assert.doesNotMatch(html,/Synthetic draft form|Private upstream detail|Private timeout detail|No report card templates are set up|Later exact template section/);
    retry=link(html,'Retry selected template');
    assert.deepEqual(retry,selection);
    assert.deepEqual(link(html,'Back to class report roster'),{path:base,query:discovered});
    assert.deepEqual(f.paths().slice(offset),reads);
  }
  assert.ok(retry);
  issue=undefined;
  const before=f.received.length, opened=await f.compose(retry.query);
  assert.match(opened,/data-template-heading="Later exact template section">Synthetic draft form/);
  assert.doesNotMatch(opened,/Selected template preview unavailable|Retry selected template/);
  assert.deepEqual(link(opened,'Back to class report roster'),{path:base,query:discovered});
  assert.deepEqual(f.paths().slice(before),reads);
});

test('a saved draft stays readable while its default exact template preview is unavailable',async()=>{
  let failed=true;
  const f=fixture({readTemplate:(item)=>failed&&item.id===currentTemplate.id?new Response(null,{status:503}):undefined});
  const html=await f.compose(fromDiscovery);
  assert.match(html,/Draft version 3/);
  assert.match(html,/Selected template preview unavailable/);
  assert.doesNotMatch(html,/Synthetic draft form/);
  const retry=link(html,'Retry selected template');
  assert.deepEqual(retry,{path:draft,query:{template:currentTemplate.id,...fromDiscovery}});
  failed=false;
  assert.match(await f.compose(retry.query),/data-template-heading="Teacher remarks">Synthetic draft form/);
  assert.equal(f.paths().filter((path)=>path===templateApi+'/'+currentTemplate.id).length,2);
});

test('template denial, corrupt shape and mismatched template identity are not treated as a recoverable preview timeout',async()=>{
  const identifier=templates[1].id;
  for(const [reply,rejection] of [
    [new Response(null,{status:401}),redirect],[new Response(null,{status:403}),denied],[new Response(null,{status:404}),denied],
    [new Response(null,{status:500}),/Eduverse API request failed/],
    [Response.json({...templates[1],sections:[]}),/Too small|Array/],
    [Response.json(currentTemplate),/Unexpected report template version/],
  ] as const){
    const f=fixture({hasDraft:false,readTemplate:()=>reply});
    await assert.rejects(f.compose({...fromDiscovery,template:identifier}),rejection);
    assert.deepEqual(f.paths(),['/api/v1/me/schools',draftApi+'/context',draftApi,templateApi,templateApi+'/'+identifier]);
  }
});

test('direct, tampered and stale-class drafts reject raw scoped returns; reviewer still cannot draft',async()=>{
  for(const [f,query] of [
    [fixture(),{}],
    [fixture(),{...fromDiscovery,roster:term+'~'+id(92)}],
    [fixture(),{...fromDiscovery,roster:id(91)+'~'+classroom}],
    [fixture(),{...fromDiscovery,roster:[cohort,cohort]}],
    [fixture(),{...fromDiscovery,rosterAfter:'https://example.invalid/somewhere'}],
    [fixture({context:{...target,classId:id(93)}}),fromDiscovery],
  ] as const){
    const html=await f.compose(query as Query);
    assert.deepEqual(link(html,'Back to report card drafts'),{path:base,query:{}});
    assert.deepEqual(link(html,'Open exact draft version 3'),{path:draft,query:{version:'3'}});
    assert.doesNotMatch(html,/roster(?:CohortAfter|After)?=|example\.invalid/);
  }
  const reviewer=fixture({permissions:['reports.cards.approve']});
  const reviewLink = link(await reviewer.list(),'Review report card');
  assert.equal(reviewLink.path,draft+'/review');
  assert.deepEqual(Object.keys(reviewLink.query),['reviewRoster']);
  assert.ok(!reviewLink.query.reviewRoster.includes(cohort));
  await assert.rejects(reviewer.compose(fromDiscovery),denied);
  assert.ok(!reviewer.paths().includes(draftApi+'/context'));
});
for(const status of [503,206]) test('staff '+status+' draft term-context retries only the same authorized selection',async()=>{
  let unavailable=true;
  const f=fixture({readContext:()=>unavailable?(status===206?Response.json(target,{status}):
    new Response('Private synthetic upstream context failure',{status})):Response.json(target)});
  const selected={...fromDiscovery,template:currentTemplate.id,after:id(60)};
  const precheck=[{path:'/api/v1/me/schools',query:{}},{path:draftApi+'/context',query:{}}];
  const waiting=await f.compose(selected);
  assert.match(waiting,/Report draft context temporarily unavailable/);
  assert.doesNotMatch(waiting,/Synthetic learner|Grade 5|Term one|Private synthetic upstream context failure|Choose a template|Synthetic draft form|No private draft yet|Review saved report card|Back to class report roster/);
  const retry=link(waiting,'Retry this exact draft context');
  assert.deepEqual(retry,{path:draft,query:selected});
  assert.deepEqual(f.received.splice(0),precheck);

  unavailable=false;
  const fresh=await f.compose(retry.query);
  assert.match(fresh,/Synthetic learner/);
  assert.match(fresh,/Synthetic draft form/);
  assert.deepEqual(link(fresh,'Back to class report roster'),{path:base,query:discovered});
  assert.deepEqual(f.received,[...precheck,{path:draftApi,query:{}},
    {path:templateApi,query:{limit:'25',after:selected.after}},{path:templateApi+'/'+selected.template,query:{}}]);
});

test('staff context retry keeps exact version checks and only structurally valid same-term roster hints',async()=>{
  let unavailable=true;
  const f=fixture({readContext:()=>unavailable
    ? Response.json(target,{headers:{'Content-Range':'items 0-0/2'}}):Response.json(target)});
  const precheck=[{path:'/api/v1/me/schools',query:{}},{path:draftApi+'/context',query:{}}];
  const exact={version:'2',check:'1'};
  for(const invalid of [
    {...fromDiscovery,roster:id(99)+'~'+classroom},
    {...fromDiscovery,rosterAfter:[after,after]},
  ]){
    const waiting=await f.compose({...exact,...invalid});
    assert.deepEqual(link(waiting,'Retry this exact draft context'),{path:draft,query:exact});
    assert.deepEqual(f.received.splice(0),precheck);
  }
  const otherClass={...fromDiscovery,roster:term+'~'+id(99)};
  const waiting=await f.compose({...exact,...otherClass});
  const retry=link(waiting,'Retry this exact draft context');
  assert.deepEqual(retry,{path:draft,query:{...exact,...otherClass}});
  assert.deepEqual(f.received.splice(0),precheck);
  unavailable=false;
  const confirmed=await f.compose(retry.query);
  assert.match(confirmed,/Draft version 2/);
  assert.deepEqual(link(confirmed,'Back to report card drafts'),{path:base,query:{}});
  assert.deepEqual(f.received,[...precheck,{path:draftApi,query:{version:'2'}}]);
});

test('return input does not bypass school, current report context, or exact-version restrictions',async()=>{
  for(const [f,rejection] of [[fixture({membership:false}),denied],[fixture({contextStatus:403}),denied],
    [fixture({contextStatus:404}),denied],[fixture({contextStatus:401}),redirect]] as const){
    await assert.rejects(f.compose(fromDiscovery),rejection);
    assert.ok(!f.paths().includes(draftApi));
  }
  const bad=fixture();
  await assert.rejects(bad.compose({...fromDiscovery,version:'1',template:templates[0].id}),denied);
  assert.deepEqual(bad.received,[]);
});

test('review round trip from a paged roster restores exactly its cohort and both cursors',async()=>{
  const f=fixture();
  const open=link(await f.list(),'Open private report draft');
  const toReview=link(await f.compose(open.query),'Review saved report card');
  assert.deepEqual(toReview,{path:draft+'/review',query:fromDiscovery});
  const before=f.received.length;
  const review=await f.review(toReview.query);
  assert.match(review,/Review status/);
  assert.deepEqual(f.paths().slice(before),['/api/v1/me/schools',draftApi+'/review']);
  const back=link(review,'Back to report card draft');
  assert.deepEqual(back,{path:draft,query:fromDiscovery});
  assert.deepEqual(link(await f.compose(back.query),'Back to class report roster'),{path:base,query:discovered});
});
test('direct, malformed, out-of-term and reviewer-supplied raw returns never render hints',async()=>{
  for(const query of [{},{...fromDiscovery,roster:id(99)+'~'+classroom},{...fromDiscovery,roster:[cohort,cohort]},
    {...fromDiscovery,rosterAfter:'https://example.invalid/away'}] as Query[]){
    const f=fixture();
    const html=await f.review(query);
    assert.deepEqual(link(html,'Back to report card draft'),{path:draft,query:{}});
    assert.doesNotMatch(html,/rosterAfter=|example\.invalid/);
    assert.deepEqual(f.paths(),['/api/v1/me/schools',draftApi+'/review']);
  }
  const reviewer=fixture({permissions:['reports.cards.approve']});
  const html=await reviewer.review(fromDiscovery);
  assert.deepEqual(link(html,'Back to report card review list'),{path:base,query:{}});
  assert.doesNotMatch(html,/Back to report card draft|rosterCohortAfter=|rosterAfter=/);
  assert.deepEqual(reviewer.paths(),['/api/v1/me/schools',draftApi+'/review']);
});
test('review-only staff keep their exact authorized roster and both cursors without another report read',async()=>{
  const f=fixture({permissions:['reports.cards.approve']});
  const toReview=link(await f.list(),'Review report card');
  assert.equal(toReview.path,draft+'/review');
  assert.deepEqual(Object.keys(toReview.query),['reviewRoster']);
  const before=f.received.length;
  const review=await f.review(toReview.query);
  assert.match(review,/Review status/);
  assert.deepEqual(f.paths().slice(before),['/api/v1/me/schools',draftApi+'/review']);
  const back=link(review,'Back to class report roster');
  assert.deepEqual(back,{path:base,query:discovered});
  assert.doesNotMatch(review,/Back to report card draft/);
  assert.match(await f.list(back.query),/Review report card/);
  assert.deepEqual(f.received.filter(({path})=>path===rosterApi),[
    {path:rosterApi,query:{limit:'25',after}},{path:rosterApi,query:{limit:'25',after}}]);
  assert.deepEqual(f.received.filter(({path})=>path===cohortApi),[
    {path:cohortApi,query:{limit:'25',after:cohortAfter}},{path:cohortApi,query:{limit:'25',after:cohortAfter}}]);
});
test('review-only staff cannot use an altered, repeated or different session navigation ticket',async()=>{
  const permissions=['reports.cards.approve'];
  const origins=fixture({permissions});
  const value=link(await origins.list(),'Review report card').query.reviewRoster;
  const scope={schoolId:school.id,yearId:year,termId:term,studentId:learner};
  assert.deepEqual(await origins.inspectReturn(value,scope),discovered);
  for (const key of Object.keys(scope) as Array<keyof typeof scope>){
    assert.equal(await origins.inspectReturn(value,{...scope,[key]:id(99)}),null);
  }
  const parts=value.split('.');
  parts[3]=(parts[3][0]==='A'?'B':'A')+parts[3].slice(1);
  for(const [f,query] of [
    [fixture({permissions}),{reviewRoster:parts.join('.')}],
    [fixture({permissions}),{reviewRoster:[value,value]}],
    [fixture({permissions,session:'another-synthetic-signed-session'}),{reviewRoster:value}],
  ] as const) {
    const html=await f.review(query as Query);
    assert.deepEqual(link(html,'Back to report card review list'),{path:base,query:{}});
    assert.doesNotMatch(html,/Back to class report roster/);
    assert.deepEqual(f.paths(),['/api/v1/me/schools',draftApi+'/review']);
  }
});

test('same-term wrong-class context cannot bypass the destination review or draft authorization',async()=>{
  const others={...fromDiscovery,roster:term+'~'+id(93)};
  const f=fixture();
  const toDraft=link(await f.review(others),'Back to report card draft');
  assert.deepEqual(toDraft,{path:draft,query:others});
  const html=await f.compose(toDraft.query);
  assert.deepEqual(link(html,'Back to report card drafts'),{path:base,query:{}});
  assert.doesNotMatch(html,/Back to class report roster|rosterAfter=/);
  for(const [blocked,rejection] of [[fixture({membership:false}),denied],[fixture({permissions:['academics.read']}),denied],
    [fixture({reviewStatus:401}),redirect],[fixture({reviewStatus:403}),denied],[fixture({reviewStatus:404}),denied]] as const){
    await assert.rejects(blocked.review(fromDiscovery),rejection);
    assert.ok(!blocked.paths().includes(draftApi+'/context'));
    assert.ok(!blocked.paths().includes(rosterApi));
  }
});

test('released source review can open exactly the captured draft version rather than the newer draft',async()=>{
  const f=fixture({permissions:[...sourceGrants,'attendance.read','reports.cards.draft'],released:true});
  const current=await f.review(fromDiscovery);
  assert.match(current,/Draft version 3/);
  const selected=link(current,'Review sources for released version 2');
  assert.equal(selected.path,draft+'/review/released-sources');
  assert.deepEqual({...selected.query,review:'selection'},{review:'selection',...fromDiscovery});
  const before=f.received.length;
  const html=await f.sources(selected.query);
  assert.match(html,/Released version 2/);
  assert.doesNotMatch(html,/Synthetic original class/);
  const snapshot=link(html,'Open saved draft version 2');
  assert.deepEqual(snapshot,{path:draft,query:{version:'2',fromReleasedSource:selected.query.review}});
  assert.deepEqual(f.received.slice(before),[{path:'/api/v1/me/schools',query:{}},
    {path:draftApi+'/source-review',query:{version:'2'}}]);
  const comparison=await f.sources({...selected.query,compareAttendance:'true'});
  assert.match(comparison,/Captured attendance rows match/);
  assert.deepEqual(link(comparison,'Open saved draft version 2'),snapshot);
  const requested=await f.compose(snapshot.query);
  assert.match(requested,/Draft version 2/);
  assert.match(requested,/Synthetic original class/);
  assert.doesNotMatch(requested,/Choose a template|Synthetic draft form|Draft version 3/);
  assert.deepEqual(f.received.slice(-3),[{path:'/api/v1/me/schools',query:{}},{path:draftApi+'/context',query:{}},
    {path:draftApi,query:{version:'2'}}]);
  const later=fixture({permissions:[...sourceGrants,'reports.cards.draft'],wrongSnapshot:true});
  await assert.rejects(later.compose(snapshot.query),/Unexpected report card version/);
});

test('temporary passive released source failure offers exact manual retry and review return without claiming release facts',async()=>{
  for(const sourceStatus of [502,503,504,new DOMException('Private synthetic deadline','TimeoutError')]){
    const f=fixture({permissions:[...sourceGrants,'attendance.read'],released:true,sourceStatus});
    const review=link(await f.list(),'Review report card');
    const source=link(await f.review(review.query),'Review sources for released version 2');
    const before=f.received.length;
    const expected=[{path:'/api/v1/me/schools',query:{}},{path:draftApi+'/source-review',query:{version:'2'}}];
    const unavailable=await f.sources(source.query);
    assert.match(unavailable,/Released report sources temporarily unavailable/);
    assert.doesNotMatch(unavailable,/Private source error|Private synthetic deadline|Released version [23]|Open saved draft|Compare captured attendance|Exam source references|Attendance source review/);
    const retry=link(unavailable,'Retry this released source review');
    assert.deepEqual(retry,source);
    assert.deepEqual(link(unavailable,'Back to exact report review'),review);
    assert.deepEqual(f.received.slice(before),expected);

    f.setSourceStatus(200);
    assert.match(await f.sources(retry.query),/Released version 2/);
    assert.deepEqual(f.received.slice(-2),expected);
    f.setSourceStatus(404);
    await assert.rejects(f.sources(retry.query),denied);
    assert.deepEqual(f.received.slice(-2),expected);
  }
});

test('an explicit attendance comparison transport failure keeps only the same passive source and exact review',async()=>{
  const membership={path:'/api/v1/me/schools',query:{}};
  const compare={path:draftApi+'/source-review',query:{version:'2',compareAttendance:'true'}};
  const passive={path:draftApi+'/source-review',query:{version:'2'}};
  for(const sourceStatus of [502,503,504,new DOMException('Private synthetic deadline','TimeoutError')]){
    const f=fixture({permissions:[...sourceGrants,'attendance.read'],released:true,sourceStatus});
    const review=link(await f.list(),'Review report card');
    const source=link(await f.review(review.query),'Review sources for released version 2');
    const before=f.received.length;
    const selected={...source.query,compareAttendance:'true'};
    const neutral=await f.sources(selected);
    assert.match(neutral,/Attendance comparison could not be verified/);
    assert.match(neutral,/No attendance match or difference was established\. No release or delivery status was verified here\./);
    assert.doesNotMatch(neutral,/Private source error|Private synthetic deadline|Captured attendance rows (match|differ)|Released version [23]|Open saved draft|Compare captured attendance|Exam source references|Attendance source review|<form/);
    const back=link(neutral,'Back to source review without comparing');
    assert.deepEqual(back,source);
    assert.deepEqual(link(neutral,'Back to exact report review'),review);
    assert.deepEqual(f.received.slice(before),[membership,compare]);

    f.setSourceStatus(200);
    assert.match(await f.sources(back.query),/Attendance records have not been compared on this view/);
    assert.deepEqual(f.received.slice(before),[membership,compare,membership,passive]);
    assert.match(await f.sources(selected),/Captured attendance rows match/);
    assert.deepEqual(f.received.slice(before),[membership,compare,membership,passive,membership,compare]);
  }
});

test('explicit comparison still refuses missing authority and does not soften hard failures',async()=>{
  const grants=[...sourceGrants,'attendance.read'];
  const active=fixture({permissions:grants,released:true});
  const review=link(await active.list(),'Review report card');
  const source=link(await active.review(review.query),'Review sources for released version 2');
  const selected={...source.query,compareAttendance:'true'};
  const membership={path:'/api/v1/me/schools',query:{}};
  const exact={path:draftApi+'/source-review',query:{version:'2',compareAttendance:'true'}};
  const unexpected=new Error('Unexpected synthetic comparison bug');
  for(const [failure,rejection] of [[401,redirect],[403,denied],[404,denied],[unexpected,unexpected]] as const){
    const isolated=fixture({permissions:grants,released:true,sourceStatus:failure});
    await assert.rejects(isolated.sources(selected),(error:unknown)=>error===rejection);
    assert.deepEqual(isolated.received,[membership,exact]);
  }
  const withoutAttendance=fixture({permissions:sourceGrants,released:true});
  await assert.rejects(withoutAttendance.sources(selected),(error:unknown)=>error===denied);
  assert.deepEqual(withoutAttendance.received,[membership]);
});

test('reviewers without draft grant cannot acquire historical draft access and refused sources expose no link',async()=>{
  const reviewer=fixture({permissions:sourceGrants,released:true});
  const source=link(await reviewer.review({}),'Review sources for released version 2');
  assert.doesNotMatch(await reviewer.sources(source.query),/Open saved draft version/);
  await assert.rejects(reviewer.compose({version:'2'}),denied);
  assert.ok(!reviewer.paths().includes(draftApi+'/context'));
  const deniedSource=fixture({permissions:[...sourceGrants,'reports.cards.draft'],released:true,sourceStatus:404});
  const blocked=link(await deniedSource.review({}),'Review sources for released version 2');
  await assert.rejects(deniedSource.sources(blocked.query),denied);
  assert.ok(!deniedSource.paths().includes(draftApi));
});


test('pending schedule manual release handoff carries the exact reviewed version and revision, without releasing or notifying',async()=>{
  const permissions=['reports.cards.publish'];
  const f=fixture({permissions,scheduleContext:{version:2,reviewRevision:4}});
  const schedule=await f.schedule();
  const handoff=link(schedule,'Open manual release review for version 2');
  assert.deepEqual(handoff,{path:draft+'/review',query:{scheduleVersion:'2',scheduleReviewRevision:'4'}});
  assert.match(schedule,/#report-review-action-title/);
  assert.match(schedule,/No notifications are sent/);
  const before=f.received.length;
  const exact=await f.review(handoff.query);
  assert.match(exact,/Synthetic review form/);
  assert.doesNotMatch(exact,/This release handoff needs a fresh review/);
  assert.deepEqual(f.received.slice(before),[
    {path:'/api/v1/me/schools',query:{}},{path:draftApi+'/review',query:{}},{path:draftApi+'/schedule/availability',query:{}},
  ]);
});

test('an exact/manual release link cannot silently reopen controls for a later or no-longer-releasable view',async()=>{
  const target={scheduleVersion:'2',scheduleReviewRevision:'4'};
  for(const scheduleContext of [{version:3,reviewRevision:5},{version:2,reviewRevision:5},
    {version:2,reviewRevision:4,releasedVersion:2}]){
    const staff=fixture({permissions:['reports.cards.publish'],scheduleContext});
    const stale=await staff.review(target);
    assert.match(stale,/id="report-review-action-title">This release handoff needs a fresh review/);
    assert.match(stale,/No action was taken/);
    assert.doesNotMatch(stale,/Synthetic review form/);
    const fresh=link(stale,'Open latest report review');
    assert.deepEqual(fresh,{path:draft+'/review',query:{}});
    assert.match(await staff.review(fresh.query),/Synthetic review form/);
  }
  const reviewer=fixture({permissions:['reports.cards.approve'],scheduleContext:{version:2,reviewRevision:4}});
  assert.doesNotMatch(await reviewer.review(target),/Synthetic review form/);
  await assert.rejects(reviewer.schedule(),denied);
  for(const malformed of [{scheduleVersion:'2'} as Query,{...target,scheduleVersion:['2','2']},
    {...target,scheduleReviewRevision:'https://foreign.invalid'}]){
    const invalid=fixture({permissions:['reports.cards.publish'],scheduleContext:{version:2,reviewRevision:4}});
    await assert.rejects(invalid.review(malformed),denied);
    assert.deepEqual(invalid.paths(),['/api/v1/me/schools']);
  }
});

test('a publish-only reviewer keeps the original paged roster on schedule Back and manual review without extra reads',async()=>{
  const f=fixture({permissions:['reports.cards.publish'],scheduleContext:{version:2,reviewRevision:4}});
  const opened=link(await f.list(),'Review report card');
  const reviewRoster=opened.query.reviewRoster;
  assert.ok(reviewRoster);
  const review=await f.review(opened.query);
  const scheduled=link(review,'Manage release schedule');
  assert.deepEqual(scheduled,{path:draft+'/review/schedule',query:{reviewRoster}});
  const before=f.received.length;
  const schedule=await f.schedule(scheduled.query);
  assert.deepEqual(f.paths().slice(before),['/api/v1/me/schools',draftApi+'/schedule/availability',draftApi+'/review',draftApi+'/schedule']);
  const back=link(schedule,'Back to report card review');
  assert.deepEqual(back,opened);
  assert.deepEqual(link(await f.review(back.query),'Back to class report roster'),{path:base,query:discovered});
  const manual=link(schedule,'Open manual release review for version 2');
  assert.deepEqual(manual,{path:draft+'/review',query:{scheduleVersion:'2',scheduleReviewRevision:'4',reviewRoster}});
  assert.match(schedule,/#report-review-action-title/);
  const exact=await f.review(manual.query);
  assert.match(exact,/Synthetic review form/);
  assert.deepEqual(link(exact,'Back to class report roster'),{path:base,query:discovered});
  const reloaded=fixture({permissions:['reports.cards.publish'],scheduleContext:{version:2,reviewRevision:5}});
  const stale=await reloaded.review(manual.query);
  assert.doesNotMatch(stale,/Synthetic review form/);
  const latest=link(stale,'Open latest report review');
  assert.deepEqual(latest,opened);
  assert.deepEqual(link(await reloaded.review(latest.query),'Back to class report roster'),{path:base,query:discovered});
});

test('a temporarily unreadable schedule offers only exact read-only reload, without losing a verified roster return',async()=>{
  const opts={permissions:['reports.cards.publish'],scheduleContext:{version:2,reviewRevision:4}};
  const paths=['/api/v1/me/schools',draftApi+'/schedule/availability',draftApi+'/review',draftApi+'/schedule'];
  for(const scheduleStatus of [502,503,504,new DOMException('Synthetic deadline','TimeoutError')]){
    const f=fixture({...opts,scheduleStatus});
    const exact=link(await f.list(),'Review report card');
    const scheduled=link(await f.review(exact.query),'Manage release schedule');
    const before=f.received.length;
    const unavailable=await f.schedule(scheduled.query);
    assert.match(unavailable,/Could not check the release schedule/);
    assert.doesNotMatch(unavailable,/There is no release schedule|Schedule status|Open manual release review|Synthetic schedule controls/);
    assert.deepEqual(link(unavailable,'Back to report card review'),exact);
    const retry=link(unavailable,'Reload schedule');
    assert.deepEqual(retry,scheduled);
    assert.deepEqual(f.paths().slice(before),paths);
    f.setScheduleStatus(200);
    const resumed=await f.schedule(retry.query);
    assert.match(resumed,/Schedule status/);
    assert.match(resumed,/Synthetic schedule controls/);
    assert.deepEqual(f.paths().slice(before+paths.length),paths);
  }
  for(const [scheduleStatus,error] of [[401,redirect],[403,denied],[429,/Eduverse API request failed/]] as const)
    await assert.rejects(fixture({...opts,scheduleStatus}).schedule(),error);
  await assert.rejects(fixture({...opts,scheduleStatus:503,reviewStatus:503}).schedule(),/Eduverse API request failed/);
});

test('a drafter who can publish keeps both exact roster cursors through schedule, recovery and manual review',async()=>{
  const options={permissions:['reports.cards.draft','reports.cards.publish'],scheduleContext:{version:2,reviewRevision:4}};
  const f=fixture({...options,scheduleStatus:503});
  const start=link(await f.list(),'Open private report draft');
  const opened=link(await f.compose(start.query),'Review saved report card');
  assert.deepEqual(opened,{path:draft+'/review',query:fromDiscovery});

  const schedulePath=link(await f.review(opened.query),'Manage release schedule');
  assert.deepEqual(schedulePath,{path:draft+'/review/schedule',query:fromDiscovery});
  const readPaths=['/api/v1/me/schools',draftApi+'/schedule/availability',draftApi+'/review',draftApi+'/schedule'];
  let before=f.paths().length;
  const unavailable=await f.schedule(schedulePath.query);
  assert.deepEqual(f.paths().slice(before),readPaths);
  assert.doesNotMatch(unavailable,/Open manual release review|Synthetic schedule controls/);
  assert.deepEqual(link(unavailable,'Back to report card review'),opened);
  const retry=link(unavailable,'Reload schedule');
  assert.deepEqual(retry,schedulePath);

  f.setScheduleStatus(200);
  before=f.paths().length;
  const schedule=await f.schedule(retry.query);
  assert.deepEqual(f.paths().slice(before),readPaths);
  assert.deepEqual(link(schedule,'Back to report card review'),opened);
  const manual=link(schedule,'Open manual release review for version 2');
  assert.deepEqual(manual,{path:draft+'/review',query:{
    scheduleVersion:'2',scheduleReviewRevision:'4',...fromDiscovery,
  }});
  assert.match(schedule,/rosterAfter=[^"&]+#report-review-action-title"/);
  const back=link(await f.review(manual.query),'Back to report card draft');
  assert.deepEqual(back,start);
  assert.deepEqual(link(await f.compose(back.query),'Back to class report roster'),{path:base,query:discovered});

  const wrongTerm={...fromDiscovery,roster:id(18)+'~'+classroom};
  const forged=await f.schedule(wrongTerm);
  assert.deepEqual(link(forged,'Back to report card review'),{path:draft+'/review',query:{}});
  assert.deepEqual(link(forged,'Open manual release review for version 2'),{
    path:draft+'/review',query:{scheduleVersion:'2',scheduleReviewRevision:'4'},
  });
  const wrongClass={...fromDiscovery,roster:term+'~'+id(99)};
  const advisory=link(await f.schedule(wrongClass),'Back to report card review');
  const wrongDraft=link(await f.review(advisory.query),'Back to report card draft');
  assert.deepEqual(link(await f.compose(wrongDraft.query),'Back to report card drafts'),{path:base,query:{}});
});

test('schedule does not relay navigation from a direct visit, different session or draft-capable caller',async()=>{
  const options={permissions:['reports.cards.publish'],scheduleContext:{version:2,reviewRevision:4}};
  const original=fixture(options);
  const {reviewRoster}=link(await original.list(),'Review report card').query;
  assert.ok(reviewRoster);
  for(const [f,query] of [
    [original,{}],
    [original,fromDiscovery],
    [original,{reviewRoster:[reviewRoster,reviewRoster]}],
    [fixture({...options,session:'different-signed-session'}),{reviewRoster}],
    [fixture({...options,permissions:[...options.permissions,'reports.cards.draft']}),{reviewRoster}],
  ] as const) {
    const schedule=await f.schedule(query as Query);
    assert.doesNotMatch(schedule,/reviewRoster=|rosterCohortAfter=/);
    assert.deepEqual(link(schedule,'Back to report card review'),{path:draft+'/review',query:{}});
    assert.deepEqual(link(schedule,'Open manual release review for version 2'),{
      path:draft+'/review',query:{scheduleVersion:'2',scheduleReviewRevision:'4'},
    });
  }
  const prohibited=fixture({...options,permissions:['reports.cards.approve']});
  await assert.rejects(prohibited.schedule({reviewRoster}),denied);
  assert.deepEqual(prohibited.paths(),['/api/v1/me/schools']);
});

test('explicit attendance comparison returns through passive or exact review to the original roster for a scoped publisher',async()=>{
  const f=fixture({permissions:[...sourceGrants,'attendance.read'],released:true});
  const opened=link(await f.list(),'Review report card');
  const source=link(await f.review(opened.query),'Review sources for released version 2');
  assert.deepEqual(Object.keys(source.query),['review','reviewRoster']);
  assert.ok(source.query.review.length<=1700);
  assert.ok(source.query.reviewRoster.length<=1000);
  assert.ok(source.query.reviewRoster===opened.query.reviewRoster,'source link must relay the original ticket only');
  assert.ok(!source.query.review.includes(opened.query.reviewRoster));
  const start=f.received.length;
  const passive=await f.sources(source.query);
  assert.match(passive,/Attendance records have not been compared on this view/);
  assert.ok(passive.includes('name="review" value="'+source.query.review+'"'));
  assert.ok(passive.includes('name="reviewRoster" value="'+opened.query.reviewRoster+'"'));
  assert.doesNotMatch(passive,/Open saved draft version/);
  const compared=await f.sources({...source.query,compareAttendance:'true'});
  assert.match(compared,/Captured attendance rows match/);
  const restored=link(compared,'Back to source review without comparing');
  assert.deepEqual(restored,source);
  const next=await f.sources(restored.query);
  assert.doesNotMatch(next,/Captured attendance rows match/);
  assert.deepEqual(f.received.slice(start).filter(({path})=>path!== '/api/v1/me/schools'),[
    {path:draftApi+'/source-review',query:{version:'2'}},
    {path:draftApi+'/source-review',query:{version:'2',compareAttendance:'true'}},
    {path:draftApi+'/source-review',query:{version:'2'}},
  ]);
  for(const view of [passive,compared,next]){
    const back=link(view,'Back to exact report review');
    assert.equal(back.path,opened.path);
    assert.ok(back.query.reviewRoster===opened.query.reviewRoster,'original roster must survive, unchanged');
    assert.deepEqual(link(await f.review(back.query),'Back to class report roster'),{path:base,query:discovered});
  }
  const withoutAttendance=fixture({permissions:sourceGrants,released:true});
  await assert.rejects(withoutAttendance.sources({...source.query,compareAttendance:'true'}),denied);
  assert.ok(!withoutAttendance.paths().includes(draftApi+'/source-review'));
  const canDraftNow=fixture({permissions:[...sourceGrants,'reports.cards.draft'],released:true});
  assert.deepEqual(link(await canDraftNow.sources(source.query),'Back to exact report review'),{path:draft+'/review',query:{}});
});

test('invalid or absent roster navigation never changes exact source reads or comparison authority',async()=>{
  const f=fixture({permissions:[...sourceGrants,'attendance.read'],released:true});
  const source=link(await f.review({}),'Review sources for released version 2');
  assert.deepEqual(Object.keys(source.query),['review']);
  const valid=link(await f.list(),'Review report card').query.reviewRoster;
  const another=fixture({permissions:sourceGrants,released:true,session:'different-source-test-session'});
  const different=link(await another.list(),'Review report card').query.reviewRoster;
  for(const reviewRoster of [undefined,[valid,valid],'a'.repeat(1701),different]){
    const before=f.received.length;
    const passive=await f.sources({...source.query,reviewRoster});
    assert.deepEqual(link(passive,'Back to exact report review'),{path:draft+'/review',query:{}});
    assert.doesNotMatch(passive,/name="reviewRoster"/);
    assert.deepEqual(f.received.slice(before),[
      {path:'/api/v1/me/schools',query:{}},{path:draftApi+'/source-review',query:{version:'2'}},
    ]);
  }
  const before=f.received.length;
  await assert.rejects(f.sources({...source.query,reviewRoster:valid,compareAttendance:'false'}),denied);
  assert.equal(f.received.length,before);
  await assert.rejects(f.sources({...source.query,reviewRoster:valid,review:['duplicated','source']}),denied);
  assert.equal(f.received.length,before);
});

test('an expired original roster ticket drops only navigation while a fresh exact released source remains usable',async(t)=>{
  const f=fixture({permissions:[...sourceGrants,'attendance.read'],released:true});
  const expiredRoster=link(await f.list(),'Review report card').query.reviewRoster;
  t.mock.timers.enable({apis:['Date'],now:Date.now()+482_000});
  const fresh=link(await f.review({}),'Review sources for released version 2');
  const compared=await f.sources({...fresh.query,reviewRoster:expiredRoster,compareAttendance:'true'});
  assert.match(compared,/Captured attendance rows match/);
  assert.deepEqual(link(compared,'Back to exact report review'),{path:draft+'/review',query:{}});
  assert.deepEqual(link(compared,'Back to source review without comparing'),fresh);
});

test('from an explicit comparison the exact immutable snapshot offers a passive return to the same released sources',async()=>{
  const f=fixture({permissions:[...sourceGrants,'attendance.read','reports.cards.draft'],released:true});
  const source=link(await f.review({}),'Review sources for released version 2');
  const compared=await f.sources({...source.query,compareAttendance:'true'});
  assert.match(compared,/Captured attendance rows match/);
  const snapshot=link(compared,'Open saved draft version 2');
  const before=f.received.length;
  const actual=await f.compose(snapshot.query);
  assert.match(actual,/Draft version 2/);
  assert.match(actual,/Synthetic original class/);
  assert.doesNotMatch(actual,/Synthetic draft form|Draft version 3/);
  const back=link(actual,'Back to released report source review');
  assert.deepEqual(back,source);
  assert.deepEqual(f.received.slice(before),[
    {path:'/api/v1/me/schools',query:{}},{path:draftApi+'/context',query:{}},{path:draftApi,query:{version:'2'}},
  ]);
  const passive=await f.sources(back.query);
  assert.match(passive,/Attendance records have not been compared on this view/);
  assert.doesNotMatch(passive,/Captured attendance rows match/);
  assert.deepEqual(f.received.at(-1),{path:draftApi+'/source-review',query:{version:'2'}});
});

test('only fresh same-session same-version source context with current grants can affect saved draft navigation',async(t)=>{
  const grants=[...sourceGrants,'reports.cards.draft'];
  const ready=fixture({permissions:grants,released:true});
  const original=link(await ready.review({}),'Review sources for released version 2');
  const opened=link(await ready.sources(original.query),'Open saved draft version 2');
  const same=opened.query;
  assert.deepEqual(Object.keys(same),['version','fromReleasedSource']);
  const denyGrant=fixture({permissions:['reports.cards.draft'],released:true});
  const otherSession=fixture({permissions:grants,released:true,session:'different-report-draft-session'});
  for(const [f,query,version] of [
    [ready,{version:'2'},'2'],
    [ready,{...same,fromReleasedSource:[same.fromReleasedSource,same.fromReleasedSource]},'2'],
    [ready,{...same,version:'1'},'1'],
    [denyGrant,same,'2'],
    [otherSession,same,'2'],
  ] as const){
    const before=f.received.length;
    const html=await f.compose(query as Query);
    assert.match(html,new RegExp('Draft version '+version));
    assert.doesNotMatch(html,/Back to released report source review/);
    assert.deepEqual(link(html,'Back to report card drafts'),{path:base,query:{}});
    assert.deepEqual(f.received.slice(before),[
      {path:'/api/v1/me/schools',query:{}},{path:draftApi+'/context',query:{}},{path:draftApi,query:{version}},
    ]);
  }
  const unpublished=fixture({permissions:grants,released:true,sourceStatus:404});
  const old=link(await unpublished.compose(same),'Back to released report source review');
  await assert.rejects(unpublished.sources(old.query),denied);
  assert.deepEqual(unpublished.received.at(-1),{path:draftApi+'/source-review',query:{version:'2'}});
  t.mock.timers.enable({apis:['Date'],now:Date.now()+482_000});
  const expired=await ready.compose(same);
  assert.deepEqual(link(expired,'Back to report card drafts'),{path:base,query:{}});
  assert.doesNotMatch(expired,/Back to released report source review/);
});

test('incomplete report review hides private draft and controls, keeping the exact read-only scheduled-handoff retry', async()=>{
  const permissions=['reports.cards.draft','reports.cards.publish'];
  const pin={scheduleVersion:'2',scheduleReviewRevision:'4'};
  const scheduleContext={version:2,reviewRevision:4};
  const envelope=[
    {reviewStatus:202}, {reviewStatus:206}, {reviewRange:true},
    {reviewStatus:503}, {reviewStatus:new DOMException('Private timeout detail','TimeoutError')},
  ] as const;
  for(const trouble of envelope){
    const unavailable=fixture({permissions,scheduleContext,...trouble});
    const html=await unavailable.review({...fromDiscovery,...pin,other:'must not propagate'});
    assert.match(html,/Review status temporarily unavailable/);
    assert.doesNotMatch(html,/Synthetic learner|Historical original class|Version 2|Synthetic review form|Manage release schedule|Private (?:review|timeout)|must not propagate/);
    const read=link(html,'Try checking report review again');
    assert.deepEqual(read,{path:draft+'/review',query:{...pin,...fromDiscovery}});
    assert.deepEqual(unavailable.paths(),['/api/v1/me/schools',draftApi+'/review']);

    const fresh=fixture({permissions,scheduleContext});
    assert.match(await fresh.review(read.query),/Synthetic review form/);
    const changed=fixture({permissions,scheduleContext:{version:3,reviewRevision:5}});
    const changedHtml=await changed.review(read.query);
    assert.match(changedHtml,/This release handoff needs a fresh review/);
    assert.doesNotMatch(changedHtml,/Synthetic review form/);
  }
  const reviewOnly=['reports.cards.publish'];
  const seed=fixture({permissions:reviewOnly});
  const ticket=link(await seed.list(),'Review report card').query.reviewRoster;
  const reviewOnlyOutage=fixture({permissions:reviewOnly,reviewStatus:503});
  const verified=await reviewOnlyOutage.review({...pin,reviewRoster:ticket});
  const verifiedRetry=link(verified,'Try checking report review again');
  assert.deepEqual(verifiedRetry,{path:draft+'/review',query:{...pin,reviewRoster:ticket}});
  assert.deepEqual(reviewOnlyOutage.paths(),['/api/v1/me/schools',draftApi+'/review']);
  const otherSession=fixture({permissions:reviewOnly,session:'changed-synthetic-session',reviewStatus:503});
  assert.deepEqual(link(await otherSession.review(verifiedRetry.query),'Try checking report review again'),
    {path:draft+'/review',query:pin});
  for(const reviewStatus of [403,404]){
    await assert.rejects(fixture({permissions,reviewStatus}).review(pin),denied);
  }
  await assert.rejects(fixture({permissions,reviewStatus:401}).review(pin),redirect);
  const malformed=fixture({permissions,reviewStatus:503});
  await assert.rejects(malformed.review({scheduleVersion:['2','2'],scheduleReviewRevision:'4'}),denied);
  assert.deepEqual(malformed.paths(),['/api/v1/me/schools']);
});


test('terminal report review reload preserves the verified original page and drops its one-action schedule handoff',async()=>{
  const options={permissions:['reports.cards.publish'],scheduleContext:{version:2,reviewRevision:4}} as const;
  const publishing=fixture({permissions:[...options.permissions],scheduleContext:options.scheduleContext,reviewOutcome:'unconfirmed'});
  const opened=link(await publishing.list(),'Review report card');
  const reviewRoster=opened.query.reviewRoster;
  const before=publishing.received.length;
  const terminal=await publishing.review({...opened.query,scheduleVersion:'2',scheduleReviewRevision:'4'});
  assert.match(terminal,/role="alert"[^>]*>Safe terminal review result/);
  assert.match(terminal,/<fieldset[^>]* disabled=""/);
  const reload=link(terminal,'Reload review status');
  assert.deepEqual(reload,{path:draft+'/review',query:{reviewRoster}});
  assert.deepEqual(publishing.paths().slice(before),[
    '/api/v1/me/schools',draftApi+'/review',draftApi+'/schedule/availability',
  ]);
  const refreshed=fixture({permissions:[...options.permissions],scheduleContext:{version:2,reviewRevision:5}});
  const refreshedHtml=await refreshed.review(reload.query);
  assert.doesNotMatch(refreshedHtml,/release handoff needs a fresh review/);
  const back=link(refreshedHtml,'Back to class report roster');
  assert.deepEqual(back,{path:base,query:discovered});
  await refreshed.list(back.query);
  assert.deepEqual(refreshed.received.filter(({path})=>path===rosterApi),[
    {path:rosterApi,query:{limit:'25',after}},
  ]);
});

test('terminal reload keeps only existing safe draft navigation and rejects an unverified publisher ticket',async()=>{
  const draftEditor=fixture({permissions:['reports.cards.draft','reports.cards.approve'],reviewOutcome:'conflict'});
  const verified=link(await draftEditor.review({...fromDiscovery,extra:'https://example.invalid'}),'Reload review status');
  assert.deepEqual(verified,{path:draft+'/review',query:fromDiscovery});
  const wrongTerm=link(await draftEditor.review({...fromDiscovery,roster:id(90)+'~'+classroom}),'Reload review status');
  assert.deepEqual(wrongTerm,{path:draft+'/review',query:{}});
  const permissions=['reports.cards.publish'];
  const origin=fixture({permissions});
  const {reviewRoster}=link(await origin.list(),'Review report card').query;
  for(const [f,query] of [
    [fixture({permissions,reviewOutcome:'conflict'}),{reviewRoster:'invalid'}],
    [fixture({permissions,reviewOutcome:'conflict'}),{reviewRoster:[reviewRoster,reviewRoster]}],
    [fixture({permissions,reviewOutcome:'conflict',session:'different-signed-session'}),{reviewRoster}],
  ] as const){
    const html=await f.review(query as Query);
    assert.deepEqual(link(html,'Reload review status'),{path:draft+'/review',query:{}});
    assert.deepEqual(link(html,'Back to report card review list'),{path:base,query:{}});
    assert.deepEqual(f.paths(),['/api/v1/me/schools',draftApi+'/review',draftApi+'/schedule/availability']);
  }
});

test('same class label and term in distinct sections have distinct accessible exact-roster links',async()=>{
  const other={...defaultCohort,classId:id(32),cursor:term+'~'+id(32),section:'B'};
  const f=fixture({cohorts:[defaultCohort,other]});
  const html=await f.list({cohortAfter});
  const rosterLinks=[...html.matchAll(/<a [^>]*aria-label="([^"]+)"[^>]*>View class roster<[\/]a>/g)];
  assert.deepEqual(rosterLinks.map(([,name])=>name),[
    'View class roster: Grade 5, Section A, Term one, 2026',
    'View class roster: Grade 5, Section B, Term one, 2026',
  ]);
  assert.deepEqual(rosterLinks.map(([tag])=>{
    const match=/href="([^"]+)"/.exec(tag);
    assert.ok(match);
    const url=new URL(match[1].replaceAll('&amp;','&'),origin);
    return {path:url.pathname,query:Object.fromEntries(url.searchParams)};
  }),[
    {path:base,query:{cohort:defaultCohort.cursor,cohortAfter}},
    {path:base,query:{cohort:other.cursor,cohortAfter}},
  ]);
  assert.deepEqual(f.received,[{path:'/api/v1/me/schools',query:{}},{path:cohortApi,query:{limit:'25',after:cohortAfter}}]);
});

test('a drafter can read released sources and return through exact review and draft to the originating class roster page',async()=>{
  const f=fixture({permissions:[...sourceGrants,'reports.cards.draft'],released:true});
  const direct=link(await f.review(fromDiscovery),'Review sources for released version 2');
  assert.equal(direct.path,draft+'/review/released-sources');
  assert.deepEqual({...direct.query,review:'selection'},{review:'selection',...fromDiscovery});
  const before=f.received.length;
  const source=await f.sources(direct.query);
  assert.match(source,/Released version 2/);
  assert.deepEqual(f.received.slice(before),[{path:'/api/v1/me/schools',query:{}},
    {path:draftApi+'/source-review',query:{version:'2'}}]);
  const back=link(source,'Back to exact report review');
  assert.deepEqual(back,{path:draft+'/review',query:fromDiscovery});
  const backDraft=link(await f.review(back.query),'Back to report card draft');
  assert.deepEqual(backDraft,{path:draft,query:fromDiscovery});
  assert.deepEqual(link(await f.compose(backDraft.query),'Back to class report roster'),{path:base,query:discovered});
});


test('draft source Back relays no malformed or wrong-term hints and the draft still verifies current class',async()=>{
  const f=fixture({permissions:[...sourceGrants,'attendance.read','reports.cards.draft'],released:true});
  const source=link(await f.review(fromDiscovery),'Review sources for released version 2');
  const reviewOnly={path:draft+'/review',query:{}};
  for(const hint of [{rosterAfter:after},{...fromDiscovery,rosterAfter:[after,after]},
    {...fromDiscovery,roster:id(99)+'~'+classroom},{...fromDiscovery,rosterCohortAfter:'bad'}]){
    const html=await f.sources({review:source.query.review,...hint});
    assert.match(html,/Released version 2/);
    assert.deepEqual(link(html,'Back to exact report review'),reviewOnly);
  }
  const withoutDraft=fixture({permissions:[...sourceGrants,'attendance.read'],released:true});
  assert.deepEqual(link(await withoutDraft.sources(source.query),'Back to exact report review'),reviewOnly);
  const otherClass={...fromDiscovery,roster:term+'~'+id(99)};
  const back=link(await f.sources({review:source.query.review,...otherClass}),'Back to exact report review');
  assert.deepEqual(back.query,otherClass);
  const composer=link(await f.review(back.query),'Back to report card draft');
  const draftView=await f.compose(composer.query);
  assert.deepEqual(link(draftView,'Back to report card drafts'),{path:base,query:{}});
  const direct=await f.sources(source.query);
  assert.doesNotMatch(direct,/name="roster(?:After|CohortAfter)?"/);
  const saved=link(direct,'Open saved draft version 2');
  assert.deepEqual(saved.query,{version:'2',fromReleasedSource:source.query.review});
  const active=await f.sources({...source.query,compareAttendance:'true'});
  assert.deepEqual(link(active,'Back to exact report review'),reviewOnly);
  assert.deepEqual(link(active,'Back to source review without comparing').query,{review:source.query.review});
});


test('incomplete explicit attendance comparisons cannot establish a match, difference or release fact',async context=>{
  for(const [name,marker,envelope] of [
    ['accepted comparison','CAPTURED_ROWS_MATCH',{status:202}],
    ['partial comparison','CAPTURED_ROWS_DIFFER',{status:206}],
    ['partial comparison with range','CAPTURED_ROWS_MATCH',{status:206,headers:{'Content-Range':'bytes 0-10/100'}}],
    ['range-marked comparison','CAPTURED_ROWS_MATCH',{status:200,headers:{'Content-Range':'bytes 0-10/100'}}],
  ] as const){
    await context.test(name,async()=>{
      const payload={version:releasedVersion,examSources:'NOT_INCLUDED',attendanceSources:marker};
      const f=fixture({permissions:[...sourceGrants,'attendance.read'],released:true,sourceStatus:Response.json(payload,envelope)});
      const review=link(await f.list(),'Review report card');
      const source=link(await f.review(review.query),'Review sources for released version 2');
      const before=f.received.length;
      const html=await f.sources({...source.query,compareAttendance:'true'});
      assert.match(html,/Attendance comparison could not be verified/);
      assert.match(html,/No attendance match or difference was established/);
      assert.doesNotMatch(html,/Captured attendance rows (match|differ)|Released version [23]|Compare captured attendance|Open saved draft version|Exam source references/);
      const passive=link(html,'Back to source review without comparing');
      assert.deepEqual(passive,source);
      assert.deepEqual(link(html,'Back to exact report review'),review);
      assert.deepEqual(f.received.slice(before),[
        {path:'/api/v1/me/schools',query:{}},{path:draftApi+'/source-review',query:{version:'2',compareAttendance:'true'}},
      ]);
      f.setSourceStatus(200);
      const restored=await f.sources(passive.query);
      assert.match(restored,/Attendance records have not been compared/);
      assert.deepEqual(f.received.at(-1),{path:draftApi+'/source-review',query:{version:'2'}});
      const verified=await f.sources({...passive.query,compareAttendance:'true'});
      assert.match(verified,/Captured attendance rows match/);
      assert.deepEqual(f.received.at(-1),{path:draftApi+'/source-review',query:{version:'2',compareAttendance:'true'}});
    });
  }
});

test('a partial ordinary report cohort cannot expose a choice or load a roster, and retry retains exactly both cursors', async () => {
  const exactReads = [{path:'/api/v1/me/schools',query:{}},{path:cohortApi,query:{limit:'25',after:cohortAfter}}];
  for (const faulty of [
    () => Response.json([],{status:206}),
    () => Response.json([defaultCohort],{status:202}),
    () => Response.json([defaultCohort],{headers:{'Content-Range':'items 0-0/2'}}),
    () => Response.json([{...defaultCohort,cursor:learner}]),
    () => new Response(null,{status:503}),
  ]) {
    const f=fixture();
    f.setCohortReply(faulty);
    const unavailable=await f.list();
    assert.match(unavailable,/Class and term choices could not be verified/);
    assert.doesNotMatch(unavailable,/Grade 5|Synthetic learner|View class roster|Open private report draft|No available classes|First page|Next page/);
    assert.deepEqual(f.received.splice(0),exactReads);
    const retry=link(unavailable,'Retry this exact report-card page');
    assert.deepEqual(retry,{path:base,query:discovered});
    f.setCohortReply();
    const restored=await f.list(retry.query);
    assert.match(restored,/Synthetic learner/);
    assert.deepEqual(f.received,[...exactReads,{path:rosterApi,query:{limit:'25',after}}]);
  }
  const initial=fixture();
  initial.setCohortReply(()=>Response.json([],{status:206}));
  assert.deepEqual(link(await initial.list({cohortAfter}),'Retry this exact report-card page'),{path:base,query:{cohortAfter}});
  assert.deepEqual(initial.received,exactReads);
});

test('a partial exact class report roster hides student controls without claiming absence; complete empty still means empty', async () => {
  const privateRow = {studentId:learner,studentName:target.studentName};
  const exactReads = [{path:'/api/v1/me/schools',query:{}},{path:cohortApi,query:{limit:'25',after:cohortAfter}},
    {path:rosterApi,query:{limit:'25',after}}];
  for (const faulty of [
    () => Response.json([privateRow],{status:206}),
    () => Response.json([],{headers:{'Content-Range':'items 0-0/2'}}),
    () => new Response('{',{headers:{'Content-Type':'application/json'}}),
  ]) {
    const f=fixture({permissions:['reports.cards.publish']});
    f.setRosterReply(faulty);
    const unavailable=await f.list();
    assert.match(unavailable,/Class report roster could not be verified/);
    assert.doesNotMatch(unavailable,/Grade 5|Synthetic learner|Review report card|No private drafts|First page|Next page/);
    assert.deepEqual(f.received.splice(0),exactReads);
    f.setRosterReply(()=>Response.json([]));
    const retry=link(unavailable,'Retry this exact report-card page');
    assert.deepEqual(retry,{path:base,query:discovered});
    assert.match(await f.list(retry.query),/No private drafts are available for review on this page/);
    assert.deepEqual(f.received,exactReads);
  }
  const empty=fixture();
  empty.setCohortReply(()=>Response.json([]));
  assert.match(await empty.list({cohortAfter}),/No available classes and terms are listed on this page/);
  await assert.rejects(empty.list(discovered),(error)=>error===denied);
});

test('reason-specific staff permission denial is preserved before or during scoped report discovery', async () => {
  const membershipPath='/api/v1/me/schools';
  for (const status of [401,403,404]) {
    for (const stage of ['cohort','roster'] as const) {
      const f=fixture();
      const response=()=>new Response(null,{status});
      if (stage==='cohort') f.setCohortReply(response); else f.setRosterReply(response);
      await assert.rejects(f.list(),(error)=>error===(status===401?redirect:denied));
      assert.deepEqual(f.paths(),stage==='cohort'?[membershipPath,cohortApi]:[membershipPath,cohortApi,rosterApi]);
    }
  }
  const noPermission=fixture({permissions:['academics.read']});
  await assert.rejects(noPermission.list(),(error)=>error===denied);
  assert.deepEqual(noPermission.paths(),[membershipPath]);
});

test('ordinary approve-only staff can reread the exact review after losing an unrelated academic read grant',async()=>{
  const approve='reports.cards.approve';
  const richer=fixture({permissions:[approve,'academics.read'],released:true});
  const bookmarked=link(await richer.list(),'Review report card');
  assert.equal(bookmarked.path,draft+'/review');
  assert.deepEqual(Object.keys(bookmarked.query),['reviewRoster']);
  const currentReads=['/api/v1/me/schools',draftApi+'/review'];

  const outage=fixture({permissions:[approve],reviewStatus:503,released:true});
  const unavailable=await outage.review({...bookmarked.query,unverifiedNavigation:'must not propagate'});
  const retry=link(unavailable,'Try checking report review again');
  assert.deepEqual(retry,bookmarked);
  assert.match(unavailable,/Review status temporarily unavailable/);
  assert.doesNotMatch(unavailable,/Synthetic learner|review sources for released|Back to report card draft|Manage release schedule|must not propagate/i);
  assert.deepEqual(outage.paths(),currentReads);

  const fresh=fixture({permissions:[approve],released:true});
  const panel=await fresh.review(retry.query);
  assert.match(panel,/Synthetic learner/);
  assert.match(panel,/Review status/);
  assert.doesNotMatch(panel,/Review status temporarily unavailable|Review sources for released version|Back to report card draft|Manage release schedule/);
  assert.deepEqual(fresh.paths(),currentReads);
  assert.deepEqual(link(panel,'Back to class report roster'),{path:base,query:discovered});

  // Losing the last ordinary review capability is a distinct denial, not a retry.
  const noReview=fixture({permissions:['academics.read'],reviewStatus:503,released:true});
  await assert.rejects(noReview.review(retry.query),denied);
  assert.deepEqual(noReview.paths(),['/api/v1/me/schools']);
});

for (const [label, outage] of [
  ['rate limit', 429],
  ['network loss', new TypeError('Synthetic private upstream failure')],
  ['request interruption', new DOMException('Synthetic private upstream failure', 'AbortError')],
] as const) {
  test('publish-only first report review keeps exact read-only recovery after '+label,async()=>{
    const publish='reports.cards.publish';
    const context={version:1,reviewRevision:1};
    const membershipPath='/api/v1/me/schools';
    const scopedReview=draftApi+'/review';
    const healthy=fixture({permissions:[publish],scheduleContext:context});
    const selected=link(await healthy.list(),'Review report card');
    assert.equal(selected.path,draft+'/review');
    assert.deepEqual(Object.keys(selected.query),['reviewRoster']);

    const failed=fixture({permissions:[publish],scheduleContext:context,reviewStatus:outage});
    const unavailable=await failed.review({...selected.query,otherQuery:'Synthetic unrelated navigation'});
    assert.match(unavailable,/Review status temporarily unavailable/);
    assert.doesNotMatch(unavailable,/Synthetic learner|Synthetic private upstream|Synthetic unrelated navigation|Synthetic review form|Manage release schedule/);
    const retry=link(unavailable,'Try checking report review again');
    assert.deepEqual(retry,selected);
    assert.deepEqual(failed.paths(),[membershipPath,scopedReview]);

    const fresh=fixture({permissions:[publish],scheduleContext:context});
    const exact=await fresh.review(retry.query);
    assert.match(exact,/Synthetic learner/);
    assert.match(exact,/<dt>Current draft<\/dt><dd>Version 1<\/dd><dt>Approved<\/dt><dd>Version 1<\/dd><dt>Released<\/dt><dd>None<\/dd>/);
    assert.match(exact,/Synthetic review form/);
    assert.deepEqual(link(exact,'Back to class report roster'),{path:base,query:discovered});
    assert.deepEqual(fresh.paths(),[membershipPath,scopedReview,draftApi+'/schedule/availability']);

    const revoked=fixture({permissions:[],scheduleContext:context,reviewStatus:outage});
    await assert.rejects(revoked.review(retry.query),denied);
    assert.deepEqual(revoked.paths(),[membershipPath]);
    for (const status of [401,403,404]) {
      const refused=fixture({permissions:[publish],scheduleContext:context,reviewStatus:status});
      await assert.rejects(refused.review(retry.query),status===401?redirect:denied);
      assert.deepEqual(refused.paths(),[membershipPath,scopedReview]);
    }
  });
}
