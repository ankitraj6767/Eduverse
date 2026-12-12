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
const origin='http://127.0.0.1:8080',token='synthetic-fee-plan-session';
const id=(n:number)=>'b56d6498-df08-463f-8c32-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-fees',displayName:'Synthetic school'};
const planId=id(2),yearId=id(3),classId=id(4),studentAfter='Q37.A';
const plan={plan:{id:planId,yearId,classId,label:'Synthetic private fee plan',currency:'INR',
  currencyMinorDigits:2,published:true,revision:7},lines:[{label:'Synthetic installment',dueOn:'2090-05-01',amountMinor:7250}],totalMinor:7250};
const member='/api/v1/me/schools',year='/api/v1/schools/'+school.id+'/academic-years';
const planApi='/api/v1/schools/'+school.id+'/fee-plans/'+planId;
const classes=year+'/'+yearId+'/classes',roster=classes+'/'+classId+'/students?after='+studentAfter+'&limit=25';
const detailPath='/workspace/'+school.id+'/fees/'+planId;
const draftPath='/workspace/'+school.id+'/fees/invoices/new';
const forbidden=new Error('Synthetic not found'),renew=new Error('Synthetic renew');
const defaultGrants=['fees.read','fees.manage','fees.issue','academics.read','students.read'];

const healthyAcademicYear=()=>Response.json([{id:yearId,label:'Synthetic year',startsOn:'2090-01-01',endsOn:'2090-12-31'}]);
const healthyAcademicClass=()=>Response.json([{id:classId,yearId,label:'Synthetic class',section:'A'}]);
function fixture(initial:()=>Response,permissions=defaultGrants,academic:{year?:()=>Response;classes?:()=>Response}={}){
  let reply=initial;
  const calls:string[]=[],modCache=new Map<string,Record<string,unknown>>();
  const http:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('authorization'),'Bearer '+token);
    const path=url.pathname+url.search;
    calls.push(path);
    if(path===member)return Response.json([{...school,permissions}]);
    if(path===planApi)return reply();
    if(path===year)return (academic.year??healthyAcademicYear)();
    if(path===classes)return (academic.classes??healthyAcademicClass)();
    if(path===roster)return Response.json([{id:id(5),studentNumber:'Q37.Z',displayName:'Synthetic student'}]);
    return assert.fail('Unexpected path '+path);
  };
  function load(file:string):Record<string,unknown>{
    const cached=modCache.get(file);if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
      fileName:file,reportDiagnostics:true,compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,
        target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'},
    });
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};modCache.set(file,module.exports);
    const imports=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw forbidden;},redirect:(href:string)=>{assert.equal(href,'/workspace');throw renew;}};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      if(path.endsWith('/fees/[planId]/publication'))return {FeePublication:({summary}:{summary:{revision:number}})=>
        createElement('section',{ 'aria-label':'Synthetic publication action' },'Publication revision '+summary.revision)};
      if(path.endsWith('/fees/invoices/new/form'))return {GenerateDraftForm:({plan:selected,candidates}:{plan:{label:string;revision:number};candidates:{displayName:string}[]})=>
        createElement('section',{'aria-label':'Synthetic draft action'},[selected.label,selected.revision,...candidates.map(row=>row.displayName)].join(' · '))};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      imports,module,module.exports,http,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const routes='app/workspace/[schoolId]/fees';
  const detail=load(resolve(web,routes,'[planId]/page.tsx')).default as typeof import('../app/workspace/[schoolId]/fees/[planId]/page.tsx').default;
  const draft=load(resolve(web,routes,'invoices/new/page.tsx')).default as typeof import('../app/workspace/[schoolId]/fees/invoices/new/page.tsx').default;
  return {calls,setReply:(next:()=>Response)=>{reply=next;},
    detail:()=>detail({params:Promise.resolve({schoolId:school.id,planId})}).then(renderToStaticMarkup),
    draft:(query={plan:planId,studentAfter})=>draft({params:Promise.resolve({schoolId:school.id}),searchParams:Promise.resolve(query)}).then(renderToStaticMarkup)};
}

function replay(html:string) {
  const href=html.match(/<a [^>]*href="([^"]+)">Check this exact fee plan again<\/a>/)?.[1];
  assert.ok(href);
  return new URL(href.replaceAll('&amp;','&'),origin);
}

test('both exact fee-plan surfaces withhold schedule and student reads until the same plan revision is complete',async()=>{
  for(const bad of [
    ()=>Response.json(plan,{status:206}),
    ()=>Response.json(plan,{status:202}),
    ()=>Response.json(plan,{headers:{'Content-Range':'rows 0-0/2'}}),
    ()=>new Response(JSON.stringify(plan),{headers:{'Content-Type':'text/plain'}}),
    ()=>new Response('{',{headers:{'Content-Type':'application/json'}}),
    ()=>Response.json({...plan,totalMinor:plan.totalMinor+1}),
    ()=>new Response(null,{status:503}),
  ]){
    const f=fixture(bad);
    const detail=await f.detail();
    assert.match(detail,/Current fee plan not verified/);
    assert.doesNotMatch(detail,/Synthetic installment|Synthetic private fee plan|Publication revision|Generate invoice draft/);
    assert.equal(replay(detail).pathname,detailPath);
    assert.deepEqual(f.calls,[member,planApi]);
    f.calls.length=0;
    const invoice=await f.draft();
    assert.match(invoice,/Current fee plan not verified/);
    assert.doesNotMatch(invoice,/Synthetic student|Synthetic draft action|Synthetic private fee plan|Fee plan is not published|No students/);
    const exact=replay(invoice);
    assert.equal(exact.pathname,draftPath);
    assert.deepEqual(Object.fromEntries(exact.searchParams),{plan:planId,studentAfter});
    assert.deepEqual(f.calls,[member,planApi]);

    f.setReply(()=>Response.json(plan));
    f.calls.length=0;
    const restored=await f.draft({plan:exact.searchParams.get('plan')!,studentAfter:exact.searchParams.get('studentAfter')!});
    assert.match(restored,/Synthetic private fee plan · 7 · Synthetic student/);
    assert.deepEqual(f.calls,[member,planApi,roster]);
  }
});

test('a complete different fee plan is a hard identity rejection before amounts, retry or student reads',async()=>{
  const f=fixture(()=>Response.json({...plan,plan:{...plan.plan,id:id(99),label:'Synthetic wrong plan'}}));
  await assert.rejects(f.detail(),{name:'Error',message:'Unexpected fee plan'});
  assert.deepEqual(f.calls,[member,planApi]);
  f.calls.length=0;
  await assert.rejects(f.draft(),{name:'Error',message:'Unexpected fee plan'});
  assert.deepEqual(f.calls,[member,planApi]);
});

test('verified plan detail and genuine unpublished plan retain the existing controls without a duplicate read',async()=>{
  const f=fixture(()=>Response.json(plan));
  const detail=await f.detail();
  assert.match(detail,/Synthetic installment/);
  assert.match(detail,/Publication revision 7/);
  assert.match(detail,/Generate invoice draft/);
  assert.deepEqual(f.calls,[member,planApi,year,classes]);
  f.calls.length=0;
  f.setReply(()=>Response.json({...plan,plan:{...plan.plan,published:false}}));
  const draft=await f.draft();
  assert.match(draft,/Fee plan is not published/);
  assert.doesNotMatch(draft,/Current fee plan not verified|Synthetic student|Synthetic draft action/);
  assert.deepEqual(f.calls,[member,planApi]);
});

test('fee-plan readback preserves access boundaries on both exact routes',async()=>{
  for(const [status,result] of [[401,renew],[403,forbidden],[404,forbidden]] as const){
    const f=fixture(()=>new Response(null,{status}));
    await assert.rejects(f.detail(),result);
    await assert.rejects(f.draft(),result);
    assert.deepEqual(f.calls,[member,planApi,member,planApi]);
  }
  const limited=fixture(()=>Response.json(plan),['fees.read']);
  await assert.rejects(limited.draft(),forbidden);
  assert.deepEqual(limited.calls,[member]);
  limited.calls.length=0;
  const read=await limited.detail();
  assert.match(read,/Synthetic installment/);
  assert.doesNotMatch(read,/Publication revision|Generate invoice draft/);
  assert.deepEqual(limited.calls,[member,planApi]);
});

test('temporary optional academic year outage preserves already verified same-plan installments read-only', async()=>{
  let fault = true;
  const f = fixture(()=>Response.json(plan),defaultGrants,{
    year:()=>fault?new Response(null,{status:503}):healthyAcademicYear(),
  });
  const read = await f.detail();
  assert.match(read,/Synthetic private fee plan/);
  assert.match(read,/Synthetic installment.*2090-05-01.*INR 72\.50/);
  assert.match(read,/Academic labels temporarily unavailable/);
  assert.doesNotMatch(read,/Synthetic year|Synthetic class|Current fee plan not verified|Publication revision|Generate invoice draft/);
  assert.ok(read.includes('href="'+detailPath+'">Check academic labels again'));
  assert.deepEqual(f.calls,[member,planApi,year]);
  fault = false;
  f.calls.length = 0;
  const recovered = await f.detail();
  assert.match(recovered,/Synthetic year/);
  assert.match(recovered,/Synthetic class · A/);
  assert.match(recovered,/Publication revision 7|Generate invoice draft/);
  assert.doesNotMatch(recovered,/Academic labels temporarily unavailable/);
  assert.deepEqual(f.calls,[member,planApi,year,classes]);
});

test('temporary class label failure preserves only the exact verified year and schedule, never a scope action', async()=>{
  for(const classReply of [
    ()=>new Response(null,{status:502}),
    ()=>new Response(null,{status:504}),
    ()=>{throw new DOMException('Synthetic optional class timeout','TimeoutError');},
  ]){
    const f=fixture(()=>Response.json(plan),defaultGrants,{classes:classReply});
    const read=await f.detail();
    assert.match(read,/Synthetic year/);
    assert.match(read,/Synthetic installment.*2090-05-01.*INR 72\.50/);
    assert.match(read,/Academic labels temporarily unavailable/);
    assert.doesNotMatch(read,/Synthetic class|Publication revision|Generate invoice draft/);
    assert.deepEqual(f.calls,[member,planApi,year,classes]);
  }
});

test('fee schedule keeps hard academic refusal, unrecognized status and schema failure distinguishable', async()=>{
  for(const [status,error] of [[401,renew],[403,forbidden],[404,forbidden],[429,{status:429}]] as const){
    const f=fixture(()=>Response.json(plan),defaultGrants,{year:()=>new Response(null,{status})});
    await assert.rejects(f.detail(),error);
    assert.deepEqual(f.calls,[member,planApi,year]);
  }
  const incoherent=fixture(()=>Response.json(plan),defaultGrants,{classes:()=>Response.json([{label:'Invalid synthetic class'}])});
  await assert.rejects(incoherent.detail(),{name:'ZodError'});
  assert.deepEqual(incoherent.calls,[member,planApi,year,classes]);
});
