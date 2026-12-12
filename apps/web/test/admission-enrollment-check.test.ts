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
function load<T>(path:string,deps:Record<string,unknown>):T{
  const file=new URL(path,import.meta.url);
  const body=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX}}).outputText;
  const exports={};
  compileFunction(body,['require','exports'])((name:string)=>Object.hasOwn(deps,name)?deps[name]:external(name),exports);
  return exports as T;
}
function fixture({activeSchool=school,activeActor=actor,canRead=true,allowed=true,reply=()=>Response.json(receipt),
  write=()=>{throw new ApiError(503);},requestOrigin=origin}:{
  activeSchool?:string;activeActor?:string;canRead?:boolean;allowed?:boolean;reply?:()=>Response;write?:()=>void;requestOrigin?:string;
}={}){
  const trace:unknown[][]=[];
  const transport={ApiError,async response(path:string,token:string,...args:unknown[]){
    assert.equal(token,activeActor);
    assert.deepEqual(args,[]);
    trace.push(['GET',path]);return reply();
  }};
  const helper=load<typeof import('../lib/admission-enrollment-check.ts')>('../lib/admission-enrollment-check.ts',
    {'server-only':{},'./api':transport,'./admission-contracts':contracts});
  const auth={key:()=>key,appOrigin:()=>origin,sessionToken:async()=>activeActor};
  const action=load<typeof import('../app/workspace/[schoolId]/admissions/actions.ts')>(
    '../app/workspace/[schoolId]/admissions/actions.ts',{
      'next/cache':{revalidatePath:()=>{}},'next/headers':{headers:async()=>new Headers({origin:requestOrigin})},
      'next/navigation':{redirect:()=>{throw denied;}},
      '../../../../lib/api':transport,'../../../../lib/auth':auth,'../../../../lib/contracts':{schoolIdSchema:z.uuid()},
      '../../../../lib/admission-contracts':contracts,'../../../../lib/admission-enrollment-check':helper,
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
    return action.changeAdmissionCase(activeSchool,caseId,operation,{kind:'idle'},form,returnContext);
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
  assert.deepEqual(f.trace,[['PUT',actor,school,caseId,{studentNumber:number,expectedRevision:4}]]);
  const html=await f.render(Object.fromEntries(path.searchParams));
  assert.match(html,/An enrollment is recorded for this case and the submitted student number/);
  assert.match(html,/did not resend enrollment/);
  assert.doesNotMatch(html,new RegExp(student+'|'+number+'|<form'));
  assert.deepEqual(f.trace,[['PUT',actor,school,caseId,{studentNumber:number,expectedRevision:4}],['GET',native]]);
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
    const f=fixture({reply:()=>known?Response.json(receipt):Response.json(receipt,{status:206})});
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
      ['PUT',actor,school,caseId,{studentNumber:number,expectedRevision:4}],['GET',native],['GET',native],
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
    ()=>Response.json({...receipt,studentNumber:'SYNTHETIC.OTHER'}),
    ()=>Response.json({...receipt,caseId:differentCase}),
    ()=>Response.json(receipt,{status:206}),
    ()=>Response.json(receipt,{headers:{'Content-Range':'items 0-0/1'}}),
    ()=>new Response('{',{headers:{'Content-Type':'application/json'}}),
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
