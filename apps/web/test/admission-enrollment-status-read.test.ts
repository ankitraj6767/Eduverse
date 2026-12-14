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
const origin='http://127.0.0.1:8080',token='synthetic-staff-session';
const id=(n:number)=>'e9690783-b587-4c06-a4e9-'+String(n).padStart(12,'0');
const school=id(1),caseId=id(2),studentId=id(3),pipelineId=id(4),cursor=id(5),otherCase=id(6);
const api='/api/v1/schools/'+school,caseApi=api+'/admission-cases/'+caseId;
const exact=caseApi+'/enrollment',workspace='/workspace/'+school+'/admissions/'+caseId;
const documentAfter=id(9),documentApi=caseApi+'/documents?limit=17&after='+documentAfter;
const permissions=['admissions.read','admissions.enroll','students.read','students.create','academics.read','academics.manage'];
const approved={id:caseId,pipelineId,reference:'SYNTHETIC-CASE',applicantName:'Synthetic Applicant',
  stageKey:'approved',stageLabel:'Approved',outcome:'ADMITTED',revision:2};
const time='2026-12-03T08:00:00Z',receipt={caseId,studentId,studentNumber:'SYNTHETIC-ENROLLED',enrolledAt:time};
const matchingHistory=[{revision:2,previousStage:'review',nextStage:'approved',occurredAt:time}];
const historyApi=caseApi+'/history?limit=25&after=0';
const wrong='NEVER-SHOW-UNVERIFIED-RECEIPT';
const denied=new Error('Synthetic notFound'),signIn=new Error('Synthetic sign-in redirect');

function fixture(grants=permissions){
  const modules=new Map<string,Record<string,unknown>>(),calls:string[]=[];
  let reply:()=>Response=()=>Response.json(receipt);
  let historyReply=matchingHistory;
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');assert.equal(options?.body,undefined);assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname+url.search;
    calls.push(path);
    if(path==='/api/v1/me/schools')return Response.json([{id:school,slug:'synthetic-admissions',displayName:'Synthetic School',permissions:grants}]);
    if(path===caseApi)return Response.json(approved);
    if(path===exact)return reply();
    if(path===api+'/admission-pipelines/'+pipelineId)return Response.json({id:pipelineId,label:'Synthetic admissions pipeline',createdAt:time,
      stages:[{key:'inquiry',label:'Inquiry',entryPoint:true,outcome:'OPEN'},{key:'review',label:'Review',entryPoint:false,outcome:'OPEN'},
        {key:'approved',label:'Approved',entryPoint:false,outcome:'ADMITTED'},{key:'declined',label:'Declined',entryPoint:false,outcome:'REJECTED'}],
      transitions:[{fromStage:'inquiry',toStage:'review'},{fromStage:'review',toStage:'approved'},{fromStage:'review',toStage:'declined'}]});
    if(path===historyApi)return Response.json(historyReply);
    if(path===caseApi+'/form-answers'||path===caseApi+'/document-content-capability')return new Response(null,{status:404});
    if(path===documentApi)return Response.json([{id:id(10),label:'Synthetic exact document row',state:'CLEAN'}]);
    assert.fail('Unexpected scoped GET '+path);
  };
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file);if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}};
    modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw signIn;}};
      if(name==='next/link')return ({children,href}:{children:ReactNode;href:string})=>createElement('a',{href},children);
      if(!name.startsWith('.'))return external(name);
      const target=resolve(dirname(file),name);
      if(target===resolve(web,'lib/auth'))return {sessionToken:async()=>token,key:()=>Buffer.alloc(32,43)};
      if(target===resolve(web,'app/mark'))return {EduverseMark:()=>null};
      if(target===resolve(web,'app/workspace/[schoolId]/admissions/forms'))
        return {AdmissionUpdateForm:({operation}:{operation:string})=>createElement('span',{},'Synthetic '+operation+' control')};
      return load([target,target+'.ts',target+'.tsx'].find(existsSync)??target);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const {default:Page}=load(resolve(web,'app/workspace/[schoolId]/admissions/[caseId]/page.tsx')) as {
    default:(args:{params:Promise<{schoolId:string;caseId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>})=>Promise<ReactNode>;
  };
  return {calls, reply:(next:()=>Response)=>{reply=next;},
    history:(events:typeof matchingHistory)=>{historyReply=events;},
    async render(query:Record<string,string|string[]|undefined>={}){
      calls.length=0;
      return renderToStaticMarkup(await Page({params:Promise.resolve({schoolId:school,caseId}),
        searchParams:Promise.resolve({caseListAfter:cursor,revisionAfter:'0',...query})}));
    },
    async renderDocuments(query:Record<string,string|string[]|undefined>){
      calls.length=0;
      const {default:Documents}=load(resolve(web,'app/workspace/[schoolId]/admissions/[caseId]/documents/page.tsx')) as
        typeof import('../app/workspace/[schoolId]/admissions/[caseId]/documents/page');
      return renderToStaticMarkup(await Documents({params:Promise.resolve({schoolId:school,caseId}),
        searchParams:Promise.resolve(query)}));
    }};
}
const checkPath=workspace+'?caseListAfter='+cursor+'&amp;revisionAfter=0';
function link(html:string,label:string) {
  const row=[...html.matchAll(/<a\b([^>]*)>([^<]*)<\/a>/gu)].find(value=>value[2]===label);
  const href=row?.[1].match(/\bhref="([^"]+)"/u)?.[1];
  assert.ok(href,'Missing exact link '+label);
  return new URL(href.replaceAll('&amp;','&'),'https://synthetic.test');
}

test('staff return from a later verified document page reopens the exact case register position',async()=>{
  const f=fixture([...permissions,'admissions.documents.manage']);
  const pageQuery={caseListAfter:cursor,revisionAfter:'0',after:documentAfter};
  const register=await f.renderDocuments(pageQuery);
  assert.match(register,/Synthetic exact document row/);
  const caseLink=link(register,'Back to this admission case');
  assert.equal(caseLink.pathname,workspace);
  assert.deepEqual(Object.fromEntries(caseLink.searchParams),{
    caseListAfter:cursor,revisionAfter:'0',documentAfter,
  });
  assert.deepEqual(f.calls,['/api/v1/me/schools',documentApi]);

  const page=await f.render(Object.fromEntries(caseLink.searchParams));
  assert.match(page,/Continue to class placement/);
  assert.doesNotMatch(page,/Synthetic exact document row|[?&]slot=/);
  assert.ok(!f.calls.includes(documentApi),'case must not eagerly fetch its document register');
  const reopen=link(page,'Open case document status');
  assert.equal(reopen.pathname,workspace+'/documents');
  assert.deepEqual(Object.fromEntries(reopen.searchParams),pageQuery);
  assert.match(await f.renderDocuments(Object.fromEntries(reopen.searchParams)),/Synthetic exact document row/);
  assert.deepEqual(f.calls,['/api/v1/me/schools',documentApi]);

  const without=fixture();
  const noLink=await without.render(Object.fromEntries(caseLink.searchParams));
  assert.match(noLink,/Continue to class placement/);
  assert.doesNotMatch(noLink,/Open case document status|documentAfter|Synthetic exact document row/);
  await assert.rejects(without.renderDocuments(pageQuery),(error:unknown)=>error===denied);
  assert.deepEqual(without.calls,['/api/v1/me/schools']);

  for(const value of ['//other.example.test', [documentAfter,documentAfter]]) {
    const fallBack=link(await f.render({documentAfter:value}),'Open case document status');
    assert.deepEqual(Object.fromEntries(fallBack.searchParams),{caseListAfter:cursor,revisionAfter:'0'});
  }
});

test('conflicting current history cannot open enrollment or expose an enrolled handoff',async()=>{
  const f=fixture([...permissions,'admissions.documents.manage']);
  f.reply(()=>new Response(null,{status:404}));
  const older={...matchingHistory[0],revision:1,previousStage:'inquiry',nextStage:'review'};
  f.history([older]);
  const incompletePage=await f.render({documentAfter});
  assert.match(incompletePage,/history page did not confirm this case’s recorded stage revision/);
  assert.doesNotMatch(incompletePage,/Synthetic enroll control|Continue to class placement/);

  f.history([older,...matchingHistory]);
  const completePage=await f.render({documentAfter});
  assert.match(completePage,/Synthetic enroll control/);
  assert.doesNotMatch(completePage,/Case status could not be verified/);
  const allowedCalls=[...f.calls].sort();

  const contradicted={...matchingHistory[0],nextStage:'declined'};
  for(const read of [()=>new Response(null,{status:404}),()=>Response.json(receipt)]) {
    f.history([contradicted]);
    f.reply(read);
    const blocked=await f.render({documentAfter});
    assert.match(blocked,/Case status could not be verified/);
    assert.match(blocked,/The reported stage does not match the case history/);
    assert.doesNotMatch(blocked,/This case is approved|Synthetic enroll control|Enrolled as|Continue to class placement|SYNTHETIC-ENROLLED|Synthetic move control/);
    const reload=link(blocked,'Reload this case');
    assert.equal(reload.pathname,workspace);
    assert.deepEqual(Object.fromEntries(reload.searchParams),{caseListAfter:cursor,revisionAfter:'0',documentAfter});
    assert.deepEqual([...f.calls].sort(),allowedCalls);
  }

  f.history(matchingHistory);
  const verified=await f.render({documentAfter});
  assert.match(verified,/Enrolled as/);
  assert.match(verified,/Continue to class placement/);
  assert.doesNotMatch(verified,/Case status could not be verified/);
  assert.deepEqual([...f.calls].sort(),allowedCalls);

  f.history([{...matchingHistory[0],revision:3}]);
  const newer=await f.render({documentAfter});
  assert.match(newer,/The case and its stage history were read at different revisions/);
  assert.doesNotMatch(newer,/Synthetic enroll control|Continue to class placement/);
});

test('ordinary approved case can recheck undecodable or incomplete enrollment without resending',async()=>{
  const f=fixture();
  for(const failed of [
    ()=>new Response('{'+wrong,{status:200,headers:{'Content-Type':'application/json'}}),
    ()=>Response.json({...receipt,studentNumber:wrong},{status:206}),
    ()=>Response.json({...receipt,studentNumber:wrong},{headers:{'Content-Range':'items 0-0/1'}}),
    ()=>new Response(null,{status:503}),
  ]){
    f.reply(failed);
    const page=await f.render();
    assert.match(page,/Enrollment status could not be checked/);
    assert.ok(page.includes('href="'+checkPath+'">Check enrollment status'));
    assert.doesNotMatch(page,/NEVER-SHOW-UNVERIFIED-RECEIPT|Continue to class placement|Synthetic enroll control|Enrolled as/);
    assert.equal(f.calls.filter(p=>p===exact).length,1);
    assert.equal(f.calls.length,6);
  }
  f.reply(()=>Response.json(receipt));
  const recovered=await f.render();
  assert.match(recovered,/Enrolled as/);
  assert.match(recovered,/SYNTHETIC-ENROLLED/);
  assert.match(recovered,/Continue to class placement/);
  assert.doesNotMatch(recovered,/Synthetic enroll control|Check enrollment status/);
  assert.equal(f.calls.filter(p=>p===exact).length,1);
});

test('known exact absence, native denial and missing enrollment read permission remain distinct',async()=>{
  const f=fixture();
  f.reply(()=>new Response(null,{status:404}));
  const absent=await f.render();
  assert.match(absent,/Synthetic enroll control/);
  assert.doesNotMatch(absent,/Check enrollment status|Continue to class placement/);
  assert.equal(f.calls.filter(p=>p===exact).length,1);
  for(const [status,refusal] of [[401,signIn],[403,denied]] as const){
    f.reply(()=>new Response(wrong,{status}));
    await assert.rejects(f.render(),(error:unknown)=>error===refusal);
    assert.equal(f.calls.filter(p=>p===exact).length,1);
  }
  const without=fixture(permissions.filter(grant=>grant!=='students.read'));
  const hidden=await without.render();
  assert.match(hidden,/Your role cannot view enrollment status for this approved case/);
  assert.doesNotMatch(hidden,/Check enrollment status|Synthetic enroll control|SYNTHETIC-ENROLLED|Continue to class placement/);
  assert.ok(!without.calls.includes(exact));
});

test('wrong-case evidence, decoded shape failure and unrelated exceptions stay hard failures',async()=>{
  const f=fixture();
  f.reply(()=>Response.json({...receipt,caseId:otherCase,studentNumber:wrong}));
  await assert.rejects(f.render(),{message:'Unexpected enrollment'});
  assert.equal(f.calls.filter(path=>path===exact).length,1);
  f.reply(()=>Response.json({...receipt,studentId:null,studentNumber:wrong}));
  await assert.rejects(f.render(),{name:'ZodError'});
  assert.equal(f.calls.filter(path=>path===exact).length,1);
  for(const error of [new TypeError(wrong),new SyntaxError(wrong)]){
    f.reply(()=>{throw error;});
    await assert.rejects(f.render(),(cause:unknown)=>cause===error);
    assert.equal(f.calls.filter(path=>path===exact).length,1);
  }
});
