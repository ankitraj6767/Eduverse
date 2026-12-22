import assert from 'node:assert/strict';
import {test} from 'node:test';
import {randomBytes,createHash} from 'node:crypto';
import {EncryptJWT} from 'jose';
import {readPipelineCopyPrivateWire,parseExactPipelineJson} from '../lib/reviewed-pipeline-copy-wire.ts';
import {exactPipelineCopyGraph,pipelineCopyScope,canonicalPipelineInstant,pipelineSourceFingerprint,pipelineCopyOperation,pipelineCopyDestination,
  verifyPipelineCopyReview,verifyPipelineCopyReceipt,runPipelineCopy,type PipelineCopyReview} from '../lib/reviewed-pipeline-copy-contracts.ts';
import {sealPipelineCopy,openPipelineCopy} from '../lib/reviewed-pipeline-copy-ticket.ts';
const id=(n:number)=>'a132f0ad-8f27-4018-8000-'+String(n).padStart(12,'0');
const actor='synthetic-configurer',scope=pipelineCopyScope.parse({school:id(1),source:id(8)});
const source=exactPipelineCopyGraph.parse({id:scope.source,label:'Source intake',createdAt:'2027-01-01T18:00:00.123456+05:30',
  stages:[{key:'new',label:'Initial',entryPoint:true,outcome:'OPEN'},
    {key:'admitted',label:'Approved',entryPoint:false,outcome:'ADMITTED'},
    {key:'rejected',label:'Rejected',entryPoint:false,outcome:'REJECTED'}],
  transitions:[{fromStage:'new',toStage:'admitted'},{fromStage:'new',toStage:'rejected'}]});
const newLabel='Next intake शिक्षा 🏫',sourceFingerprint=pipelineSourceFingerprint(actor,scope,source);
const operationId=pipelineCopyOperation(actor,scope,sourceFingerprint,newLabel);
const review={source,newLabel,sourceFingerprint,operationId};
const receipt={sourcePipelineId:source.id,sourceFingerprint,operationId,pipeline:{...source,
  id:pipelineCopyDestination(actor,scope,operationId),label:newLabel,createdAt:'2027-01-02T07:01:00.000123Z'}};
const selection={scope,review};
function fixture(prior:unknown|null,after:unknown|null,post:()=>Promise<{status:number;body:unknown}>,before:PipelineCopyReview=review,auth=()=>true){
  let reads=0,reviews=0,writes=0;
  return {run:()=>runPipelineCopy(selection,actor,async()=>{reviews++;return before;},async()=>++reads===1?prior:after,
    async()=>{writes++;return post();},async()=>auth()),counts:()=>({reads,reviews,writes})};
}
test('Java-compatible instant and length-prefixed graph fingerprint retain source microseconds and graph order',()=>{
  assert.equal(canonicalPipelineInstant(source.createdAt),'2027-01-01T12:30:00.123456Z');
  assert.equal(canonicalPipelineInstant('2027-01-01T12:30:00.100000000Z'),'2027-01-01T12:30:00.100Z');
  assert.equal(canonicalPipelineInstant('2027-01-01T12:30:00.000001Z'),'2027-01-01T12:30:00.000001Z');
  assert.equal(canonicalPipelineInstant('2027-01-01T12:30:00Z'),'2027-01-01T12:30:00Z');
  assert.equal(pipelineSourceFingerprint(actor,scope,{...source,createdAt:'2027-01-01T12:30:00.123456Z'}),sourceFingerprint);
  assert.notEqual(pipelineSourceFingerprint(actor,scope,{...source,createdAt:'2027-01-01T12:30:00.123457Z'}),sourceFingerprint);
  assert.notEqual(pipelineSourceFingerprint(actor,scope,{...source,stages:[source.stages[0],source.stages[2],source.stages[1]]}),sourceFingerprint);
  assert.notEqual(pipelineSourceFingerprint('another',scope,source),sourceFingerprint);
  // Independent byte layout reference corresponding to DataOutputStream:
  // each UTF-8 string has a signed 32-bit length, booleans are one byte.
  const bytes:Buffer[]=[];
  const word=(s:string)=>{const b=Buffer.from(s,'utf8'),n=Buffer.alloc(4);n.writeInt32BE(b.length);bytes.push(n,b);};
  const size=(n:number)=>{const b=Buffer.alloc(4);b.writeInt32BE(n);bytes.push(b);};
  for(const w of ['eduverse-admission-pipeline-copy-source-v1',actor,scope.school,source.id,source.label,'2027-01-01T12:30:00.123456Z'])word(w);
  size(3);
  for(const row of source.stages){word(row.key);word(row.label);bytes.push(Buffer.from([row.entryPoint?1:0]));word(row.outcome);}
  size(2);for(const edge of source.transitions){word(edge.fromStage);word(edge.toStage);}
  assert.equal(createHash('sha256').update(Buffer.concat(bytes)).digest('hex'),sourceFingerprint);
  // Independently generated SHA-256 golden from native Java DataOutputStream
  // layout; the companion native test uses exactly the same fixture.
  assert.equal(sourceFingerprint,'665de11bdc0a711c062b9e0a6acb32e1d450f0bb563743a37d2fc7ef453d5e71');
  assert.equal(operationId,'f6fdae5f-a5b0-8ed3-9170-575ed4a5a67e');
  assert.equal(receipt.pipeline.id,'83e5e96c-5237-85bd-9460-0e1ce0a7c04b');
});
test('strict reviewed source and recorded copied graph reject wrong scope, actor, name, destination, order and extra fields',()=>{
  assert.deepEqual(verifyPipelineCopyReview(review,scope,actor,source,newLabel),review);
  assert.deepEqual(verifyPipelineCopyReceipt(receipt,scope,actor,review),receipt);
  assert.throws(()=>verifyPipelineCopyReview(review,scope,'another',source,newLabel));
  assert.throws(()=>verifyPipelineCopyReview({...review,newLabel:'Different'},scope,actor,source,newLabel));
  assert.throws(()=>verifyPipelineCopyReview({...review,source:{...source,applicantName:'private'}},scope,actor,source,newLabel));
  assert.throws(()=>verifyPipelineCopyReceipt({...receipt,pipeline:{...receipt.pipeline,id:id(99)}},scope,actor,review));
  assert.throws(()=>verifyPipelineCopyReceipt({...receipt,pipeline:{...receipt.pipeline,transitions:[...source.transitions].reverse()}},scope,actor,review));
  assert.throws(()=>verifyPipelineCopyReceipt({...receipt,currentForm:'private'},scope,actor,review));
  assert.throws(()=>exactPipelineCopyGraph.parse({...source,transitions:[source.transitions[0],source.transitions[0]]}));
});
test('strict JOSE envelope checks exact claims, actor school session and roundtrip',async()=>{
  const key=randomBytes(32),sealed=await sealPipelineCopy(key,'session-A',selection);
  assert.deepEqual(await openPipelineCopy(key,'session-A',scope.school,scope.source,sealed),selection);
  assert.equal(await openPipelineCopy(key,'session-B',scope.school,scope.source,sealed),null);
  assert.equal(await openPipelineCopy(key,'session-A',id(2),scope.source,sealed),null);
  assert.equal(await openPipelineCopy(key,'session-A',scope.school,id(99),sealed),null);
  const payload={binding:createHash('sha256').update('session-A').digest('hex'),selection};
  const bad=await new EncryptJWT({...payload,extra:'unknown'}).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer('eduverse-web').setAudience('eduverse-reviewed-admission-pipeline-copy-v1').setIssuedAt().setExpirationTime('10m').encrypt(key);
  assert.equal(await openPipelineCopy(key,'session-A',scope.school,scope.source,bad),null);
  const mixed=await new EncryptJWT(payload).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer('eduverse-web').setAudience(['eduverse-reviewed-admission-pipeline-copy-v1','another']).setIssuedAt().setExpirationTime('10m').encrypt(key);
  assert.equal(await openPipelineCopy(key,'session-A',scope.school,scope.source,mixed),null);
});
test('one explicit copy needs strict received receipt and independent exact readback',async()=>{
  const f=fixture(null,receipt,async()=>({status:201,body:receipt}));
  assert.deepEqual(await f.run(),{kind:'recorded',receipt});assert.deepEqual(f.counts(),{reads:2,reviews:1,writes:1});
  const invalid=fixture(null,receipt,async()=>({status:201,body:{...receipt,pipeline:{...receipt.pipeline,label:'Wrong'}}}));
  assert.deepEqual(await invalid.run(),{kind:'uncertain'});assert.equal(invalid.counts().writes,1);
  const missing=fixture(null,null,async()=>({status:201,body:receipt}));
  assert.deepEqual(await missing.run(),{kind:'uncertain'});
});
test('prior or lost response exact historical receipt prevents another POST, never infer current form use',async()=>{
  const prior=fixture(receipt,null,async()=>{assert.fail('No new copy');});
  assert.deepEqual(await prior.run(),{kind:'recorded',receipt});assert.equal(prior.counts().writes,0);
  const lost=fixture(null,receipt,async()=>{throw Error('lost');});
  assert.deepEqual(await lost.run(),{kind:'recorded',receipt});assert.equal(lost.counts().writes,1);
  const rejected=fixture(null,receipt,async()=>({status:409,body:null}));
  assert.deepEqual(await rejected.run(),{kind:'uncertain'});
});
test('changed reviewed graph and current config permission loss prevent submission and historical success',async()=>{
  const changed=fixture(null,null,async()=>{assert.fail('No stale copy');},{...review,newLabel:'Changed'});
  assert.deepEqual(await changed.run(),{kind:'stale'});assert.equal(changed.counts().writes,0);
  let checks=0;
  const lost=fixture(null,null,async()=>{assert.fail('No unauthorized copy');},review,()=>++checks===1);
  assert.deepEqual(await lost.run(),{kind:'unavailable'});assert.equal(lost.counts().writes,0);
  checks=0;
  const after=fixture(null,receipt,async()=>({status:201,body:receipt}),review,()=>++checks<3);
  assert.deepEqual(await after.run(),{kind:'uncertain'});
});

test('private bounded copy wire rejects conflicting directives, encoding, declared size and duplicate keys',async()=>{
  const valid=JSON.stringify(review),headers={'cache-control':'no-store','content-type':'application/json','content-length':String(Buffer.byteLength(valid))};
  assert.deepEqual(await readPipelineCopyPrivateWire(new Response(valid,{headers}),[200],true),review);
  const malformedHeaders: Record<string,string>[] = [
    {'cache-control':'public, no-store, max-age=9'},{'cache-control':'no-store,no-store'},
    {'content-encoding':'unknown'},{'content-encoding':'gzip,br'},{'content-length':'1'},{'age':'5'},{'content-range':'bytes 0-10/100'},
  ];
  for(const changed of malformedHeaders){
    await assert.rejects(readPipelineCopyPrivateWire(new Response(valid,{headers:{...headers,...changed}}),[200],true));
  }
  // Response bodies returned by Fetch have already been decoded; the wire
  // length remains the encoded length and must not be compared to decoded bytes.
  for(const encoding of ['gzip','br','deflate']){
    assert.deepEqual(await readPipelineCopyPrivateWire(new Response(valid,{headers:{...headers,'content-encoding':encoding,'content-length':'42'}}),[200],true),review);
    await assert.rejects(readPipelineCopyPrivateWire(new Response(' '.repeat(32_769),{headers:{...headers,'content-encoding':encoding,'content-length':'42'}}),[200],true));
  }
  assert.throws(()=>parseExactPipelineJson('{"x":1,"x":2}'));
  assert.throws(()=>parseExactPipelineJson('{"nested":{"x":1,"\\u0078":2}}'));
  const missing=await readPipelineCopyPrivateWire(new Response(null,{status:404,headers:{'cache-control':'no-cache,no-store,max-age=0,must-revalidate','content-length':'0'}}),[404],false);
  assert.equal(missing,null);
  await assert.rejects(readPipelineCopyPrivateWire(new Response(null,{status:404,headers:{'cache-control':'no-store,public'}}),[404],false));
});
