import assert from 'node:assert/strict';
import test from 'node:test';
import {boundedFollowUpJson,proveCurrentOwnFollowUpRead} from '../lib/operational-follow-ups-read.ts';
import {followUpCapability,followUpPage,followUpRow,exactFollowUpPage} from '../lib/operational-follow-ups-contracts.ts';

const school='f90a0000-0000-4000-8000-000000000001',id='f90a0000-0000-4000-8000-000000000002';
const cap=followUpCapability.parse({schoolToday:'2026-11-27',timezone:'Asia/Kolkata',latestDueOn:'2027-02-25'});
const row=followUpRow.parse({id,kind:'CHECK_SHARED_EQUIPMENT',priority:'NORMAL',dueOn:'2026-11-26',timezone:'Asia/Kolkata',state:'OPEN',revision:1});
const res=(body:BodyInit,init:ResponseInit={})=>{
  const headers=new Headers(init.headers);
  if(!headers.has('content-type'))headers.set('content-type','application/json');
  if(!headers.has('cache-control'))headers.set('cache-control','no-store');
  return new Response(body,{...init,headers});
};
test('bounded whole capability, list and exact record retain original due date',async()=>{
  assert.deepEqual(followUpCapability.parse(await boundedFollowUpJson(res(JSON.stringify(cap)))),cap);
  const list=followUpPage.parse(await boundedFollowUpJson(res(JSON.stringify([row]))));
  assert.deepEqual(list,[row]);assert.equal(exactFollowUpPage(list,'OPEN'),true);
  assert.deepEqual(followUpRow.parse(await boundedFollowUpJson(res(JSON.stringify(row)))),row);
});
test('bounded own follow-up replies reject partial, wrong media and invalid declared lengths',async()=>{
  const variants:ResponseInit[]=[{status:206},{headers:{'content-range':'bytes 0-1/2'}},{headers:{'content-type':'text/plain'}},
    {headers:{'content-type':'application/json,text/plain'}},{headers:{'content-length':'5'}},{headers:{'content-length':'99999999'}}];
  for(const init of variants)await assert.rejects(boundedFollowUpJson(res('{}',init)));
});
test('bounded own follow-up replies reject malformed UTF8, oversized stream and duplicate or nested members',async()=>{
  await assert.rejects(boundedFollowUpJson(res(new Uint8Array([123,255,125]))));
  await assert.rejects(boundedFollowUpJson(res('[]'),1));
  for(const raw of ['{"id":"x","id":"y"}','[{"id":"x","\\u0069d":"y"}]','[{"outer":{"inner":1}}]','{"outer":[{}]}','{}{}'])
    await assert.rejects(boundedFollowUpJson(res(raw)));
});
const members=[{id:school,permissions:['staff_followups.own']}];
const valid=()=>({session:async()=> 'token',memberships:async()=>members,capability:async()=>cap});
test('final read proof requires exact current session, unique own grant and school clock',async()=>{
  assert.equal(await proveCurrentOwnFollowUpRead('token',school,cap,valid()),true);
  for(const list of [[],[{id,permissions:['staff_followups.own']}],[{id:school,permissions:[]}],[...members,...members]])
    assert.equal(await proveCurrentOwnFollowUpRead('token',school,cap,{...valid(),memberships:async()=>list}),false);
  assert.equal(await proveCurrentOwnFollowUpRead('token',school,cap,{...valid(),session:async()=>null}),false);
  assert.equal(await proveCurrentOwnFollowUpRead('token',school,cap,{...valid(),capability:async()=>({...cap,timezone:'Asia/Singapore'})}),false);
});
test('final read proof fails closed on delayed session or capability denial without retry',async()=>{
  let sessionHits=0,capHits=0;
  assert.equal(await proveCurrentOwnFollowUpRead('token',school,cap,{...valid(),session:async()=>++sessionHits===1?'token':'rotated',
    capability:async()=>{capHits++;return cap;}}),false);
  assert.equal(sessionHits,2);assert.equal(capHits,1);
  assert.equal(await proveCurrentOwnFollowUpRead('token',school,cap,{...valid(),capability:async()=>{capHits++;throw Error('denied');}}),false);
  assert.equal(capHits,2);
});

test('whole own follow-up replies require exact native no-store before body parsing',async()=>{
  const body=JSON.stringify(cap);
  const make=(value:string|null)=>{
    const headers=new Headers({'content-type':'application/json'});
    if(value!==null)headers.set('cache-control',value);
    return new Response(body,{headers});
  };
  for(const valid of ['no-store',' No-Store '])
    assert.deepEqual(await boundedFollowUpJson(make(valid)),cap);
  for(const invalid of [null,'public','max-age=0','no-cache','no-store, max-age=0','no-store, no-store','"no-store"'])
    await assert.rejects(boundedFollowUpJson(make(invalid)));
  let cancelled=false;
  const tracked=new ReadableStream<Uint8Array>({cancel(){cancelled=true;}});
  const invalid=new Response(tracked,{headers:{'content-type':'application/json'}});
  await assert.rejects(boundedFollowUpJson(invalid));
  assert.equal(cancelled,true);
});
