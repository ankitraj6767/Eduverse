import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import ts from 'typescript';
import * as contracts from '../lib/reviewed-owner-rotation-contracts.ts';
import * as platformContracts from '../lib/platform-contracts.ts';
import {test} from 'node:test';
import {randomBytes} from 'node:crypto';
import {ownerRotationSelection,ownerRotationEndpoint,rotationDestinationId,verifyOwnerRotationReceipt,verifyOwnerRotationReview,
  sameOwnerRotationReview,runOwnerRotation,type OwnerRotationReview} from '../lib/reviewed-owner-rotation-contracts.ts';
import {sealOwnerRotation,openOwnerRotation,openOwnerRotationAttempt,ownerRotationEpoch,ownerRotationBlocked,
  claimOwnerRotation,finishOwnerRotation,claimLegacyOwnerRotation,finishLegacyOwnerRotation} from '../lib/reviewed-owner-rotation-ticket.ts';

const id=(n:number)=>'a132f07a-8f27-4018-8000-'+String(n).padStart(12,'0');
const actor='synthetic-operator';
const scope={school:id(1),prior:id(8)};
const operation=id(10);
const review={priorInvitationId:scope.prior,expiresAt:'2027-01-01T12:30:00.123456Z',state:'PENDING'} as const;
const selection=ownerRotationSelection.parse({scope,review,operation,email:'synthetic@example.invalid'});
const receipt={priorInvitationId:scope.prior,operationId:operation,replacementInvitationId:rotationDestinationId(actor,scope,operation),
  expiresAt:'2027-01-02T12:30:00.987654Z',replacementState:'PENDING'} as const;
const code='Z'.repeat(43);
const issued={id:receipt.replacementInvitationId,expiresAt:receipt.expiresAt,token:code};
function fixture(prior:unknown|null,after:unknown|null,post:()=>Promise<{status:number;body:unknown}>,before:OwnerRotationReview=review,auth=()=>true){
  let reads=0,reviews=0,writes=0;
  return {run:()=>runOwnerRotation(selection,actor,async()=>{reviews++;return before;},async()=>++reads===1?prior:after,
    async()=>{writes++;return post();},async()=>auth()),counts:()=>({reads,reviews,writes})};
}
test('strict exact scope and microsecond reviewed expiry are preserved, no unknown identity or code fields',()=>{
  assert.equal(ownerRotationEndpoint(scope),'/api/v1/platform/schools/'+scope.school+'/owner-invites/'+scope.prior);
  assert.deepEqual(verifyOwnerRotationReview(review,scope),review);
  assert.throws(()=>verifyOwnerRotationReview({...review,priorInvitationId:id(99)},scope));
  assert.throws(()=>verifyOwnerRotationReview({...review,email:'private'},scope));
  assert.equal(sameOwnerRotationReview(review,{...review,expiresAt:'2027-01-01T12:30:00.123457Z'}),false);
  assert.equal(sameOwnerRotationReview(review,{...review,state:'EXPIRED'}),false);
  assert.deepEqual(verifyOwnerRotationReceipt(receipt,scope,operation,actor),receipt);
  assert.throws(()=>verifyOwnerRotationReceipt({...receipt,token:code},scope,operation,actor));
  assert.throws(()=>verifyOwnerRotationReceipt(receipt,scope,id(99),actor));
  assert.throws(()=>verifyOwnerRotationReceipt(receipt,scope,operation,'different-operator'));
});
test('session-bound review ticket expires and cannot be reused in another session',async()=>{
  const key=randomBytes(32),sealed=await sealOwnerRotation(key,'session-A',selection);
  assert.ok(!sealed.includes(selection.email));assert.ok(!sealed.includes(scope.school));
  assert.deepEqual(await openOwnerRotation(key,'session-A',sealed),selection);
  assert.equal(await openOwnerRotation(key,'session-B',sealed),null);
  assert.equal(await openOwnerRotation(randomBytes(32),'session-A',sealed),null);
});
test('only strict 201 and separate matching pending receipt allow transient plaintext',async()=>{
  const f=fixture(null,receipt,async()=>({status:201,body:issued}));
  assert.deepEqual(await f.run(),{kind:'issued',receipt,code});assert.deepEqual(f.counts(),{reads:2,reviews:1,writes:1});
  for(const bad of [
    {status:200,body:issued},{status:201,body:{...issued,id:id(99)}},
    {status:201,body:{...issued,expiresAt:'2027-01-02T12:30:00.987655Z'}},
    {status:201,body:{...issued,email:'private'}},{status:201,body:{...issued,token:'invalid'}},
  ]){
    const f=fixture(null,receipt,async()=>bad);
    assert.deepEqual(await f.run(),{kind:'recorded',receipt});assert.equal(f.counts().writes,1);
  }
});
test('previous exact recorded receipt is recovery only and never posts or returns a code',async()=>{
  const retired={...receipt,replacementState:'RETIRED'};
  const f=fixture(retired,null,async()=>{assert.fail('No second issuance');});
  assert.deepEqual(await f.run(),{kind:'recorded',receipt:retired});assert.deepEqual(f.counts(),{reads:1,reviews:0,writes:0});
});
test('lost response can prove recorded rotation only, never recover plaintext or retry',async()=>{
  const f=fixture(null,receipt,async()=>{throw Error('lost');});
  assert.deepEqual(await f.run(),{kind:'recorded',receipt});assert.equal(f.counts().writes,1);
  const missing=fixture(null,null,async()=>{throw Error('lost');});
  assert.deepEqual(await missing.run(),{kind:'uncertain'});assert.equal(missing.counts().writes,1);
});
test('later claimed, expired or retired replacement never returns an old plaintext code',async()=>{
  for(const state of ['CLAIMED','EXPIRED','RETIRED'] as const){
    const current={...receipt,replacementState:state};
    const f=fixture(null,current,async()=>({status:201,body:issued}));
    assert.deepEqual(await f.run(),{kind:'recorded',receipt:current});assert.equal(f.counts().writes,1);
  }
});
test('stale prior or current permission loss immediately before write prevents mutation',async()=>{
  const f=fixture(null,receipt,async()=>{assert.fail('No stale operation');},{...review,state:'EXPIRED'});
  assert.deepEqual(await f.run(),{kind:'stale'});assert.equal(f.counts().writes,0);
  let checks=0;
  const g=fixture(null,receipt,async()=>{assert.fail('No unauthorized operation');},review,()=>++checks===1);
  assert.deepEqual(await g.run(),{kind:'unavailable'});assert.equal(g.counts().writes,0);
});
test('response without exact receipt or final current authorization cannot reveal plaintext',async()=>{
  const missing=fixture(null,null,async()=>({status:201,body:issued}));
  assert.deepEqual(await missing.run(),{kind:'uncertain'});
  const wrong=fixture(null,{...receipt,operationId:id(99)},async()=>({status:201,body:issued}));
  assert.deepEqual(await wrong.run(),{kind:'uncertain'});
  let checks=0;
  const lost=fixture(null,receipt,async()=>({status:201,body:issued}),review,()=>++checks<3);
  assert.deepEqual(await lost.run(),{kind:'uncertain'});
});

test('same-session pending reviewed operation blocks legacy school-level rotation; matching redacted receipt alone clears and old epoch fails',async()=>{
  const key=randomBytes(32),session='synthetic-owner-fence';
  const first=await openOwnerRotationAttempt(key,session,await sealOwnerRotation(key,session,selection));
  const second=await openOwnerRotationAttempt(key,session,await sealOwnerRotation(key,session,{...selection,operation:id(22)}));
  assert.ok(first&&second);
  assert.equal(claimOwnerRotation(session,first),true);
  assert.equal(ownerRotationBlocked(session,scope.school),true);
  assert.equal(claimLegacyOwnerRotation(session,scope.school.toUpperCase()),null);
  assert.equal(claimOwnerRotation(session,second),false);
  assert.equal(finishOwnerRotation(session,scope,id(22)),false);
  assert.equal(finishOwnerRotation(session,scope,operation),true);
  assert.equal(claimOwnerRotation(session,second),false);
  const next=await openOwnerRotationAttempt(key,session,await sealOwnerRotation(key,session,{...selection,operation:id(22)}));assert.ok(next);
  const legacy=claimLegacyOwnerRotation(session,scope.school);assert.ok(legacy);
  assert.equal(claimOwnerRotation(session,next),false);
  finishLegacyOwnerRotation(legacy);
  assert.equal(claimOwnerRotation(session,next),false);
  assert.ok(ownerRotationEpoch('other-session',scope.school));
});
test('failed local claim cannot issue plaintext or send POST; matching recorded recovery only clears',async()=>{
  let sends=0,clears=0;
  assert.deepEqual(await runOwnerRotation(selection,actor,async()=>review,async()=>null,
    async()=>{sends++;return {status:201,body:issued};},async()=>true,()=>false,()=>{clears++;}),{kind:'unavailable'});
  assert.equal(sends,0);assert.equal(clears,0);
  assert.deepEqual(await runOwnerRotation(selection,actor,async()=>{assert.fail('No review on recovery');},async()=>receipt,
    async()=>{sends++;return {status:201,body:issued};},async()=>true,()=>false,()=>{clears++;}),{kind:'recorded',receipt});
  assert.equal(sends,0);assert.equal(clears,1);
});
function wireApi(next:()=>Response){
  const file=new URL('../lib/reviewed-owner-rotation-api.ts',import.meta.url),external=createRequire(import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,ignoreDeprecations:'6.0'}});
  assert.deepEqual(diagnostics,[]);
  const mod={exports:{}},fetcher:typeof fetch=async(url,opts)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,'https://synthetic.example.test');
    assert.equal(url.pathname,ownerRotationEndpoint(scope)+'/rotation-receipt/'+operation);
    assert.equal(opts?.method,'GET');assert.equal(opts?.redirect,'error');assert.equal(opts?.cache,'no-store');
    assert.equal(new Headers(opts?.headers).get('authorization'),'Bearer synthetic');return next();
  };
  compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
    if(name==='server-only')return {};
    if(name==='./reviewed-owner-rotation-contracts')return contracts;
    if(name==='./platform-contracts')return platformContracts;
    if(!name.startsWith('.'))return external(name);
    assert.fail('Unexpected fixture module '+name);
  },mod,mod.exports,fetcher,{env:{EDUVERSE_API_ORIGIN:'https://synthetic.example.test'}});
  return mod.exports as typeof import('../lib/reviewed-owner-rotation-api.ts');
}
test('exact private receipt accepts bounded 404 without invented JSON contract; malformed wire never becomes absence or proof',async()=>{
  for(const good of [()=>new Response(null,{status:404,headers:{'Cache-Control':'no-cache, no-store, max-age=0, must-revalidate'}}),
      ()=>new Response('{"status":404}',{status:404,headers:{'Cache-Control':'no-store','Content-Type':'application/problem+json'}})]){
    assert.equal(await wireApi(good).readOwnerRotationReceipt('synthetic',scope,operation,actor),null);
  }
  assert.deepEqual(await wireApi(()=>Response.json(receipt,{headers:{'Cache-Control':'no-store'}})).readOwnerRotationReceipt('synthetic',scope,operation,actor),receipt);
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
  ])await assert.rejects(wireApi(bad).readOwnerRotationReceipt('synthetic',scope,operation,actor));
});

import {EncryptJWT,jwtDecrypt} from 'jose';
test('exact encrypted review admits only canonical registered metadata and strict application claims',async()=>{
  const key=randomBytes(32),token='synthetic-owner-claims';
  const sealed=await sealOwnerRotation(key,token,selection);
  const open=(v:string)=>openOwnerRotationAttempt(key,token,v);
  assert.ok(await open(sealed));
  const {payload}=await jwtDecrypt(sealed,key);
  const reseal=(value:typeof payload)=>new EncryptJWT(value).setProtectedHeader({alg:'dir',enc:'A256GCM'}).encrypt(key);
  for(const malformed of [{...payload,sub:'unapproved'},{...payload,unexpected:true},{...payload,aud:[payload.aud as string]},
    {...payload,iat:(payload.iat as number)+0.25},{...payload,exp:(payload.exp as number)+0.25},
    {...payload,iss:'unexpected-issuer'},{...payload,exp:1}]){
    assert.equal(await open(await reseal(malformed)),null);
  }
});
