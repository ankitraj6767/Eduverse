import assert from 'node:assert/strict';
import test from 'node:test';
import {downloadStudentRecordSample,STUDENT_RECORD_SAMPLE,STUDENT_RECORD_SAMPLE_NAME} from '../lib/student-record-sample.ts';

const origin='https://workspace.eduverse.example';
const url=origin+'/workspace/00000000-0000-4000-8000-000000000001/student-record-sample.csv';
const request=(headers:Record<string,string>={'sec-fetch-site':'same-origin'})=>new Request(url,{headers});
const granted=async()=>'granted' as const;

test('exact sample has only single-student form fields, safe fictional contents and attachment metadata',async()=>{
  const file=await downloadStudentRecordSample(request(),()=>origin,granted);
  assert.equal(file.status,200);
  assert.equal(file.headers.get('content-type'),'text/csv; charset=utf-8');
  assert.equal(file.headers.get('content-disposition'),'attachment; filename="eduverse-student-record-sample-v1.csv"');
  assert.equal(STUDENT_RECORD_SAMPLE_NAME,'eduverse-student-record-sample-v1.csv');
  assert.equal(file.headers.get('cache-control'),'private, no-store');
  assert.equal(file.headers.get('cross-origin-resource-policy'),'same-origin');
  assert.equal(file.headers.get('x-content-type-options'),'nosniff');
  const csv=await file.text();
  assert.equal(csv,STUDENT_RECORD_SAMPLE);
  assert.equal(file.headers.get('content-length'),String(new TextEncoder().encode(csv).byteLength));
  assert.deepEqual(csv.split('\r\n'),['studentNumber,displayName','EXAMPLE-001,Sample learner (fictional)','']);
  assert.match(csv.split('\r\n')[1].split(',')[0],/^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$/);
});

test('same-origin referrer can prove origin on browsers without fetch metadata',async()=>{
  const r=request({referer:origin+'/workspace/00000000-0000-4000-8000-000000000001'});
  assert.equal((await downloadStudentRecordSample(r,()=>origin,granted)).status,200);
});

test('no attachment or access call for cross-origin, bare, prefetched, HEAD or query requests',async()=>{
  const invalid=[
    request({}),request({'sec-fetch-site':'cross-site'}),request({'sec-fetch-site':'same-site'}),
    request({'sec-fetch-site':'same-origin',origin:'https://other.example'}),
    request({'sec-fetch-site':'same-origin',referer:'https://other.example/'}),
    request({'sec-fetch-site':'same-origin','sec-purpose':'prefetch;prerender'}),
    request({'sec-fetch-site':'same-origin','next-router-prefetch':'1'}),
    new Request(url,{method:'HEAD',headers:{'sec-fetch-site':'same-origin'}}),
    new Request(url+'?file=example',{headers:{'sec-fetch-site':'same-origin'}}),
  ];
  let calls=0;
  for(const r of invalid){
    const res=await downloadStudentRecordSample(r,()=>origin,async()=>{calls++;return 'granted';});
    assert.equal(res.status,403);
    assert.equal(res.headers.get('content-disposition'),null);
    assert.equal(res.headers.get('cache-control'),'private, no-store');
  }
  assert.equal(calls,0);
});

test('rechecks live authorization on each download and fails closed if authority is absent',async()=>{
  for(const [access,status] of [['granted',200],['missing',404],['signed-out',401]] as const){
    const res=await downloadStudentRecordSample(request(),()=>origin,async()=>access);
    assert.equal(res.status,status);
    assert.equal(res.headers.has('content-disposition'),status===200);
  }
  const unavailable=await downloadStudentRecordSample(request(),()=>origin,async()=>{throw new Error('upstream');});
  assert.equal(unavailable.status,503);
  assert.equal(unavailable.headers.has('content-disposition'),false);
  assert.deepEqual(await unavailable.json(),{message:'The sample CSV is unavailable right now.'});
});
