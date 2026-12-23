import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {test} from 'node:test';
import {compileFunction} from 'node:vm';
import {renderToStaticMarkup} from 'react-dom/server';
import {EncryptJWT} from 'jose';
import {createHash} from 'node:crypto';
import ts from 'typescript';
import {z} from 'zod';
import * as contracts from '../lib/admission-contracts.ts';

const id=(n:number)=>'afd248a5-cf00-4df7-a683-'+String(n).padStart(12,'0');
const school=id(1),other=id(2),caseId=id(3),differentCase=id(4),student=id(5);
const origin='https://synthetic.test',key=new Uint8Array(32).fill(6),actor='synthetic-authorized-reader';
const number='SYNTHETIC.018',root='/workspace/'+school+'/admissions',native='/api/v1/schools/'+school+'/admission-cases/'+caseId+'/enrollment';
const receipt={caseId,studentId:student,studentNumber:number,enrolledAt:'2026-11-30T08:00:00Z'};
const denied=new Error('Synthetic denied');
class ApiError extends Error {
  readonly status:number;
  constructor(status:number){super('Synthetic API failure');this.status=status;}
}
const external=createRequire(import.meta.url);
function load<T>(path:string,deps:Record<string,unknown>,transport:unknown=fetch):T{
  const file=new URL(path,import.meta.url);
  const body=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX}}).outputText;
  const exports={};
  compileFunction(body,['require','exports','fetch','process'])((name:string)=>Object.hasOwn(deps,name)?deps[name]:external(name),exports,transport,{env:{EDUVERSE_API_ORIGIN:origin}});
  return exports as T;
}
const marker={'X-Eduverse-Enrollment-Scope':'current-v1','Cache-Control':'no-store'};
const recordedResponse=(value:unknown)=>Response.json(value,{headers:marker});
function fixture({activeSchool=school,activeActor=actor,canRead=true,allowed=true,reply=()=>recordedResponse(receipt),
  write=()=>{throw new ApiError(503);},requestOrigin=origin}:{
  activeSchool?:string;activeActor?:string;canRead?:boolean;allowed?:boolean;reply?:()=>Response;write?:()=>void;requestOrigin?:string;
}={}){
  const trace:unknown[][]=[];
  let updating=false,sent=false;
  const transport={ApiError,memberships:async()=>[{id:activeSchool,permissions:canRead?
    ['admissions.read','students.read','admissions.enroll','students.create']:['admissions.read']}]};
  const auth={key:()=>key,appOrigin:()=>origin,sessionToken:async()=>activeActor};
  const reviewed=load('../lib/reviewed-admission-enrollment.ts',{
    'server-only':{},'./api':transport,'./auth':auth,'./admissions':{loadCase:async()=>({
      id:caseId,pipelineId:id(7),reference:'SYNTHETIC-CASE',applicantName:'Synthetic applicant',
      stageKey:'admitted',stageLabel:'Admitted',outcome:'ADMITTED',revision:4,
    })},'./admission-contracts':contracts,
  },async(url:URL,request:RequestInit)=>{
    assert.equal(url.pathname,'/api/v1/schools/'+activeSchool+'/admission-cases/'+caseId+'/enrollment');
    assert.equal(new Headers(request.headers).get('authorization'),'Bearer '+activeActor);
    assert.equal(new Headers(request.headers).get('accept'),'application/json, application/problem+json');
    if(request.method==='PUT'){
      trace.push(['PUT',activeActor,activeSchool,caseId,JSON.parse(String(request.body))]);
      sent=true;write();return recordedResponse(receipt);
    }
    assert.equal(request.method,'GET');
    if(updating&&!sent){
      trace.push(['GET',native]);
      return Response.json({type:'about:blank',title:'Not Found',status:404,instance:url.pathname},
        {status:404,headers:{...marker,'Content-Type':'application/problem+json'}});
    }
    trace.push(['GET',native]);return reply();
  });
  const helper=load<typeof import('../lib/admission-enrollment-check.ts')>('../lib/admission-enrollment-check.ts',
    {'server-only':{},'./api':transport,'./reviewed-admission-enrollment':reviewed,'./admission-contracts':contracts});
  const action=load<typeof import('../app/workspace/[schoolId]/admissions/actions.ts')>(
    '../app/workspace/[schoolId]/admissions/actions.ts',{
      'next/cache':{revalidatePath:()=>{}},'next/headers':{headers:async()=>new Headers({origin:requestOrigin})},
      'next/navigation':{redirect:()=>{throw denied;}},
      '../../../../lib/api':transport,'../../../../lib/auth':auth,'../../../../lib/contracts':{schoolIdSchema:z.uuid()},
      '../../../../lib/admission-contracts':contracts,'../../../../lib/admission-enrollment-check':helper,
      '../../../../lib/reviewed-admission-enrollment':reviewed,
      '../../../../lib/admissions':{
        async enrollCase(token:string,sc:string,id:string,value:unknown){trace.push(['PUT',token,sc,id,value]);write();},
        async moveCase(){throw new ApiError(503);},
      },
    });
  const page=load<typeof import('../app/workspace/[schoolId]/admissions/[caseId]/enrollment-check/page')>(
    '../app/workspace/[schoolId]/admissions/[caseId]/enrollment-check/page.tsx',{
      'next/navigation':{notFound(){throw denied;}},
      '../../../../../../lib/auth':auth,'../../../../../../lib/contracts':{schoolIdSchema:z.uuid()},
      '../../../../../../lib/admission-enrollment-check':helper,
      '../../../homework/frame':{HomeworkFrame:({children}:{children:unknown})=>children},
      '../../../my-report-cards/print-controls':{RevalidatePrivatePage:()=>null},
      '../../access':{async schoolForAdmissions(requested:string){
        if(!allowed||requested!==activeSchool)throw denied;
        return {school:{id:activeSchool,displayName:'Fictional school',permissions:canRead?['admissions.read','students.read']:['admissions.read']},
          token:activeActor,url:'/workspace/'+activeSchool+'/admissions'};
      },onAdmissionError(error:unknown):never{throw error;}},
    }).default;
  return {trace,helper,async update(operation:'enroll'|'move'='enroll',returnContext?:unknown){
    const form=new FormData();form.set('revision','4');form.set('studentNumber',number);form.set('targetStage','review');
    updating=true;
    try{return await action.changeAdmissionCase(activeSchool,caseId,operation,{kind:'idle'},form,returnContext);}
    finally{updating=false;}
  },async render(searchParams:Record<string,string|string[]|undefined>,requested=caseId){
    return renderToStaticMarkup(await page({params:Promise.resolve({schoolId:activeSchool,caseId:requested}),
      searchParams:Promise.resolve(searchParams)}));
  }};
}
test('unconfirmed native write offers a private manual exact GET, independently verifying only a recorded enrollment',async()=>{
  const f=fixture();
  const state=await f.update();
  assert.equal(state.kind,'unconfirmed');
  assert.ok(state.enrollmentCheck);
  const path=new URL(state.enrollmentCheck,origin);
  assert.equal(path.pathname,root+'/'+caseId+'/enrollment-check');
  assert.deepEqual([...path.searchParams.keys()],['selection']);
  assert.ok(!state.enrollmentCheck.includes(number));
  assert.deepEqual(f.trace,[['GET',native],['PUT',actor,school,caseId,{studentNumber:number,expectedRevision:4}]]);
  const html=await f.render(Object.fromEntries(path.searchParams));
  assert.match(html,/An enrollment is recorded for this case and the submitted student number/);
  assert.match(html,/did not resend enrollment/);
  assert.doesNotMatch(html,new RegExp(student+'|'+number+'|<form'));
  assert.deepEqual(f.trace,[['GET',native],['PUT',actor,school,caseId,{studentNumber:number,expectedRevision:4}],['GET',native]]);
});
test('manual enrollment readback retains only the original validated case navigation and does not replay',async()=>{
  const caseListAfter=id(8),context={caseListAfter,revisionAfter:0};
  const base=root+'/'+caseId;
  for(const [source,tail] of [
    [context,{caseListAfter,revisionAfter:'0'}],
    [{caseListAfter:['https://elsewhere.test'],revisionAfter:-1},{}],
    [{...context,url:'https://elsewhere.test',caseId:differentCase},{}],
  ] as const){
    let known=false;
    const f=fixture({reply:()=>known?recordedResponse(receipt):Response.json(receipt,{status:206,headers:marker})});
    const state=await f.update('enroll',source);
    assert.equal(state.kind,'unconfirmed');
    assert.ok(state.enrollmentCheck);
    const path=new URL(state.enrollmentCheck,origin);
    assert.deepEqual([...path.searchParams.keys()],['selection']);
    assert.ok(!state.enrollmentCheck.includes(caseListAfter));
    const query=Object.fromEntries(path.searchParams);
    for(const recovered of [false,true]){
      known=recovered;
      const html=await f.render(query);
      assert.match(html,recovered?/An enrollment is recorded/:/No matching enrollment could be verified/);
      const back=html.match(/href="([^"]+)">Back to this admission case/)?.[1];
      assert.ok(back);
      const returnTo=new URL(back.replaceAll('&amp;','&'),origin);
      assert.equal(returnTo.pathname,base);
      assert.equal(returnTo.origin,origin);
      assert.deepEqual(Object.fromEntries(returnTo.searchParams),tail);
      assert.doesNotMatch(html,/elsewhere.test|SYNTHETIC.018|<form/);
      if(!recovered)assert.ok(html.includes(state.enrollmentCheck));
    }
    assert.deepEqual(f.trace,[
      ['GET',native],['PUT',actor,school,caseId,{studentNumber:number,expectedRevision:4}],['GET',native],['GET',native],
    ]);
  }
});

test('moves, definite API declines, wrong-origin and success never receive an unconfirmed enrollment proof',async()=>{
  for(const status of [400,401,403,404,409,422,429]){
    const f=fixture({write:()=>{throw new ApiError(status);}});
    assert.equal((await f.update()).enrollmentCheck,undefined);
  }
  const m=fixture();assert.equal((await m.update('move')).enrollmentCheck,undefined);
  const good=fixture({write:()=>{}});assert.equal((await good.update()).enrollmentCheck,undefined);
  const disallowed=fixture({requestOrigin:'https://other.synthetic.test'});
  assert.equal((await disallowed.update()).kind,'error');
  assert.deepEqual(disallowed.trace,[]);
});
test('altered, expired, foreign-case, foreign-school and other-session enrollment links issue no native read',async()=>{
  const base=fixture();
  const selection=await base.helper.sealEnrollmentCheck(key,actor,school,caseId,number);
  const hash=(value:string)=>createHash('sha256').update(value).digest('hex');
  const earlier=Math.floor(Date.now()/1000)-301;
  const expired=await new EncryptJWT({school,caseId,viewer:hash(actor),numberDigest:hash(number)})
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer('eduverse-web')
    .setAudience('eduverse-admission-enrollment-check-v1').setIssuedAt(earlier).setExpirationTime(earlier+300).encrypt(key);
  const wrongPurpose=await new EncryptJWT({school,caseId,viewer:hash(actor),numberDigest:hash(number)})
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer('eduverse-web').setAudience('session')
    .setIssuedAt().setExpirationTime('5m').encrypt(key);
  for(const [f,value,route] of [
    [fixture({activeSchool:other}),selection,caseId],[fixture({activeActor:'other-session'}),selection,caseId],
    [fixture({canRead:false}),selection,caseId],[fixture({allowed:false}),selection,caseId],
    [base,selection,differentCase],[base,(selection[0]==='A'?'B':'A')+selection.slice(1),caseId],
    [base,expired,caseId],[base,wrongPurpose,caseId],
  ] as const){
    await assert.rejects(f.render({selection:value},route),(error:unknown)=>error===denied);
    assert.deepEqual(f.trace,[]);
  }
});
test('missing, mismatched, partial, malformed and unavailable results expose no unrelated enrollment and never resend',async()=>{
  for(const reply of [
    ()=>{throw new ApiError(404);},
    ()=>{throw new ApiError(503);},
    ()=>recordedResponse({...receipt,studentNumber:'SYNTHETIC.OTHER'}),
    ()=>recordedResponse({...receipt,caseId:differentCase}),
    ()=>Response.json(receipt,{status:206,headers:marker}),
    ()=>Response.json(receipt,{headers:{...marker,'Content-Range':'items 0-0/1'}}),
    ()=>new Response('{',{headers:{...marker,'Content-Type':'application/json'}}),
  ]){
    const f=fixture({reply});
    const selection=await f.helper.sealEnrollmentCheck(key,actor,school,caseId,number);
    const html=await f.render({selection});
    assert.match(html,/No matching enrollment could be verified/);
    assert.match(html,/Check this same enrollment again/);
    assert.doesNotMatch(html,/An enrollment is recorded|SYNTHETIC.OTHER|<form/);
    assert.deepEqual(f.trace,[['GET',native]]);
  }
  for(const status of [401,403,429]){
    const f=fixture({reply:()=>{throw new ApiError(status);}});
    const selection=await f.helper.sealEnrollmentCheck(key,actor,school,caseId,number);
    await assert.rejects(f.render({selection}),ApiError);
    assert.deepEqual(f.trace,[['GET',native]]);
  }
});

test('current marked exact absence is required before dispatch, and lost current proof cannot confirm',async()=>{
  const absent=(headers:Record<string,string>={...marker,'Content-Type':'application/problem+json'},instance=native)=>
    Response.json({type:'about:blank',title:'Not Found',status:404,instance},{status:404,headers});
  const basis={id:caseId,pipelineId:id(7),reference:'SYNTHETIC-CASE',applicantName:'Synthetic applicant',
    stageKey:'admitted',stageLabel:'Admitted',outcome:'ADMITTED',revision:4};
  const required=['admissions.read','students.read','admissions.enroll','students.create'];
  function lane(options:{first?:()=>Response;receipt?:()=>Response;last?:()=>Response;rotateAt?:'absence'|'write';
    stale?:boolean;duplicate?:boolean;duplicateOther?:'exact'|'alias';inputNumber?:string;revokeAfter?:boolean}={}){
    let currentActor=actor,dispatched=false,confirmed=0,reads=0;
    const trace:string[]=[];
    const helper=load<typeof import('../lib/reviewed-admission-enrollment.ts')>('../lib/reviewed-admission-enrollment.ts',{
      'server-only':{},'./api':{ApiError,memberships:async(token:string,mode:unknown)=>{
        assert.equal(token,actor);assert.deepEqual(mode,{requireCompleteResponse:true});
        const row={id:school,permissions:dispatched&&options.revokeAfter?['admissions.read']:required};
        return options.duplicate?[row,row]:options.duplicateOther?[row,{id:other,permissions:[]},{id:options.duplicateOther==='alias'?other.toUpperCase():other,permissions:[]}]:[row];
      }},'./auth':{sessionToken:async()=>currentActor},'./admissions':{loadCase:async()=>
        options.stale?{...basis,revision:5}:basis},'./admission-contracts':contracts,
    },async(url:URL,request:RequestInit)=>{
      assert.equal(url.pathname,native);assert.equal(request.cache,'no-store');assert.equal(request.redirect,'error');
      assert.equal(new Headers(request.headers).get('authorization'),'Bearer '+actor);
      assert.equal(new Headers(request.headers).get('accept'),'application/json, application/problem+json');
      trace.push(String(request.method));
      if(request.method==='PUT'){
        assert.deepEqual(JSON.parse(String(request.body)),{studentNumber:number,expectedRevision:4});
        dispatched=true;if(options.rotateAt==='write')currentActor='rotated';
        return options.receipt?.()??recordedResponse(receipt);
      }
      if(reads++===0){if(options.rotateAt==='absence')currentActor='rotated';return options.first?.()??absent();}
      return options.last?.()??recordedResponse(receipt);
    });
    return {helper,trace,confirmed:()=>confirmed,run:()=>helper.enrollReviewedCase(actor,school,caseId,
      {studentNumber:options.inputNumber??number,expectedRevision:4},()=>{confirmed++;})};
  }
  for(const options of [
    {first:()=>absent({'Content-Type':'application/problem+json','Cache-Control':'no-store'})},
    {first:()=>absent({...marker,'Content-Type':'application/problem+json'},native+'/other')},
    {first:()=>absent({...marker,'Content-Type':'application/problem+json','X-Eduverse-Enrollment-Scope':'current-v1, current-v1'})},
    {first:()=>Response.json(receipt,{status:404,headers:marker})},
    {first:()=>absent({...marker,'Cache-Control':'public','Content-Type':'application/problem+json'})},
    {first:()=>new Response('{"type":"about:blank","title":"Not Found","status":404,"status":404,"instance":'+JSON.stringify(native)+'}',
      {status:404,headers:{...marker,'Content-Type':'application/problem+json'}})},
    {first:()=>Response.json(receipt)}, {duplicate:true},{duplicateOther:'exact' as const},{duplicateOther:'alias' as const},{stale:true},{rotateAt:'absence' as const},
    {inputNumber:number+'\n'},{inputNumber:number+'\r\n'},
    {first:()=>recordedResponse({...receipt,studentNumber:number+'\n'})},
  ]){
    const f=lane(options);await assert.rejects(f.run());assert.equal(f.confirmed(),0);assert.ok(!f.trace.includes('PUT'));
  }
  for(const options of [
    {receipt:()=>Response.json(receipt)}, {last:()=>recordedResponse({...receipt,studentId:id(19)})},
    {receipt:()=>recordedResponse({...receipt,studentNumber:number+'\n'})},
    {last:()=>recordedResponse({...receipt,studentNumber:number+'\n'})},
    {last:()=>recordedResponse({...receipt,enrolledAt:'2026-12-01T00:00:00Z'})},
    {rotateAt:'write' as const},{revokeAfter:true},{last:()=>{throw new ApiError(503);}},
    {receipt:()=>new Response(JSON.stringify(receipt),{headers:{...marker,'Content-Type':'application/json','Content-Length':'4097'}})},
  ]){
    const f=lane(options);await assert.rejects(f.run(),f.helper.EnrollmentUnconfirmed);
    assert.equal(f.confirmed(),1);assert.equal(f.trace.filter(x=>x==='PUT').length,1);
  }
  const good=lane();assert.deepEqual(await good.run(),receipt);assert.deepEqual(good.trace,['GET','PUT','GET']);
  const historical=lane({first:()=>recordedResponse(receipt)});
  assert.deepEqual(await historical.run(),receipt);assert.deepEqual(historical.trace,['GET']);assert.equal(historical.confirmed(),0);
});
