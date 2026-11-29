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
const invoicePath='/api/v1/schools/'+school.id+'/fee-invoices/'+draft.id;
const member='/api/v1/me/schools',denied=new Error('Synthetic not found');

function issuance({permissions=['fees.read','fees.issue'],saved=issued}:{permissions?:string[];saved?:InvoiceSummary}={}){
  let summary=draft,localMirror:unknown;
  let state:InvoiceState={kind:'idle'};
  let reduce:((before:InvoiceState,form:FormData)=>Promise<InvoiceState>)|undefined;
  const calls:string[]=[],actions:unknown[][]=[];
  const cache=new Map<string,Record<string,unknown>>();
  const transport:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,'http://127.0.0.1:8080');
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer synthetic-invoice-actor');
    calls.push(url.pathname);
    if(url.pathname===member)return Response.json([{...school,permissions}]);
    assert.equal(url.pathname,invoicePath);
    return Response.json({invoice:summary,lines:[{label:'School fee',dueOn:'2026-11-30',amountMinor:1234}],totalMinor:1234});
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
    default:(input:{params:Promise<{schoolId:string;invoiceId:string}>})=>Promise<ReactNode>;
  };
  return {calls,actions,
    async render(invoice:InvoiceSummary=draft){
      summary=invoice;
      return renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId:school.id,invoiceId:invoice.id})}));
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
