import assert from 'node:assert/strict';
import {randomBytes,createHash} from 'node:crypto';
import {test} from 'node:test';
import {EncryptJWT} from 'jose';
import {scopeSchema,eventId,verifyReview,verifyReceipt,verifyDraft,verifyPublication,knownFromReview,type Scope,type Review,type DraftView,type DraftReview,type Receipt,type Selection} from '../lib/custom-page-private-contracts.ts';
import {parseExactPageJson,parseDraftDocument,readPrivatePageJson,boundedDraftBody} from '../lib/custom-page-private-wire.ts';
import {sealPrivatePageTicket,openPrivatePageTicket} from '../lib/custom-page-private-ticket.ts';
import {runDraft,runPublication} from '../lib/custom-page-private-run.ts';
const actor='synthetic-custom-page-reviewer',scope:Scope={school:'aa131000-0000-4000-8000-000000000001',page:'school-information'};
const document=parseDraftDocument(JSON.stringify({schemaVersion:1,title:'Synthetic page',blocks:[{kind:'TEXT',heading:'Heading',body:'Body'}]}));
const review:Review={schoolId:scope.school,pageKey:scope.page,action:'PUBLISH',expectedPublicationRevision:0,expectedDraftRevision:1,document,eventId:eventId(actor,scope,'PUBLISH',0,1)};
const receipt:Receipt={schoolId:scope.school,pageKey:scope.page,recordedPublicationRevision:1,recordedDraftRevision:1,recordedAction:'PUBLISH',eventId:review.eventId};
const known=knownFromReview(scope,review),selection:Selection={mode:'review',scope,review};
const draft:DraftReview={scope,expectedRevision:0,document};
const before:DraftView={schoolId:scope.school,pageKey:scope.page,revision:0,document:null};
const after:DraftView={...before,revision:1,document};
test('exact native model and event binding distinguish school/page/actor/action/revisions',()=>{
  assert.deepEqual(verifyReview(review,scope,actor,'PUBLISH'),review);
  assert.deepEqual(verifyReceipt(receipt,known,actor),receipt);
  assert.deepEqual(verifyDraft(before,scope),before);
  assert.deepEqual(verifyPublication({schoolId:scope.school,pageKey:scope.page,publicationRevision:0,publishedDraftRevision:null,publishedDocument:null,draftRevision:1,draftDocument:document,canPublish:true,canWithdraw:false},scope).draftDocument,document);
  for(const value of [{...scope,page:'home'},{...scope,page:'foo--bar'},{...scope,page:'foo\n'},{...scope,school:scope.school+'\r'},{...scope,page:'foo/bar'},{...scope,page:'foo%2fbar'}])assert.equal(scopeSchema.safeParse(value).success,false);
  assert.notEqual(eventId('other',scope,'PUBLISH',0,1),review.eventId);
  assert.notEqual(eventId(actor,{...scope,page:'other'},'PUBLISH',0,1),review.eventId);
  assert.notEqual(eventId(actor,scope,'WITHDRAW',0,1),review.eventId);
  assert.notEqual(eventId(actor,scope,'PUBLISH',1,1),review.eventId);
  assert.notEqual(eventId(actor,scope,'PUBLISH',0,2),review.eventId);
  assert.throws(()=>verifyReview({...review,document:null},scope,actor,'PUBLISH'));
  assert.throws(()=>verifyReview({...review,pageKey:'other'},scope,actor,'PUBLISH'));
  const withdrawn={...review,action:'WITHDRAW',expectedPublicationRevision:1,document:null,eventId:eventId(actor,scope,'WITHDRAW',1,1)};
  assert.deepEqual(verifyReview(withdrawn,scope,actor,'WITHDRAW'),withdrawn);
  assert.throws(()=>verifyReceipt({...receipt,recordedDraftRevision:2},known,actor));
  assert.throws(()=>verifyReceipt({...receipt,eventId:eventId('other',scope,'PUBLISH',0,1)},known,actor));
  assert.throws(()=>verifyReceipt({...receipt,currentPublic:true},known,actor));
  assert.throws(()=>verifyDraft({...before,document},scope));
});
test('strict bounded raw JSON, duplicate keys and complete private wire',async()=>{
  assert.deepEqual(parseDraftDocument(boundedDraftBody(0,document).replace(',"expectedRevision":0','')),document);
  assert.throws(()=>parseExactPageJson('{"title":1,"\\u0074itle":2}'));
  assert.throws(()=>parseExactPageJson('['.repeat(9)+'0'+']'.repeat(9)));
  assert.throws(()=>parseExactPageJson(' '.repeat(24*1024+1)));
  for(const numeric of ['1.0','1e0','1E+0','-0','-1','01','9007199254740990.9','9007199254740992','9007199254740993','1e999','0.00000000000000000001']){
    assert.throws(()=>parseExactPageJson('{"revision":'+numeric+'}'),numeric);
    assert.throws(()=>parseDraftDocument('{"schemaVersion":'+numeric+',"title":"Synthetic","blocks":[{"kind":"TEXT","heading":"Heading","body":"Body"}]}'),numeric);
  }
  assert.deepEqual(parseExactPageJson('{"revision":9007199254740991,"zero":0,"text":"1.0 and 1e0 and -0"}'),
    {revision:Number.MAX_SAFE_INTEGER,zero:0,text:'1.0 and 1e0 and -0'});
  const raw=JSON.stringify(review),headers={'cache-control':'no-store','content-type':'application/json','content-length':String(Buffer.byteLength(raw))};
  assert.deepEqual(await readPrivatePageJson(new Response(raw,{headers}),[200]),review);
  const malformed:Record<string,string>[]=[{'cache-control':'no-store,public'},{'cache-control':'no-store,no-store'},{'content-encoding':'unknown'},{'content-encoding':'gzip,br'},{age:'9'},{'content-range':'bytes 0-5/10'},{'content-length':'1'}];
  for(const change of malformed)await assert.rejects(readPrivatePageJson(new Response(raw,{headers:{...headers,...change}}),[200]));
  for(const coding of ['gzip','br','deflate'])assert.deepEqual(await readPrivatePageJson(new Response(raw,{headers:{...headers,'content-encoding':coding,'content-length':'24'}}),[200]),review);
  assert.equal(await readPrivatePageJson(new Response(null,{status:404,headers:{'cache-control':'no-store'}}),[404],false),null);
});
test('sealed route/mode/session exact claims, no extra fields or JOSE headers',async()=>{
  const key=randomBytes(32),sealed=await sealPrivatePageTicket(key,'synthetic-token',selection);
  assert.deepEqual(await openPrivatePageTicket(key,'synthetic-token',scope,'review',sealed),selection);
  assert.equal(await openPrivatePageTicket(key,'other',scope,'review',sealed),null);
  assert.equal(await openPrivatePageTicket(key,'synthetic-token',{...scope,page:'other'},'review',sealed),null);
  assert.equal(await openPrivatePageTicket(key,'synthetic-token',scope,'draft',sealed),null);
  const payload={binding:createHash('sha256').update('synthetic-token').digest('hex'),selection};
  const extra=await new EncryptJWT({...payload,extra:true}).setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer('eduverse-web')
    .setAudience('eduverse-private-custom-page-v1').setIssuedAt().setExpirationTime('10m').encrypt(key);
  assert.equal(await openPrivatePageTicket(key,'synthetic-token',scope,'review',extra),null);
  const header=await new EncryptJWT(payload).setProtectedHeader({alg:'dir',enc:'A256GCM',typ:'JWT'}).setIssuer('eduverse-web')
    .setAudience('eduverse-private-custom-page-v1').setIssuedAt().setExpirationTime('10m').encrypt(key);
  assert.equal(await openPrivatePageTicket(key,'synthetic-token',scope,'review',header),null);
});
test('draft one PUT after original revision proof, current latest exact only; stale/lost/false success neutral',async()=>{
  let reads=0,writes=0;
  const result=await runDraft(draft,async()=>++reads===1?before:after,async()=>{writes++;return after;},async()=>true);
  assert.deepEqual(result,{kind:'saved',draft:after});assert.equal(writes,1);
  writes=0;assert.deepEqual(await runDraft(draft,async()=>after,async()=>{writes++;return after;},async()=>true),{kind:'stale'});assert.equal(writes,0);
  reads=0;assert.deepEqual(await runDraft(draft,async()=>{reads++;return before;},async()=>{writes++;throw Error('loss');},async()=>true),{kind:'unknown'});assert.equal(writes,1);assert.equal(reads,1);
  assert.deepEqual(await runDraft(draft,async()=>before,async()=>after,async()=>true),{kind:'unknown'});
  let auth=0;assert.deepEqual(await runDraft(draft,async()=>before,async()=>assert.fail('No unauthorized PUT'),async()=>++auth===1),{kind:'unavailable'});
});
test('publication receipt before/after one PUT, stale/no authority/malformed/lost never become false positive or retry',async()=>{
  let writes=0,reads=0;
  const r=await runPublication(scope,review,actor,async()=>review,async()=>++reads===1?null:receipt,async()=>{writes++;return receipt;},async()=>true);
  assert.deepEqual(r,{kind:'recorded',receipt});assert.equal(writes,1);assert.equal(reads,2);
  writes=0;assert.deepEqual(await runPublication(scope,review,actor,async()=>assert.fail('No re-review'),async()=>receipt,async()=>{writes++;return receipt;},async()=>true),{kind:'recorded',receipt});assert.equal(writes,0);
  const stale={...review,expectedDraftRevision:2,eventId:eventId(actor,scope,'PUBLISH',0,2)};
  assert.deepEqual(await runPublication(scope,review,actor,async()=>stale,async()=>null,async()=>assert.fail('No stale PUT'),async()=>true),{kind:'stale'});
  reads=0;assert.deepEqual(await runPublication(scope,review,actor,async()=>review,async()=>{reads++;return null;},async()=>{writes++;throw Error('loss');},async()=>true),{kind:'unknown'});assert.equal(writes,1);assert.equal(reads,1);
  assert.deepEqual(await runPublication(scope,review,actor,async()=>review,async()=>null,async()=>({...receipt,recordedDraftRevision:2}),async()=>true),{kind:'unknown'});
  let auth=0;assert.deepEqual(await runPublication(scope,review,actor,async()=>review,async()=>null,async()=>assert.fail('No unauthorized PUT'),async()=>++auth===1),{kind:'unavailable'});
});
