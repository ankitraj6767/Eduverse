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

const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const id=(n:number)=>'7fbd0000-0000-4000-8000-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-school',displayName:'Synthetic school'};
const origin='http://127.0.0.1:8080', token='synthetic-authorized-invoice-actor', key=Buffer.alloc(32,17);
const grants=['admissions.read','students.read','fees.read'];
const enrolledDate='2026-12-01T01:00:00.123456Z';
const record={id:id(2),reference:'CASE-2',pipelineId:id(3),applicantName:'Synthetic learner',stageKey:'approved',
  stageLabel:'Approved',outcome:'ADMITTED',revision:4};
const enrolled={caseId:record.id,studentId:id(4),studentNumber:'S-4',enrolledAt:enrolledDate};
const scope={school:school.id,caseReturn:{caseId:record.id,caseListAfter:id(6),revisionAfter:2},revision:record.revision,
  student:enrolled.studentId,enrolledAt:enrolled.enrolledAt};
const amount=15_000;
const matching={id:id(104),planId:id(10),studentId:enrolled.studentId,reference:'FEE-EXACT',currency:'INR',currencyMinorDigits:2,
  state:'ISSUED',createdAt:enrolledDate,revision:1,issuedAt:enrolledDate};
const draft={...matching,id:id(103),state:'DRAFT',reference:'NEVER-DRAFT-REF',issuedAt:null};
const foreignStudent=id(9), foreign={...matching,id:id(102),studentId:foreignStudent,reference:'NEVER-FOREIGN-REF'};
const lookahead={...matching,id:id(126),reference:'EXACT-SECOND-PAGE'};
const invoiceDetail={invoice:matching,lines:[{label:'Issued invoice line',dueOn:'2026-12-02',amountMinor:amount}],totalMinor:amount};
function ledgerView(status='FULLY_RECORDED'){
  return {currency:'INR',currencyMinorDigits:2,schoolToday:'2026-12-02',invoiceMinor:'15000',
    scheduledThroughTodayMinor:'15000',grossRecordedMinor:'17000',reversedMinor:'2000',activeRecordedMinor:'15000',
    remainingMinor:'0',status,discrepancies:[]};
}
const member='/api/v1/me/schools', base='/api/v1/schools/'+school.id, caseRead=base+'/admission-cases/'+record.id;
const enrollmentRead=caseRead+'/enrollment', invoiceBase=base+'/fee-invoices', invoice=invoiceBase+'/'+matching.id;
const integrity=invoice+'/recorded-payments/integrity', landing='/workspace/'+school.id+'/admissions/'+record.id;
const caseSource='app/workspace/[schoolId]/admissions/[caseId]/page.tsx';
const reviewSource='app/workspace/[schoolId]/admissions/[caseId]/invoice-review/page.tsx';
const denied=new Error('Synthetic neutral denial'), signin=new Error('Synthetic sign in');
type Query=Record<string,string|string[]|undefined>;
type Page=(args:{params:Promise<{schoolId:string;caseId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
type Options={
  actor:string;permissions:string[];statusCase:number;statusEnrollment:number;caseData:unknown;enrollmentData:unknown;
  list:null|Response|unknown[];invoiceStatus:number;invoiceHeaders?:HeadersInit;detail:unknown;integrityStatus:number;ledger:unknown;
  integrityHeaders?:HeadersInit;historyRows:unknown[];
};

const firstPage=[foreign,draft,matching,...Array.from({length:21},(_,i)=>({
  ...foreign,id:id(105+i),reference:'NEVER-FOREIGN-'+i,
})),lookahead];
const cursor=firstPage[23].id;
assert.equal(firstPage.length,25);
function fixture(opts:Partial<Options>={}){
  const state:Options={actor:token,permissions:grants,statusCase:200,statusEnrollment:200,caseData:record,enrollmentData:enrolled,
    list:null,invoiceStatus:200,detail:invoiceDetail,integrityStatus:200,ledger:ledgerView(),
    historyRows:[{revision:record.revision,previousStage:'review',nextStage:record.stageKey,occurredAt:enrolledDate}],...opts};
  const calls:string[]=[],g=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async (url,init)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(init?.method,'GET');
    assert.equal(init?.cache,'no-store');
    assert.equal(init.body,undefined);
    assert.equal(new Headers(init.headers).get('Authorization'),'Bearer '+state.actor);
    const req=url.pathname+url.search;
    calls.push(req);
    if(url.pathname===member)return Response.json([{...school,permissions:state.permissions}]);
    if(url.pathname===caseRead)return Response.json(state.caseData,{status:state.statusCase});
    if(url.pathname===enrollmentRead)return Response.json(state.enrollmentData,{status:state.statusEnrollment});
    if(url.pathname===caseRead+'/history')return Response.json(state.historyRows);
    if(url.pathname===caseRead+'/form-answers')return new Response('',{status:404});
    if(url.pathname===base+'/admission-pipelines/'+record.pipelineId)return Response.json({
      id:record.pipelineId,createdAt:enrolledDate,label:'Intake pipeline',stages:[
        {key:'review',label:'Review',entryPoint:true,outcome:'OPEN'},
        {key:'approved',label:'Approved',entryPoint:false,outcome:'ADMITTED'},
      ],transitions:[{fromStage:'review',toStage:'approved'}],
    });
    if(url.pathname===invoiceBase){
      assert.equal(url.searchParams.get('limit'),'25');
      const after=url.searchParams.get('after');
      assert.ok(after===null||after===cursor);
      return state.list instanceof Response?state.list:Response.json(state.list??(after?[lookahead]:firstPage));
    }
    if([invoice,invoiceBase+'/'+foreign.id,invoiceBase+'/'+draft.id].includes(url.pathname))
      return Response.json(state.detail,{status:state.invoiceStatus,headers:state.invoiceHeaders});
    if(url.pathname===integrity)
      return Response.json(state.ledger,{status:state.integrityStatus,headers:state.integrityHeaders});
    throw new Error('Unplanned synthetic route '+req);
  };
  function load(file:string):Record<string,unknown>{
    const previous=g.get(file);if(previous)return previous;
    const output=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,compilerOptions:{
      module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0',
    }});
    assert.deepEqual(output.diagnostics,[]);
    const mod={exports:{}};g.set(file,mod.exports);
    compileFunction(output.outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw signin;}};
      if(name==='next/link')return ({href,children,className}:{href:string;children?:ReactNode;className?:string})=>createElement('a',{href,className},children);
      if(name.endsWith('.module.css'))return {};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>state.actor,key:()=>key};
      if(path===resolve(web,'app/workspace/[schoolId]/admissions/forms'))return {AdmissionUpdateForm:()=>null};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const render=async(path:string,query:Query,schoolId=school.id,caseId=record.id)=>{
    const page=load(resolve(web,path)).default as Page;
    return renderToStaticMarkup(await page({params:Promise.resolve({schoolId,caseId}),searchParams:Promise.resolve(query)}));
  };
  return {state,calls,admission:(query:Query={revisionAfter:'2',caseListAfter:id(6)})=>render(caseSource,query),
    review:(query:Query,schoolId=school.id,caseId=record.id)=>render(reviewSource,query,schoolId,caseId),
    seal: (data=scope,actor=token)=>{
      const seal=load(resolve(web,'lib/admission-invoice-review.ts')).sealAdmissionInvoiceReview as
        (key:Uint8Array,actor:string,data:typeof scope)=>Promise<string>;
      return seal(key,actor,data);
    },
  };
}
function link(html:string,caption:RegExp){
  const found=[...html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<\/a>/g)]
    .find(row=>caption.test(row[2]));
  assert.ok(found);
  return new URL(found[1].replaceAll('&amp;','&'),origin);
}
const query=(url:URL)=>Object.fromEntries(url.searchParams);
const listed=invoiceBase+'?limit=25';

test('admissions exposes an explicit same-learner offline invoice review to current cross-granted staff, not an eager list or guessed payment',async()=>{
  const f=fixture(), html=await f.admission();
  const start=link(html,/Review this student.*issued invoices/);
  assert.equal(start.pathname,landing+'/invoice-review');
  assert.deepEqual([...start.searchParams.keys()],['selection']);
  assert.doesNotMatch(start.href,new RegExp(enrolled.studentId));
  assert.ok(!f.calls.some(path=>path.startsWith(invoiceBase)));
  const at=f.calls.length;
  const directory=await f.review(query(start));
  assert.deepEqual(f.calls.slice(at),[member,caseRead,enrollmentRead,listed]);
  assert.match(directory,/FEE-EXACT/);
  assert.doesNotMatch(directory,/NEVER-FOREIGN|NEVER-DRAFT|EXACT-SECOND-PAGE|FEE-EXACT.*150.00/);
  const back=link(directory,/Back to this admission case/);
  assert.equal(back.pathname,landing);
  assert.deepEqual(query(back),{caseListAfter:id(6),revisionAfter:'2'});
  const next=link(directory,/Next directory page/);
  assert.doesNotMatch(next.href,new RegExp(cursor));
  assert.deepEqual([...next.searchParams.keys()],['selection']);
  const after=f.calls.length;
  const forward=await f.review(query(next));
  assert.match(forward,/EXACT-SECOND-PAGE/);
  assert.doesNotMatch(forward,/FEE-EXACT|NEVER-FOREIGN/);
  assert.deepEqual(f.calls.slice(after),[member,caseRead,enrollmentRead,listed+'&after='+cursor]);
  const selected=link(directory,/Review issued invoice FEE-EXACT/);
  const checkAt=f.calls.length;
  const review=await f.review(query(selected));
  assert.deepEqual(f.calls.slice(checkAt),[member,caseRead,enrollmentRead,invoice,integrity]);
  assert.match(review,/This exact issued invoice belongs to the student enrolled on this case/);
  assert.match(review,/Independent offline ledger check/);
  assert.match(review,/Offline ledger status:<\/strong> Fully recorded/);
  assert.match(review,/are not a verified guardian payment/);
  assert.match(review,/does not establish when or why an invoice was created, which academic year it covers, or whether payment settled/);
  assert.equal(link(review,/Open source fee plan/).pathname,'/workspace/'+school.id+'/fees/'+matching.planId);
  assert.equal(link(review,/Open exact issued invoice/).pathname,'/workspace/'+school.id+'/fees/invoices/'+matching.id);
});

test('only verified same-learner issue and enrollment times appear without changing order or attribution',async()=>{
  const recent={...matching,issuedAt:'2026-12-03T09:30:00.234567+05:30'};
  const earlier={...matching,id:id(105),reference:'FEE-EARLIER',issuedAt:'2026-12-02T03:00:00Z'};
  const unrelated={...foreign,issuedAt:'2026-12-04T06:20:00Z'};
  const rows=[unrelated,draft,recent,earlier];
  const f=fixture({list:rows,detail:{...invoiceDetail,invoice:recent}}), selection=await f.seal();
  const exactTime=(html:string,instant:string,text:string)=>{
    assert.ok(html.includes('<time dateTime="'+instant+'">'+text+'</time>'),'Missing exact recorded time');
  };
  const enrollmentText='2026-12-01 01:00:00.123456 UTC';
  const issueText='2026-12-03 09:30:00.234567 +05:30';
  const directory=await f.review({selection});
  exactTime(directory,enrolledDate,enrollmentText);
  exactTime(directory,recent.issuedAt,issueText);
  exactTime(directory,earlier.issuedAt,'2026-12-02 03:00:00 UTC');
  assert.ok(directory.indexOf('FEE-EXACT')<directory.indexOf('FEE-EARLIER'),'Do not infer chronological invoice order');
  assert.ok(!directory.includes(unrelated.issuedAt));
  assert.doesNotMatch(directory,/NEVER-DRAFT|NEVER-FOREIGN|first invoice|payment confirmed/i);
  assert.deepEqual(f.calls,[member,caseRead,enrollmentRead,listed]);
  const exact=await f.review({selection,invoice:recent.id});
  exactTime(exact,enrolledDate,enrollmentText);
  exactTime(exact,recent.issuedAt,issueText);
  assert.match(exact,/Enrollment recorded:<[/]strong>/);
  assert.match(exact,/Issued at:<[/]strong>/);
  assert.match(exact,/does not establish when or why an invoice was created.*whether payment settled/);
  assert.ok(!exact.includes(earlier.issuedAt));
  assert.deepEqual(f.calls.slice(4),[member,caseRead,enrollmentRead,invoice,integrity]);

  const unverified=fixture({list:Response.json(rows,{status:206})});
  const incomplete=await unverified.review({selection});
  assert.match(incomplete,/No invoice amounts are shown/);
  for(const time of [enrolledDate,recent.issuedAt,earlier.issuedAt,unrelated.issuedAt])
    assert.ok(!incomplete.includes(time));
  assert.deepEqual(unverified.calls,[member,caseRead,enrollmentRead,listed]);
  const mislabeled=fixture({detail:{...invoiceDetail,invoice:{...recent,state:'DRAFT'}}});
  const noIssuedTime=await mislabeled.review({selection,invoice:recent.id});
  assert.match(noIssuedTime,/No invoice amounts are shown/);
  assert.ok(!noIssuedTime.includes(enrolledDate)&&!noIssuedTime.includes(recent.issuedAt));
  assert.deepEqual(mislabeled.calls,[member,caseRead,enrollmentRead,invoice]);
  const outside=fixture({detail:{...invoiceDetail,invoice:unrelated}});
  await assert.rejects(outside.review({selection,invoice:unrelated.id}),denied);
  assert.deepEqual(outside.calls,[member,caseRead,enrollmentRead,invoiceBase+'/'+unrelated.id]);
});

test('a page without matches preserves one opaque paging action, while incomplete or unordered pages do not prove absence',async()=>{
  const f=fixture({list:firstPage.map(row=>({...row,studentId:foreignStudent}))}), selection=await f.seal();
  const page=await f.review({selection});
  assert.match(page,/No matching issued invoice on this page/);
  assert.match(page,/does not mean there are no invoices for the student/);
  assert.ok(link(page,/Next directory page/));
  assert.doesNotMatch(page,/NEVER-FOREIGN|FEE-EXACT|EXACT-SECOND-PAGE/);
  assert.deepEqual(f.calls,[member,caseRead,enrollmentRead,listed]);
  for(const list of [
    Response.json(firstPage,{status:202}),
    Response.json(firstPage,{headers:{'Content-Range':'items 0-23/32'}}),
    [firstPage[0],firstPage[0]],
    [firstPage[1],firstPage[0]],
  ]){
    const f=fixture({list});
    const unavailable=await f.review({selection});
    assert.match(unavailable,/No invoice amounts are shown/);
    assert.doesNotMatch(unavailable,/No matching issued invoice|Next directory page|NEVER-FOREIGN|FEE-EXACT/);
    assert.deepEqual(f.calls,[member,caseRead,enrollmentRead,listed]);
  }
});

test('fresh school and all current directory grants plus exact current enrollment are required before any fee read',async()=>{
  const valid=fixture();
  const selection=await valid.seal();
  for(const f of [
    fixture({permissions:grants.filter(x=>x!=='fees.read')}),
    fixture({permissions:grants.filter(x=>x!=='students.read')}),
    fixture({permissions:grants.filter(x=>x!=='admissions.read')}),
    fixture({actor:'changed-actor'}),
  ]){
    await assert.rejects(f.review({selection}),denied);
    assert.deepEqual(f.calls,[member]);
  }
  assert.doesNotMatch(await fixture({permissions:['admissions.read','fees.read']}).admission(),/Review this student.*issued invoices/);
  assert.doesNotMatch(await fixture({statusEnrollment:202}).admission(),/Review this student.*issued invoices/);
  assert.doesNotMatch(await fixture({historyRows:[]}).admission(),/Review this student.*issued invoices/);
  assert.doesNotMatch(await fixture({historyRows:[{revision:5,previousStage:'review',nextStage:'approved',occurredAt:enrolledDate}]}).admission(),
    /Review this student.*issued invoices/);
  const deniedDirectory=fixture({list:new Response('Never render foreign directory denial',{status:403})});
  await assert.rejects(deniedDirectory.review({selection}),denied);
  assert.deepEqual(deniedDirectory.calls,[member,caseRead,enrollmentRead,listed]);
  const falseCase=fixture({caseData:{...record,revision:5}});
  await assert.rejects(falseCase.review({selection}),denied);
  assert.deepEqual(falseCase.calls,[member,caseRead]);
  for(const f of [
    fixture({enrollmentData:{...enrolled,studentId:foreignStudent}}),
    fixture({enrollmentData:{...enrolled,enrolledAt:'2026-12-01T01:00:00.123457Z'}}),
    fixture({statusEnrollment:404}),
  ]){
    await assert.rejects(f.review({selection}),denied);
    assert.deepEqual(f.calls,[member,caseRead,enrollmentRead]);
  }
  const partial=fixture({statusCase:206});
  assert.match(await partial.review({selection}),/No invoice amounts are shown/);
  assert.deepEqual(partial.calls,[member,caseRead]);
  for(const [schoolId,caseId] of [[id(99),record.id],[school.id,id(99)]]){
    const f=fixture();
    await assert.rejects(f.review({selection},schoolId,caseId),denied);
    assert.deepEqual(f.calls,[member]);
  }
});

test('only an exact issued invoice of the enrolled student can reach the independent integrity read',async()=>{
  const valid=fixture(), selection=await valid.seal();
  for(const row of [foreign,draft]){
    const f=fixture({detail:{...invoiceDetail,invoice:row}});
    await assert.rejects(f.review({selection,invoice:row.id}),denied);
    assert.deepEqual(f.calls,[member,caseRead,enrollmentRead,invoiceBase+'/'+row.id]);
  }
  for(const settings of [{detail:{...invoiceDetail,invoice:{...matching,id:id(178)}}},{invoiceStatus:206},
    {detail:{...invoiceDetail,totalMinor:16000}},{invoiceHeaders:{'Content-Range':'items 0-0/13'}}]){
    const f=fixture(settings);
    const html=await f.review({selection,invoice:matching.id});
    assert.match(html,/No invoice amounts are shown/);
    assert.doesNotMatch(html,/FEE-EXACT|Active recorded amount|Open source fee plan/);
    assert.deepEqual(f.calls,[member,caseRead,enrollmentRead,invoice]);
  }
});

test('a denied, unconfirmed, or inconsistent ledger never becomes a confirmed payment or shows any ledger totals',async()=>{
  const valid=fixture(), selection=await valid.seal();
  for(const integrityStatus of [401,403,404]){
    const f=fixture({integrityStatus});
    await assert.rejects(f.review({selection,invoice:matching.id}),integrityStatus===401?signin:denied);
    assert.deepEqual(f.calls,[member,caseRead,enrollmentRead,invoice,integrity]);
  }
  for(const settings of [{integrityStatus:503},{integrityStatus:206},{integrityHeaders:{'Content-Range':'items 0-1/6'}},
    {ledger:{...ledgerView(),currency:'USD'}},
    {ledger:{...ledgerView(),invoiceMinor:'16000',scheduledThroughTodayMinor:'16000',activeRecordedMinor:'16000',grossRecordedMinor:'18000'}},
  ]){
    const f=fixture(settings);
    const html=await f.review({selection,invoice:matching.id});
    assert.match(html,/Issued invoice FEE-EXACT/);
    assert.match(html,/No ledger totals or payment status are shown/);
    assert.doesNotMatch(html,/Fully recorded|Active recorded amount|Amount not recorded against this invoice/);
    const retry=link(html,/Retry this invoice review/);
    assert.deepEqual(query(retry),{selection,invoice:matching.id});
    assert.deepEqual(f.calls,[member,caseRead,enrollmentRead,invoice,integrity]);
  }
});

test('a matched official offline discrepancy is visible, but its missing remaining amount is not replaced with zero',async()=>{
  const fixtureData={...ledgerView('NEEDS_REVIEW'),grossRecordedMinor:'18000',activeRecordedMinor:'16000',remainingMinor:null,
    discrepancies:['ACTIVE_EXCEEDS_INVOICE']};
  const f=fixture({ledger:fixtureData}), selection=await f.seal();
  const html=await f.review({selection,invoice:matching.id});
  assert.match(html,/Active recorded amounts exceed the invoice amount/);
  assert.match(html,/No ledger amounts are shown here until these records can be reconciled/);
  assert.doesNotMatch(html,/Active recorded amount<\/dt>|Amount not recorded against this invoice|Fully recorded|Paid successfully/);
});
