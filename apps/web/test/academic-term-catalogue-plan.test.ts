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
import {canCopyTermCatalogue,catalogueCopyScope,catalogueCopyReview,catalogueCopyReceipt,catalogueCopyEnvelope,
  termOptions,termPlan,planFromReview,matchesExplicitReview,matchesTermOptionsComparison,validatesExplicitPlan,recoveryFor,catalogueNativeFingerprint,catalogueNativeOperation,catalogueNativeDestination,
  provesNativeCatalogueReview,provesNativeCatalogueReceipt}
  from '../lib/academic-term-catalogue-plan-contracts.ts';
import {configurationComparison} from '../lib/academic-configuration-comparison-contracts.ts';

const id=(n:number)=>'ac134000-0000-4000-8000-'+String(n).padStart(12,'0');
const school=id(1),peer=id(2),sourceYearId=id(3),targetYearId=id(4),choice={sourceYearId,targetYearId};
const scope=catalogueCopyScope.parse({school,...choice}),source={id:sourceYearId,label:'Synthetic source',startsOn:'2030-01-01',endsOn:'2030-12-31'},
  target={id:targetYearId,label:'Synthetic target',startsOn:'2031-01-01',endsOn:'2031-12-31'};
const actor='synthetic-term-plan';
const rows=[{sourceTermId:id(5),label:'Term A',sourceStartsOn:'2030-02-01',sourceEndsOn:'2030-04-01',startsOn:'2031-01-01',endsOn:'2031-03-15'},
  {sourceTermId:id(6),label:'Term B',sourceStartsOn:'2030-07-01',sourceEndsOn:'2030-09-01',startsOn:'2031-04-01',endsOn:'2031-08-31'}];
const options=termOptions.parse({schoolId:school,source,target,reviewedSchoolDay:'2030-10-01',reviewedTimezone:'UTC',
  terms:rows.map(r=>({id:r.sourceTermId,label:r.label,startsOn:r.sourceStartsOn,endsOn:r.sourceEndsOn}))});
const comparison=configurationComparison.parse({schoolId:school,source,target,classes:[],subjects:[],
  terms:rows.map(r=>({label:r.label,sourceStartsOn:r.sourceStartsOn,sourceEndsOn:r.sourceEndsOn,targetStartsOn:null,targetEndsOn:null,status:'SOURCE_ONLY'}))});
const review=catalogueCopyReview.parse({schoolId:school,source,target,reviewedSchoolDay:'2030-10-01',reviewedTimezone:'UTC',
  expectedFingerprint:'447ccb236d197e192b5d288a4d8eede58bb28c9123fc985a0db40db52f0c8bab',operationId:'a43a6eb3-6c89-85b9-85ed-3e0ea743deb8',terms:rows});
const proof=recoveryFor(review),envelope=catalogueCopyEnvelope.parse({scope,review}),plan=planFromReview(review);
const receipt=catalogueCopyReceipt.parse({schoolId:school,sourceYearId,targetYearId,...proof,
  recordedTerms:rows.map((row,i)=>({...row,generatedTermId:['629eeaef-7da3-8c1c-adf4-87cfcc795c48','69028d86-af51-8208-993b-4ce0a5f9c0ea'][i]}))});
const grants=['academics.read','academics.manage','academic_rollover.preview'];
const noStore={'Cache-Control':'no-store'};
const base='/api/v1/schools/'+school+'/academic-years',copy=base+'/'+sourceYearId+'/term-catalogue-plan/'+targetYearId,
  receiptPath=copy+'/receipts/'+proof.operationId+'?'+new URLSearchParams({reviewedSchoolDay:proof.reviewedSchoolDay,reviewedTimezone:proof.reviewedTimezone,expectedFingerprint:proof.expectedFingerprint}),
  optionsPath=copy+'/options',comparisonPath=base+'/'+sourceYearId+'/configuration-comparison?targetYearId='+targetYearId;
const route='app/workspace/[schoolId]/academic-configuration-comparison/term-plan/';
const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
// Mock HTTP fixture; token is only decoded locally to bind the exact native actor. Real signed auth is a separate acceptance gate.
const token=Buffer.from(JSON.stringify({alg:'RS256'})).toString('base64url')+'.'+
  Buffer.from(JSON.stringify({sub:actor})).toString('base64url')+'.AA',sessionKey=randomBytes(32),origin='https://eduverse.test';
type Options={enabled?:boolean;permissions?:string[];memberGrants?:(call:number)=>string[];options?:()=>Response;copyReview?:()=>Response;confirm?:()=>Response|Promise<Response>;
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
    if(path===comparisonPath){assert.equal(method,'GET');return opts.comparison?.()??Response.json(comparison,{headers:noStore});}
    if(path===optionsPath){assert.equal(method,'GET');return opts.options?.()??Response.json(options,{headers:noStore});}
    if(path===copy+'/review'){assert.equal(method,'POST');assert.deepEqual(JSON.parse(String(init?.body)),plan);return opts.copyReview?.()??Response.json(review,{headers:noStore});}
    if(path===copy+'/confirm'){
      assert.equal(method,'POST');assert.deepEqual(JSON.parse(String(init?.body)),{...proof,...plan});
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
    },mod,mod.exports,fetcher,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080',EDUVERSE_REVIEWED_TERM_CATALOGUE_PLAN_ENABLED:opts.enabled===false?'false':'true'}});
    return mod.exports;
  }
  async function render(parent=false){
    const page=load(resolve(web,parent?'app/workspace/[schoolId]/academic-configuration-comparison/page.tsx':route+'page.tsx')).default as (p:{params:Promise<{schoolId:string}>;searchParams:Promise<typeof choice>})=>Promise<ReactNode>;
    return renderToStaticMarkup(await page({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(choice)}));
  }
  const api=()=>load(resolve(web,'lib/academic-term-catalogue-plan-api.ts')) as typeof import('../lib/academic-term-catalogue-plan-api');
  const tickets=()=>load(resolve(web,'lib/academic-term-catalogue-plan-ticket.ts')) as typeof import('../lib/academic-term-catalogue-plan-ticket');
  const actions=()=>load(resolve(web,route+'actions.ts')) as typeof import('../app/workspace/[schoolId]/academic-configuration-comparison/term-plan/actions');
  const count=(method:string,path?:string)=>calls.filter(c=>c.method===method&&(!path||c.path===path)).length;
  return {render,api,tickets,actions,calls,count,makeTicket:()=>tickets().sealCatalogueCopy(sessionKey,token,envelope)};
}


function explicit(){
  const form=new FormData();
  for(const r of plan.terms){form.set('start-'+r.sourceTermId,r.startsOn);form.set('end-'+r.sourceTermId,r.endsOn);}
  return form;
}
test('independent Java byte framing golden exact actor, day, zone, original dates and explicit target dates',()=>{
  assert.equal(catalogueNativeFingerprint(actor,scope,review),review.expectedFingerprint);
  assert.equal(catalogueNativeOperation(actor,scope,review.expectedFingerprint),review.operationId);
  for(const r of receipt.recordedTerms)assert.equal(catalogueNativeDestination(actor,scope,proof.operationId,r.sourceTermId),r.generatedTermId);
  assert.ok(provesNativeCatalogueReview(actor,scope,review));assert.ok(provesNativeCatalogueReceipt(actor,scope,proof,receipt,review));
  assert.equal(provesNativeCatalogueReview('peer',scope,review),false);
  assert.equal(provesNativeCatalogueReview(actor,scope,{...review,reviewedTimezone:'Asia/Kolkata'}),false);
  assert.equal(provesNativeCatalogueReview(actor,scope,{...review,terms:[{...rows[0],startsOn:'2031-01-02'},rows[1]]}),false);
  assert.equal(provesNativeCatalogueReceipt(actor,scope,proof,{...receipt,recordedTerms:[{...receipt.recordedTerms[0],generatedTermId:id(99)},receipt.recordedTerms[1]]}),false);
});
test('exact complete dates and known source constraints: overlap, absent/duplicate IDs, range invalid',()=>{
  assert.ok(canCopyTermCatalogue(grants));assert.ok(matchesExplicitReview(options,plan,review));
  assert.equal(matchesExplicitReview(options,plan,{...review,reviewedTimezone:'Asia/Kolkata'}),false);
  assert.equal(validatesExplicitPlan(options,{terms:[plan.terms[0]]}),false);
  assert.equal(termPlan.safeParse({terms:[plan.terms[0],{...plan.terms[1],startsOn:'2031-03-15'}]}).success,false);
  assert.equal(termPlan.safeParse({terms:[plan.terms[0],{...plan.terms[1],sourceTermId:plan.terms[0].sourceTermId}]}).success,false);
  assert.equal(validatesExplicitPlan(options,{terms:[{...plan.terms[0],startsOn:'2030-12-31'},plan.terms[1]]}),false);
  assert.equal(catalogueCopyReview.safeParse({...review,terms:[...rows].reverse()}).success,false);
});
test('private exact options and review wire rejects wrong scope, missing no-store, oversized decoded content',async()=>{
  const f=fixture(),api=f.api();
  assert.deepEqual(await api.readTermOptions(token,scope),options);
  assert.deepEqual(await api.readCatalogueCopyReview(token,scope,plan,options),review);
  assert.deepEqual(await api.cataloguePrivateJson(Response.json(review,{headers:{...noStore,'Content-Encoding':'br','Content-Length':'24'}}),[200]),review);
  await assert.rejects(()=>fixture({options:()=>Response.json({...options,schoolId:peer},{headers:noStore})}).api().readTermOptions(token,scope));
  await assert.rejects(()=>api.cataloguePrivateJson(Response.json(review),[200]));
  await assert.rejects(()=>api.cataloguePrivateJson(new Response(JSON.stringify(review).padEnd(96001),{headers:{...noStore,'Content-Type':'application/json'}}),[200]));
});
test('strict encrypted ticket binds exact same bearer, route, full JOSE header and claims',async()=>{
  const f=fixture(),ticket=await f.makeTicket(),open=f.tickets().openCatalogueCopy;
  assert.deepEqual(await open(sessionKey,token,scope,ticket),envelope);
  assert.equal(await open(sessionKey,'replacement-token',scope,ticket),null);
  assert.equal(await open(sessionKey,token,{...scope,targetYearId:id(99)},ticket),null);
  const now=Math.floor(Date.now()/1000),payload={envelope,binding:createHash('sha256').update(token).digest('hex')};
  const forged=await new EncryptJWT(payload).setProtectedHeader({alg:'dir',enc:'A256GCM',typ:'JWT'}).setIssuer('eduverse-web')
    .setAudience('eduverse-exact-term-catalogue-plan-v1').setIssuedAt(now).setExpirationTime(now+600).encrypt(sessionKey);
  assert.equal(await open(sessionKey,token,scope,forged),null);
});
test('default-off and native unavailable page hidden; options render empty target date inputs, never POST',async()=>{
  const off=fixture({enabled:false});await assert.rejects(off.render,/not found/);assert.equal(off.calls.length,0);
  const denied=fixture({permissions:grants.slice(0,2)});await assert.rejects(denied.render,/not found/);assert.equal(denied.count('GET',optionsPath),0);
  const absent=fixture({options:()=>new Response(null,{status:404})});await assert.rejects(absent.render,/not found/);
  const ready=fixture(),html=await ready.render();assert.match(html,/Enter target dates/);assert.match(html,/Term A/);
  assert.doesNotMatch(html,/value="2030-02-01"/);assert.doesNotMatch(html,/Generate reviewed term plan/);assert.equal(ready.count('POST'),0);
  const full=fixture({options:()=>new Response(null,{status:409})});assert.doesNotMatch(await full.render(),/Enter target dates/);
});
test('review validates explicit dates, confirm once and GET independent receipt; uncertainty never resends',async()=>{
  const f=fixture(),bad=explicit();bad.delete('end-'+id(5));
  assert.deepEqual(await f.actions().reviewTermPlan(scope,bad),{kind:'invalid'});assert.equal(f.count('POST'),0);
  const checked=await f.actions().reviewTermPlan(scope,explicit());
  assert.equal(checked.kind,'reviewed');if(checked.kind!=='reviewed')throw Error('missing review');
  assert.equal(f.count('POST',copy+'/confirm'),0);
  const form=new FormData();form.set('confirmed','yes');
  assert.deepEqual(await f.actions().confirmTermCatalogue(scope,checked.ticket,form),{kind:'recorded',receipt});
  assert.equal(f.count('POST',copy+'/confirm'),1);assert.equal(f.count('GET',receiptPath),1);
  const lost=fixture({confirm:async()=>{throw Error('lost');}});
  const ticket=await lost.makeTicket();
  assert.deepEqual(await lost.actions().confirmTermCatalogue(scope,ticket,form),{kind:'uncertain'});
  assert.deepEqual(await lost.actions().checkTermCatalogueTicket(scope,ticket),{kind:'recorded',receipt});
  assert.equal(lost.count('POST',copy+'/confirm'),1);assert.equal(lost.count('GET',receiptPath),1);
  const manual=new FormData();for(const [key,value] of Object.entries(proof))manual.set(key,value);
  const check=fixture();assert.deepEqual(await check.actions().checkKnownTermCatalogue(scope,manual),{kind:'recorded',receipt});assert.equal(check.count('POST'),0);
});
test('stale native options/permission loss or forged receipt cannot claim saved result',async()=>{
  const form=new FormData();form.set('confirmed','yes');
  const revoked=fixture({memberGrants:n=>n<3?grants:grants.slice(0,2)});
  assert.deepEqual(await revoked.actions().confirmTermCatalogue(scope,await revoked.makeTicket(),form),{kind:'unavailable'});
  assert.equal(revoked.count('POST',copy+'/confirm'),0);
  const stale=fixture({copyReview:()=>Response.json({...review,reviewedTimezone:'Asia/Kolkata'},{headers:noStore})});
  assert.deepEqual(await stale.actions().confirmTermCatalogue(scope,await stale.makeTicket(),form),{kind:'unavailable'});
  assert.equal(stale.count('POST',copy+'/confirm'),0);
  const wrong=fixture({receipt:()=>Response.json({...receipt,recordedTerms:[{...receipt.recordedTerms[0],generatedTermId:id(99)},receipt.recordedTerms[1]]},{headers:noStore})});
  assert.deepEqual(await wrong.actions().confirmTermCatalogue(scope,await wrong.makeTicket(),form),{kind:'uncertain'});
  assert.equal(wrong.count('POST',copy+'/confirm'),1);
});

test('complete exact source term tuples and year windows are required for planning navigation',()=>{
  assert.equal(matchesTermOptionsComparison(options,comparison),true);
  for(const mismatch of [
    {...comparison,schoolId:peer},
    {...comparison,target:{...target,label:'Different target'}},
    {...comparison,terms:comparison.terms.slice(0,1)},
    {...comparison,terms:[{...comparison.terms[0],sourceStartsOn:'2030-01-02'},comparison.terms[1]]},
    {...comparison,terms:[{...comparison.terms[0],status:'MATCHED' as const,targetStartsOn:rows[0].sourceStartsOn,targetEndsOn:rows[0].sourceEndsOn},comparison.terms[1]]},
  ])assert.equal(matchesTermOptionsComparison(options,mismatch),false);
});
test('comparison navigation is default-off, exact options GET only, and respects current same token and grants',async()=>{
  const off=fixture({enabled:false});assert.doesNotMatch(await off.render(true),/Reviewed academic term plan/);assert.equal(off.count('GET',optionsPath),0);
  const ready=fixture();const html=await ready.render(true);
  assert.match(html,/Review explicit next-year term dates/);assert.match(html,/term-plan\?sourceYearId=/);
  assert.equal(ready.count('GET',optionsPath),1);assert.equal(ready.count('POST'),0);
  const denied=fixture({permissions:grants.slice(0,2)});assert.doesNotMatch(await denied.render(true),/Reviewed academic term plan/);assert.equal(denied.count('GET',optionsPath),0);
  for(const status of [409,422]){
    const conflict=fixture({options:()=>Response.json({}, {status})});
    assert.match(await conflict.render(true),/Check exact historical term plan receipt/);assert.equal(conflict.count('POST'),0);
  }
  for(const status of [401,403,404,500]){
    const missing=fixture({options:()=>Response.json({}, {status})});
    assert.doesNotMatch(await missing.render(true),/Reviewed academic term plan/);assert.equal(missing.count('POST'),0);
  }
  const stale=fixture({options:()=>Response.json({...options,terms:options.terms.slice(0,1)},{headers:noStore})});
  assert.doesNotMatch(await stale.render(true),/Reviewed academic term plan/);
  const lost=fixture({memberGrants:call=>call<3?grants:grants.slice(0,2)});
  assert.doesNotMatch(await lost.render(true),/Reviewed academic term plan/);assert.equal(lost.count('POST'),0);
  let current=token;
  const swapped=fixture({actor:()=>current,options:()=>{current='another session';return Response.json(options,{headers:noStore});}});
  await assert.rejects(()=>swapped.render(true),/not found/);assert.equal(swapped.count('POST'),0);
});
