import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import ts from 'typescript';
import {test} from 'node:test';
import {randomBytes} from 'node:crypto';
import {canOpenOwnClaim,ownClaimScope,ownClaimQuery,exactOwnClaimEndpoint,verifyOwnClaimReview,verifyOwnClaimReceipt,
  runOwnClaimRelease,type OwnClaimReview} from '../lib/helpdesk-own-claim-release-contracts.ts';
import {sealOwnClaimRelease,openOwnClaimRelease,openOwnClaimReleaseAttempt,ownClaimEpoch,claimOwnClaimRelease,finishOwnClaimRelease,claimLegacyHelpdeskAction,finishLegacyHelpdeskAction} from '../lib/helpdesk-own-claim-release-ticket.ts';
const id=(n:number)=>'a132f05e-8f27-4018-8000-'+String(n).padStart(12,'0');
const scope=ownClaimScope.parse({school:id(1),ticket:id(2)});
const review:OwnClaimReview={...scope,revision:7};
const context={ticketId:scope.ticket,reviewedRevision:7};
const receipt={ticketId:scope.ticket,reviewedRevision:7,recordedOpenRevision:8};
const authorized=async()=>true;
function fixture(first:unknown|null,last:unknown|null|Error,post:()=>Promise<{status:number;body:unknown}>,before:unknown=context){
  let reads=0,reviewReads=0,writes=0;
  return {run:()=>runOwnClaimRelease(review,async()=>{reviewReads++;return before;},
    async()=>{if(++reads===1)return first;if(last instanceof Error)throw last;return last;},
    async()=>{writes++;return post();},authorized),counts:()=>({reads,reviewReads,writes})};
}
test('requires existing read and manage together for Web exact detail and strict bounded review',()=>{
  assert.equal(canOpenOwnClaim(['helpdesk.queue.manage']),false);
  assert.equal(canOpenOwnClaim(['helpdesk.queue.read']),false);
  assert.equal(canOpenOwnClaim(['helpdesk.queue.read','helpdesk.queue.manage']),true);
  assert.equal(ownClaimQuery.safeParse({revision:'07'}).success,false);
  assert.equal(ownClaimQuery.safeParse({revision:['7','7']}).success,false);
  assert.equal(ownClaimQuery.safeParse({revision:'9007199254740991'}).success,false);
  assert.equal(ownClaimQuery.safeParse({revision:'7',check:'1'}).success,false);
  assert.equal(ownClaimQuery.safeParse({revision:'7'}).success,true);
  assert.match(exactOwnClaimEndpoint(review),new RegExp('/queue/'+scope.ticket+'/own-claim-release$'));
});
test('exact context and receipt reject wrong ticket, revision, extra current-state or private fields',()=>{
  assert.deepEqual(verifyOwnClaimReview(context,review),context);
  assert.throws(()=>verifyOwnClaimReview({...context,reviewedRevision:8},review));
  assert.throws(()=>verifyOwnClaimReview({...context,assignedSubject:'private'},review));
  assert.deepEqual(verifyOwnClaimReceipt(receipt,review,201),receipt);
  assert.deepEqual(verifyOwnClaimReceipt(receipt,review,200),receipt);
  assert.throws(()=>verifyOwnClaimReceipt(receipt,review,202));
  assert.throws(()=>verifyOwnClaimReceipt({...receipt,ticketId:id(9)},review,201));
  assert.throws(()=>verifyOwnClaimReceipt({...receipt,recordedOpenRevision:9},review,201));
  assert.throws(()=>verifyOwnClaimReceipt({...receipt,state:'OPEN'},review,200));
  assert.throws(()=>verifyOwnClaimReceipt({...receipt,owner:'private'},review,200));
});
test('strict POST and separate authoritative receipt GET required before positive status',async()=>{
  const f=fixture(null,receipt,async()=>({status:201,body:receipt}));
  assert.deepEqual(await f.run(),{kind:'verified',recordedOpenRevision:8});
  assert.deepEqual(f.counts(),{reads:2,reviewReads:1,writes:1});
  const missing=fixture(null,null,async()=>({status:201,body:receipt}));
  assert.deepEqual(await missing.run(),{kind:'uncertain'});assert.equal(missing.counts().writes,1);
});
test('already recorded exact release never invokes review of current assignment or POST',async()=>{
  const f=fixture(receipt,null,async()=>{assert.fail('Must not release again');});
  assert.deepEqual(await f.run(),{kind:'verified',recordedOpenRevision:8});
  assert.deepEqual(f.counts(),{reads:1,reviewReads:0,writes:0});
});
test('stale or wrong exact current assignment review submits nothing',async()=>{
  for(const bad of [{...context,reviewedRevision:9},{...context,ticketId:id(9)},null]){
    const f=fixture(null,receipt,async()=>{assert.fail('No stale POST');},bad);
    assert.deepEqual(await f.run(),{kind:'stale'});assert.equal(f.counts().writes,0);
  }
});
test('malformed initial receipt or authority outage prevents new POST',async()=>{
  const f=fixture({...receipt,ticketId:id(9)},receipt,async()=>{assert.fail('No ambiguous POST');});
  assert.deepEqual(await f.run(),{kind:'unavailable'});assert.equal(f.counts().writes,0);
  let calls=0;
  assert.deepEqual(await runOwnClaimRelease(review,async()=>{calls++;return context;},async()=>{calls++;return null;},
    async()=>{calls++;return {status:201,body:receipt};},async()=>false),{kind:'unavailable'});
  assert.equal(calls,0);
});
test('lost response uses exact receipt only and never automatically repeats write',async()=>{
  const f=fixture(null,receipt,async()=>{throw Error('response lost');});
  assert.deepEqual(await f.run(),{kind:'verified',recordedOpenRevision:8});assert.equal(f.counts().writes,1);
  const unknown=fixture(null,new Error('readback lost'),async()=>{throw Error('response lost');});
  assert.deepEqual(await unknown.run(),{kind:'uncertain'});assert.equal(unknown.counts().writes,1);
});
test('received invalid or rejected response is never reported as verified from same submission',async()=>{
  for(const write of [{status:409,body:null},{status:201,body:{...receipt,recordedOpenRevision:9}}]){
    const f=fixture(null,receipt,async()=>write);
    assert.deepEqual(await f.run(),{kind:'uncertain'});assert.equal(f.counts().writes,1);
  }
});
test('current manager loss during GET readback suppresses positive status',async()=>{
  let reads=0,writes=0,checks=0;
  assert.deepEqual(await runOwnClaimRelease(review,async()=>context,async()=>++reads===1?null:receipt,
    async()=>{writes++;return {status:201,body:receipt};},async()=>++checks<3),{kind:'uncertain'});
  assert.equal(writes,1);
});
test('review encryption only opens for same authenticated session and exact ticket school',async()=>{
  const key=randomBytes(32),token='fictional-helpdesk-session';
  const sealed=await sealOwnClaimRelease(key,token,review);
  assert.deepEqual(await openOwnClaimRelease(key,token,scope,sealed),review);
  assert.equal(await openOwnClaimRelease(key,'other token',scope,sealed),null);
  assert.equal(await openOwnClaimRelease(key,token,{...scope,ticket:id(30)},sealed),null);
  assert.equal(await openOwnClaimRelease(key,token,{...scope,school:id(30)},sealed),null);
  assert.equal(await openOwnClaimRelease(key,token,scope,(sealed[0]==='a'?'b':'a')+sealed.slice(1)),null);
});

test('loss of fresh authority after exact review sends no POST or fence claim',async()=>{
  let checks=0,writes=0,claims=0;
  assert.deepEqual(await runOwnClaimRelease(review,async()=>context,async()=>null,
    async()=>{writes++;return {status:201,body:receipt};},async()=>++checks===1,
    ()=>{claims++;return true;}),{kind:'unavailable'});
  assert.equal(writes,0);assert.equal(claims,0);
});
test('same-session opaque ticket fence excludes legacy competing action and old review after recorded release',async()=>{
  const key=randomBytes(32),session='synthetic-helpdesk-fence';
  const first=await openOwnClaimReleaseAttempt(key,session,scope,await sealOwnClaimRelease(key,session,review));
  const other=await openOwnClaimReleaseAttempt(key,session,scope,await sealOwnClaimRelease(key,session,review));
  assert.ok(first&&other);
  assert.equal(claimOwnClaimRelease(session,first),true);
  assert.equal(claimOwnClaimRelease(session,other),false);
  assert.equal(ownClaimEpoch(session,scope),null);
  assert.equal(claimLegacyHelpdeskAction(session,scope),null);
  assert.equal(finishOwnClaimRelease(session,other),false);
  assert.equal(finishOwnClaimRelease(session,first),true);
  assert.equal(claimOwnClaimRelease(session,other),false);
  const clean=await openOwnClaimReleaseAttempt(key,session,scope,await sealOwnClaimRelease(key,session,review));
  assert.ok(clean);
  const legacy=claimLegacyHelpdeskAction(session,scope);assert.ok(legacy);
  assert.equal(claimOwnClaimRelease(session,clean),false);
  finishLegacyHelpdeskAction(legacy);
  assert.equal(claimOwnClaimRelease(session,clean),false);
  assert.ok(ownClaimEpoch('other-session',scope));
});

import * as testedContracts from '../lib/helpdesk-own-claim-release-contracts.ts';
import * as otherContracts from '../lib/staff-helpdesk-contracts.ts';
import * as membershipsContract from '../lib/contracts.ts';

function wireApi(next:()=>Response){
  const file=new URL('../lib/helpdesk-own-claim-release-api.ts',import.meta.url),external=createRequire(import.meta.url);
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
    if(name==='./helpdesk-own-claim-release-contracts')return testedContracts;
    if(name==='./staff-helpdesk-contracts')return otherContracts;
    if(name==='./contracts')return membershipsContract;
    if(!name.startsWith('.'))return external(name);
    assert.fail('Unexpected fixture module '+name);
  },mod,mod.exports,fetcher,{env:{EDUVERSE_API_ORIGIN:'https://synthetic.example.test'}});
  return mod.exports as typeof import('../lib/helpdesk-own-claim-release-api.ts');
}
test('exact GET historical receipt preserves raw private envelope and never treats malformed 404 as absence',async()=>{
  for(const good of [()=>new Response(null,{status:404,headers:{'Cache-Control':'no-cache, no-store, max-age=0, must-revalidate'}}),
      ()=>new Response('{"status":404}',{status:404,headers:{'Cache-Control':'no-store','Content-Type':'application/problem+json'}})]){
    const api=wireApi(good);assert.equal(await api.readRecordedOwnClaimRelease('synthetic',review),null);
  }
  const api=wireApi(()=>Response.json(receipt,{headers:{'Cache-Control':'no-store'}}));
  assert.deepEqual(await api.readRecordedOwnClaimRelease('synthetic',review),receipt);
  for(const bad of [
    ()=>new Response(null,{status:404}),
    ()=>new Response(null,{status:404,headers:{'Cache-Control':'public, no-store, max-age=3600'}}),
    ()=>new Response(null,{status:404,headers:{'Cache-Control':'no-store, no-store'}}),
    ()=>new Response(null,{status:404,headers:{'Cache-Control':'no-store','Age':'1'}}),
    ()=>new Response(null,{status:404,headers:{'Cache-Control':'no-store','Content-Encoding':'gzip'}}),
    ()=>new Response(null,{status:404,headers:{'Cache-Control':'no-store','Content-Range':'bytes 0-1/2'}}),
    ()=>new Response('x',{status:404,headers:{'Cache-Control':'no-store','Content-Length':'2'}}),
    ()=>new Response('x'.repeat(8193),{status:404,headers:{'Cache-Control':'no-store'}}),
    ()=>Response.json(receipt,{status:206,headers:{'Cache-Control':'no-store'}}),
    ()=>new Response(JSON.stringify(receipt).replace('{','{"duplicate":1,"duplicate":2,'),{headers:{'Cache-Control':'no-store','Content-Type':'application/json'}}),
  ]){
    const api=wireApi(bad);await assert.rejects(api.readRecordedOwnClaimRelease('synthetic',review));
  }
});

import {EncryptJWT,jwtDecrypt} from 'jose';
test('exact encrypted review admits only canonical registered metadata and strict application claims',async()=>{
  const key=randomBytes(32),token='synthetic-helpdesk-claims';
  const sealed=await sealOwnClaimRelease(key,token,review);
  const open=(v:string)=>openOwnClaimReleaseAttempt(key,token,scope,v);
  assert.ok(await open(sealed));
  const {payload}=await jwtDecrypt(sealed,key);
  const reseal=(value:typeof payload)=>new EncryptJWT(value).setProtectedHeader({alg:'dir',enc:'A256GCM'}).encrypt(key);
  for(const malformed of [{...payload,sub:'unapproved'},{...payload,unexpected:true},{...payload,aud:[payload.aud as string]},
    {...payload,iat:(payload.iat as number)+0.25},{...payload,exp:(payload.exp as number)+0.25},
    {...payload,iss:'unexpected-issuer'},{...payload,exp:1}]){
    assert.equal(await open(await reseal(malformed)),null);
  }
});
