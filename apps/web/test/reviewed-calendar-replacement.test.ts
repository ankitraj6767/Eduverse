import assert from 'node:assert/strict';
import {randomBytes,createHash} from 'node:crypto';
import {test} from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import ts from 'typescript';
import * as contracts from '../lib/reviewed-calendar-replacement-contracts.ts';
import * as wire from '../lib/reviewed-calendar-replacement-wire.ts';
import {EncryptJWT} from 'jose';
import {replacementFingerprint,replacementId,verifyReplacementReview,verifyReplacementReceipt,knownFromReview,runReplacement,
  replacementScope,proposeReplacement,type ReplacementReview,type ReplacementReceipt} from '../lib/reviewed-calendar-replacement-contracts.ts';
import {sealCalendarReplacement,openCalendarReplacement} from '../lib/reviewed-calendar-replacement-ticket.ts';
import {readCalendarReplacementPrivateWire,parseExactCalendarJson} from '../lib/reviewed-calendar-replacement-wire.ts';
const id=(n:number)=>'a132f0be-8f27-4018-8000-'+String(n).padStart(12,'0');
const actor='synthetic-calendar-draft-manager',scope={school:id(1),original:id(2)};
const source={startsOn:'2028-01-02',endsOn:'2028-01-03'},target={startsOn:'2028-01-04',endsOn:'2028-01-06'};
const review:ReplacementReview={schoolId:scope.school,originalId:scope.original,scope:{yearId:id(3),classId:id(4),title:'Synthetic class event',kind:'EVENT'},
  source,target,reviewedTimezone:'Asia/Kolkata',reviewedSchoolDay:'2028-01-01',fingerprint:'',operationId:''};
review.fingerprint=replacementFingerprint(actor,review);review.operationId=replacementId('operation',actor,scope,review.fingerprint);
const receipt:ReplacementReceipt={...review,replacementId:replacementId('destination',actor,scope,review.operationId)};
const selection={scope,review},known=knownFromReview(scope,review);
test('exact native draft replacement proof binds actor, school, original, immutable scope, intervals and reviewed clock',()=>{
  assert.equal(review.fingerprint,'1c107d49585ec830a7260337d1ce2714b369aa616f61627aa7a5caadb8da9e34');
  assert.equal(review.operationId,'b9249645-8f9b-86d4-879e-a036c4be7113');
  assert.equal(receipt.replacementId,'af62a0fc-1692-86f5-ab10-2d8a258afffc');
  assert.deepEqual(verifyReplacementReview(review,scope,actor,target),review);
  assert.deepEqual(verifyReplacementReceipt(receipt,known,actor,review),receipt);
  assert.deepEqual(verifyReplacementReceipt(receipt,known,actor),receipt);
  for(const row of [{...review,schoolId:id(9)},{...review,originalId:id(9)},{...review,scope:{...review.scope,classId:null}},{...review,scope:{...review.scope,kind:'CLOSURE'}},
    {...review,source:{...source,startsOn:'2028-01-03'}},{...review,reviewedTimezone:'UTC'},{...review,target:{...target,startsOn:'2028-01-01'}},
    {...review,registrations:['private']},{...review,scope:{...review.scope,title:'Synthetic class event '}}])assert.throws(()=>verifyReplacementReview(row,scope,actor,target));
  assert.throws(()=>verifyReplacementReview(review,scope,'other',target));
  assert.throws(()=>verifyReplacementReceipt({...receipt,replacementId:id(9)},known,actor));
  assert.throws(()=>verifyReplacementReceipt({...receipt,state:'PUBLISHED'},known,actor));
  assert.equal(proposeReplacement.safeParse({scope,target:{startsOn:'2028-01-03',endsOn:'2028-01-03'}}).success,true);
  assert.equal(proposeReplacement.safeParse({scope,target:{startsOn:'2028-01-02',endsOn:'2030-01-02'}}).success,false);
  assert.equal(replacementScope.safeParse({...scope,original:scope.original+'\n'}).success,false);
  assert.throws(()=>verifyReplacementReview({...review,target:source},scope,actor,source));
});
test('sealed review is route, session and strict registered claim bound; never accept stale or foreign ticket',async()=>{
  const key=randomBytes(32),sealed=await sealCalendarReplacement(key,'synthetic-session',selection);
  assert.deepEqual(await openCalendarReplacement(key,'synthetic-session',scope.school,scope.original,sealed),selection);
  assert.equal(await openCalendarReplacement(key,'other',scope.school,scope.original,sealed),null);
  assert.equal(await openCalendarReplacement(key,'synthetic-session',id(8),scope.original,sealed),null);
  assert.equal(await openCalendarReplacement(key,'synthetic-session',scope.school,id(8),sealed),null);
  const payload={binding:createHash('sha256').update('synthetic-session').digest('hex'),selection};
  const extra=await new EncryptJWT({...payload,other:1}).setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer('eduverse-web')
    .setAudience('eduverse-reviewed-calendar-draft-replacement-v1').setIssuedAt().setExpirationTime('10m').encrypt(key);
  assert.equal(await openCalendarReplacement(key,'synthetic-session',scope.school,scope.original,extra),null);
  const extraHeader=await new EncryptJWT(payload).setProtectedHeader({alg:'dir',enc:'A256GCM',typ:'JWT'}).setIssuer('eduverse-web')
    .setAudience('eduverse-reviewed-calendar-draft-replacement-v1').setIssuedAt().setExpirationTime('10m').encrypt(key);
  assert.equal(await openCalendarReplacement(key,'synthetic-session',scope.school,scope.original,extraHeader),null);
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
  assert.deepEqual(await readCalendarReplacementPrivateWire(new Response(valid,{headers}),[200],true),review);
  const malformedHeaders: Record<string,string>[] = [{'cache-control':'no-store, public'},{'cache-control':'no-store,no-store'},{'content-length':'2'},
    {'content-encoding':'unknown'},{'content-encoding':'gzip,br'},{'content-range':'bytes 0-10/100'},{age:'1'}];
  for(const change of malformedHeaders)
    await assert.rejects(readCalendarReplacementPrivateWire(new Response(valid,{headers:{...headers,...change}}),[200],true));
  for(const encoding of ['gzip','br','deflate']){
    assert.deepEqual(await readCalendarReplacementPrivateWire(new Response(valid,{headers:{...headers,'content-encoding':encoding,'content-length':'42'}}),[200],true),review);
    await assert.rejects(readCalendarReplacementPrivateWire(new Response(' '.repeat(8193),{headers:{...headers,'content-encoding':encoding,'content-length':'42'}}),[200],true));
  }
  assert.throws(()=>parseExactCalendarJson('{"x":1,"\\u0078":2}'));
  assert.equal(await readCalendarReplacementPrivateWire(new Response(null,{status:404,headers:{'cache-control':'no-cache,no-store,max-age=0,must-revalidate'}}),[404],false),null);
});

test('exact native API edge sends only authorized known paths, no-store and exact date fields; default off reads nothing',async()=>{
  const file=new URL('../lib/reviewed-calendar-replacement-api.ts',import.meta.url),external=createRequire(import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
  assert.deepEqual(diagnostics,[]);
  const env:Record<string,string|undefined>={EDUVERSE_API_ORIGIN:'https://synthetic.invalid'};
  const token=Buffer.from('{"alg":"none"}').toString('base64url')+'.'+Buffer.from(JSON.stringify({sub:actor})).toString('base64url')+'.synthetic';
  const calls:{method:string;path:string;body:unknown}[]=[];let duplicate=false,foreign=false;
  const fetcher:typeof fetch=async(input,init)=>{
    const url=new URL(String(input)),headers=new Headers(init?.headers);assert.equal(url.origin,env.EDUVERSE_API_ORIGIN);
    assert.equal(headers.get('authorization'),'Bearer '+token);assert.equal(init?.cache,'no-store');assert.equal(init?.redirect,'error');
    calls.push({method:init?.method??'GET',path:url.pathname+url.search,body:init?.body?JSON.parse(String(init.body)):null});
    if(url.pathname.endsWith('/replacement-review'))return Response.json(foreign?{...review,schoolId:id(9)}:review,{headers:{'Cache-Control':'no-store'}});
    if(url.pathname.endsWith('/reviewed-replacement'))return Response.json(receipt,{status:201,headers:{'Cache-Control':'no-store'}});
    return Response.json(receipt,{headers:{'Cache-Control':'no-store'}});
  };
  const m={exports:{}},member={id:scope.school,slug:'synthetic-school',displayName:'Synthetic school',permissions:['calendar.manage']};
  const deps:Record<string,unknown>={'server-only':{},'./api':{memberships:async(t:string,options:unknown)=>{
    assert.equal(t,token);assert.deepEqual(options,{requireCompleteResponse:true});return duplicate?[member,member]:[member];
  }},'./reviewed-calendar-replacement-contracts':contracts,'./reviewed-calendar-replacement-wire':wire};
  compileFunction(outputText,['require','module','exports','process','fetch'],{filename:file.pathname})((name:string)=>{
    if(name in deps)return deps[name];if(!name.startsWith('.'))return external(name);assert.fail('Unexpected dependency '+name);
  },m,m.exports,{env},fetcher);
  const api=m.exports as typeof import('../lib/reviewed-calendar-replacement-api');
  assert.equal(await api.currentCalendarManager(token,scope.school),null);
  await assert.rejects(api.readCalendarReplacementReview(token,scope,actor,target));assert.deepEqual(calls,[]);
  env.EDUVERSE_REVIEWED_CALENDAR_DRAFT_REPLACEMENT_ENABLED='true';
  assert.deepEqual(await api.currentCalendarManager(token,scope.school),member);duplicate=true;assert.equal(await api.currentCalendarManager(token,scope.school),null);duplicate=false;
  assert.deepEqual(await api.readCalendarReplacementReview(token,scope,actor,target),review);
  assert.deepEqual(await api.submitCalendarReplacement(token,known),{status:201,body:receipt});
  assert.deepEqual(await api.readCalendarReplacementReceipt(token,known,actor,review),receipt);
  const base='/api/v1/schools/'+scope.school+'/calendar-events/'+scope.original;
  const input=contracts.replacementInput(known),{operationId,...query}=input;
  assert.deepEqual(calls,[{method:'POST',path:base+'/replacement-review',body:{targetStartsOn:target.startsOn,targetEndsOn:target.endsOn}},
    {method:'POST',path:base+'/reviewed-replacement',body:input},
    {method:'GET',path:base+'/replacement-receipt/'+operationId+'?'+new URLSearchParams(query),body:null}]);
  foreign=true;await assert.rejects(api.readCalendarReplacementReview(token,scope,actor,target));
});
