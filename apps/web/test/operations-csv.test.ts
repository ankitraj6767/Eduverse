import assert from 'node:assert/strict';
import {test} from 'node:test';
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
