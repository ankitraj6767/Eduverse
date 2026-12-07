import assert from 'node:assert/strict';
import {test} from 'node:test';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import type {NextRequest} from 'next/server';
import ts from 'typescript';
import {
  isOperationsCsv,isOperationsCsvIntent,OPERATIONS_CSV_MAX_BYTES,operationsCsvDay,operationsCsvPath,readOperationsCsv,
} from '../lib/operations-csv-contracts.ts';

const school='a39fbe8c-91ed-4e0b-9b86-82cbe511bf72';
const today='2024-03-01',day='2024-02-29';
const head='date_basis,school_local_date,section,indicator,count\r\n';
const attendance=[
  'attendance_day,'+day+',attendance,marked,3',
  'attendance_day,'+day+',attendance,present,2',
  'attendance_day,'+day+',attendance,late,1',
  'attendance_day,'+day+',attendance,absent,0',
  'attendance_day,'+day+',attendance,excused,0',
].join('\r\n')+'\r\n';
const admissions='current_school_day,'+today+',admissions,cases,0\r\n';
const valid=head+attendance+admissions;
const bytes=(value:string)=>new TextEncoder().encode(value);
const headers={'Content-Type':'text/csv; charset=UTF-8'};

test('CSV intent only accepts same-origin explicit fetch; rejects speculative or direct navigations',()=>{
  const origin='https://eduverse.example.test';
  const raw={'x-eduverse-operations-download':'1',accept:'text/csv','sec-fetch-site':'same-origin','sec-fetch-mode':'same-origin'};
  assert(isOperationsCsvIntent(new Headers(raw),origin));
  assert(isOperationsCsvIntent(new Headers({
    'x-eduverse-operations-download':'1',accept:'text/csv',referer:origin+'/workspace',
  }),origin));
  const deniedHeaders=[
    ['sec-fetch-site','same-site'],['sec-fetch-mode','navigate'],['sec-fetch-site','cross-site'],
    ['origin','https://evil.example.test'],['next-router-prefetch','1'],
    ['sec-purpose','prefetch;prerender'],['purpose','PREFETCH'],['x-eduverse-operations-download','0'],['accept','*/*'],
  ] as const;
  for(const [name,value] of deniedHeaders){
    const altered=new Headers(raw);
    altered.set(name,value);
    assert(!isOperationsCsvIntent(altered,origin));
  }
  assert(!isOperationsCsvIntent(new Headers({accept:'text/csv','x-eduverse-operations-download':'1'}),origin));
  assert(!isOperationsCsvIntent(new Headers({'sec-fetch-site':'same-origin'}),origin));
});

test('download requires one exact valid date and a canonical school ID',()=>{
  assert.equal(operationsCsvPath(school,day),'/workspace/'+school+'/operations/overview.csv?day='+day);
  assert.equal(operationsCsvDay(new URLSearchParams({day})),day);
  for(const input of ['', 'day=2025-02-29','day=1899-12-31','day=2024-2-29','day='+day+'&day='+day,
    'day='+day+'&forward=https://evil.example.test','date='+day])
    assert.equal(operationsCsvDay(new URLSearchParams(input)),null);
  assert.throws(()=>operationsCsvPath('../not-a-school',day));
});

test('only the complete canonical aggregate groups and exact dates are allowed',()=>{
  assert(isOperationsCsv(bytes(valid),today,day));
  assert(isOperationsCsv(bytes(head+admissions),today,day));
  assert(isOperationsCsv(bytes(head),today,day)); // legitimately no permitted groups
  for(const bad of [
    '\ufeff'+valid, valid.replace(/\r\n/g,'\n'), valid+'\r\n', head+admissions+admissions,
    head+admissions+attendance, valid.replace(day,'2024-02-28'), valid.replace(today,'2024-02-28'),
    valid.replace('cases,0','cases,=1+2'), valid.replace('cases,0','cases,Private Pupil'),
    valid.replace('cases,0','cases,00'), valid.replace('cases,0','cases,9007199254740992'),
    valid.replace('cases,0','pupil_name,0'), valid.replace('cases,0','cases,0,extra'),
    valid.replace('attendance,marked,3','attendance,marked,4'),
    valid.replace('attendance,excused,0\r\n',''), valid.replace('date_basis','unknown'),
    head+'current_school_day,'+today+',learners,rostered,0\r\ncurrent_school_day,'+today+',learners,placed_today,1\r\n',
  ])assert(!isOperationsCsv(bytes(bad),today,day));
  assert(!isOperationsCsv(Uint8Array.of(255,0,10),today,day));
});

test('bounded upstream reader validates type, stream, length and content instead of trusting attachment metadata',async()=>{
  const normal=new Response(valid,{headers:{...headers,'content-length':String(bytes(valid).length),
    'content-disposition':'attachment; filename="untrusted.html"'}});
  assert.deepEqual(await readOperationsCsv(normal,today,day),bytes(valid));
  for(const response of [
    new Response(valid,{headers:{'content-type':'text/html'}}),
    new Response(valid,{status:206,headers}),
    new Response(valid,{headers:{...headers,'Content-Range':'bytes 0-99/200'}}),
    new Response(valid,{headers:{...headers,'Content-Range':''}}),
    new Response(valid,{headers:{...headers,'content-length':String(bytes(valid).length+1)}}),
    new Response(valid,{headers:{...headers,'content-length':String(OPERATIONS_CSV_MAX_BYTES+1)}}),
  ])await assert.rejects(readOperationsCsv(response,today,day));
  let canceled=false;
  const extra=new ReadableStream<Uint8Array>({
    start(controller){controller.enqueue(new Uint8Array(OPERATIONS_CSV_MAX_BYTES+1));},
    cancel(){canceled=true;},
  });
  await assert.rejects(readOperationsCsv(new Response(extra,{headers}),today,day),/size limit/);
  assert(canceled);
});

test('the CSV GET rejects a ranged 200 without losing legitimate permission-filtered downloads',async()=>{
  const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
  const origin='https://api.eduverse.example.test',app='https://eduverse.example.test',token='synthetic-aggregate-reader';
  const base='/api/v1/schools/'+school+'/operations';
  const expected=['/api/v1/me/schools',base+'/capabilities',base+'/overview.csv?day='+day];
  const calls:string[]=[],modules=new Map<string,Record<string,unknown>>();
  let csv=()=>new Response(head+admissions,{headers:{...headers,'Cache-Control':'no-store'}});
  const request:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.method,'GET');
    assert.equal(options?.redirect,'error');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname+url.search);
    if(url.pathname===expected[0])return Response.json([{id:school,slug:'synthetic-school',
      displayName:'Synthetic school',permissions:['analytics.overview.read']}]);
    if(url.pathname===expected[1])return Response.json({enabled:true,schoolToday:today,
      earliestAttendanceDay:'2024-01-31',timezone:'Asia/Kolkata'});
    assert.equal(url.pathname+url.search,expected[2]);
    assert.equal(new Headers(options?.headers).get('Accept'),'text/csv');
    return csv();
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only')return {};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,appOrigin:()=>app};
      return load([path,path+'.ts'].find(existsSync)??path);
    },mod,mod.exports,request,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/operations/overview.csv/route.ts')) as
    typeof import('../app/workspace/[schoolId]/operations/overview.csv/route.ts');
  const download=async()=>{
    const nextUrl=new URL(app+operationsCsvPath(school,day));
    const incoming=new Request(nextUrl,{headers:{accept:'text/csv','sec-fetch-site':'same-origin','sec-fetch-mode':'same-origin',
      'x-eduverse-operations-download':'1'}});
    const response=await route.GET(Object.assign(incoming,{nextUrl}) as unknown as NextRequest,
      {params:Promise.resolve({schoolId:school})});
    assert.deepEqual(calls.splice(0),expected);
    assert.equal(response.headers.get('Cache-Control'),'private, no-store');
    return response;
  };
  const scoped=await download();
  assert.equal(scoped.status,200);
  assert.equal(await scoped.text(),head+admissions);
  assert.match(scoped.headers.get('Content-Disposition')??'',/^attachment;/);
  csv=()=>new Response(head,{headers:{...headers,'Cache-Control':'no-store'}});
  const empty=await download();
  assert.equal(empty.status,200);
  assert.equal(await empty.text(),head);
  const complete=head+admissions+'current_school_day,'+today+',transport,published_routes,1\r\n';
  csv=()=>new Response(head+admissions,{headers:{...headers,'Cache-Control':'no-store',
    'Content-Range':'bytes 0-'+(bytes(head+admissions).length-1)+'/'+bytes(complete).length}});
  const ranged=await download();
  assert.equal(ranged.status,503);
  assert.equal(ranged.headers.get('Content-Disposition'),null);
  assert.deepEqual(await ranged.json(),{message:'The operations CSV is unavailable right now.'});
});
