import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {sealMySurvey} from '../lib/my-staff-survey-ticket.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const school='0a30c4a2-9d34-4df3-9c46-d34b2e50a024',survey='df62e984-fa6c-4982-b3e2-77385dae6ac7';
const unrelated='ab62e984-fa6c-4982-b3e2-77385dae6ac7';
const token='synthetic-current-staff-session',origin='http://127.0.0.1:8080',key=new Uint8Array(32).fill(52);
const schoolApi='/api/v1/schools/'+school;
const membership='/api/v1/me/schools',capabilities=schoolApi+'/staff-surveys/capabilities';
const ballotApi=schoolApi+'/my-staff-surveys/'+survey,aggregateApi=schoolApi+'/staff-surveys/'+survey+'/results';
const ballotReads=[membership,capabilities,ballotApi];
const recheckedBallotReads=[...ballotReads,membership,capabilities];
const canonicalHref='/workspace/'+school+'/staff-surveys/results/'+survey;
const closed={id:survey,title:'Exact synthetic vote',state:'CLOSED',submitted:false,questions:[],
  privacyNotice:'Synthetic confidential notice'};
const nativeHeaders={'Content-Type':'application/json','Cache-Control':'no-store'};

function fixture(options:{permissions?:string[];canReadResults?:boolean;withdrawAfterBallot?:boolean;ballot?:()=>Response}={}){
  const calls:string[]=[],modules=new Map<string,Record<string,unknown>>();
  let canReadResults=options.canReadResults??true;
  const request:typeof fetch=async(url,init)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);assert.equal(url.search,'');
    assert.equal(init?.method,'GET');assert.equal(init?.body,undefined);assert.equal(init?.cache,'no-store');
    assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname);
    if(url.pathname===membership)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic School',
      permissions:options.permissions??['surveys.respond','surveys.results.read']}]);
    if(url.pathname===capabilities)return Response.json({canManage:false,canRespond:true,canReadResults,
      privacyNotice:closed.privacyNotice,authorGuidance:'Synthetic guidance'},{headers:nativeHeaders});
    if(url.pathname===ballotApi){
      if(options.withdrawAfterBallot)canReadResults=false;
      return options.ballot?.()??Response.json(closed,{headers:nativeHeaders});
    }
    if(url.pathname===aggregateApi)return Response.json({id:survey,title:'Synthetic released aggregate',
      privacyNotice:closed.privacyNotice,questions:[{questionIndex:0,prompt:'Synthetic choice question',
        status:'SUPPRESSED',counts:null}]},{headers:nativeHeaders});
    throw Error('Unexpected synthetic read: '+url.pathname);
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const mod={exports:{}};
    modules.set(file,mod.exports);
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw Error('Synthetic not found');},redirect:()=>{throw Error('Synthetic redirect');}};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,key:()=>key};
      if(path.endsWith('/homework/frame'))return {HomeworkFrame:()=>null};
      if(path.endsWith('/my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(path.endsWith('/my-staff-surveys/ballot'))return {ConfidentialBallot:()=>null};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,request,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  async function ballotPage(selection:string){
    const page=load(resolve(web,'app/workspace/[schoolId]/my-staff-surveys/page.tsx')) as
      typeof import('../app/workspace/[schoolId]/my-staff-surveys/page');
    const element=await page.default({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve({selection})});
    return renderToStaticMarkup(element.props.children);
  }
  async function resultsPage(href:string){
    assert.equal(href,canonicalHref);
    const page=load(resolve(web,'app/workspace/[schoolId]/staff-surveys/results/[surveyId]/page.tsx')) as
      typeof import('../app/workspace/[schoolId]/staff-surveys/results/[surveyId]/page');
    const element=await page.default({params:Promise.resolve({schoolId:school,surveyId:href.split('/').at(-1)!})});
    return renderToStaticMarkup(element.props.children);
  }
  return {calls,ballotPage,resultsPage,revokeResults:()=>{canReadResults=false;}};
}
const select=(session=token,schoolId=school)=>sealMySurvey(key,session,schoolId,{kind:'ballot',survey});

test('a complete closed ballot offers the exact private aggregate only on deliberate navigation',async()=>{
  const f=fixture(),selection=await select();
  const html=await f.ballotPage(selection);
  assert.match(html,/This survey is closed/);
  const links=Array.from(html.matchAll(/href="([^"]*)">View closed survey results<\/a>/g));
  assert.equal(links.length,1);
  assert.equal(links[0][1],canonicalHref);
  assert.equal(html.includes(selection),false);
  assert.equal(html.includes(token),false);
  assert.doesNotMatch(html,/Synthetic released aggregate|Synthetic choice question/);
  assert.deepEqual(f.calls,recheckedBallotReads);
  const aggregate=await f.resultsPage(links[0][1]);
  assert.match(aggregate,/Synthetic released aggregate/);
  assert.match(aggregate,/Counts hidden under the survey privacy rules/);
  assert.deepEqual(f.calls,[...recheckedBallotReads,membership,capabilities,aggregateApi]);
});

test('the linked result rechecks access rather than relying on the stale ballot trigger',async()=>{
  const f=fixture(),html=await f.ballotPage(await select());
  assert.ok(html.includes(canonicalHref));
  f.revokeResults();
  await assert.rejects(f.resultsPage(canonicalHref),/Synthetic not found/);
  assert.deepEqual(f.calls,[...recheckedBallotReads,membership,capabilities]);
});

test('loss of the result capability during the ballot read never discloses the exact URL',async()=>{
  const f=fixture({withdrawAfterBallot:true});
  const html=await f.ballotPage(await select());
  assert.match(html,/This survey is closed/);
  assert.equal(html.includes(survey),false);
  assert.doesNotMatch(html,/View closed survey results/);
  assert.deepEqual(f.calls,recheckedBallotReads);
});

for(const [label,options] of [
  ['results permission missing from membership',{permissions:['surveys.respond']}],
  ['results capability no longer present',{canReadResults:false}],
  ['response permission missing from membership',{permissions:['surveys.results.read']}],
  ['submitted but still open',{ballot:()=>Response.json({...closed,state:'OPEN',submitted:true,
    questions:[{prompt:'Synthetic fixture question',choices:['Option A','Option B']}]},{headers:nativeHeaders})}],
  ['ballot missing native private header',{ballot:()=>Response.json(closed)}],
  ['ambiguous ballot content type',{ballot:()=>Response.json(closed,{headers:{...nativeHeaders,
    'Content-Type':'application/json; charset=utf-8, text/plain'}})}],
] satisfies [string,Parameters<typeof fixture>[0]][]){
  test('no closed aggregate link when '+label,async()=>{
    const f=fixture(options);
    const html=await f.ballotPage(await select());
    assert.doesNotMatch(html,/View closed survey results|Synthetic released aggregate/);
    assert.equal(html.includes(survey),false);
    assert.deepEqual(f.calls,ballotReads);
  });
}

test('a session or school mismatch never reads a ballot or an aggregate',async()=>{
  for(const selection of [await select('other-synthetic-session'),await select(token,unrelated)]){
    const f=fixture();
    await assert.rejects(f.ballotPage(selection),/Synthetic not found/);
    assert.deepEqual(f.calls,ballotReads.slice(0,2));
  }
});

test('hard denial, incomplete or wrong exact ballot never opens an aggregate',async()=>{
  for(const [ballot,error] of [
    [()=>new Response(null,{status:403}),/Synthetic not found/],
    [()=>Response.json(closed,{status:206,headers:nativeHeaders}),/Incomplete exact survey ballot/],
    [()=>Response.json(closed,{headers:{...nativeHeaders,'Content-Range':'bytes 0-30/99'}}),/Incomplete exact survey ballot/],
    [()=>Response.json({...closed,id:unrelated},{headers:nativeHeaders}),/Unexpected exact ballot/],
  ] as const){
    const f=fixture({ballot});
    await assert.rejects(f.ballotPage(await select()),error);
    assert.deepEqual(f.calls,ballotReads);
  }
});
