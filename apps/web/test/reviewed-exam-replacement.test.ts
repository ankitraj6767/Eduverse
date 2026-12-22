import assert from 'node:assert/strict';
import {randomBytes,createHash} from 'node:crypto';
import {test} from 'node:test';
import {EncryptJWT} from 'jose';
import {replacementFingerprint,replacementId,verifyReplacementReview,verifyReplacementReceipt,knownFromReview,runReplacement,
  type ReplacementReview,type ReplacementReceipt} from '../lib/reviewed-exam-replacement-contracts.ts';
import {sealExamReplacement,openExamReplacement} from '../lib/reviewed-exam-replacement-ticket.ts';
import {readExamReplacementPrivateWire,parseExactExamJson} from '../lib/reviewed-exam-replacement-wire.ts';
const id=(n:number)=>'a132f0be-8f27-4018-8000-'+String(n).padStart(12,'0');
const actor='synthetic-exam-draft-manager',scope={school:id(1),original:id(2)};
const source={examOn:'2028-01-02',startsAt:'10:00',endsAt:'11:00'},target={examOn:'2028-01-03',startsAt:'09:00',endsAt:'10:00'};
const review:ReplacementReview={schoolId:scope.school,originalId:scope.original,scope:{yearId:id(3),termId:id(4),classId:id(5),subjectId:id(6),title:'Class test 📚',room:'Room A'},
  source,target,reviewedTimezone:'Asia/Kolkata',reviewedSchoolDay:'2028-01-01',fingerprint:'',operationId:''};
review.fingerprint=replacementFingerprint(actor,review);review.operationId=replacementId('operation',actor,scope,review.fingerprint);
const receipt:ReplacementReceipt={...review,replacementId:replacementId('destination',actor,scope,review.operationId)};
const selection={scope,review},known=knownFromReview(scope,review);
test('exact native draft replacement proof binds actor, school, original, immutable scope, intervals and reviewed clock',()=>{
  assert.equal(review.fingerprint,'c43798aad2821a5acfb856588c20f0945a5bf8d0d53fe89c7bd39208e1984ddf');
  assert.equal(review.operationId,'8f8c6f5a-b96c-82e9-ab6f-6313e62806ff');
  assert.equal(receipt.replacementId,'d209ca02-5a03-8a01-9076-71d531f7d668');
  assert.deepEqual(verifyReplacementReview(review,scope,actor,target),review);
  assert.deepEqual(verifyReplacementReceipt(receipt,known,actor,review),receipt);
  assert.deepEqual(verifyReplacementReceipt(receipt,known,actor),receipt);
  for(const row of [{...review,schoolId:id(9)},{...review,originalId:id(9)},{...review,scope:{...review.scope,room:'other'}},
    {...review,source:{...source,startsAt:'10:01'}},{...review,reviewedTimezone:'UTC'},{...review,target:{...target,examOn:'2028-01-01'}},
    {...review,marks:['private']}])assert.throws(()=>verifyReplacementReview(row,scope,actor,target));
  assert.throws(()=>verifyReplacementReview(review,scope,'other',target));
  assert.throws(()=>verifyReplacementReceipt({...receipt,replacementId:id(9)},known,actor));
  assert.throws(()=>verifyReplacementReceipt({...receipt,state:'PUBLISHED'},known,actor));
});
test('sealed review is route, session and strict registered claim bound; never accept stale or foreign ticket',async()=>{
  const key=randomBytes(32),sealed=await sealExamReplacement(key,'synthetic-session',selection);
  assert.deepEqual(await openExamReplacement(key,'synthetic-session',scope.school,scope.original,sealed),selection);
  assert.equal(await openExamReplacement(key,'other',scope.school,scope.original,sealed),null);
  assert.equal(await openExamReplacement(key,'synthetic-session',id(8),scope.original,sealed),null);
  assert.equal(await openExamReplacement(key,'synthetic-session',scope.school,id(8),sealed),null);
  const payload={binding:createHash('sha256').update('synthetic-session').digest('hex'),selection};
  const extra=await new EncryptJWT({...payload,other:1}).setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer('eduverse-web')
    .setAudience('eduverse-reviewed-exam-draft-replacement-v1').setIssuedAt().setExpirationTime('10m').encrypt(key);
  assert.equal(await openExamReplacement(key,'synthetic-session',scope.school,scope.original,extra),null);
  const extraHeader=await new EncryptJWT(payload).setProtectedHeader({alg:'dir',enc:'A256GCM',typ:'JWT'}).setIssuer('eduverse-web')
    .setAudience('eduverse-reviewed-exam-draft-replacement-v1').setIssuedAt().setExpirationTime('10m').encrypt(key);
  assert.equal(await openExamReplacement(key,'synthetic-session',scope.school,scope.original,extraHeader),null);
});
function fixture(reads:(ReplacementReceipt|null)[],submit:()=>Promise<{status:number;body:unknown}>,fresh=review,authorized=async()=>true){
  let writes=0,checks=0,reviews=0;
  return {counts:()=>({writes,checks,reviews}),run:()=>runReplacement(selection,actor,async()=>{reviews++;return fresh;},
    async()=>{checks++;return reads.shift()??null;},async()=>{writes++;return submit();},authorized)};
}
test('one explicit confirmation needs strict response and separate historical readback',async()=>{
  const yes=fixture([null,receipt],async()=>({status:201,body:receipt}));
  assert.deepEqual(await yes.run(),{kind:'recorded',receipt});assert.deepEqual(yes.counts(),{writes:1,checks:2,reviews:1});
  const stale=fixture([null],async()=>{assert.fail('No stale write');},{...review,reviewedTimezone:'UTC'});
  assert.deepEqual(await stale.run(),{kind:'stale'});assert.equal(stale.counts().writes,0);
  const bad=fixture([null,receipt],async()=>({status:201,body:{...receipt,replacementId:id(8)}}));
  assert.deepEqual(await bad.run(),{kind:'uncertain'});assert.deepEqual(bad.counts(),{writes:1,checks:1,reviews:1});
  const missing=fixture([null,null],async()=>({status:201,body:receipt}));assert.deepEqual(await missing.run(),{kind:'uncertain'});
});
test('exact prior or lost response receipt prevents duplicate writes; current session change denies success',async()=>{
  const prior=fixture([receipt],async()=>{assert.fail('No repeat');});
  assert.deepEqual(await prior.run(),{kind:'recorded',receipt});assert.equal(prior.counts().writes,0);
  const lost=fixture([null,receipt],async()=>{throw Error('Transport loss');});
  assert.deepEqual(await lost.run(),{kind:'recorded',receipt});assert.equal(lost.counts().writes,1);
  const rejected=fixture([null,receipt],async()=>({status:409,body:null}));assert.deepEqual(await rejected.run(),{kind:'uncertain'});
  let calls=0;const denied=fixture([null],async()=>{assert.fail('No stale authority');},review,async()=>++calls===1);
  assert.deepEqual(await denied.run(),{kind:'unavailable'});assert.equal(denied.counts().writes,0);
});
test('private bounded decoded receipt wire rejects contradictory cache, unknown compression and duplicates',async()=>{
  const valid=JSON.stringify(review),headers={'cache-control':'no-store','content-type':'application/json','content-length':String(Buffer.byteLength(valid))};
  assert.deepEqual(await readExamReplacementPrivateWire(new Response(valid,{headers}),[200],true),review);
  const malformedHeaders: Record<string,string>[] = [{'cache-control':'no-store, public'},{'cache-control':'no-store,no-store'},{'content-length':'2'},
    {'content-encoding':'unknown'},{'content-encoding':'gzip,br'},{'content-range':'bytes 0-10/100'},{age:'1'}];
  for(const change of malformedHeaders)
    await assert.rejects(readExamReplacementPrivateWire(new Response(valid,{headers:{...headers,...change}}),[200],true));
  for(const encoding of ['gzip','br','deflate']){
    assert.deepEqual(await readExamReplacementPrivateWire(new Response(valid,{headers:{...headers,'content-encoding':encoding,'content-length':'42'}}),[200],true),review);
    await assert.rejects(readExamReplacementPrivateWire(new Response(' '.repeat(8193),{headers:{...headers,'content-encoding':encoding,'content-length':'42'}}),[200],true));
  }
  assert.throws(()=>parseExactExamJson('{"x":1,"\\u0078":2}'));
  assert.equal(await readExamReplacementPrivateWire(new Response(null,{status:404,headers:{'cache-control':'no-cache,no-store,max-age=0,must-revalidate'}}),[404],false),null);
});
