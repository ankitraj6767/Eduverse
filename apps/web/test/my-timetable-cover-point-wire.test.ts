import assert from 'node:assert/strict';
import { test } from 'node:test';
import { isWholePrivateCoverJson,readBoundedCoverJson,readWholePrivateCoverJson } from '../lib/my-timetable-cover-point-wire.ts';
const headers={'Content-Type':'application/json; charset=utf-8','Cache-Control':'private, no-store'};
test('confirmed cover point only decodes whole complete private no-store JSON',async()=>{
  const expected={id:'exact'};
  assert.deepEqual(await readWholePrivateCoverJson(new Response(JSON.stringify(expected),{headers})),expected);
  for(const [status,extra] of [[206,{}],[202,{}],[404,{}],[200,{'Content-Range':'bytes 0-2/3'}],
    [200,{'Cache-Control':'public, no-store'}],[200,{'Cache-Control':'private'}],[200,{'Content-Type':'text/html'}]] as const){
    const reply=new Response(JSON.stringify(expected),{status,headers:{...headers,...extra}});
    assert.equal(isWholePrivateCoverJson(reply),false);
    assert.equal(await readWholePrivateCoverJson(reply),null);
  }
});
test('confirmed cover point rejects truncated, malformed and oversized bodies',async()=>{
  assert.equal(await readWholePrivateCoverJson(new Response('{"id":',{headers})),null);
  assert.equal(await readWholePrivateCoverJson(new Response('{}',{headers:{...headers,'Content-Length':'20'}})),null);
  assert.equal(await readWholePrivateCoverJson(new Response(JSON.stringify('x'.repeat(3000)),{headers})),null);
  assert.deepEqual(await readBoundedCoverJson(new Response('[]'),65536),[]);
});
