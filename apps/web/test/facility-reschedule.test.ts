import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import ts from 'typescript';
import {test} from 'node:test';
import {randomBytes} from 'node:crypto';
import {facilityMoveScope,facilityMoveInterval,facilityMoveReview,facilityMoveDestinationId,exactFacilityMoveEndpoint,
  facilityMoveQuery,sameFacilityMoveInterval,sameFacilityMoveReview,verifyFacilityMoveReceipt,verifyFacilityMoveReview,
  runFacilityMove,type FacilityMoveReview} from '../lib/facility-reschedule-contracts.ts';
import {sealFacilityMove,openFacilityMove,openFacilityMoveAttempt,facilityMoveEpochs,claimFacilityMove,finishFacilityMove,claimLegacyFacilityAction,finishLegacyFacilityAction} from '../lib/facility-reschedule-ticket.ts';

const id=(n:number)=>'a132f06c-8f27-4018-8000-'+String(n).padStart(12,'0');
const scope=facilityMoveScope.parse({school:id(1),category:id(2),facility:id(3),reservation:id(4)});
const source=facilityMoveInterval.parse({startsAt:'2027-11-07T01:45:00-04:00',endsAt:'2027-11-07T01:15:00-05:00',timezone:'America/New_York'});
const target=facilityMoveInterval.parse({startsAt:'2027-11-08T10:00:00+05:30',endsAt:'2027-11-08T10:30:00+05:30',timezone:'Asia/Kolkata'});
const review=facilityMoveReview.parse({originalReservationId:scope.reservation,reviewedOriginalRevision:0,source,target,fingerprint:'a'.repeat(64)});
const receipt=(cancelled=false)=>({originalReservationId:scope.reservation,destinationReservationId:facilityMoveDestinationId(review.fingerprint),source,target,destinationCancelled:cancelled});
function fixture(prior:unknown|null,after:unknown|null|Error,post:()=>Promise<{status:number;body:unknown}>,before:FacilityMoveReview=review){
  let reads=0,reviews=0,writes=0;
  return {run:()=>runFacilityMove(review,async()=>{reviews++;return before;},async()=>{
    if(++reads===1)return prior;if(after instanceof Error)throw after;return after;},async()=>{writes++;return post();},async()=>true),
    counts:()=>({reads,reviews,writes})};
}
test('exact same room path and strict review/receipt proof do not infer ownership or current active state',()=>{
  assert.match(exactFacilityMoveEndpoint(scope),new RegExp('/items/'+scope.facility+'/reservations/'+scope.reservation+'$'));
  assert.deepEqual(verifyFacilityMoveReview(review,scope,source,target),review);
  assert.throws(()=>verifyFacilityMoveReview({...review,originalReservationId:id(10)},scope,source,target));
  assert.throws(()=>verifyFacilityMoveReview({...review,source:{...source,ownerSubject:'private'}},scope,source,target));
  assert.throws(()=>verifyFacilityMoveReview({...review,reviewedOriginalRevision:1},scope,source,target));
  assert.deepEqual(verifyFacilityMoveReceipt(receipt(),review,201),receipt());
  assert.deepEqual(verifyFacilityMoveReceipt(receipt(true),review,200),receipt(true));
  assert.throws(()=>verifyFacilityMoveReceipt(receipt(true),review,201));
  assert.throws(()=>verifyFacilityMoveReceipt({...receipt(),state:'BOOKED'},review,200));
  assert.throws(()=>verifyFacilityMoveReceipt({...receipt(),destinationReservationId:id(7)},review,200));
});
test('stored original DST offsets and zone are immutable, even when another representation has same instant',()=>{
  assert.equal(sameFacilityMoveInterval(source,{...source,startsAt:'2027-11-07T05:45:00Z'}),false);
  assert.equal(sameFacilityMoveInterval(source,{...source,timezone:'UTC'}),false);
  assert.equal(sameFacilityMoveInterval(target,{...target,endsAt:'2027-11-08T05:00:00Z'}),false);
  assert.equal(sameFacilityMoveInterval({startsAt:'2027-11-08T10:00:00Z',endsAt:'2027-11-08T11:00:00Z',timezone:'UTC'},
    {startsAt:'2027-11-08T10:00:00+00:00',endsAt:'2027-11-08T11:00:00+00:00',timezone:'UTC'}),true);
  assert.equal(sameFacilityMoveReview(review,{...review,target:{...target,timezone:'UTC'}}),false);
  assert.throws(()=>verifyFacilityMoveReview({...review,target:{...target,timezone:'UTC'}},scope,source,target));
  assert.equal(facilityMoveQuery.safeParse({selection:'bad',check:'1'}).success,false);
});
test('strict receipt and separate recorded GET are both required for a new move',async()=>{
  const f=fixture(null,receipt(),async()=>({status:201,body:receipt()}));
  assert.deepEqual(await f.run(),{kind:'verified',destinationCancelled:false});assert.deepEqual(f.counts(),{reads:2,reviews:1,writes:1});
  const absent=fixture(null,null,async()=>({status:201,body:receipt()}));assert.deepEqual(await absent.run(),{kind:'uncertain'});
});
test('previous exact receipt, including later explicit cancellation, never submits again',async()=>{
  const f=fixture(receipt(true),null,async()=>{assert.fail('Must not rebook');});
  assert.deepEqual(await f.run(),{kind:'verified',destinationCancelled:true});assert.deepEqual(f.counts(),{reads:1,reviews:0,writes:0});
});
test('stale timezone or immutable reviewed interval blocks write even after receipt absence',async()=>{
  const altered={...review,target:{...target,timezone:'UTC'}};
  const f=fixture(null,receipt(),async()=>{assert.fail('Must not submit stale review');},altered);
  assert.deepEqual(await f.run(),{kind:'stale'});assert.equal(f.counts().writes,0);
});
test('lost response uses exact GET historical proof without another POST',async()=>{
  const f=fixture(null,receipt(true),async()=>{throw Error('lost response');});
  assert.deepEqual(await f.run(),{kind:'verified',destinationCancelled:true});assert.equal(f.counts().writes,1);
  const missing=fixture(null,new Error('readback lost'),async()=>{throw Error('lost response');});
  assert.deepEqual(await missing.run(),{kind:'uncertain'});assert.equal(missing.counts().writes,1);
});
test('malformed/received non-success and wrong receipt offset never announce positive status',async()=>{
  for(const result of [{status:409,body:null},{status:201,body:{...receipt(),target:{...target,timezone:'UTC'}}}]){
    const f=fixture(null,receipt(),async()=>result);
    assert.deepEqual(await f.run(),{kind:'uncertain'});assert.equal(f.counts().writes,1);
  }
});
test('missing initial authority or authority lost after exact historical GET fails closed',async()=>{
  let reads=0,writes=0,checks=0;
  assert.deepEqual(await runFacilityMove(review,async()=>review,async()=>{reads++;return null;},async()=>{writes++;return{status:201,body:receipt()};},async()=>false),
    {kind:'unavailable'});assert.equal(writes,0);assert.equal(reads,0);
  assert.deepEqual(await runFacilityMove(review,async()=>review,async()=>++reads===1?null:receipt(),
    async()=>{writes++;return{status:201,body:receipt()};},async()=>++checks<3),{kind:'uncertain'});assert.equal(writes,1);
});
test('encrypted source and review bind only current session and exact school',async()=>{
  const key=randomBytes(32),token='fictional-facility-booker';
  const sourceSelection={kind:'source' as const,scope,source},reviewSelection={kind:'review' as const,scope,review};
  for(const value of [sourceSelection,reviewSelection]){
    const sealed=await sealFacilityMove(key,token,value);
    assert.deepEqual(await openFacilityMove(key,token,scope.school,sealed),value);
    assert.equal(await openFacilityMove(key,'another session',scope.school,sealed),null);
    assert.equal(await openFacilityMove(key,token,id(9),sealed),null);
    assert.equal(await openFacilityMove(key,token,scope.school,(sealed[0]==='a'?'b':'a')+sealed.slice(1)),null);
  }
});

test('authority loss after exact target review sends no POST or fence claim',async()=>{
  let checks=0,writes=0,claims=0;
  assert.deepEqual(await runFacilityMove(review,async()=>review,async()=>null,
    async()=>{writes++;return {status:201,body:receipt()};},async()=>++checks===1,
    ()=>{claims++;return true;}),{kind:'unavailable'});
  assert.equal(writes,0);assert.equal(claims,0);
});
test('same-session reviewed source and identical normalized target exclude ordinary cancel/booking; old review epoch cannot write after proof',async()=>{
  const key=randomBytes(32),session='synthetic-facility-fence',selection={kind:'review' as const,scope,review};
  const first=await openFacilityMoveAttempt(key,session,scope.school,await sealFacilityMove(key,session,selection));
  const other=await openFacilityMoveAttempt(key,session,scope.school,await sealFacilityMove(key,session,selection));
  assert.ok(first&&other);
  assert.equal(claimFacilityMove(session,first),true);
  assert.equal(facilityMoveEpochs(session,scope,target),null);
  assert.equal(claimLegacyFacilityAction(session,scope.school,{kind:'cancel',...scope}),null);
  const utc={startsAt:new Date(target.startsAt).toISOString(),endsAt:new Date(target.endsAt).toISOString()};
  assert.equal(claimLegacyFacilityAction(session,scope.school,{kind:'book',...scope,...utc}),null);
  assert.equal(finishFacilityMove(session,other),false);
  assert.equal(finishFacilityMove(session,first),true);
  assert.equal(claimFacilityMove(session,other),false);
  const clean=await openFacilityMoveAttempt(key,session,scope.school,await sealFacilityMove(key,session,selection));assert.ok(clean);
  const legacy=claimLegacyFacilityAction(session,scope.school,{kind:'book',...scope,...utc});assert.ok(legacy);
  assert.equal(claimFacilityMove(session,clean),false);
  finishLegacyFacilityAction(legacy);
  assert.equal(claimFacilityMove(session,clean),false);
  assert.ok(facilityMoveEpochs('other-session',scope,target));
});

import * as testedContracts from '../lib/facility-reschedule-contracts.ts';
import * as otherContracts from '../lib/facility-contracts.ts';
import * as membershipsContract from '../lib/contracts.ts';

function wireApi(next:()=>Response){
  const file=new URL('../lib/facility-reschedule-api.ts',import.meta.url),external=createRequire(import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,
    reportDiagnostics:true,compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,ignoreDeprecations:'6.0'}});
  assert.deepEqual(diagnostics,[]);
  const mod={exports:{}},fetcher:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,'https://synthetic.example.test');
    assert.equal(options?.method,'GET');assert.equal(options?.cache,'no-store');
    assert.equal(options?.redirect,'error');assert.equal(new Headers(options?.headers).get('authorization'),'Bearer synthetic');
    return next();
  };
  compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
    if(name==='server-only')return {};
    if(name==='./api')return {ApiError:class extends Error{},response:()=>assert.fail('Receipt must preserve raw 404 envelope')};
    if(name==='./facility-reschedule-contracts')return testedContracts;
    if(name==='./facility-contracts')return otherContracts;
    if(name==='./contracts')return membershipsContract;
    if(!name.startsWith('.'))return external(name);
    assert.fail('Unexpected fixture module '+name);
  },mod,mod.exports,fetcher,{env:{EDUVERSE_API_ORIGIN:'https://synthetic.example.test'}});
  return mod.exports as typeof import('../lib/facility-reschedule-api.ts');
}
test('exact GET historical receipt preserves raw private envelope and never treats malformed 404 as absence',async()=>{
  for(const good of [()=>new Response(null,{status:404,headers:{'Cache-Control':'no-cache, no-store, max-age=0, must-revalidate'}}),
      ()=>new Response('{"status":404}',{status:404,headers:{'Cache-Control':'no-store','Content-Type':'application/problem+json'}})]){
    const api=wireApi(good);assert.equal(await api.readFacilityMoveReceipt('synthetic',scope,review),null);
  }
  const api=wireApi(()=>Response.json(receipt(),{headers:{'Cache-Control':'no-store'}}));
  assert.deepEqual(await api.readFacilityMoveReceipt('synthetic',scope,review),receipt());
  for(const bad of [
    ()=>new Response(null,{status:404}),
    ()=>new Response(null,{status:404,headers:{'Cache-Control':'public, no-store, max-age=3600'}}),
    ()=>new Response(null,{status:404,headers:{'Cache-Control':'no-store, no-store'}}),
    ()=>new Response(null,{status:404,headers:{'Cache-Control':'no-store','Age':'1'}}),
    ()=>new Response(null,{status:404,headers:{'Cache-Control':'no-store','Content-Encoding':'gzip'}}),
    ()=>new Response(null,{status:404,headers:{'Cache-Control':'no-store','Content-Range':'bytes 0-1/2'}}),
    ()=>new Response('x',{status:404,headers:{'Cache-Control':'no-store','Content-Length':'2'}}),
    ()=>new Response('x'.repeat(8193),{status:404,headers:{'Cache-Control':'no-store'}}),
    ()=>Response.json(receipt(),{status:206,headers:{'Cache-Control':'no-store'}}),
    ()=>new Response(JSON.stringify(receipt()).replace('{','{"duplicate":1,"duplicate":2,'),{headers:{'Cache-Control':'no-store','Content-Type':'application/json'}}),
  ]){
    const api=wireApi(bad);await assert.rejects(api.readFacilityMoveReceipt('synthetic',scope,review));
  }
});

import {EncryptJWT,jwtDecrypt} from 'jose';
test('exact encrypted review admits only canonical registered metadata and strict application claims',async()=>{
  const key=randomBytes(32),token='synthetic-facility-claims';
  const sealed=await sealFacilityMove(key,token,{kind:'source',scope,source});
  const open=(v:string)=>openFacilityMoveAttempt(key,token,scope.school,v);
  assert.ok(await open(sealed));
  const {payload}=await jwtDecrypt(sealed,key);
  const reseal=(value:typeof payload)=>new EncryptJWT(value).setProtectedHeader({alg:'dir',enc:'A256GCM'}).encrypt(key);
  for(const malformed of [{...payload,sub:'unapproved'},{...payload,unexpected:true},{...payload,aud:[payload.aud as string]},
    {...payload,iat:(payload.iat as number)+0.25},{...payload,exp:(payload.exp as number)+0.25},
    {...payload,iss:'unexpected-issuer'},{...payload,exp:1}]){
    assert.equal(await open(await reseal(malformed)),null);
  }
});
