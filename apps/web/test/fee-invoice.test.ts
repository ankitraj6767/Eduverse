import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import type { InvoiceState } from '../app/workspace/[schoolId]/fees/invoices/actions.ts';
import type { InvoiceSummary } from '../lib/fee-invoice-contracts.ts';
import { draftRevisionSchema, familyInvoiceSummarySchema, feeInvoiceSchema, issueRevisionSchema } from '../lib/fee-invoice-contracts.ts';

test('invoice summary minimizes family data, retains exact totals and validates lifecycle timestamps', () => {
  const id = '35f545da-a4d1-4238-89e9-52d772b95ec2';
  const clock = '2026-11-26T08:00:00Z';
  const staff = { id, planId: id, studentId: id, reference: 'Fixture reference', currency: 'KWD', currencyMinorDigits: 3,
    state: 'DRAFT', revision: 0, createdAt: clock, issuedAt: null };
  const lines = [{ label: 'Fixture fee', amountMinor: 1234, dueOn: '2025-07-01' }];
  assert.equal(feeInvoiceSchema.safeParse({ invoice: staff, lines, totalMinor: 1234 }).success, true);
  assert.equal(feeInvoiceSchema.safeParse({ invoice: staff, lines, totalMinor: 1235 }).success, false);
  assert.equal(feeInvoiceSchema.safeParse({ invoice: { ...staff, issuedAt: clock }, lines, totalMinor: 1234 }).success, false);
  const family = familyInvoiceSummarySchema.parse({ ...staff, studentName: 'Fixture student', issuedAt: clock, totalMinor: 1234 });
  assert.equal(Object.hasOwn(family, 'studentId'), false);
  assert.equal(Object.hasOwn(family, 'planId'), false);
  assert.equal(draftRevisionSchema.safeParse('9007199254740991').success, true);
  assert.equal(issueRevisionSchema.safeParse('9007199254740991').success, false);
});


const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'35f545da-a4d1-4238-89e9-'+String(n).padStart(12,'0');
const school={id:id(1),displayName:'Synthetic school',slug:'synthetic-school'};
const draft:InvoiceSummary={id:id(2),planId:id(4),studentId:id(5),reference:'INV-FIXTURE',currency:'KWD',currencyMinorDigits:3,
  state:'DRAFT',revision:0,createdAt:'2026-11-26T08:00:00Z',issuedAt:null};
const issued:InvoiceSummary={...draft,state:'ISSUED',revision:1,issuedAt:'2026-11-26T10:00:00Z'};
const listPath='/api/v1/schools/'+school.id+'/fee-invoices';
const invoicePath=listPath+'/'+draft.id;
const planPath='/api/v1/schools/'+school.id+'/fee-plans/'+draft.planId;
const planUrl='/workspace/'+school.id+'/fees/'+draft.planId;
const listUrl='/workspace/'+school.id+'/fees/invoices';
const detailUrl=listUrl+'/'+draft.id;
type Query = Record<string,string|string[]|undefined>;
const syntheticLines=[{label:'School fee',dueOn:'2026-11-30',amountMinor:1234}];
const member='/api/v1/me/schools',denied=new Error('Synthetic not found');

function issuance({permissions=['fees.read','fees.issue'],saved=issued}:{permissions?:string[];saved?:InvoiceSummary}={}){
  let summary=draft,localMirror:unknown;
  let currentPermissions=permissions, invoiceOutput:Response|undefined, planOverride:Response|undefined;
  let state:InvoiceState={kind:'idle'};
  let reduce:((before:InvoiceState,form:FormData)=>Promise<InvoiceState>)|undefined;
  const calls:string[]=[],actions:unknown[][]=[],listQueries:Query[]=[];
  const cache=new Map<string,Record<string,unknown>>();
  const transport:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,'http://127.0.0.1:8080');
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer synthetic-invoice-actor');
    calls.push(url.pathname);
    if(url.pathname===member)return Response.json([{...school,permissions:currentPermissions}]);
    if(url.pathname===listPath){
      listQueries.push(Object.fromEntries(url.searchParams));
      return Response.json([issued]);
    }
    if(url.pathname===planPath)return planOverride??Response.json({
      plan:{id:draft.planId,yearId:id(6),classId:null,label:'Configured source fee plan',currency:'KWD',
        currencyMinorDigits:3,published:true,revision:1},lines:syntheticLines,totalMinor:1234});
    assert.equal(url.pathname,invoicePath);
    return invoiceOutput??Response.json({invoice:summary,lines:syntheticLines,totalMinor:1234});
  };
  function load(file:string):Record<string,unknown>{
    const existing=cache.get(file);
    if(existing)return existing;
    const compiled=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(compiled.diagnostics,[]);
    const module={exports:{}};
    cache.set(file,module.exports);
    const from=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name==='next/link')return ({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children);
      if(name==='react'&&file.endsWith('/issue.tsx'))return {
        useSyncExternalStore:()=>true,
        useState:(seed:unknown)=>[localMirror??=seed,(value:unknown)=>{localMirror=value;}],
        useActionState:(callback:typeof reduce)=>{reduce=callback;return [state,()=>{},false];},
      };
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=> 'synthetic-invoice-actor'};
      if(path===resolve(web,'app/workspace/[schoolId]/fees/invoices/issued-reference-form'))return {
        IssuedReferenceForm:()=>createElement('p',null,'Exact invoice reference form'),
      };
      if(path===resolve(web,'app/workspace/[schoolId]/fees/invoices/actions'))return {
        issueDraft:async(schoolId:string,invoiceId:string,fields:FormData)=>{
          actions.push([schoolId,invoiceId,fields.get('expectedRevision')]);
          return {kind:'success',message:'Fixture issuance confirmed',saved} satisfies InvoiceState;
        },
      };
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(compiled.outputText,['require','module','exports','fetch','process'],{filename:file})(
      from,module,module.exports,transport,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return module.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/fees/invoices/[invoiceId]/page.tsx')) as {
    default:(input:{params:Promise<{schoolId:string;invoiceId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
  };
  return {calls,actions,listQueries,
    access(values:string[]){currentPermissions=values;},
    invoiceResponse(raw:Response){invoiceOutput=raw;},
    planResponse(raw:Response){planOverride=raw;},
    async openPlan(href:string, selectedSchool=school.id){
      const target=new URL(href,'https://fixture.example');
      assert.equal(target.origin,'https://fixture.example');
      assert.equal(target.search,'');
      const route=load(resolve(web,'app/workspace/[schoolId]/fees/[planId]/page.tsx')) as {
        default:(input:{params:Promise<{schoolId:string;planId:string}>})=>Promise<ReactNode>;
      };
      return renderToStaticMarkup(await route.default({
        params:Promise.resolve({schoolId:selectedSchool,planId:target.pathname.split('/').at(-1)!}),
      }));
    },
    async render(invoice:InvoiceSummary=draft, query:Query={}){
      summary=invoice;
      return renderToStaticMarkup(await route.default({
        params:Promise.resolve({schoolId:school.id,invoiceId:invoice.id}),searchParams:Promise.resolve(query),
      }));
    },
    async renderList(query:Query={}){
      const list=load(resolve(web,'app/workspace/[schoolId]/fees/invoices/page.tsx')) as {
        default:(input:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
      };
      return renderToStaticMarkup(await list.default({
        params:Promise.resolve({schoolId:school.id}),searchParams:Promise.resolve(query),
      }));
    },
    async confirm(){
      assert.ok(reduce,'must have an existing mounted action');
      const fields=new FormData();
      fields.set('expectedRevision','0'); fields.set('confirm','on');
      state=await reduce(state,fields);
      return state;
    },
  };
}

test('refreshing an authorized staff invoice to issued removes the old draft controls on that same mounted record',async()=>{
  const f=issuance();
  assert.match(await f.render(),/aria-label="Issue invoice"/);
  const fresh=await f.render(issued);
  assert.match(fresh,/Issued to linked families/);
  assert.match(fresh,/This invoice has already been issued to the family portal/);
  assert.doesNotMatch(fresh,/aria-label="Issue invoice"|expectedRevision|Fixture issuance confirmed/);
  await f.confirm();
  assert.deepEqual(f.actions,[]);
  assert.deepEqual(f.calls,[member,invoicePath,member,invoicePath]);
});

test('an exact local confirmation hides the draft during the render gap and a queued duplicate does not issue again',async()=>{
  const f=issuance();
  await f.render();
  const reply=await f.confirm();
  assert.equal(reply.kind,'success');
  assert.match(await f.render(),/Fixture issuance confirmed/);
  assert.doesNotMatch(await f.render(),/aria-label="Issue invoice"/);
  const duplicate=await f.confirm();
  assert.deepEqual(f.actions,[[school.id,draft.id,'0']]);
  assert.equal(duplicate,reply);
  const viewOnly=issuance({permissions:['fees.read']});
  assert.doesNotMatch(await viewOnly.render(),/Family portal visibility|aria-label="Issue invoice"/);
  const cannotRead=issuance({permissions:['fees.issue']});
  await assert.rejects(cannotRead.render(),denied);
  assert.deepEqual(cannotRead.calls,[member]);
});

test('staff can open the exact source plan of a verified invoice without browsing or prefetching the plan list',async()=>{
  const f=issuance({permissions:['fees.read']});
  for(const invoice of [draft,issued]){
    const before=f.calls.length;
    const html=await f.render(invoice);
    const href=html.match(/href="([^"]+)">View source fee plan<\/a>/)?.[1];
    assert.equal(href,planUrl);
    assert.deepEqual(f.calls.slice(before),[member,invoicePath]);
    const plan=await f.openPlan(href!);
    assert.match(plan,/Configured source fee plan/);
    assert.match(plan,/Installments/);
    assert.doesNotMatch(plan,/Issue invoice|Generate invoice draft|Record money/);
    assert.deepEqual(f.calls.slice(before),[member,invoicePath,member,planPath]);
  }
});

test('source plan selection rechecks same-school read permission and exact returned plan independently',async()=>{
  const f=issuance({permissions:['fees.read']});
  const href=(await f.render(issued)).match(/href="([^"]+)">View source fee plan<\/a>/)?.[1];
  assert.equal(href,planUrl);
  f.calls.length=0;
  await assert.rejects(f.openPlan(href!,id(10)),denied);
  assert.deepEqual(f.calls,[member]);
  f.access(['fees.issue']);
  await assert.rejects(f.openPlan(href!),denied);
  assert.deepEqual(f.calls,[member,member]);
  f.access(['fees.read']);
  f.planResponse(new Response(null,{status:403}));
  await assert.rejects(f.openPlan(href!),denied);
  assert.deepEqual(f.calls,[member,member,member,planPath]);
  f.planResponse(Response.json({plan:{id:id(11),yearId:id(6),classId:null,label:'Wrong source fee plan',currency:'KWD',
    currencyMinorDigits:3,published:true,revision:1},lines:syntheticLines,totalMinor:1234}));
  await assert.rejects(f.openPlan(href!),/Unexpected fee plan/);
  assert.deepEqual(f.calls,[member,member,member,planPath,member,planPath]);
});

test('an incomplete staff invoice cannot offer its draft controls, amount, receipt routes or source plan link',async()=>{
  for(const result of [
    Response.json({invoice:draft,lines:syntheticLines,totalMinor:1234},{status:202}),
    Response.json({invoice:issued,lines:syntheticLines,totalMinor:1234},{status:206}),
    Response.json({invoice:issued,lines:syntheticLines,totalMinor:1234},{headers:{'Content-Range':'bytes 0-128/256'}}),
  ]){
    const f=issuance();
    f.invoiceResponse(result);
    const html=await f.render();
    assert.match(html,/Invoice could not be verified/);
    assert.match(html,/Reload this invoice/);
    assert.doesNotMatch(html,/INV-FIXTURE|KWD 1\.234|View source fee plan|Ledger integrity check|Recorded payments|Issue invoice/);
    assert.deepEqual(f.calls,[member,invoicePath]);
  }
});


function renderedLink(html:string,label:string){
  const href=Array.from(html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<\/a>/g)).find((row)=>row[2]===label)?.[1];
  assert.ok(href,label);
  return href.replaceAll('&amp;','&');
}

test('an authorized staff reader opens one exact issued invoice and returns to the originating continuation',async()=>{
  const f=issuance({permissions:['fees.read']});
  const after=id(1), query={after};
  const list=await f.renderList(query);
  assert.match(list,/Issued to linked families/);
  assert.doesNotMatch(list,/Generate invoice draft|Exact invoice reference form/);
  const selected=renderedLink(list,'View invoice');
  assert.equal(selected,detailUrl+'?after='+after);
  const target=new URL(selected,'https://fixture.example');
  const exact=await f.render(issued,Object.fromEntries(target.searchParams));
  assert.match(exact,/INV-FIXTURE|Issued to linked families/);
  assert.doesNotMatch(exact,/Issue invoice|Paid in full|Payment settled/);
  assert.equal(renderedLink(exact,'Back to invoices'),listUrl+'?after='+after);
  assert.equal(renderedLink(exact,'View source fee plan'),planUrl);
  assert.equal(renderedLink(exact,'Recorded payments'),detailUrl+'/recorded-payments');
  await f.renderList(query);
  assert.deepEqual(f.calls,[member,listPath,member,invoicePath,member,listPath]);
  assert.deepEqual(f.listQueries,[{limit:'25',after},{limit:'25',after}]);
  assert.deepEqual(f.actions,[]);
});

test('an incomplete exact-issued read keeps only the same retry and the validated list return',async()=>{
  const after=id(1);
  const f=issuance({permissions:['fees.read']});
  f.invoiceResponse(Response.json({invoice:issued,lines:syntheticLines,totalMinor:1234},{status:206}));
  const hidden=await f.render(issued,{after});
  assert.equal(renderedLink(hidden,'Reload this invoice'),detailUrl+'?after='+after);
  assert.equal(renderedLink(hidden,'Back to invoices'),listUrl+'?after='+after);
  assert.doesNotMatch(hidden,/INV-FIXTURE|KWD 1\.234|View source fee plan|Ledger integrity check|Issue invoice/);
  assert.deepEqual(f.calls,[member,invoicePath]);
});

test('invalid or repeated origin cannot alter the exact authorized invoice or be relayed',async()=>{
  for(const after of [undefined,'https://foreign.invalid/',[id(1),id(1)]]){
    const f=issuance({permissions:['fees.read']});
    const html=await f.render(issued,{after});
    assert.equal(renderedLink(html,'Back to invoices'),listUrl);
    assert.doesNotMatch(html,/foreign\.invalid|after=/);
    assert.deepEqual(f.calls,[member,invoicePath]);
  }
  const deniedReader=issuance({permissions:['fees.issue']});
  await assert.rejects(deniedReader.render(issued,{after:id(1)}),denied);
  assert.deepEqual(deniedReader.calls,[member]);
});
