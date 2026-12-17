import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as invoiceIntegrity from '../lib/invoice-integrity-contracts.ts';
import {invoiceIntegrityPath,invoiceIntegrityView} from '../lib/invoice-integrity-contracts.ts';

const full={currency:'INR',currencyMinorDigits:2,schoolToday:'2090-01-10',invoiceMinor:'9007199254740993',
  scheduledThroughTodayMinor:'9007199254740993',grossRecordedMinor:'90071992547409930000000000000000',
  reversedMinor:'90071992547409920992800745259007',activeRecordedMinor:'9007199254740993',remainingMinor:'0',
  status:'FULLY_RECORDED',discrepancies:[]};
test('exact string arithmetic validates fully recorded and rejects forged healthy totals',()=>{
  assert.equal(invoiceIntegrityView.safeParse(full).success,true);
  assert.equal(invoiceIntegrityView.safeParse({...full,activeRecordedMinor:'9007199254740992'}).success,false);
  for(const change of [{remainingMinor:'4'},{remainingMinor:null},{invoiceMinor:24},{currencyMinorDigits:4},
    {scheduledThroughTodayMinor:'9007199254740994'},{status:'UNRECORDED'},{schoolToday:'2090-02-30'}]){
    assert.equal(invoiceIntegrityView.safeParse({...full,...change}).success,false);
  }
});
test('uncertain totals remain unavailable while named independent discrepancies are preserved',()=>{
  const review={...full,status:'NEEDS_REVIEW',discrepancies:['UNSUPPORTED_CURRENCY','RECEIPT_PARTITION_MISMATCH'],
    currency:'ZZZ',currencyMinorDigits:null,grossRecordedMinor:'9',remainingMinor:null};
  const parsed=invoiceIntegrityView.parse({...review,studentName:'not exposed',receiptId:'not exposed'});
  assert.equal(parsed.currencyMinorDigits,null);
  assert.equal(parsed.remainingMinor,null);
  assert.equal('studentName' in parsed,false);
  assert.equal('receiptId' in parsed,false);
  assert.equal(invoiceIntegrityView.safeParse({...review,remainingMinor:'0'}).success,false);
  assert.equal(invoiceIntegrityView.safeParse({...review,discrepancies:['UNSUPPORTED_CURRENCY','UNSUPPORTED_CURRENCY']}).success,false);
  assert.equal(invoiceIntegrityView.safeParse({...review,discrepancies:['UNRECOGNIZED']}).success,false);
});
test('integrity remains nested under one scoped staff invoice only',()=>{
  const school='a509f140-6adf-4a60-ae2d-84a2f6416037',invoice='55f6d177-2c8c-45c6-a62d-27aa88f92182';
  assert.equal(invoiceIntegrityPath(school,invoice),'/workspace/'+school+'/fees/invoices/'+invoice+'/integrity');
  assert.throws(()=>invoiceIntegrityPath(school,'../my-invoices'));
});

const structuralScheduleFindings=['MISSING_ISSUED_LINES','INVALID_LINE_SEQUENCE','INVALID_LINE_SCHEDULE'];
for(const finding of structuralScheduleFindings){
  test(finding+' cannot accompany an amount scheduled through today',()=>{
    const reviewed={...full,status:'NEEDS_REVIEW',discrepancies:[finding],remainingMinor:null};
    assert.equal(invoiceIntegrityView.safeParse({...reviewed,scheduledThroughTodayMinor:null}).success,true);
    assert.equal(invoiceIntegrityView.safeParse(reviewed).success,false);
  });
}
test('ledger-only review preserves an independently valid schedule and rejects a contradictory omission',()=>{
  const reviewed={...full,status:'NEEDS_REVIEW',discrepancies:['RECEIPT_PARTITION_MISMATCH'],
    grossRecordedMinor:'90071992547409930000000000000001',remainingMinor:null};
  assert.equal(invoiceIntegrityView.safeParse(reviewed).success,true);
  assert.equal(invoiceIntegrityView.safeParse({...reviewed,scheduledThroughTodayMinor:null}).success,false);
});

test('only native findings coherent with the same exact receipt totals survive review',()=>{
  const review={...full,status:'NEEDS_REVIEW',remainingMinor:null};
  const partition='RECEIPT_PARTITION_MISMATCH',exceeds='ACTIVE_EXCEEDS_INVOICE';
  const grossHigher='90071992547409930000000000000001',activeHigher='9007199254740994';
  const separate='RECEIPT_EXCEEDS_INVOICE';
  for(const row of [
    {...review,discrepancies:[partition]},
    {...review,discrepancies:[exceeds]},
    {...review,grossRecordedMinor:grossHigher,discrepancies:[separate]},
    {...review,activeRecordedMinor:activeHigher,grossRecordedMinor:grossHigher,discrepancies:[separate]},
    {...review,activeRecordedMinor:activeHigher,discrepancies:[exceeds]},
    {...review,activeRecordedMinor:activeHigher,discrepancies:[partition]},
  ])assert.equal(invoiceIntegrityView.safeParse(row).success,false);
  for(const row of [
    {...review,discrepancies:[separate]},
    {...review,grossRecordedMinor:grossHigher,discrepancies:[partition]},
    {...review,activeRecordedMinor:activeHigher,grossRecordedMinor:grossHigher,discrepancies:[exceeds]},
    {...review,activeRecordedMinor:activeHigher,grossRecordedMinor:grossHigher,discrepancies:[exceeds,separate]},
    {...review,activeRecordedMinor:activeHigher,discrepancies:[partition,exceeds]},
    // Missing lines can produce an actual zero issued total in the native review snapshot.
    {...review,invoiceMinor:'0',scheduledThroughTodayMinor:null,discrepancies:['MISSING_ISSUED_LINES',exceeds,separate]},
  ])assert.equal(invoiceIntegrityView.safeParse(row).success,true);
});

const web=fileURLToPath(new URL('../',import.meta.url));
const external=createRequire(import.meta.url);
const school='a509f140-6adf-4a60-ae2d-84a2f6416037', invoice='55f6d177-2c8c-45c6-a62d-27aa88f92182';
const invoicePath='/workspace/'+school+'/fees/invoices/'+invoice, integrityApi='/api/v1/schools/'+school+'/fee-invoices/'+invoice+'/recorded-payments/integrity';
const membershipApi='/api/v1/me/schools';
const routeDirectory='app/workspace/[schoolId]/fees/invoices/[invoiceId]/integrity';
function routeFixture(options:{row?:unknown;status?:number;headers?:HeadersInit;schoolId?:string;invoiceId?:string;permissions?:readonly string[];signed?:boolean}={}){
  const session='synthetic-integrity-staff',cache=new Map<string,object>(),calls:string[]=[];
  const fixtureFetch:typeof fetch=async(input,init)=>{
    assert.ok(input instanceof URL);
    calls.push(input.pathname+input.search);
    assert.equal(input.origin,'https://integrity-fixture.invalid');
    assert.equal(init?.method,'GET');
    assert.equal(init?.body,undefined);
    assert.equal(init?.cache,'no-store');
    assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+session);
    if(input.pathname===membershipApi){
      return Response.json([{id:school,displayName:'Synthetic school',slug:'synthetic-school',
        permissions:options.permissions??['fees.read']}]);
    }
    assert.equal(input.pathname+input.search,integrityApi);
    return options.status&&options.status>=400?new Response(null,{status:options.status}):
      Response.json(options.row??full,{status:options.status,headers:options.headers});
  };
  function load(file:string){
    const cached=cache.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const exports={};
    cache.set(file,exports);
    const imports=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {
        notFound:()=>{throw Error('Synthetic 404');},
        redirect:(path:string)=>{throw Error('Synthetic redirect: '+path);},
      };
      if(name.endsWith('/frame'))return {FeeFrame:({children}:{children:ReactNode})=>createElement('main',null,children)};
      if(name.endsWith('/auth'))return {sessionToken:async()=>options.signed===false?undefined:session};
      if(name.endsWith('/invoice-integrity-contracts'))return invoiceIntegrity;
      if(name.startsWith('.'))return load(resolve(dirname(file),name+'.ts'));
      return external(name);
    };
    compileFunction(outputText,['require','exports','fetch','process'],{filename:file})(
      imports,exports,fixtureFetch,{env:{EDUVERSE_API_ORIGIN:'https://integrity-fixture.invalid'}});
    return exports;
  }
  const route=load(resolve(web,routeDirectory,'page.tsx')) as typeof import('../app/workspace/[schoolId]/fees/invoices/[invoiceId]/integrity/page.tsx');
  const render=async(ledgerAfter?:string|string[])=>renderToStaticMarkup(await route.default({params:Promise.resolve({
    schoolId:options.schoolId??school,invoiceId:options.invoiceId??invoice,
  }),searchParams:Promise.resolve({ledgerAfter})}));
  return {render,calls};
}
test('inconsistent schedule evidence gives a neutral no-amount view with exact invoice and manual refresh links',async()=>{
  const review={...full,status:'NEEDS_REVIEW',discrepancies:['INVALID_LINE_SCHEDULE'],remainingMinor:null};
  const contradicted=routeFixture({row:review,schoolId:school.toUpperCase(),invoiceId:invoice.toUpperCase()});
  const html=await contradicted.render();
  assert.match(html,/Integrity information unavailable/);
  assert.match(html,/role="alert"/);
  assert.doesNotMatch(html,/Ledger amounts|Needs review|INR [0-9]|[Rr]ecord payment|[Pp]ay now/);
  assert.ok(html.includes('href="'+invoicePath+'"'));
  assert.ok(html.includes('href="'+invoicePath+'/integrity"'));
  assert.deepEqual(contradicted.calls,[membershipApi,integrityApi]);

  const verified=routeFixture({row:{...review,scheduledThroughTodayMinor:null}});
  const validHtml=await verified.render();
  assert.match(validHtml,/Needs review/);
  assert.match(validHtml,/The issued due-date schedule is invalid/);
  assert.match(validHtml,/<dt>Scheduled through the school date<\/dt><dd>Unavailable<\/dd>/);
  assert.match(validHtml,/<dt>Amount not recorded against this invoice<\/dt><dd>Unavailable<\/dd>/);
  assert.doesNotMatch(validHtml,/[Rr]ecord payment|[Pp]ay now/);
  assert.deepEqual(verified.calls,[membershipApi,integrityApi]);
});
test('hard role, tenant and non-issued denials never become a recoverable amount view',async()=>{
  for(const [opts,expected,calls] of [
    [{signed:false},/Synthetic redirect: \/workspace/ ,[]],
    [{schoolId:'c24eb8c5-4f64-48d3-8be8-eb090fc619af'},/Synthetic 404/,[membershipApi]],
    [{permissions:['fees.payments.record']},/Synthetic 404/,[membershipApi]],
    [{invoiceId:'not-an-invoice'},/Synthetic 404/,[]],
    [{status:401},/Synthetic redirect: \/workspace/,[membershipApi,integrityApi]],
    [{status:403},/Synthetic 404/,[membershipApi,integrityApi]],
    [{status:404},/Synthetic 404/,[membershipApi,integrityApi]],
  ] as const){
    const fixture=routeFixture(opts);
    await assert.rejects(fixture.render(),expected);
    assert.deepEqual(fixture.calls,calls);
  }
});
test('temporary integrity read failure keeps only the exact retry and invoice navigation',async()=>{
  const outage=routeFixture({status:503});
  const html=await outage.render();
  assert.match(html,/Integrity information unavailable/);
  assert.doesNotMatch(html,/Ledger amounts|Fully recorded|INR [0-9]/);
  assert.ok(html.includes('href="'+invoicePath+'"'));
  assert.ok(html.includes('href="'+invoicePath+'/integrity"'));
  assert.deepEqual(outage.calls,[membershipApi,integrityApi]);
});

test('a nominally successful ranged integrity response cannot certify the invoice snapshot',async()=>{
  const rangeOptions={row:full,headers:{'Content-Range':'items 0-0/2'}};
  for(const options of [rangeOptions,{row:full,status:202},{row:full,status:206}]){
    const f=routeFixture(options);
    const neutral=await f.render();
    assert.match(neutral,/Integrity information unavailable/);
    assert.doesNotMatch(neutral,/No discrepancy was found|Ledger amounts|Fully recorded|INR [0-9]/);
    assert.ok(neutral.includes('href="'+invoicePath+'">Back to this invoice'));
    assert.ok(neutral.includes('href="'+invoicePath+'/integrity">Refresh integrity check'));
    assert.deepEqual(f.calls,[membershipApi,integrityApi]);
  }
  const complete=routeFixture({row:full});
  const verified=await complete.render();
  assert.match(verified,/Ledger amounts/);
  assert.match(verified,/Fully recorded/);
  assert.match(verified,/No discrepancy was found/);
  assert.doesNotMatch(verified,/Integrity information unavailable/);
  assert.deepEqual(complete.calls,[membershipApi,integrityApi]);
});

test('reconciling this invoice preserves the exact originating receipt page through refresh and outages',async()=>{
  const after='77b668fb-afca-46e8-9193-565a95328e03';
  for(const status of [200,503]){
    const fixture=routeFixture({status});
    const html=await fixture.render(after);
    assert.ok(html.includes('href="'+invoicePath+'/recorded-payments?after='+after+'">Back to the recorded payments page'));
    assert.ok(html.includes('href="'+invoicePath+'/integrity?ledgerAfter='+after+'">Refresh integrity check'));
    assert.deepEqual(fixture.calls,[membershipApi,integrityApi],'return links must not read any receipt or alter the native integrity path');
  }
  const first=routeFixture(),firstPage=await first.render('first');
  assert.ok(firstPage.includes('href="'+invoicePath+'/recorded-payments">Back to the recorded payments page'));
  for(const input of [undefined,['first',after],'https://not-eduverse.test',after+'?other=1']){
    const invalid=routeFixture(),html=await invalid.render(input);
    assert.doesNotMatch(html,/Back to the recorded payments page|not-eduverse.test|ledgerAfter=/);
    assert.match(html,/Ledger amounts/);
    assert.deepEqual(invalid.calls,[membershipApi,integrityApi]);
  }
  const denied=routeFixture({status:404});
  await assert.rejects(denied.render(after),/Synthetic 404/);
  assert.deepEqual(denied.calls,[membershipApi,integrityApi]);
});

test('contradictory receipt review evidence exposes no amounts and preserves exact receipt navigation',async()=>{
  const after='77b668fb-afca-46e8-9193-565a95328e03';
  const review={...full,status:'NEEDS_REVIEW',remainingMinor:null,discrepancies:['ACTIVE_EXCEEDS_INVOICE']};
  for(const row of [review,{...review,discrepancies:['RECEIPT_EXCEEDS_INVOICE'],activeRecordedMinor:'9007199254740994',
    grossRecordedMinor:'90071992547409930000000000000001'}]){
    const fixture=routeFixture({row});
    const html=await fixture.render(after);
    assert.match(html,/Integrity information unavailable/);
    assert.doesNotMatch(html,/Ledger amounts|Needs review|9007199254740993|Active recorded amounts exceed/);
    assert.ok(html.includes('href="'+invoicePath+'/recorded-payments?after='+after+'">Back to the recorded payments page'));
    assert.deepEqual(fixture.calls,[membershipApi,integrityApi]);
  }

  const coherent=routeFixture({row:{...review,activeRecordedMinor:'9007199254740994',
    grossRecordedMinor:'90071992547409930000000000000001'}});
  const html=await coherent.render(after);
  assert.match(html,/Needs review/);
  assert.match(html,/Active recorded amounts exceed the invoice amount/);
  assert.match(html,/<dt>Amount not recorded against this invoice<\/dt><dd>Unavailable<\/dd>/);
  assert.deepEqual(coherent.calls,[membershipApi,integrityApi]);
});
