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
import {staffIntakeScope,staffIntakeInput,staffIntakeNonce,staffIntakeReceipt,staffIntakeReview,staffIntakeEnvelope,
  canReviewStaffIntake,matchesStaffIntakeAvailability,matchesStaffIntakeReview,runStaffIntake}
  from '../lib/reviewed-staff-intake-contracts.ts';

const id=(n:number)=>'ac142000-0000-4000-8000-'+String(n).padStart(12,'0');
const school=id(1),foreign=id(2),pipelineId=id(3),otherPipeline=id(4),operationId=id(5),actor='synthetic-intake-subject';
// Independent native Java DataOutputStream-compatible vector.
const rawId=createHash('sha256').update(Buffer.concat(['eduverse-reviewed-staff-intake-v1:destination',actor,school,pipelineId,operationId]
  .flatMap(value=>{const buffer=Buffer.from(value,'utf8'),count=Buffer.alloc(4);count.writeUInt32BE(buffer.length);return [count,buffer];}))).digest().subarray(0,16);
rawId[6]=(rawId[6]&15)|128;rawId[8]=(rawId[8]&63)|128;
const vector=rawId.toString('hex'),caseId=[vector.slice(0,8),vector.slice(8,12),vector.slice(12,16),vector.slice(16,20),vector.slice(20)].join('-');
const scope=staffIntakeScope.parse({school,pipelineId,pipelineLabel:'Synthetic admissions',entryStage:'entry',entryStageLabel:'Entry'});
const available={schoolId:school,pipelineId,entryStage:'entry',entryStageLabel:'Entry'};
const input={reference:'SYN-REVIEW-1',applicantName:'Synthetic Applicant \uD83D\uDE80'};
const review=staffIntakeReview.parse({...available,pipelineLabel:scope.pipelineLabel,...input,operationId,expectedFingerprint:'a'.repeat(64)});
const receipt=staffIntakeReceipt.parse({schoolId:school,pipelineId,caseId,recordedEntryStage:'entry',recordedRevision:0,operationId});
const envelope=staffIntakeEnvelope.parse({scope,review});
const grants=['admissions.read','admissions.intake'], token=[Buffer.from('{"alg":"RS256"}').toString('base64url'),Buffer.from(JSON.stringify({sub:actor})).toString('base64url'),'synthetic-signature'].join('.'),origin='https://eduverse.test',
  key=randomBytes(32),noStore={'Cache-Control':'no-store'};
const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const route='app/workspace/[schoolId]/admissions/',base='/api/v1/schools/'+school,
  native=base+'/admission-pipelines/'+pipelineId+'/staff-intake';
type Options={permissions?:string[];memberGrants?:(call:number)=>string[];capability?:()=>Response;review?:()=>Response;
  confirm?:()=>Response|Promise<Response>;receipt?:()=>Response;actor?:()=>string|null;origin?:string};

function fixture(opts:Options={}){
  const modules=new Map<string,Record<string,unknown>>(),calls:{path:string;method:string}[]=[];
  let members=0;
  const fetcher:typeof fetch=async(inputUrl,init)=>{
    assert.ok(inputUrl instanceof URL);assert.equal(inputUrl.origin,'http://127.0.0.1:8080');
    assert.equal(init?.cache,'no-store');assert.equal(init?.redirect,'error');
    assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+token);
    const path=inputUrl.pathname+inputUrl.search,method=init?.method??'GET';calls.push({path,method});
    assert.doesNotMatch(path,/SYN-REVIEW-1|Synthetic%20Applicant/);
    if(path==='/api/v1/me/schools'){
      members++;
      return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',
        permissions:opts.memberGrants?.(members)??opts.permissions??grants}]);
    }
    if(path===base+'/admission-pipelines')return Response.json([{id:pipelineId,label:scope.pipelineLabel,createdAt:'2030-01-01T00:00:00Z'}]);
    if(path===base+'/admission-cases?limit=25')return Response.json([]);
    if(path===native+'/availability'){assert.equal(method,'GET');assert.equal(init?.body,undefined);return opts.capability?.()??Response.json(available,{headers:noStore});}
    if(path===native+'/review'){
      assert.equal(method,'POST');assert.deepEqual(JSON.parse(String(init?.body)),input);
      return opts.review?.()??Response.json(review,{headers:noStore});
    }
    if(path===native+'/confirm'){
      assert.equal(method,'POST');assert.deepEqual(JSON.parse(String(init?.body)),{...input,expectedFingerprint:review.expectedFingerprint,operationId});
      return opts.confirm?.()??Response.json(receipt,{status:201,headers:noStore});
    }
    if(path===native+'/receipts/'+operationId){assert.equal(method,'GET');assert.equal(init?.body,undefined);return opts.receipt?.()??Response.json(receipt,{headers:noStore});}
    throw Error('Unexpected upstream path '+path);
  };
  function load(file:string):Record<string,unknown>{
    if(file.endsWith('/lib/auth.ts'))return {sessionToken:async()=>opts.actor?opts.actor():token,key:()=>key,appOrigin:()=>origin};
    const cached=modules.get(file);if(cached)return cached;
    const result=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,compilerOptions:{
      module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(result.diagnostics,[]);
    const mod={exports:{}};modules.set(file,mod.exports);
    compileFunction(result.outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/headers')return {headers:async()=>new Headers({origin:opts.origin??origin})};
      if(name==='next/navigation')return {notFound:()=>{throw Error('not found');},redirect:()=>{throw Error('redirect');}};
      if(name==='next/link')return ({children,...props}:{children?:ReactNode;href:string})=>createElement('a',props,children);
      if(!name.startsWith('.'))return external(name);
      const local=resolve(dirname(file),name);
      if(local===resolve(web,route+'forms'))return {AdmissionIntakeForm:()=>createElement('p',null,'Legacy intake form')};
      for(const path of [local,local+'.ts',local+'.tsx'])if(existsSync(path)&&(path.endsWith('.ts')||path.endsWith('.tsx')))return load(path);
      throw Error('Unexpected module '+name);
    },mod,mod.exports,fetcher,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return mod.exports;
  }
  const api=()=>load(resolve(web,'lib/reviewed-staff-intake-api.ts')) as typeof import('../lib/reviewed-staff-intake-api');
  const tickets=()=>load(resolve(web,'lib/reviewed-staff-intake-ticket.ts')) as typeof import('../lib/reviewed-staff-intake-ticket');
  const actions=()=>load(resolve(web,route+'reviewed-intake-actions.ts')) as typeof import('../app/workspace/[schoolId]/admissions/reviewed-intake-actions');
  const count=(path:string,method?:string)=>calls.filter(c=>c.path===path&&(!method||c.method===method)).length;
  async function render(selected?:string|string[]){
    const page=load(resolve(web,route+'page.tsx')).default as (p:{params:Promise<{schoolId:string}>;searchParams:Promise<{reviewedPipeline?:string|string[]}>})=>Promise<ReactNode>;
    return renderToStaticMarkup(await page({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve({reviewedPipeline:selected})}));
  }
  return {api,tickets,actions,count,render,calls,makeTicket:()=>tickets().sealStaffIntakeReview(key,token,envelope)};
}
const reviewForm=()=>{const f=new FormData();f.set('reference',input.reference);f.set('applicantName',' '+input.applicantName+' ');return f;};
const confirmation=()=>{const f=new FormData();f.set('confirmed','yes');return f;};
const recovery=()=>{const f=new FormData();f.set('operationId',operationId);return f;};

test('exact scope, normalized private input, random v4 nonce and minimal receipt fail closed',()=>{
  assert.ok(canReviewStaffIntake(grants));assert.equal(canReviewStaffIntake(['admissions.read']),false);
  assert.deepEqual(staffIntakeInput.parse({...input,applicantName:' '+input.applicantName+' '}),input);
  assert.equal(staffIntakeInput.safeParse({...input,applicantName:'x\uD800'}).success,false);
  assert.equal(staffIntakeInput.safeParse({...input,applicantName:'bad\nname'}).success,false);
  assert.equal(staffIntakeNonce.safeParse('ac142000-0000-8000-8000-000000000005').success,false);
  assert.ok(matchesStaffIntakeAvailability(scope,available));assert.ok(matchesStaffIntakeReview(scope,review,input));
  assert.equal(matchesStaffIntakeReview(scope,{...review,schoolId:foreign},input),false);
  assert.equal(matchesStaffIntakeReview(scope,{...review,applicantName:'Other'},input),false);
  assert.equal(staffIntakeReceipt.safeParse({...receipt,expectedFingerprint:'a'.repeat(64)}).success,false);
  assert.equal(staffIntakeReceipt.safeParse({...receipt,applicantName:input.applicantName}).success,false);
  assert.equal(staffIntakeReceipt.safeParse({...receipt,recordedRevision:1}).success,false);
});
test('strict private native response blocks duplicate keys, caches, wrong scope and oversized body',async()=>{
  const f=fixture(),api=f.api();
  assert.deepEqual(await api.readStaffIntakeAvailability(token,school,pipelineId),available);
  assert.equal(api.expectedStaffIntakeCaseId(token,scope,operationId),caseId);
  assert.match(caseId,/^[a-f0-9]{8}-[a-f0-9]{4}-8[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/);
  assert.deepEqual(await api.staffIntakePrivateJson(new Response(JSON.stringify(available),{headers:{...noStore,'Content-Type':'application/json','Content-Encoding':'gzip','Content-Length':'12'}}),[200]),available);
  for(const reply of [Response.json(available),Response.json(available,{status:206,headers:noStore}),
    Response.json(available,{headers:{...noStore,Age:'1'}}),Response.json(available,{headers:{...noStore,'Content-Encoding':'unknown'}}),
    Response.json(available,{headers:{...noStore,'Content-Length':'12'}}),
    new Response(JSON.stringify(available).replace('"schoolId":','"schoolId":"'+foreign+'","schoolId":'),{headers:{...noStore,'Content-Type':'application/json'}}),
    new Response(JSON.stringify(available).padEnd(8193),{headers:{...noStore,'Content-Type':'application/json'}})]){
    await assert.rejects(()=>api.staffIntakePrivateJson(reply,[200]));
  }
  await assert.rejects(()=>fixture({capability:()=>Response.json({...available,pipelineId:otherPipeline},{headers:noStore})}).api().readStaffIntakeAvailability(token,school,pipelineId));
});
test('encrypted ticket binds actor, school, exact pipeline and entry without plaintext private fields',async()=>{
  const f=fixture(),ticket=await f.makeTicket(),open=f.tickets().openStaffIntakeReview;
  assert.doesNotMatch(ticket,/SYN-REVIEW-1|Synthetic Applicant/);
  assert.deepEqual(await open(key,token,scope,ticket),envelope);
  assert.equal(await open(key,'other-bearer',scope,ticket),null);
  assert.equal(await open(key,token,{...scope,pipelineId:otherPipeline},ticket),null);
  assert.equal(await open(key,token,{...scope,entryStage:'other'},ticket),null);
  assert.equal(await open(key,token,scope,(ticket[0]==='a'?'b':'a')+ticket.slice(1)),null);
  const now=Math.floor(Date.now()/1000),bound=createHash('sha256').update(token).digest('hex');
  const baseClaims={envelope,binding:bound,iss:'eduverse-web',aud:'eduverse-reviewed-staff-intake-v1',iat:now,exp:now+300};
  for(const invalid of [{...baseClaims,unknown:'x'},{...baseClaims,aud:[baseClaims.aud]},{...baseClaims,exp:now+301},
    {...baseClaims,iat:now-0.5},{...baseClaims,iat:now-5,exp:now-6}]){
    const encoded=await new EncryptJWT(invalid).setProtectedHeader({alg:'dir',enc:'A256GCM'}).encrypt(key);
    assert.equal(await open(key,token,scope,encoded),null);
  }
  const extraHeader=await new EncryptJWT(baseClaims).setProtectedHeader({alg:'dir',enc:'A256GCM',kid:'unexpected'}).encrypt(key);
  assert.equal(await open(key,token,scope,extraHeader),null);
});
test('existing admissions page checks one known pipeline and reveals private input only after exact capability',async()=>{
  const ordinary=fixture(),html=await ordinary.render();
  assert.match(html,/Legacy intake form/);assert.doesNotMatch(html,/Reviewed staff admission intake/);
  assert.equal(ordinary.count(native+'/availability'),0);
  const off=fixture({capability:()=>new Response(null,{status:404})}),offHtml=await off.render(pipelineId);
  assert.doesNotMatch(offHtml,/Legacy intake form|Reviewed staff admission intake/);assert.match(offHtml,/Return explicitly to ordinary admissions/);
  const denied=fixture({permissions:['admissions.read']});
  assert.doesNotMatch(await denied.render(pipelineId),/Reviewed staff admission intake/);assert.equal(denied.count(native+'/availability'),0);
  const forged=fixture();assert.doesNotMatch(await forged.render(otherPipeline),/Reviewed staff admission intake|Legacy intake form/);
  assert.equal(forged.count(native+'/availability'),0);
  const invalid=fixture({capability:()=>Response.json({...available,schoolId:foreign},{headers:noStore})});
  assert.doesNotMatch(await invalid.render(pipelineId),/Reviewed staff admission intake/);
  const lost=fixture({memberGrants:n=>n===1?grants:['admissions.read']});
  assert.doesNotMatch(await lost.render(pipelineId),/Reviewed staff admission intake/);
  const ready=fixture(),readyHtml=await ready.render(pipelineId);
  assert.match(readyHtml,/Reviewed staff admission intake/);assert.doesNotMatch(readyHtml,/Legacy intake form/);
  assert.equal(ready.count(native+'/review'),0);assert.equal(ready.count(native+'/confirm'),0);
});
test('explicit review and confirm use one native review nonce, no PII in recovery and independent GET before positive',async()=>{
  const f=fixture(),proof=await f.actions().reviewStaffIntake(scope,reviewForm());
  assert.equal(proof.kind,'reviewed');if(proof.kind!=='reviewed')throw Error('expected reviewed');
  assert.equal(proof.reference,input.reference);assert.equal(proof.applicantName,input.applicantName);
  assert.equal(proof.operationId,operationId);assert.equal('expectedFingerprint' in proof,false);
  assert.deepEqual(await f.actions().confirmStaffIntake(scope,proof.ticket,confirmation()),{kind:'recorded',receipt});
  assert.equal(f.count(native+'/review','POST'),1);assert.equal(f.count(native+'/confirm','POST'),1);
  assert.equal(f.count(native+'/receipts/'+operationId,'GET'),1);
  const manual=fixture();assert.deepEqual(await manual.actions().checkStaffIntakeReceipt(scope,recovery()),{kind:'recorded',receipt});
  assert.equal(manual.count(native+'/confirm'),0);assert.equal(manual.count(native+'/review'),0);
});
test('stale entry, lost grant, origin and foreign bearer/scope stop mutation; failed receipt never repeats it',async()=>{
  const stale=fixture({capability:()=>Response.json({...available,entryStage:'other'},{headers:noStore})});
  assert.deepEqual(await stale.actions().confirmStaffIntake(scope,await stale.makeTicket(),confirmation()),{kind:'unavailable'});
  assert.equal(stale.count(native+'/confirm'),0);
  let tokenReads=0;
  const switched=fixture({actor:()=>++tokenReads===3?'different-token':token});
  assert.deepEqual(await switched.actions().confirmStaffIntake(scope,await switched.makeTicket(),confirmation()),{kind:'unavailable'});
  assert.equal(switched.count(native+'/confirm'),0);
  const denied=fixture({memberGrants:n=>n<3?grants:['admissions.read']});
  assert.deepEqual(await denied.actions().confirmStaffIntake(scope,await denied.makeTicket(),confirmation()),{kind:'unavailable'});
  assert.equal(denied.count(native+'/confirm'),0);
  const foreignOrigin=fixture({origin:'https://foreign.invalid'});
  assert.deepEqual(await foreignOrigin.actions().reviewStaffIntake(scope,reviewForm()),{kind:'invalid'});
  assert.equal(foreignOrigin.count(native+'/review'),0);
  const wrong=fixture();assert.deepEqual(await wrong.actions().confirmStaffIntake({...scope,pipelineId:otherPipeline},await wrong.makeTicket(),confirmation()),{kind:'unavailable'});
  assert.equal(wrong.count(native+'/confirm'),0);
  const lost=fixture({confirm:async()=>{throw Error('lost response');}});
  assert.deepEqual(await lost.actions().confirmStaffIntake(scope,await lost.makeTicket(),confirmation()),{kind:'uncertain'});
  assert.deepEqual(await lost.actions().checkStaffIntakeReceipt(scope,recovery()),{kind:'recorded',receipt});
  assert.equal(lost.count(native+'/confirm'),1);
  const wrongReceipt=fixture({receipt:()=>Response.json({...receipt,caseId:id(99)},{headers:noStore})});
  assert.deepEqual(await wrongReceipt.actions().confirmStaffIntake(scope,await wrongReceipt.makeTicket(),confirmation()),{kind:'uncertain'});
  assert.equal(wrongReceipt.count(native+'/confirm'),1);
  const wrongPost=fixture({confirm:()=>Response.json({...receipt,caseId:id(99)},{headers:noStore,status:201})});
  assert.deepEqual(await wrongPost.actions().confirmStaffIntake(scope,await wrongPost.makeTicket(),confirmation()),{kind:'uncertain'});
  assert.equal(wrongPost.count(native+'/receipts/'+operationId),0);
  const wrongManual=fixture({receipt:()=>Response.json({...receipt,caseId:id(99)},{headers:noStore})});
  assert.deepEqual(await wrongManual.actions().checkStaffIntakeReceipt(scope,recovery()),{kind:'uncertain'});
  assert.equal(wrongManual.count(native+'/confirm'),0);
  const missing=fixture({receipt:()=>new Response(null,{status:404})});
  assert.deepEqual(await missing.actions().checkStaffIntakeReceipt(scope,recovery()),{kind:'uncertain'});
  assert.equal(missing.count(native+'/confirm'),0);
});
test('orchestrator uses one send and requires independent exact receipt and current capability after response',async()=>{
  let sends=0,reads=0,checks=0;
  const result=await runStaffIntake(envelope,async()=>true,async()=>available,async()=>{sends++;return receipt;},
    async()=>{reads++;return receipt;});
  assert.deepEqual(result,{kind:'recorded',receipt});assert.deepEqual({sends,reads},{sends:1,reads:1});
  const denied=await runStaffIntake(envelope,async()=>++checks<3,async()=>available,async()=>{sends++;return receipt;},async()=>receipt);
  assert.deepEqual(denied,{kind:'uncertain'});assert.equal(sends,2);
});
