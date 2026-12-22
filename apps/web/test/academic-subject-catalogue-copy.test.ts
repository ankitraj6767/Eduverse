import assert from 'node:assert/strict';
import {randomBytes,createHash} from 'node:crypto';
import {EncryptJWT} from 'jose';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import test from 'node:test';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {canCopySubjectCatalogue,catalogueCopyScope,catalogueCopyReview,catalogueCopyReceipt,catalogueCopyEnvelope,catalogueCopyRecovery,
  matchesCatalogueComparison,matchesCatalogueReceipt,recoveryFor,runCatalogueCopy,catalogueNativeFingerprint,catalogueNativeOperation,catalogueNativeDestination,
  provesNativeCatalogueReview,provesNativeCatalogueReceipt,type CatalogueCopyReview,type CatalogueCopyReceipt}
  from '../lib/academic-subject-catalogue-copy-contracts.ts';
import {configurationComparison} from '../lib/academic-configuration-comparison-contracts.ts';

const id=(n:number)=>'ac134000-0000-4000-8000-'+String(n).padStart(12,'0');
const school=id(1),peer=id(2),sourceYearId=id(3),targetYearId=id(4),choice={sourceYearId,targetYearId};
const scope=catalogueCopyScope.parse({school,...choice}),source={id:sourceYearId,label:'Synthetic source',startsOn:'2030-01-01',endsOn:'2030-12-31'},
  target={id:targetYearId,label:'Synthetic target',startsOn:'2031-01-01',endsOn:'2031-12-31'};
const sourceRows=[{id:id(5),code:'MATH',label:'Mathematics'},{id:id(6),code:'ENG',label:'English'}];
const actor='synthetic-subject-copy-actor';
// Independent golden vector using a separate byte-level SHA-256 implementation over native DataOutputStream framing.
const review=catalogueCopyReview.parse({schoolId:school,source,target,reviewedSchoolDay:'2030-10-01',
  expectedFingerprint:'2ef3c2a43a5caa78f386090125b3c522c05c1dba7e3bd5938517c591eb49648b',operationId:'ad9721ce-c732-8a7f-b4a8-0c99cb746e34',subjects:sourceRows});
const proof=recoveryFor(review),envelope=catalogueCopyEnvelope.parse({scope,review});
const receipt=catalogueCopyReceipt.parse({schoolId:school,sourceYearId,targetYearId,...proof,
  recordedSubjects:sourceRows.map((row,i)=>({sourceSubjectId:row.id,generatedSubjectId:['9af383a8-cf69-8b6c-a4d7-6681192d140d','b53ce836-be0c-8ad0-96cf-754d1c7212ca'][i],code:row.code,label:row.label}))});
const comparison=configurationComparison.parse({schoolId:school,source,target,classes:[],subjects:sourceRows.map(c=>({code:c.code,sourceLabel:c.label,targetLabel:null,status:'SOURCE_ONLY'})).sort((a,b)=>a.code.localeCompare(b.code)),terms:[]});
const grants=['academics.read','academics.manage','academic_rollover.preview'];
const noStore={'Cache-Control':'no-store'};
const base='/api/v1/schools/'+school+'/academic-years',copy=base+'/'+sourceYearId+'/subject-catalogue-copy/'+targetYearId,
  receiptPath=copy+'/receipts/'+proof.operationId+'?'+new URLSearchParams({reviewedSchoolDay:proof.reviewedSchoolDay,expectedFingerprint:proof.expectedFingerprint}),
  comparePath=base+'/'+sourceYearId+'/configuration-comparison?targetYearId='+targetYearId;
const route='app/workspace/[schoolId]/academic-configuration-comparison/subject-copy/';
const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
// Mock HTTP fixture; token is only decoded locally to bind the exact native actor. Real signed auth is a separate acceptance gate.
const token=Buffer.from(JSON.stringify({alg:'RS256'})).toString('base64url')+'.'+
  Buffer.from(JSON.stringify({sub:actor})).toString('base64url')+'.AA',sessionKey=randomBytes(32),origin='https://eduverse.test';
type Options={enabled?:boolean;permissions?:string[];memberGrants?:(call:number)=>string[];copyReview?:()=>Response;confirm?:()=>Response|Promise<Response>;
  receipt?:()=>Response;actor?:()=>string|null;origin?:string;comparison?:()=>Response};

function fixture(opts:Options={}){
  const calls:{path:string;method:string}[]=[],modules=new Map<string,Record<string,unknown>>();
  let membershipCalls=0;
  const fetcher:typeof fetch=async(input,init)=>{
    assert.ok(input instanceof URL);assert.equal(input.origin,'http://127.0.0.1:8080');
    assert.equal(init?.cache,'no-store');assert.equal(init?.redirect,'error');
    assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+token);
    const path=input.pathname+input.search,method=init?.method??'GET';calls.push({path,method});
    if(path==='/api/v1/me/schools'){
      membershipCalls++;
      return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',
        permissions:opts.memberGrants?.(membershipCalls)??opts.permissions??grants}]);
    }
    if(path===base)return Response.json([source,target],{headers:noStore});
    if(path===comparePath)return opts.comparison?.()??Response.json(comparison,{headers:noStore});
    if(path===copy+'/review'){assert.equal(method,'GET');return opts.copyReview?.()??Response.json(review,{headers:noStore});}
    if(path===copy+'/confirm'){
      assert.equal(method,'POST');assert.deepEqual(JSON.parse(String(init?.body)),proof);
      return opts.confirm?.()??Response.json(receipt,{status:201,headers:noStore});
    }
    if(path===receiptPath){assert.equal(method,'GET');assert.equal(init?.body,undefined);return opts.receipt?.()??Response.json(receipt,{headers:noStore});}
    throw new Error('Unexpected native path '+path);
  };
  function load(file:string):Record<string,unknown>{
    if(file.endsWith('/lib/auth.ts'))return {sessionToken:async()=>opts.actor?opts.actor():token,key:()=>sessionKey,appOrigin:()=>origin};
    const cached=modules.get(file);if(cached)return cached;
    const result=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,compilerOptions:{
      module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0',
    }});
    assert.deepEqual(result.diagnostics,[]);
    const mod={exports:{}};modules.set(file,mod.exports);
    compileFunction(result.outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/headers')return {headers:async()=>new Headers({origin:opts.origin??origin})};
      if(name==='next/navigation')return {notFound:()=>{throw Error('not found');},redirect:()=>{throw Error('redirect');}};
      if(name==='next/link')return ({children,...attrs}:{children?:ReactNode;href:string})=>createElement('a',attrs,children);
      if(name.endsWith('.module.css'))return new Proxy({},{get:(_target,p)=>p==='__esModule'?false:p});
      if(!name.startsWith('.'))return external(name);
      const local=resolve(dirname(file),name);
      for(const path of [local,local+'.ts',local+'.tsx'])if(existsSync(path)&&(path.endsWith('.ts')||path.endsWith('.tsx')))return load(path);
      throw new Error('Unexpected module '+name);
    },mod,mod.exports,fetcher,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080',EDUVERSE_REVIEWED_SUBJECT_CATALOGUE_COPY_ENABLED:opts.enabled===false?'false':'true'}});
    return mod.exports;
  }
  async function render(){
    const page=load(resolve(web,route+'page.tsx')).default as (p:{params:Promise<{schoolId:string}>;searchParams:Promise<typeof choice>})=>Promise<ReactNode>;
    return renderToStaticMarkup(await page({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(choice)}));
  }
  const api=()=>load(resolve(web,'lib/academic-subject-catalogue-copy-api.ts')) as typeof import('../lib/academic-subject-catalogue-copy-api');
  const tickets=()=>load(resolve(web,'lib/academic-subject-catalogue-copy-ticket.ts')) as typeof import('../lib/academic-subject-catalogue-copy-ticket');
  const actions=()=>load(resolve(web,route+'actions.ts')) as typeof import('../app/workspace/[schoolId]/academic-configuration-comparison/subject-copy/actions');
  const count=(method:string,path?:string)=>calls.filter(c=>c.method===method&&(!path||c.path===path)).length;
  return {render,api,tickets,actions,calls,count,makeTicket:()=>tickets().sealCatalogueCopy(sessionKey,token,envelope)};
}

test('exact complete catalogue contract rejects foreign, duplicate, malformed and nonfuture reviews or receipts',()=>{
  assert.ok(canCopySubjectCatalogue(grants));for(const grant of grants)assert.equal(canCopySubjectCatalogue(grants.filter(g=>g!==grant)),false);
  assert.ok(matchesCatalogueComparison(review,comparison));
  assert.equal(matchesCatalogueComparison(review,{...comparison,subjects:[{...comparison.subjects[0],status:'MATCHED'}]}),false);
  assert.equal(matchesCatalogueComparison(review,{...comparison,source:{...source,label:'Changed'}}),false);
  for(const bad of [{...review,subjects:[sourceRows[0],sourceRows[0]]},
    {...review,subjects:[...sourceRows].reverse()},{...review,subjects:[]},{...review,reviewedSchoolDay:'2031-01-01'},
    {...review,subjects:[{...sourceRows[0],label:'bad\uD800'}]},{...review,studentId:id(99)}]){
    assert.equal(catalogueCopyReview.safeParse(bad).success,false);
  }
  assert.equal(catalogueCopyRecovery.safeParse({...proof,expectedFingerprint:proof.expectedFingerprint+'\n'}).success,false);
  assert.equal(catalogueCopyReview.safeParse({...review,expectedFingerprint:review.expectedFingerprint+'\n'}).success,false);
  assert.equal(catalogueCopyReview.safeParse({...review,subjects:[{...sourceRows[0],code:'MATH\n'}]}).success,false);
  assert.equal(catalogueCopyReceipt.safeParse({...receipt,recordedSubjects:[{...receipt.recordedSubjects[0],code:'MATH\n'}]}).success,false);
  assert.ok(matchesCatalogueReceipt(scope,proof,receipt,review));
  assert.equal(matchesCatalogueReceipt(scope,proof,{...receipt,schoolId:peer},review),false);
  assert.equal(matchesCatalogueReceipt(scope,proof,{...receipt,recordedSubjects:[receipt.recordedSubjects[0]]},review),false);
  assert.equal(catalogueCopyReceipt.safeParse({...receipt,recordedSubjects:[receipt.recordedSubjects[0],{...receipt.recordedSubjects[1],generatedSubjectId:receipt.recordedSubjects[0].generatedSubjectId}]}).success,false);
  assert.equal(catalogueCopyEnvelope.safeParse({scope:{...scope,targetYearId:id(90)},review}).success,false);
});
test('native wire strict no-store and bounded UTF-8 rejects malformed or wrong scope data',async()=>{
  const f=fixture(),api=f.api();
  assert.deepEqual(await api.readCatalogueCopyReview(token,scope),review);
  assert.deepEqual(await api.cataloguePrivateJson(Response.json(review,{headers:{...noStore,'Content-Encoding':'gzip','Content-Length':'24'}}),[200]),review);
  const bad=[
    Response.json(review),Response.json(review,{status:206,headers:noStore}),
    Response.json(review,{headers:{...noStore,'Content-Encoding':'unknown'}}),Response.json(review,{headers:{...noStore,'Content-Length':'1'}}),
    Response.json(review,{headers:{...noStore,'Age':'1'}}),Response.json(review,{headers:{...noStore,'Content-Range':'bytes 0-1/2'}}),
    new Response(JSON.stringify(review).replace('"schoolId":','"schoolId":"'+peer+'","schoolId":'),{headers:{...noStore,'Content-Type':'application/json'}}),
    new Response(JSON.stringify(review).padEnd(320_001),{headers:{...noStore,'Content-Type':'application/json'}}),
    new Response(new Uint8Array([0xff]),{headers:{...noStore,'Content-Type':'application/json'}}),
  ];
  for(const value of bad)await assert.rejects(()=>api.cataloguePrivateJson(value,[200]));
  await assert.rejects(()=>fixture({copyReview:()=>Response.json({...review,schoolId:peer},{headers:noStore})}).api().readCatalogueCopyReview(token,scope));
});
test('encrypted review binds same bearer and both exact year route keys',async()=>{
  const f=fixture(),ticket=await f.makeTicket(),open=f.tickets().openCatalogueCopy;
  assert.deepEqual(await open(sessionKey,token,scope,ticket),envelope);
  assert.equal(await open(sessionKey,'replacement-token',scope,ticket),null);
  assert.equal(await open(sessionKey,token,{...scope,targetYearId:id(99)},ticket),null);
  assert.equal(await open(sessionKey,token,{...scope,school:peer},ticket),null);
  assert.equal(await open(sessionKey,token,scope,(ticket[0]==='a'?'b':'a')+ticket.slice(1)),null);
  const payload={envelope,binding:createHash('sha256').update(token).digest('hex')};
  const now=Math.floor(Date.now()/1000),reseal=(custom:Record<string,unknown>,aud:string|string[],exp:number)=>new EncryptJWT(custom)
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer('eduverse-web').setAudience(aud).setIssuedAt(now).setExpirationTime(exp).encrypt(sessionKey);
  const audience='eduverse-exact-subject-catalogue-copy-v1';
  const extraHeader=await new EncryptJWT(payload).setProtectedHeader({alg:'dir',enc:'A256GCM',typ:'JWT'}).setIssuer('eduverse-web').setAudience(audience).setIssuedAt(now).setExpirationTime(now+600).encrypt(sessionKey);
  assert.equal(await open(sessionKey,token,scope,extraHeader),null);
  for(const forged of [await reseal({...payload,extra:true},audience,now+600),await reseal(payload,[audience,'other'],now+600),
    await reseal(payload,audience,now+601)])assert.equal(await open(sessionKey,token,scope,forged),null);
});
test('one mutation only after same fresh review; positive requires exact receipt and independent GET',async()=>{
  let sends=0,reads=0;
  const run=(fresh:CatalogueCopyReview,post:()=>Promise<CatalogueCopyReceipt>,after:CatalogueCopyReceipt,allowed=async()=>true)=>
    runCatalogueCopy(envelope,allowed,async()=>fresh,async()=>{sends++;return post();},async()=>{reads++;return after;});
  assert.deepEqual(await run({...review,expectedFingerprint:'b'.repeat(64)},async()=>receipt,receipt),{kind:'unavailable'});
  assert.equal(sends,0);
  assert.deepEqual(await run(review,async()=>receipt,receipt),{kind:'recorded',receipt});
  assert.deepEqual({sends,reads},{sends:1,reads:1});
  assert.deepEqual(await run(review,async()=>{throw Error('response lost');},receipt),{kind:'uncertain'});
  assert.deepEqual({sends,reads},{sends:2,reads:1});
  assert.deepEqual(await run(review,async()=>receipt,{...receipt,schoolId:peer}),{kind:'uncertain'});
  let checks=0;
  assert.deepEqual(await run(review,async()=>receipt,receipt,async()=>++checks<3),{kind:'uncertain'});
});
test('separate exact subject page is opt-in, never shows confirm when unavailable or target filled',async()=>{
  const webOff=fixture({enabled:false});await assert.rejects(webOff.render,/not found/);assert.equal(webOff.calls.length,0);
  const hidden=fixture({permissions:grants.slice(0,2)});await assert.rejects(hidden.render,/not found/);
  assert.equal(hidden.count('GET',copy+'/review'),0);
  const off=fixture({copyReview:()=>new Response(null,{status:404})});await assert.rejects(off.render,/not found/);
  const foreign=fixture({copyReview:()=>Response.json({...review,schoolId:peer},{headers:noStore})});await assert.rejects(foreign.render,/not found/);
  const denied=fixture({memberGrants:n=>n===1?grants:grants.slice(0,2)});await assert.rejects(denied.render,/not found/);
  const ready=fixture(),html=await ready.render();
  assert.match(html,/Generate reviewed subject catalogue/);assert.match(html,/Exact reviewed source subjects/);
  assert.match(html,/Mathematics/);assert.equal(ready.count('POST'),0);
  const full=fixture({copyReview:()=>new Response(null,{status:409})});
  const readOnly=await full.render();assert.doesNotMatch(readOnly,/Generate reviewed subject catalogue/);assert.match(readOnly,/Check exact receipt/);
});
test('server actions bind origin, route, current authority and exact independent GET receipt with no resend',async()=>{
  const form=new FormData();form.set('confirmed','yes');
  const f=fixture(),ticket=await f.makeTicket();
  assert.deepEqual(await f.actions().confirmSubjectCatalogue(scope,ticket,form),{kind:'recorded',receipt});
  assert.equal(f.count('POST',copy+'/confirm'),1);assert.equal(f.count('GET',receiptPath),1);
  const lost=fixture({confirm:async()=>{throw Error('lost');}}),lostTicket=await lost.makeTicket();
  assert.deepEqual(await lost.actions().confirmSubjectCatalogue(scope,lostTicket,form),{kind:'uncertain'});
  assert.deepEqual(await lost.actions().checkSubjectCatalogueTicket(scope,lostTicket),{kind:'recorded',receipt});
  assert.equal(lost.count('POST',copy+'/confirm'),1);assert.equal(lost.count('GET',receiptPath),1);
  const denied=fixture({memberGrants:n=>n<3?grants:grants.slice(0,2)}),deniedTicket=await denied.makeTicket();
  assert.deepEqual(await denied.actions().confirmSubjectCatalogue(scope,deniedTicket,form),{kind:'unavailable'});
  assert.equal(denied.count('POST'),0);
  const forged=fixture({origin:'https://foreign.test'});
  assert.deepEqual(await forged.actions().confirmSubjectCatalogue(scope,await forged.makeTicket(),form),{kind:'invalid'});
  assert.equal(forged.count('POST'),0);
  const wrong=fixture();
  assert.deepEqual(await wrong.actions().confirmSubjectCatalogue({...scope,targetYearId:id(99)},await wrong.makeTicket(),form),{kind:'unavailable'});
  assert.equal(wrong.count('POST'),0);
  const bad=fixture({receipt:()=>Response.json({...receipt,targetYearId:id(99)},{headers:noStore})});
  assert.deepEqual(await bad.actions().confirmSubjectCatalogue(scope,await bad.makeTicket(),form),{kind:'uncertain'});
  assert.equal(bad.count('POST'),1);
  const known=new FormData();for(const [key,value] of Object.entries(proof))known.set(key,value);
  const manual=fixture();assert.deepEqual(await manual.actions().checkKnownSubjectCatalogue(scope,known),{kind:'recorded',receipt});
  assert.equal(manual.count('POST'),0);
  const missing=fixture({receipt:()=>new Response(null,{status:404})});
  assert.deepEqual(await missing.actions().checkKnownSubjectCatalogue(scope,known),{kind:'uncertain'});
  assert.equal(missing.count('POST'),0);
});

test('native actor-bound catalogue golden framing proves exact review, operation and every generated destination',()=>{
  assert.equal(catalogueNativeFingerprint(actor,scope,review),review.expectedFingerprint);
  assert.equal(catalogueNativeOperation(actor,scope,review.expectedFingerprint),review.operationId);
  for(const row of receipt.recordedSubjects){
    assert.equal(catalogueNativeDestination(actor,scope,review.operationId,row.sourceSubjectId),row.generatedSubjectId);
  }
  assert.ok(provesNativeCatalogueReview(actor,scope,review));assert.ok(provesNativeCatalogueReceipt(actor,scope,proof,receipt,review));
  assert.ok(provesNativeCatalogueReceipt(actor,scope,proof,receipt));
  assert.equal(provesNativeCatalogueReview('another-actor',scope,review),false);
  assert.equal(provesNativeCatalogueReview(actor,scope,{...review,operationId:id(99)}),false);
  assert.equal(provesNativeCatalogueReview(actor,scope,{...review,subjects:[{...sourceRows[0],label:'Different'},sourceRows[1]]}),false);
  const wrong={...receipt,recordedSubjects:[{...receipt.recordedSubjects[0],generatedSubjectId:id(91)},receipt.recordedSubjects[1]]};
  assert.equal(provesNativeCatalogueReceipt(actor,scope,proof,wrong),false);
  assert.equal(provesNativeCatalogueReceipt(actor,scope,proof,wrong,review),false);
});
test('wrong native operation ID or fresh catalogue fingerprint is unsent; wrong generated ID cannot confirm or recover',async()=>{
  const form=new FormData();form.set('confirmed','yes');
  const no=fixture({copyReview:()=>Response.json({...review,operationId:id(91)},{headers:noStore})});
  assert.deepEqual(await no.actions().confirmSubjectCatalogue(scope,await no.makeTicket(),form),{kind:'unavailable'});
  assert.equal(no.count('POST'),0);
  const receiptWrong={...receipt,recordedSubjects:[{...receipt.recordedSubjects[0],generatedSubjectId:id(91)},receipt.recordedSubjects[1]]};
  const failed=fixture({receipt:()=>Response.json(receiptWrong,{headers:noStore})});
  assert.deepEqual(await failed.actions().confirmSubjectCatalogue(scope,await failed.makeTicket(),form),{kind:'uncertain'});
  assert.equal(failed.count('POST'),1);
  const known=new FormData();for(const [k,v] of Object.entries(proof))known.set(k,v);
  assert.deepEqual(await failed.actions().checkKnownSubjectCatalogue(scope,known),{kind:'uncertain'});
  assert.equal(failed.count('POST'),1);
  known.set('operationId',id(91));const invalid=fixture();
  assert.deepEqual(await invalid.actions().checkKnownSubjectCatalogue(scope,known),{kind:'uncertain'});
  assert.equal(invalid.count('GET',receiptPath),0);assert.equal(invalid.count('POST'),0);
});
test('session change after membership wait before reviewed mutation prevents dispatch',async()=>{
  let tokenReads=0;
  // Initial session plus two current-token checks for each of three
  // authority observations. Change exactly after the pre-dispatch read.
  const changed=fixture({actor:()=>++tokenReads===7?'replaced':token});
  const form=new FormData();form.set('confirmed','yes');
  assert.deepEqual(await changed.actions().confirmSubjectCatalogue(scope,await changed.makeTicket(),form),{kind:'unavailable'});
  assert.equal(changed.count('POST'),0);
});

test('conditional comparison navigation probes exact native scope only under current authority, never writes',async()=>{
  const off=fixture({enabled:false});assert.equal(await off.api().subjectCopyNavigation(token,scope,comparison),null);assert.equal(off.calls.length,0);
  const noGrant=fixture({permissions:grants.slice(0,2)});assert.equal(await noGrant.api().subjectCopyNavigation(token,scope,comparison),null);
  assert.equal(noGrant.count('GET',copy+'/review'),0);
  const nativeOff=fixture({copyReview:()=>new Response(null,{status:404})});assert.equal(await nativeOff.api().subjectCopyNavigation(token,scope,comparison),null);
  const valid=fixture();assert.equal(await valid.api().subjectCopyNavigation(token,scope,comparison),'review');assert.equal(valid.count('POST'),0);
  const full=fixture({copyReview:()=>new Response(null,{status:409})});assert.equal(await full.api().subjectCopyNavigation(token,scope,comparison),'receipt');
  const revoked=fixture({memberGrants:n=>n===1?grants:grants.slice(0,2)});assert.equal(await revoked.api().subjectCopyNavigation(token,scope,comparison),null);
});
test('complete native 400-subject bound is accepted, 401 or duplicate code is refused',()=>{
  const rows=Array.from({length:400},(_,index)=>({id:id(100+index),code:'SUB_'+index,label:'Synthetic subject '+index}));
  assert.equal(catalogueCopyReview.safeParse({...review,subjects:rows}).success,true);
  assert.equal(catalogueCopyReview.safeParse({...review,subjects:[...rows,{id:id(600),code:'EXTRA',label:'Extra'}]}).success,false);
  assert.equal(catalogueCopyReview.safeParse({...review,subjects:[rows[0],{...rows[1],code:rows[0].code}]}).success,false);
});
