import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';

const web = fileURLToPath(new URL('../',import.meta.url));
const requireExternal = createRequire(import.meta.url);
const school = {id:'4b015a56-bceb-48ae-bdcd-536e529ee9e6',displayName:'Synthetic school'};
const invoice = {id:'adf94945-9b5c-4614-874e-b7ef754ca903',reference:'INV-SYNTHETIC'};
const exactIssuedAt='2026-03-01T00:15:45+05:30';
const installmentDate='2026-03-01';
const earlierInvoice = { id:'9d7f0012-04f0-4061-9ae8-f3c73d4f111e', reference:'INV-EARLIER', issuedAt:'2026-02-01T00:15:45+05:30' };
const after = '24d52735-497f-468f-8065-1bd0d08924ba';
const alert = 'This may include installments that are not yet due. Check the dates on the issued invoice.';

const fixtureOrigin='http://127.0.0.1:8080';

class FixtureApiError extends Error {
  readonly status:number;
  constructor(status:number) { super('fixture API error'); this.status=status; }
}

type Errors = { invoiceList?:boolean; invoiceDetail?:boolean; invoiceStatus?:number; invoiceTimeout?:boolean; wrongInvoice?:boolean; receiptStatus?:number; invalidLedger?:boolean; invoiceAfter?:string|string[]; invoiceResponse?:(body:string)=>Response; invoiceListResponse?:(body:string)=>Response; calls?:string[] };

async function renderFixture(remainingMinor: number, cursor?: string, errors:Errors={}) {
  const modules = new Map<string, Record<string, unknown>>();
  const calls = errors.calls ?? [];
  const session = 'synthetic-guardian';
  const fetchFixture:typeof fetch=async (url,options)=>{
    assert.ok(errors.invoiceList||errors.invoiceDetail);
    assert.ok(url instanceof URL);
    assert.equal(url.origin,fixtureOrigin);
    if(!errors.invoiceList||url.pathname==='/api/v1/me/schools')assert.equal(url.search,'');
    assert.deepEqual([options?.method,options?.cache,options?.redirect,options?.body],['GET','no-store','error',undefined]);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+session);
    if(url.pathname==='/api/v1/me/schools'){
      calls.push('school');
      return Response.json([{...school,slug:'synthetic-school',permissions:[]}]);
    }
    if(errors.invoiceList){
      assert.equal(url.pathname,'/api/v1/schools/'+school.id+'/my-fee-invoices');
      assert.deepEqual(Object.fromEntries(url.searchParams),{limit:'25',...(cursor?{after:cursor}:{})});
      calls.push('invoice list');
      if(errors.invoiceStatus)return new Response(null,{status:errors.invoiceStatus});
      const rows=[earlierInvoice,{...invoice,issuedAt:exactIssuedAt}].map(entry=>({...entry,
        studentName:'Synthetic learner',totalMinor:1234,currencyMinorDigits:3,currency:'KWD'}));
      return errors.invoiceListResponse?.(JSON.stringify(rows))??Response.json(rows);
    }
    assert.equal(url.pathname,'/api/v1/schools/'+school.id+'/my-fee-invoices/'+invoice.id);
    calls.push('invoice');
    if(errors.invoiceTimeout)throw new DOMException('Synthetic private timeout','TimeoutError');
    if(errors.invoiceStatus)return new Response('Private fixture invoice error body',{status:errors.invoiceStatus});
    const body={invoice:{...invoice,id:errors.wrongInvoice?after:invoice.id,studentName:'Synthetic learner',issuedAt:exactIssuedAt,
      totalMinor:1234,currencyMinorDigits:3,currency:'KWD'},
      lines:[{label:'Spring installment',dueOn:installmentDate,amountMinor:1234}]};
    return errors.invoiceResponse?.(JSON.stringify(body)) ?? Response.json(body);
  };
  const paths = {
    api:resolve(web,'lib/api'),
    auth:resolve(web,'lib/auth'),
    invoice:resolve(web,'lib/fee-invoices'),
    receipts:resolve(web,'lib/family-receipts'),
    runtime:resolve(web,'app/workspace/[schoolId]/my-report-cards/print-controls'),
  };
  // Evaluate the actual server route, frame, cursor parser and currency
  // formatter. Detail uses real signed-school and HTTP adapters; ledger copy
  // checks keep their independent signed fixture responses.
  function load(file: string): Record<string, unknown> {
    const cached = modules.get(file);
    if (cached) return cached;
    const {outputText,diagnostics} = ts.transpileModule(readFileSync(file,'utf8'), {
      fileName:file, reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'},
    });
    assert.deepEqual(diagnostics,[]);
    const module = {exports:{}};
    modules.set(file,module.exports);
    const imports = (name:string): unknown => {
      if (name === 'server-only') return {};
      if (name === 'next/navigation') return {
        notFound:() => {throw new Error('fixture:notFound');},
        redirect:(path:string) => {throw new Error('fixture:redirect:' + path);},
      };
      if (name === 'next/link') return ({children,prefetch:_prefetch,...attributes}: {children?:ReactNode;href:string;prefetch?:boolean}) =>
        createElement('a',attributes,children);
      if (name.endsWith('.module.css')) return {totals:'totals',list:'list',receipt:'receipt'};
      if (!name.startsWith('.')) return requireExternal(name);
      const path = resolve(dirname(file),name);
      if (path === paths.auth) return {sessionToken:async () => session};
      if (path === paths.api && !(errors.invoiceDetail||errors.invoiceList)) return {
        ApiError:FixtureApiError,
        memberships:async (token:string) => {assert.equal(token,session); calls.push('school'); return [school];},
      };
      if (path === paths.invoice && !(errors.invoiceDetail||errors.invoiceList)) return {
        IncompleteFamilyInvoiceRead:class extends Error {},
        familyInvoice:async (token:string,schoolId:string,invoiceId:string,options:unknown) => {
          assert.deepEqual([token,schoolId,invoiceId,options],[session,school.id,invoice.id,{requireCompleteResponse:true}]);
          calls.push('invoice');
          if (errors.invoiceStatus) throw new FixtureApiError(errors.invoiceStatus);
          return {invoice};
        },
      };
      if (path === paths.receipts) return {
        IncompleteFamilyReceiptHistoryRead:class extends Error {},
        familyReceipts:async (token:string,schoolId:string,issuedInvoice:unknown,cursorInput:unknown) => {
          assert.deepEqual([token,schoolId,issuedInvoice,cursorInput],[session,school.id,invoice,cursor]);
          calls.push('receipts');
          if (errors.receiptStatus) throw new FixtureApiError(errors.receiptStatus);
          if (errors.invalidLedger) throw new Error('fixture inconsistent ledger');
          return {balance:{invoiceMinor:1234, recordedMinor:1234-remainingMinor, remainingMinor, currencyMinorDigits:3, currency:'KWD'},
            payments:[{id:'98193d07-c52f-4a68-bf32-000000000002',receiptReference:'RCPT-98193D07C52F4A68BF32000000000002',
              method:'CHEQUE',receivedOn:'2026-02-28',amountMinor:480,reversed:true}]};
        },
      };
      if (path === paths.runtime) return {RevalidatePrivatePage:() => null};
      return load([path,path + '.ts',path + '.tsx'].find(existsSync) ?? path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      imports,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:fixtureOrigin}});
    return module.exports;
  }

  type Props = {params:Promise<{schoolId:string;invoiceId:string}>;searchParams:Promise<{after?:string;invoiceAfter?:string|string[]}>};
  const routePath=errors.invoiceList?'page.tsx':errors.invoiceDetail?'[invoiceId]/page.tsx':'[invoiceId]/receipts/page.tsx';
  const route = load(resolve(web,'app/workspace/[schoolId]/my-invoices',routePath)) as {
    default:(props:Props)=>Promise<ReactNode>;
  };
  const html = renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId:school.id,invoiceId:invoice.id}),
    searchParams:Promise.resolve({after:cursor,invoiceAfter:errors.invoiceAfter})}));
  assert.deepEqual(calls,errors.invoiceList?['school','invoice list']:errors.invoiceDetail?['school','invoice']:['school','invoice','receipts']);
  return html;
}

test('a positive remainder names the entire invoice and cautions that installments may not be due', async () => {
  const html = await renderFixture(754,after);
  assert.match(html,/<dt>Remaining on this invoice<\/dt><dd>KWD 0\.754<\/dd>/);
  assert.equal(html.split(alert).length - 1,1);
  assert.doesNotMatch(html,/<dt>Remaining balance<\/dt>|<dt>Amount due/);
  assert.match(html,/KWD 1\.234/);
  assert.match(html,/Back to invoice INV-SYNTHETIC/);
  assert.match(html,/First receipt page/);
  assert.match(html,/<time dateTime="2026-02-28">2026-02-28<\/time>/i);
  assert.match(html,/<dd>Reversed<\/dd>/);
  assert.match(html,/It does not collect payments or issue refunds\./);
});

test('a zero remainder retains exact amount and disclaimer, with no installment notice', async () => {
  const html = await renderFixture(0);
  assert.match(html,/<dt>Remaining on this invoice<\/dt><dd>KWD 0\.000<\/dd>/);
  assert.ok(!html.includes(alert));
  assert.match(html,/It does not collect payments or issue refunds\./);
  assert.doesNotMatch(html,/First receipt page/);
});

test('a temporarily unavailable receipt ledger offers a read-only retry on the same page and invoice', async () => {
  const invoiceAfter='1e55254a-d379-4297-8c57-85ff992588ac';
  const detail='/workspace/' + school.id + '/my-invoices/' + invoice.id;
  for (const receiptStatus of [502,503,504]) {
    const html=await renderFixture(754,after,{receiptStatus,invoiceAfter});
    assert.match(html,/Receipts are temporarily unavailable/);
    assert.ok(html.includes('href="' + detail + '/receipts?invoiceAfter=' + invoiceAfter + '&amp;after=' + after + '"'));
    assert.ok(html.includes('href="' + detail + '?invoiceAfter=' + invoiceAfter + '&amp;receiptAfter=' + after + '"'));
    assert.doesNotMatch(html,/Invoice balance|Receipt history|No receipts|KWD|RCPT-|fixture API error/);
  }
  const restored=await renderFixture(754,after,{invoiceAfter});
  assert.match(restored,/Receipt history/);
  assert.match(restored,/<dd>Reversed<\/dd>/);
});

test('authorization and invalid response failures still fail closed instead of offering ledger retry', async () => {
  for (const [receiptStatus,error] of [[401,/fixture:redirect:\/workspace/],[403,/fixture:notFound/],[404,/fixture:notFound/]] as const) {
    await assert.rejects(renderFixture(0,undefined,{receiptStatus}),error);
  }
  const calls:string[]=[];
  await assert.rejects(renderFixture(0,undefined,{invoiceStatus:500,calls}),FixtureApiError);
  assert.deepEqual(calls,['school','invoice']);
  await assert.rejects(renderFixture(0,undefined,{receiptStatus:500}),FixtureApiError);
  await assert.rejects(renderFixture(0,undefined,{invalidLedger:true}),/fixture inconsistent ledger/);
  const unparsed:string[]=[];
  await assert.rejects(renderFixture(0,'bad-cursor',{calls:unparsed}),/fixture:notFound/);
  assert.deepEqual(unparsed,[]);
});

test('exact issued invoice distinguishes its verified issuance instant from the school installment date',async()=>{
  const invoiceAfter='1e55254a-d379-4297-8c57-85ff992588ac';
  const html=await renderFixture(0,undefined,{invoiceDetail:true,invoiceAfter});
  assert.match(html,/<strong>Issued at:<\/strong> <time dateTime="2026-03-01T00:15:45\+05:30">28 Feb 2026[^<]*18:45:45 UTC<\/time>/i);
  assert.match(html,/<th scope="col">Due date<\/th>/);
  assert.match(html,/<time dateTime="2026-03-01">2026-03-01<\/time>/i);
  assert.match(html,/INV-SYNTHETIC/);
  assert.match(html,/KWD 1\.234/);
  assert.ok(html.includes('/receipts?invoiceAfter='+invoiceAfter));
  assert.doesNotMatch(html,/Receipt history|Recorded payments|Received on/);
});

test('an exact invoice denial never returns an issuance instant or reads its receipt ledger',async()=>{
  for (const [invoiceStatus,failure] of [[401,/fixture:redirect:\/workspace/],[403,/fixture:notFound/],[404,/fixture:notFound/]] as const) {
    const calls:string[]=[];
    await assert.rejects(renderFixture(0,undefined,{invoiceStatus,invoiceDetail:true,calls}),failure);
    assert.deepEqual(calls,['school','invoice']);
  }
});


test('the exact family invoice detail retries transient GET failures without presenting an issued invoice',async()=>{
  const invoiceAfter='1e55254a-d379-4297-8c57-85ff992588ac';
  const parent='/workspace/'+school.id+'/my-invoices';
  const target=parent+'/'+invoice.id;
  for(const failure of [{invoiceStatus:502},{invoiceStatus:503},{invoiceStatus:504},{invoiceTimeout:true}]){
    const outage=await renderFixture(0,undefined,{...failure,invoiceDetail:true,invoiceAfter});
    assert.match(outage,/Invoice details are temporarily unavailable/);
    assert.match(outage,/role="alert">The invoice details could not be checked/);
    assert.ok(outage.includes('href="'+target+'?invoiceAfter='+invoiceAfter+'">Retry this invoice'));
    assert.ok(outage.includes('href="'+parent+'?after='+invoiceAfter+'">My invoices'));
    assert.doesNotMatch(outage,/Issued invoice|INV-SYNTHETIC|Synthetic learner|KWD|Installments|View recorded fee receipts|Private fixture invoice error body|Synthetic private timeout/);
  }
  const first=await renderFixture(0,undefined,{invoiceStatus:503,invoiceDetail:true});
  assert.ok(first.includes('href="'+target+'">Retry this invoice'));
  const restored=await renderFixture(0,undefined,{invoiceDetail:true,invoiceAfter});
  assert.match(restored,/INV-SYNTHETIC/);
  assert.match(restored,/View recorded fee receipts/);
  assert.doesNotMatch(restored,/Invoice details are temporarily unavailable/);
});

test('invoice detail recovery does not disguise hard denial, wrong records or invalid pagination',async()=>{
  for(const invoiceStatus of [429,500]){
    const calls:string[]=[];
    await assert.rejects(renderFixture(0,undefined,{invoiceDetail:true,invoiceStatus,calls}),{message:'Eduverse API request failed'});
    assert.deepEqual(calls,['school','invoice']);
  }
  await assert.rejects(renderFixture(0,undefined,{invoiceDetail:true,wrongInvoice:true}),/Unexpected family invoice/);
  const badJsonCalls:string[]=[];
  await assert.rejects(renderFixture(0,undefined,{invoiceDetail:true,calls:badJsonCalls,
    invoiceResponse:()=>new Response('{',{headers:{'Content-Type':'application/json'}})}),SyntaxError);
  assert.deepEqual(badJsonCalls,['school','invoice']);
  const calls:string[]=[];
  await assert.rejects(renderFixture(0,undefined,{invoiceDetail:true,invoiceAfter:[after,after],calls}),/fixture:notFound/);
  assert.deepEqual(calls,[]);
});

test('partial or wrong-media invoice responses never establish invoice access; manual retry checks the same scope',async()=>{
  const invoiceAfter='1e55254a-d379-4297-8c57-85ff992588ac';
  const parent='/workspace/'+school.id+'/my-invoices';
  const target=parent+'/'+invoice.id;
  const json={'Content-Type':'application/json; charset=utf-8'};
  const range={'Content-Range':'bytes 0-19/100'};
  for(const [status,headers] of [
    [206,json], [200,{...json,...range}], [200,{'Content-Type':'text/plain'}],
  ] as const) {
    const calls:string[]=[];
    let cancelled=false;
    const incomplete=await renderFixture(0,undefined,{invoiceDetail:true,invoiceAfter,calls,invoiceResponse:(body)=>{
      // Valid JSON, exact ID and real invoice fields are insufficient if transport is not complete.
      const stream=new ReadableStream({
        start(controller){controller.enqueue(new TextEncoder().encode(body));},
        pull(controller){controller.close();},
        cancel(){cancelled=true;},
      });
      return new Response(stream,{status,headers});
    }});
    assert.deepEqual(calls,['school','invoice']);
    assert.doesNotMatch(incomplete,/Issued invoice|INV-SYNTHETIC|Synthetic learner|KWD|Spring installment|View recorded fee receipts/);
    assert.equal(cancelled,true);
    assert.match(incomplete,/role="alert">The invoice details could not be checked/);
    assert.ok(incomplete.includes('href="'+parent+'?after='+invoiceAfter+'">My invoices'));
    const href=incomplete.match(/href="([^"]+)">Retry this invoice<\/a>/)?.[1];
    assert.ok(href);
    const retry=new URL(href,'https://synthetic.example');
    assert.equal(retry.pathname,target);
    assert.equal(retry.search,'?invoiceAfter='+invoiceAfter);

    const restoreCalls:string[]=[];
    const restored=await renderFixture(0,undefined,{invoiceDetail:true,invoiceAfter:retry.searchParams.get('invoiceAfter')??undefined,
      calls:restoreCalls,invoiceResponse:(body)=>new Response(body,{headers:json})});
    assert.deepEqual(restoreCalls,['school','invoice']);
    assert.match(restored,/INV-SYNTHETIC/);
    assert.match(restored,/Spring installment/);
    assert.match(restored,/KWD 1\.234/);
    assert.ok(restored.includes(target+'/receipts?invoiceAfter='+invoiceAfter));
    assert.doesNotMatch(restored,/The invoice details could not be checked/);

    const denialCalls:string[]=[];
    await assert.rejects(renderFixture(0,undefined,{invoiceDetail:true,invoiceAfter:retry.searchParams.get('invoiceAfter')??undefined,
      calls:denialCalls,invoiceStatus:403}),/fixture:notFound/);
    assert.deepEqual(denialCalls,['school','invoice']);
  }
});


test('same-price issued invoices show each verified issue moment on the existing family list before opening details',async()=>{
  const first=await renderFixture(0,after,{invoiceList:true});
  const descriptions=new Set<string>();
  for(const entry of [earlierInvoice,{...invoice,issuedAt:exactIssuedAt}]){
    const link=[...first.matchAll(/<a ([^>]+)>View invoice<[/]a>/g)]
      .find(([,attributes])=>attributes.includes('aria-label="View invoice '+entry.reference+'"'));
    assert.ok(link);
    const described=link[1]!.match(/aria-describedby="([^"]+)"/)?.[1];
    assert.ok(described,'the invoice link has the issue moment of its specific authorized row');
    assert.ok(!descriptions.has(described));
    descriptions.add(described);
    const description=first.match(new RegExp('<p[^>]*id="'+described+'"[^>]*>(.*?)<[/]p>'))?.[1];
    assert.ok(description?.startsWith('Issued: <time dateTime="'+entry.issuedAt+'"'));
    assert.ok(link[1]!.includes('/my-invoices/'+entry.id+'?invoiceAfter='+after));
  }
  assert.match(first,/28 Feb 2026[^<]*18:45:45 UTC/);
  assert.match(first,/31 Jan 2026[^<]*18:45:45 UTC/);
  assert.doesNotMatch(first,/Due on|Overdue|Pay now/);
  const detail=await renderFixture(0,undefined,{invoiceDetail:true});
  assert.match(detail,/28 Feb 2026[^<]*18:45:45 UTC/);
  const denied:string[]=[];
  await assert.rejects(renderFixture(0,after,{invoiceList:true,invoiceStatus:403,calls:denied}),/fixture:notFound/);
  assert.deepEqual(denied,['school','invoice list']);
});

test('an incomplete family invoice list cannot reveal references or claim an empty page; only the same cursor is retried',async()=>{
  const root='/workspace/'+school.id+'/my-invoices';
  const json={'Content-Type':'application/json; charset=utf-8'};
  for(const [status,headers,blank] of [
    [206,json,false], [200,{...json,'Content-Range':'bytes 0-19/100'},false],
    [200,{'Content-Type':'text/plain'},false], [202,json,true],
  ] as const){
    const calls:string[]=[];
    let decoded=false;
    const unverified=await renderFixture(0,after,{invoiceList:true,calls,invoiceListResponse:(body)=>{
      const raw=new Response(blank?'[]':body,{status,headers});
      const parse=raw.json.bind(raw);
      raw.json=()=>{decoded=true;return parse();};
      return raw;
    }});
    assert.match(unverified,/Issued invoice list could not be verified/);
    assert.ok(unverified.includes('href="'+root+'?after='+after+'">Reload this invoice page'));
    assert.doesNotMatch(unverified,/INV-SYNTHETIC|INV-EARLIER|Synthetic learner|KWD|No issued invoices are available|View invoice |Next page/);
    assert.equal(decoded,false);
    assert.deepEqual(calls,['school','invoice list']);
  }
  const again:string[]=[];
  const verified=await renderFixture(0,after,{invoiceList:true,calls:again,
    invoiceListResponse:(body)=>new Response(body,{headers:json})});
  assert.match(verified,/INV-SYNTHETIC/);
  assert.ok(verified.includes(root+'/'+invoice.id+'?invoiceAfter='+after));
  assert.doesNotMatch(verified,/Reload this invoice page/);
  assert.deepEqual(again,['school','invoice list']);
});
