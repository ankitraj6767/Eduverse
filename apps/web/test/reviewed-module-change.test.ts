import assert from 'node:assert/strict';
import {test} from 'node:test';
import {randomBytes,createHash} from 'node:crypto';
import {EncryptJWT} from 'jose';
import {createModuleEpochFence} from '../lib/module-epoch-fence.ts';
import {reviewedModuleScope,reviewedModulePath,moduleOperationId,verifyReviewedModuleReview,verifyReviewedModuleReceipt,
  sameReviewedModuleReview,reviewedModuleReceiptPath,runReviewedModule,type ReviewedModuleReview} from '../lib/reviewed-module-change-contracts.ts';
import {sealReviewedModule,openReviewedModule} from '../lib/reviewed-module-change-ticket.ts';
const school='31c190a2-1cd1-4d09-aadc-000000000001',peer='31c190a2-1cd1-4d09-aadc-000000000002',actor='synthetic-operator';
const scope=reviewedModuleScope.parse({school,module:'attendance'}),operationId=moduleOperationId(actor,scope,0,true,false);
const review={module:scope.module,beforeEnabled:true,beforeRevision:0,targetEnabled:false,operationId};
const receipt={module:scope.module,beforeEnabled:true,beforeRevision:0,recordedEnabled:false,recordedRevision:1,operationId};
function fixture(prior:unknown|null,after:unknown|null,post:()=>Promise<{status:number;body:unknown}>,before:ReviewedModuleReview=review,
    auth=()=>true,begin=()=>true){
  let reads=0,reviews=0,writes=0,begins=0;
  return {run:()=>runReviewedModule(review,async()=>{reviews++;return before;},async()=>++reads===1?prior:after,
    async()=>{writes++;return post();},async()=>auth(),()=>{begins++;return begin();}),counts:()=>({reads,reviews,writes,begins})};
}
test('exact actor-school-module reviewed operation and receipt cannot be reused for other state, revision, target or tenant',()=>{
  assert.equal(reviewedModulePath(scope),'/api/v1/schools/'+school+'/modules/attendance/reviewed-change');
  assert.equal(reviewedModuleReceiptPath(scope,review),reviewedModulePath(scope)+'/receipt/'+operationId+'/0/true/false');
  assert.deepEqual(verifyReviewedModuleReview(review,scope,actor),review);
  assert.deepEqual(verifyReviewedModuleReceipt(receipt,review),receipt);
  assert.throws(()=>verifyReviewedModuleReview(review,{...scope,school:peer},actor));
  assert.throws(()=>verifyReviewedModuleReview(review,scope,'another'));
  assert.throws(()=>verifyReviewedModuleReview({...review,beforeRevision:1},scope,actor));
  assert.throws(()=>verifyReviewedModuleReview({...review,targetEnabled:true},scope,actor));
  assert.throws(()=>verifyReviewedModuleReceipt({...receipt,recordedRevision:2},review));
  assert.throws(()=>verifyReviewedModuleReceipt({...receipt,currentEnabled:true},review));
  assert.equal(sameReviewedModuleReview(review,{...review,beforeRevision:1}),false);
  assert.equal(reviewedModuleScope.safeParse({school,module:'staff-leave'}).success,true);
  assert.equal(reviewedModuleScope.safeParse({school,module:'../attendance'}).success,false);
});
test('review ticket is bound to current session and exact school/module, with opaque module epoch',async()=>{
  const key=randomBytes(32),epoch='31c190a2-1cd1-4d09-aadc-000000000003',value={scope,review,epoch};
  const sealed=await sealReviewedModule(key,'token-A',value);
  assert.deepEqual(await openReviewedModule(key,'token-A',scope,sealed),value);
  assert.equal(await openReviewedModule(key,'token-B',scope,sealed),null);
  assert.equal(await openReviewedModule(key,'token-A',{...scope,school:peer},sealed),null);
  assert.equal(await openReviewedModule(key,'token-A',{...scope,module:'exams'},sealed),null);
  const unexpected=await new EncryptJWT({binding:createHash('sha256').update('token-A').digest('hex'),selection:value,extra:'unknown'})
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer('eduverse-web').setAudience('eduverse-reviewed-module-change-v1')
    .setIssuedAt().setExpirationTime('10m').encrypt(key);
  assert.equal(await openReviewedModule(key,'token-A',scope,unexpected),null);
  const mixedAudience=await new EncryptJWT({binding:createHash('sha256').update('token-A').digest('hex'),selection:value})
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer('eduverse-web').setAudience(['eduverse-reviewed-module-change-v1','other'])
    .setIssuedAt().setExpirationTime('10m').encrypt(key);
  assert.equal(await openReviewedModule(key,'token-A',scope,mixedAudience),null);
  const longLived=await new EncryptJWT({binding:createHash('sha256').update('token-A').digest('hex'),selection:value})
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer('eduverse-web').setAudience('eduverse-reviewed-module-change-v1')
    .setIssuedAt().setExpirationTime('20m').encrypt(key);
  assert.equal(await openReviewedModule(key,'token-A',scope,longLived),null);
});
test('one explicit mutation requires strict receipt plus separate exact recorded GET and final authority',async()=>{
  const f=fixture(null,receipt,async()=>({status:201,body:receipt}));
  assert.deepEqual(await f.run(),{kind:'recorded',receipt});assert.deepEqual(f.counts(),{reads:2,reviews:1,writes:1,begins:1});
  const replay=fixture(receipt,null,async()=>{assert.fail('No replay POST');});
  assert.deepEqual(await replay.run(),{kind:'recorded',receipt});assert.equal(replay.counts().writes,0);assert.equal(replay.counts().begins,0);
  const lost=fixture(null,receipt,async()=>{throw Error('lost response');});
  assert.deepEqual(await lost.run(),{kind:'recorded',receipt});assert.equal(lost.counts().writes,1);
  const missing=fixture(null,null,async()=>({status:201,body:receipt}));
  assert.deepEqual(await missing.run(),{kind:'uncertain'});
  const malformed=fixture(null,receipt,async()=>({status:201,body:{...receipt,currentEnabled:true}}));
  assert.deepEqual(await malformed.run(),{kind:'uncertain'});assert.equal(malformed.counts().writes,1);
  const rejected=fixture(null,receipt,async()=>({status:409,body:null}));
  assert.deepEqual(await rejected.run(),{kind:'uncertain'});
});
test('stale reviewed basis, late current authority loss, or shared fence refusal prevent new write',async()=>{
  const stale=fixture(null,null,async()=>{assert.fail('No stale write');},{...review,beforeRevision:1});
  assert.deepEqual(await stale.run(),{kind:'stale'});assert.equal(stale.counts().writes,0);
  let checks=0;
  const revoked=fixture(null,null,async()=>{assert.fail('No unauthorized write');},review,()=>++checks===1);
  assert.deepEqual(await revoked.run(),{kind:'unavailable'});assert.equal(revoked.counts().writes,0);
  const blocked=fixture(null,null,async()=>{assert.fail('No competing operation');},review,()=>true,()=>false);
  assert.deepEqual(await blocked.run(),{kind:'unavailable'});assert.equal(blocked.counts().writes,0);
  checks=0;
  const final=fixture(null,receipt,async()=>({status:201,body:receipt}),review,()=>++checks<3);
  assert.deepEqual(await final.run(),{kind:'uncertain'});
});
test('shared module fence serializes legacy and reviewed attempts without coupling different modules or tenants',()=>{
  const f=createModuleEpochFence(),epoch=f.observe(school,'attendance',0)!;
  const legacy=f.begin(school,'attendance',0);assert.ok(legacy);
  assert.equal(f.begin(school,'attendance',0,epoch,operationId),null);
  const other=f.begin(school,'exams',0);assert.ok(other);
  const tenant=f.begin(peer,'attendance',0);assert.ok(tenant);
  assert.equal(f.settle(legacy,'known',1),true);
  assert.equal(f.begin(school,'attendance',0,epoch,operationId),null);
  const fresh=f.observe(school,'attendance',1)!;assert.notEqual(fresh,epoch);
  const reviewed=f.begin(school,'attendance',1,fresh,operationId);assert.ok(reviewed);
  assert.equal(f.begin(school,'attendance',1),null);
  assert.equal(f.settle(reviewed,'uncertain'),true);
  assert.equal(f.observe(school,'attendance',1),null);
  assert.equal(f.begin(school,'attendance',1),null);
  assert.equal(f.verify(school,'attendance','wrong-operation',2),false);
  assert.equal(f.verify(school,'attendance',operationId,3),false);
  assert.equal(f.verify(school,'attendance',operationId,2),true);
  assert.ok(f.observe(school,'attendance',2));
  assert.equal(f.settle(reviewed,'known',2),false);
});
test('unconfirmed legacy scope can only be reopened by a strictly advanced verified native revision, not old browser state',()=>{
  const f=createModuleEpochFence(),initial=f.observe(school,'attendance',5)!;
  const a=f.begin(school,'attendance',5)!;f.settle(a,'uncertain');
  assert.equal(f.observe(school,'attendance',4),null);assert.equal(f.observe(school,'attendance',5),null);
  assert.equal(f.begin(school,'attendance',6),null);
  const fresh=f.observe(school,'attendance',6)!;assert.notEqual(fresh,initial);
  assert.equal(f.begin(school,'attendance',5,initial,operationId),null);
  assert.ok(f.begin(school,'attendance',6,fresh,operationId));
});
test('bounded process-local coordination never evicts active/held attempts; only old free entries',()=>{
  let clock=0;const f=createModuleEpochFence(1,()=>clock);
  const p=f.begin(school,'attendance',0)!;f.settle(p,'uncertain');
  clock=16*60_000;assert.equal(f.observe(peer,'exams',0),null);
  assert.ok(f.observe(school,'attendance',1));
  clock+=16*60_000;assert.ok(f.observe(peer,'exams',0));
});

import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import ts from 'typescript';
import * as contracts from '../lib/reviewed-module-change-contracts.ts';
import * as moduleContracts from '../lib/school-module-contracts.ts';
import * as sharedContracts from '../lib/contracts.ts';

function receiptWire(next:()=>Response){
  const external=createRequire(import.meta.url);
  function load(path:string,deps:Record<string,unknown>,fetcher:typeof fetch=async()=>{assert.fail('Unexpected request')}){
    const file=new URL('../lib/'+path,import.meta.url);
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only')return {};
      if(name in deps)return deps[name];
      if(!name.startsWith('.'))return external(name);
      assert.fail('Unknown fixture dependency '+name);
    },mod,mod.exports,fetcher,{env:{EDUVERSE_API_ORIGIN:'https://synthetic.example.test'}});
    return mod.exports;
  }
  const actual=load('school-modules.ts',{'./api':{response:()=>assert.fail('Reviewed receipt needs raw exact status')},
    './contracts':sharedContracts,'./school-module-contracts':moduleContracts});
  return load('reviewed-module-change-api.ts',{'./api':{},'./school-modules':actual,'./reviewed-module-change-contracts':contracts},
    async(url,opts)=>{assert.ok(url instanceof URL);assert.equal(url.href,'https://synthetic.example.test'+reviewedModuleReceiptPath(scope,review));
      assert.equal(opts?.method,'GET');assert.equal(opts?.cache,'no-store');assert.equal(opts?.redirect,'error');return next();}
  ) as typeof import('../lib/reviewed-module-change-api.ts');
}
test('exact historical receipt wire rejects contradictory cache, duplicate JSON fields, unsupported encoding, or incomplete identity length',async()=>{
  for(const good of [()=>Response.json(receipt,{headers:{'Cache-Control':'no-store'}}),
      ()=>Response.json(receipt,{headers:{'Cache-Control':'private, no-store','Content-Encoding':'gzip','Content-Length':'20'}})]){
    assert.deepEqual(await receiptWire(good).readReviewedModuleReceipt('synthetic',scope,review),receipt);
  }
  assert.equal(await receiptWire(()=>new Response(null,{status:404,headers:{'Cache-Control':'no-cache, no-store, max-age=0, must-revalidate'}}))
    .readReviewedModuleReceipt('synthetic',scope,review),null);
  for(const wrong of [
    ()=>Response.json(receipt,{headers:{'Cache-Control':'public, no-store, max-age=9'}}),
    ()=>Response.json(receipt,{headers:{'Cache-Control':'no-store, no-store'}}),
    ()=>Response.json(receipt,{headers:{'Cache-Control':'no-store','Age':'1'}}),
    ()=>Response.json(receipt,{headers:{'Cache-Control':'no-store','Content-Encoding':'unknown'}}),
    ()=>Response.json(receipt,{headers:{'Cache-Control':'no-store','Content-Length':'1'}}),
    ()=>new Response(JSON.stringify(receipt).replace('{','{"recordedRevision":999,'),{headers:{'Content-Type':'application/json','Cache-Control':'no-store'}}),
    ()=>new Response(null,{status:404,headers:{'Cache-Control':'public, no-store'}}),
    ()=>new Response(null,{status:404,headers:{'Cache-Control':'no-store','Content-Length':'12'}})
  ]){
    await assert.rejects(receiptWire(wrong).readReviewedModuleReceipt('synthetic',scope,review));
  }
});
