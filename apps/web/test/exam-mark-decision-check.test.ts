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
const id=(n:number)=>'d73b0000-0000-4000-8000-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'exam-school',displayName:'Exam school'};
const origin='http://127.0.0.1:8080', actor='synthetic-exam-decision-actor', key=new Uint8Array(32).fill(19);
const review='exams.marks.approve', publish='exams.marks.publish', enter='exams.marks.enter';
const exam={id:id(7),title:'Fictional Algebra',examOn:'2026-12-02',classLabel:'Grade 5',section:'A',subjectLabel:'Algebra',state:'PUBLISHED',maximumPoints:40};
const learner={studentId:id(11),studentName:'Private fixture learner'};
const current={status:'SCORED',points:32.5,maximumPoints:40,version:2,revision:4,approvedVersion:null,releasedVersion:1};
const approve={...current,revision:5,approvedVersion:2};
const released={...approve,revision:6,releasedVersion:2};
const sessionAfter=id(6),after=id(10);
const member='/api/v1/me/schools',base='/api/v1/schools/'+school.id, exams=base+'/exam-mark-sessions';
const roster=base+'/exam-sessions/'+exam.id+'/mark-roster';
const modePath=base+'/exam-sessions/'+exam.id+'/mark-roster-mode';
const mark=base+'/exam-sessions/'+exam.id+'/students/'+learner.studentId+'/mark';
const expected=[member,exams+'?limit=26&after='+sessionAfter,roster+'?limit=26&after='+after,mark];
const verifiedSource=[...expected,roster+'?limit=26&after='+after];
const selectionQuery={exam:exam.id,sessionAfter,after,student:learner.studentId};
const denied=new Error('Synthetic out of scope'), signIn=new Error('Synthetic sign-in');
const main='app/workspace/[schoolId]/exam-marks/page.tsx', status='app/workspace/[schoolId]/exam-marks/decision-check/page.tsx';
type Options={actor:string;roles:string[];examRows:unknown[];studentRows:unknown[];
  mark:unknown;markStatus:number;markHeaders?:HeadersInit;examStatus:number;rosterStatus:number;
};
type Page=(arg:{params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string>>})=>Promise<ReactNode>;
function fixture(options:Partial<Options>={}){
  const settings:Options={actor,roles:[review,publish],examRows:[exam],studentRows:[learner],mark:current,
    markStatus:200,examStatus:200,rosterStatus:200,...options};
  let links:Record<string,string>|undefined;
  const calls:string[]=[],cache=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,init)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(init?.method,'GET');
    assert.equal(init?.cache,'no-store');
    assert.equal(init?.body,undefined);
    assert.equal(new Headers(init.headers).get('Authorization'),'Bearer '+settings.actor);
    if(url.pathname===modePath){assert.equal(url.search,'');return Response.json({schoolId:school.id,examId:exam.id,mode:'LEGACY',firstAvailable:false,recordedAvailable:false},{headers:{'Cache-Control':'no-store'}});}
    calls.push(url.pathname+url.search);
    switch(url.pathname){
      case member:return Response.json([{...school,permissions:settings.roles}]);
      case exams:return Response.json(settings.examRows,{status:settings.examStatus});
      case roster:return Response.json(settings.studentRows,{status:settings.rosterStatus});
      case mark:return Response.json(settings.mark,{status:settings.markStatus,headers:settings.markHeaders});
      default:throw new Error('Unplanned synthetic endpoint '+url.pathname);
    }
  };
  function load(file:string):Record<string,unknown>{
    const old=cache.get(file);if(old)return old;
    const compiled=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,compilerOptions:{
      module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0',
    }});
    assert.deepEqual(compiled.diagnostics,[]);
    const mod={exports:{}};cache.set(file,mod.exports);
    compileFunction(compiled.outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw signIn;}};
      if(name==='next/link')return ({href,children}:{href:string;children?:ReactNode})=>createElement('a',{href},children);
      if(name.endsWith('.module.css'))return {};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>settings.actor,key:()=>key};
      if(path===resolve(web,'app/workspace/[schoolId]/exam-marks/forms'))return {
        ExamMarksRosterNavigation:({className,children}:{className:string;children:ReactNode})=>createElement('div',{className},children),
        MarkEditor:({decisionChecks}:{decisionChecks:Record<string,string>})=>{
        links=decisionChecks;return createElement('p',null,'Rendered exact synthetic editor');
      }};
      if(path===resolve(web,'app/workspace/[schoolId]/exam-marks/scale-picker'))return {MarkPolicySetup:()=>null};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const render=async(file:string,query:Record<string,string>,schoolId=school.id)=>{
    const page=load(resolve(web,file)).default as Page;
    return renderToStaticMarkup(await page({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(query)}));
  };
  return {calls,settings,source:()=>render(main,selectionQuery),decision:(selection:string,schoolId?:string)=>render(status,{selection},schoolId),
    exactPath(action:string){assert.ok(links?.[action]);return new URL(links[action],origin);},
    links:()=>links,
  };
}
const currentSelection=(path:URL)=>path.searchParams.get('selection')!;

test('the authorized mark review reproves the roster before offering a check; the later observation proves only current same-version state',async()=>{
  const f=fixture();
  await f.source();
  const approval=f.exactPath('APPROVE'), selection=currentSelection(approval);
  assert.equal(approval.pathname,'/workspace/'+school.id+'/exam-marks/decision-check');
  assert.deepEqual([...approval.searchParams.keys()],['selection']);
  assert.doesNotMatch(approval.href,new RegExp(learner.studentId));
  assert.deepEqual(f.calls,verifiedSource);
  assert.deepEqual(Object.keys(f.links()??{}),['APPROVE']);
  f.settings.mark=approve;
  const html=await f.decision(selection);
  assert.match(html,/Reviewed mark version 2 is currently recorded as approved/);
  assert.match(html,/does not establish who made the decision/);
  assert.match(html,/It did not retry the change or verify notification delivery/);
  assert.doesNotMatch(html,/Private fixture learner|32\.5|Fictional Algebra|Check this exact decision again/);
  const href=html.match(/href="([^"]+)"[^>]*>Back to the selected mark<[/]a>/)?.[1];
  assert.ok(href);
  assert.deepEqual(Object.fromEntries(new URL(href.replaceAll('&amp;','&'),origin).searchParams),selectionQuery);
  assert.deepEqual(f.calls,[...verifiedSource,...expected]);
});

test('a newer current mark or contradictory points/maximum never confirms the earlier reviewed decision',async()=>{
  const f=fixture({mark:approve});
  await f.source();
  const selection=currentSelection(f.exactPath('RELEASE'));
  f.settings.mark=released;
  assert.match(await f.decision(selection),/Reviewed mark version 2 is currently recorded as released/);
  f.settings.mark={...released,revision:7,version:3,approvedVersion:null,points:31};
  const later=await f.decision(selection);
  assert.match(later,/A newer mark is current/);
  assert.match(later,/does not establish the earlier decision for reviewed version 2/);
  assert.doesNotMatch(later,/recorded as released|Current version 3|31 \/ 40/);
  for(const settings of [{mark:approve},{mark:{...released,points:32.75}},{mark:{...released,maximumPoints:38}},
    {mark:released,examRows:[{...exam,state:'DRAFT'}]}]){
    f.settings.mark=released;f.settings.examRows=[exam];
    Object.assign(f.settings,settings);
    const html=await f.decision(selection);
    assert.match(html,/current records do not confirm the reviewed release/);
    assert.doesNotMatch(html,/currently recorded as released|32\.75|Private fixture learner/);
  }
});

test('action-specific fresh authority, tenant and roster fence the exact decision check',async()=>{
  const ready=fixture();
  await ready.source();
  const selection=currentSelection(ready.exactPath('APPROVE'));
  for(const settings of [{roles:[enter,publish]},{actor:'a-different-session'}]){
    const f=fixture(settings);
    await assert.rejects(f.decision(selection),denied);
    assert.deepEqual(f.calls,[member]);
  }
  await assert.rejects(fixture().decision(selection,id(99)),denied);
  const noSession=fixture({examRows:[]});
  await assert.rejects(noSession.decision(selection),denied);
  assert.deepEqual(noSession.calls,expected.slice(0,2));
  const noRoster=fixture({studentRows:[{...learner,studentId:id(12)}]});
  await assert.rejects(noRoster.decision(selection),denied);
  assert.deepEqual(noRoster.calls,expected.slice(0,3));
  for(const status of [401,403,404]){
    const f=fixture({markStatus:status});
    await assert.rejects(f.decision(selection),status===401?signIn:denied);
    assert.deepEqual(f.calls,expected);
  }
});

test('partial and out-of-order reads do not produce a decision or reveal new mark content',async()=>{
  const ready=fixture();
  await ready.source();
  const selection=currentSelection(ready.exactPath('APPROVE'));
  for(const settings of [{markStatus:206},{markStatus:202},{markStatus:503},{markHeaders:{'Content-Range':'items 0-0/8'}},
    {examStatus:202},{examRows:[exam,exam]},{rosterStatus:206},{studentRows:[learner,learner]}]){
    const f=fixture({mark:approve,...settings});
    const html=await f.decision(selection);
    assert.match(html,/The exact mark decision could not be checked right now/);
    assert.match(html,/Check this exact decision again/);
    assert.doesNotMatch(html,/currently recorded as approved|Private fixture learner|32\.5/);
  }
  const badSource=fixture({markStatus:206});
  const html=await badSource.source();
  assert.match(html,/This mark could not be checked right now/);
  assert.doesNotMatch(html,/No mark recorded for this student|Rendered exact synthetic editor/);
  assert.deepEqual(badSource.calls,expected);
});
