import assert from 'node:assert/strict';
import test from 'node:test';
import {verifiedHostelOperationWire} from '../lib/staff-hostel-operation-wire.ts';

const id='7f466285-b4d7-456c-bc19-1db0722d5987',day='2026-11-27';
const receipt={id,attendanceDay:day},json=JSON.stringify(receipt);
const headers={'Content-Type':'application/json','Cache-Control':'no-store'};
const response=(body=json,extra:ResponseInit={})=>new Response(body,{status:200,headers,...extra});

test('the complete private original date is necessary and creation status is only a write receipt',async()=>{
  assert.deepEqual(await verifiedHostelOperationWire(response(),day,false),receipt);
  assert.deepEqual(await verifiedHostelOperationWire(response(JSON.stringify({attendanceDay:day,id})),day,false),receipt);
  assert.deepEqual(await verifiedHostelOperationWire(response(json,{status:201}),day,true),receipt);
  assert.deepEqual(await verifiedHostelOperationWire(response(),day,true),receipt);
  assert.equal(await verifiedHostelOperationWire(response(json,{status:201}),day,false),null);
  assert.equal(await verifiedHostelOperationWire(response(), '2026-11-26',false),null);
});

test('async, empty, ranged and incorrectly cached replies cannot verify an original operation',async()=>{
  for(const option of [
    {status:206},{status:202},{status:404},
    {headers:{...headers,'Content-Range':'bytes 0-20/100'}},
    {headers:{...headers,'Content-Range':''}},
    {headers:{...headers,'Cache-Control':'public, no-store'}},
    {headers:{...headers,'Cache-Control':'public = "field", no-store'}},
    {headers:{'Content-Type':'application/json'}},
    {headers:{...headers,'Content-Type':'application/json; charset=latin1'}},
    {headers:{...headers,'Content-Length':String(json.length+1)}},
  ])assert.equal(await verifiedHostelOperationWire(response(json,option),day,false),null);
  assert.equal(await verifiedHostelOperationWire(new Response(null,{status:200,headers}),day,false),null);
  assert.deepEqual(await verifiedHostelOperationWire(response(json,{headers:{
    ...headers,'Content-Type':'application/json; charset=UTF-8','Content-Length':String(json.length),
  }}),day,false),receipt);
});

test('truncated, duplicate, oversize and private extra fields fail without returning a receipt',async()=>{
  for(const value of [
    json.slice(0,-1),json+'{}',' '.repeat(257)+json,'\ufeff'+json,JSON.stringify({...receipt,status:'PRESENT'}),
    '{"id":"'+id+'","id":"'+id+'"}',
    json.replace(id,'00000000-0000-0000-0000-000000000000'),json.replace(id,id.toUpperCase()),
    json.replace('"id"','"\\u0069d"'),
  ])assert.equal(await verifiedHostelOperationWire(response(value),day,true),null);
  assert.equal(await verifiedHostelOperationWire(new Response(Uint8Array.from([123,0xc3,0x28,125]),{headers}),day,false),null);
});
