'use strict';
const {test} = require('node:test');
const assert = require('node:assert/strict');
const {smoke, validateBoundary, LIMIT} = require('./check-synthetic-web-performance-smoke.cjs');
const origin = 'http://127.0.0.1:3000';
function reply(url, kind) {
  const workspace = url.endsWith('/workspace');
  const headers = {'content-type':'text/html'};
  if (workspace) Object.assign(headers, {'cache-control':'private,no-store','x-robots-tag':'noindex,nofollow'});
  let text = workspace ? '<form action="/auth/login" method="post">Sign in to Eduverse</form>' : 'The school platform <a href="/workspace">link</a>';
  if (kind === 'cookie') headers['set-cookie']='test';
  if (kind === 'cache' && workspace) headers['cache-control']='public';
  if (kind === 'large') text='x'.repeat(LIMIT+1);
  if (kind === 'wrong-home' && !workspace) text='wrong';
  if (kind === 'private' && workspace) text='Choose a school';
  const response = new Response(text,{status:kind==='status'?503:200,headers});
  Object.defineProperty(response,'url',{value:kind==='origin'?'http://example.invalid/':url});
  return response;
}
test('fixed count and phase concurrency, no dynamic target, exact signed-out responses', async()=>{
  let active=0, total=0; const maxima=[0,0,0];
  const result=await smoke(async (url, options)=>{
    assert.ok([origin+'/',origin+'/workspace'].includes(url));
    assert.equal(options.method,'GET'); assert.equal(options.redirect,'manual');
    assert.ok(options.signal instanceof AbortSignal); assert.deepEqual(options.headers,{accept:'text/html'});
    const phase=Math.floor(total++/16); active++; maxima[phase]=Math.max(maxima[phase],active);
    await new Promise(resolve=>setImmediate(resolve)); active--;
    return reply(url);
  });
  assert.equal(total,48); assert.deepEqual(maxima,[1,2,4]);
  assert.deepEqual(result.phases.map(p=>p.concurrency),[1,2,4]);
  for (const phase of result.phases) for (const row of phase.routes) {
    assert.equal(row.attempts,8); assert.equal(row.successful,8); assert.equal(row.errors,0);
    assert.ok(row.p50Ms>=0 && row.p95Ms>=row.p50Ms);
  }
});
for(const kind of ['cookie','cache','large','wrong-home','private','status','origin']) {
  test('invalid '+kind+' is never a successful measured observation',async()=>{
    const result=await smoke(async url=>reply(url,kind));
    assert.equal(result.requests,48);
    for(const phase of result.phases) assert.ok(phase.routes.some(row=>row.errors===8 && row.successful===0 && row.p50Ms===null && row.p95Ms===null));
  });
}
test('aborted deadline refuses before dispatch and prevents later batches',async()=>{
  const signal=new AbortController(); signal.abort();
  let total=0;
  await assert.rejects(smoke(async()=>{total++;},signal.signal),/DEADLINE/);
  assert.equal(total,0);
  const next=new AbortController();
  await assert.rejects(smoke(async url=>{total++;next.abort();return reply(url)},next.signal),/DEADLINE/);
  assert.equal(total,1);
});
test('runtime topology negative cases refuse before network',()=>{
  const mount='1 0 1:0 / / ro - overlay overlay ro\n2 1 0:2 / /tmp rw,nodev,nosuid,noexec - tmpfs tmpfs rw\n3 1 0:3 / /app/.next/cache rw,nodev,nosuid,noexec - tmpfs tmpfs rw';
  assert.doesNotThrow(()=>validateBoundary([1000,1000],['lo'],mount));
  assert.throws(()=>validateBoundary([0,1000],['lo'],mount),/RUNTIME_USER/);
  assert.throws(()=>validateBoundary([1000,1000],['lo','eth0'],mount),/LOOPBACK_NAMESPACE/);
  assert.throws(()=>validateBoundary([1000,1000],['lo'],mount.replace('/tmp rw,nodev','/tmp rw')),/FILE_BOUNDARIES/);
});
