import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {ACADEMIC_ROLLOVER_GRANTS} from '../lib/academic-rollover-contracts.ts';
import {individualRolloverPath,learnerReviewChoice,reviewedLearnerProof} from '../lib/academic-rollover-learner-review-contracts.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'96e0be19-f7e2-4bf8-bbb3-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-school',displayName:'Synthetic school'},learner=id(90);
const choice={sourceYearId:id(2),sourceClassId:id(3),targetYearId:id(4),targetClassId:id(5)};
const scope={school:school.id,...choice};
const schoolApi='/api/v1/schools/'+school.id,member='/api/v1/me/schools';
const capability=schoolApi+'/academic-rollover/capabilities';
const base=schoolApi+'/academic-years/'+choice.sourceYearId+'/classes/'+choice.sourceClassId;
const exact=base+'/rollover-review/students/'+learner,cohort=base+'/rollover-preview';
const targetQuery={targetYearId:choice.targetYearId,targetClassId:choice.targetClassId};
const origin='https://eduverse.invalid',apiOrigin='https://backend.invalid';
const secret=new Uint8Array(32).fill(3),apply=exact+'/apply',history=cohort+'/students/'+learner;
const actionGrant='academic_rollover.apply';
const receipt={schoolId:school.id,studentId:learner,...choice,promotedAt:'2030-01-02T09:45:03.123456Z'};
const route='app/workspace/[schoolId]/academic-rollover-preview/';
const denied=new Error('Synthetic unavailable');
const proof={fingerprint:'a'.repeat(64),schoolDay:'2030-01-02',schoolTimezone:'Asia/Kolkata',
  reason:'READY_NEW_PLACEMENT',applyAvailable:false};
type Query=Record<string,string|string[]|undefined>;
type Wire=(body:unknown,status:number)=>Response;
const confirmation=(value='yes')=>{const data=new FormData();data.append('confirmed',value);return data;};
const form=(ref=learner,confirm='yes')=>{const data=new FormData();data.append('learner',ref);data.append('confirmed',confirm);return data;};
const summary={
  source:{yearId:choice.sourceYearId,classId:choice.sourceClassId,yearLabel:'Synthetic source year',classLabel:'Synthetic source class',section:'A',
    startsOn:'2030-01-01',endsOn:'2030-12-31'},
  target:{yearId:choice.targetYearId,classId:choice.targetClassId,yearLabel:'Synthetic target year',classLabel:'Synthetic target class',section:'A',
    startsOn:'2031-01-01',endsOn:'2031-12-31'},
  schoolToday:'2030-01-02',policy:'manual-next-year-v1',targetIsNextYear:true,snapshot:'b'.repeat(64),
  counts:{total:1,readyNewPlacement:1,readyExistingTargetPlacement:0,alreadyPromoted:0,otherPromotion:0,targetClassConflict:0,targetNotNextYear:0},
};

function fixture(){
  const calls:{path:string;query:Record<string,string>}[]=[],writes:unknown[]=[],cache=new Map<string,Record<string,unknown>>();
  const redirects:string[]=[],guardFailures:unknown[]=[];
  let exactReads=0;
  const state={permissions:[...ACADEMIC_ROLLOVER_GRANTS],finalPermissions:null as string[]|null,
    token:'synthetic-session',finalToken:null as string|null,signedIn:true,origin,proof:proof as unknown,
    capabilityStatus:200,finalCapabilityStatus:200,memberPartial:false,exactStatus:200,cohortStatus:200,
    reviewWire:null as Wire|null,capabilityWire:null as Wire|null,historyWire:null as Wire|null,postWire:null as Wire|null,
    postStatus:201,historyStatus:200,postThrows:false,promoted:false,finalPostPermissions:null as string[]|null};
  const activeToken=()=>exactReads&&state.finalToken?state.finalToken:state.token;
  const reply=(body:unknown,status=200)=>Response.json(body,{status,headers:{'Cache-Control':'no-store'}});
  const fetchFixture:typeof fetch=async(input,init)=>{
    try{
      assert.ok(input instanceof URL);assert.equal(input.origin,apiOrigin);
      assert.ok(init?.method==='GET'||init?.method==='POST');if(init?.method==='GET')assert.equal(init?.body,undefined);assert.equal(init?.cache,'no-store');
      assert.equal(init?.redirect,'error');
      assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+activeToken());
      const path=input.pathname,query=Object.fromEntries(input.searchParams);
      calls.push({path,query});
      if(path===member){assert.equal(init?.method,'GET');return Response.json([{...school,permissions:writes.length&&state.finalPostPermissions?state.finalPostPermissions:exactReads&&state.finalPermissions?state.finalPermissions:state.permissions}],
        {headers:state.memberPartial?{'Content-Range':'bytes 0-1/5'}:{}});}
      if(path===capability){
        assert.equal(init?.method,'GET');
        const status=exactReads?state.finalCapabilityStatus:state.capabilityStatus;
        return state.capabilityWire?state.capabilityWire({enabled:true},status):reply({enabled:true},status);
      }
      if(path===cohort){assert.equal(init?.method,'GET');assert.deepEqual(query,targetQuery);return reply(summary,state.cohortStatus);}
      if(path===apply){
        assert.equal(init?.method,'POST');assert.deepEqual(query,{});
        const body=JSON.parse(String(init.body));writes.push(body);
        assert.deepEqual(body,{targetYearId:scope.targetYearId,targetClassId:scope.targetClassId,
          fingerprint:(state.proof as typeof proof).fingerprint,confirmed:true});
        if(state.postStatus!==201)return state.postWire?state.postWire(receipt,state.postStatus):reply({},state.postStatus);
        assert.equal(state.promoted,false);state.promoted=true;state.exactStatus=409;
        if(state.postThrows)return Promise.reject(new Error('Interrupted after commit'));
        return state.postWire?state.postWire(receipt,201):reply(receipt,201);
      }
      if(path===history){
        assert.equal(init?.method,'GET');assert.deepEqual(query,targetQuery);
        const body={reason:state.promoted?'ALREADY_PROMOTED':'READY_NEW_PLACEMENT',canUseManualPromotion:true,snapshot:'c'.repeat(64)};
        return state.historyWire?state.historyWire(body,state.historyStatus):reply(body,state.historyStatus);
      }
      assert.equal(init?.method,'GET');
      assert.equal(path,exact,'Unexpected catalogue, cohort, learner list or mutation request');
      assert.deepEqual(query,targetQuery);
      exactReads++;
      return state.reviewWire?state.reviewWire(state.proof,state.exactStatus):reply(state.proof,state.exactStatus);
    }catch(error){guardFailures.push(error);throw error;}
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);if(cached)return cached;
    const compiled=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(compiled.diagnostics,[]);
    const mod={exports:{}};cache.set(file,mod.exports);
    const importer=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(to:string)=>{redirects.push(to);throw denied;}};
      if(name==='next/headers')return {headers:async()=>new Headers({origin:state.origin})};
      if(name==='next/link')return ({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children);
      if(name.endsWith('.module.css'))return {form:'form',layout:'layout',columns:'columns'};
      if(!name.startsWith('.'))return external(name);
      const filePath=resolve(dirname(file),name);
      if(filePath===resolve(web,'lib/auth'))return {sessionToken:async()=>state.signedIn?activeToken():undefined,appOrigin:()=>origin,key:()=>secret};
      if(filePath===resolve(web,'app/workspace/[schoolId]/my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      return load([filePath,filePath+'.ts',filePath+'.tsx'].find(existsSync)??filePath);
    };
    compileFunction(compiled.outputText,['require','module','exports','fetch','process'],{filename:file})(
      importer,mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:apiOrigin}});
    return mod.exports;
  }
  return {calls,state,redirects,writes,paths:()=>calls.map(row=>row.path),
    async render(query:Query=choice,rawSchool=school.id,aggregate=false){
      try{
        const screen=load(resolve(web,route+(aggregate?'':'reviewed-learner/')+'page.tsx')) as {
          default:(props:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
        };
        return renderToStaticMarkup(await screen.default({params:Promise.resolve({schoolId:rawSchool}),searchParams:Promise.resolve(query)}));
      }finally{assert.deepEqual(guardFailures,[]);}
    },
    async apply(ticket:string,data=confirmation(),raw=scope){
      try{
        const actions=load(resolve(web,route+'reviewed-learner/apply-actions.ts')) as typeof import('../app/workspace/[schoolId]/academic-rollover-preview/reviewed-learner/apply-actions.ts');
        return await actions.confirmReviewedLearnerRollover(raw,ticket,data);
      }finally{assert.deepEqual(guardFailures,[]);}
    },
    async recover(ticket:string,raw=scope){
      try{
        const actions=load(resolve(web,route+'reviewed-learner/apply-actions.ts')) as typeof import('../app/workspace/[schoolId]/academic-rollover-preview/reviewed-learner/apply-actions.ts');
        return await actions.checkReviewedPromotionTarget(raw,ticket);
      }finally{assert.deepEqual(guardFailures,[]);}
    },
    async known(data=form(),raw=scope){
      try{
        const actions=load(resolve(web,route+'reviewed-learner/apply-actions.ts')) as typeof import('../app/workspace/[schoolId]/academic-rollover-preview/reviewed-learner/apply-actions.ts');
        return await actions.checkKnownPromotionTarget(raw,data);
      }finally{assert.deepEqual(guardFailures,[]);}
    },
    async check(data=form(),raw:unknown=scope){
      try{
        const actions=load(resolve(web,route+'reviewed-learner/actions.ts')) as {
          reviewIndividualRollover:(scope:unknown,form:FormData)=>Promise<Record<string,unknown>>;
        };
        return await actions.reviewIndividualRollover(raw,data);
      }finally{assert.deepEqual(guardFailures,[]);}
    }};
}

test('separate exact learner entry does not use cohort, member catalogue or roster discovery',async()=>{
  const f=fixture();
  const html=await f.render();
  assert.match(html,/Exact selected class references/);
  assert.ok(html.includes(choice.sourceClassId));
  assert.match(html,/Known learner UUID/);
  assert.doesNotMatch(html,/Ready review observed|Freshness fingerprint|<button[^>]*>Apply/);
  assert.ok(!html.includes(learner));
  assert.deepEqual(f.paths(),[member,capability]);
  const aggregate=fixture();const page=await aggregate.render(choice,school.id,true);
  assert.ok(page.includes(individualRolloverPath(scope).replaceAll('&','&amp;')));
  assert.deepEqual(aggregate.paths(),[member,capability,cohort]);
  const oversized=fixture();oversized.state.cohortStatus=422;
  const limited=await oversized.render(choice,school.id,true);
  assert.match(limited,/exceeds 1,000 learners/);
  assert.match(limited,/Open individual rollover review/);
  assert.doesNotMatch(limited,/Ready review observed|Exact class preview/);
  assert.deepEqual(oversized.paths(),[member,capability,cohort]);
});

test('exact read-only proof accepts only two ready reasons with apply unavailable and final authority recheck',async()=>{
  for(const reason of ['READY_NEW_PLACEMENT','READY_EXISTING_TARGET_PLACEMENT']){
    const f=fixture();f.state.proof={...proof,reason};
    assert.deepEqual(await f.check(),{kind:'reviewed',learner,proof:{...proof,reason}});
    assert.deepEqual(f.paths(),[member,capability,exact,member,capability]);
    assert.deepEqual(f.calls[2],{path:exact,query:targetQuery});
  }
  assert.equal(reviewedLearnerProof.safeParse({...proof,applyAvailable:true}).success,true);
  assert.equal(learnerReviewChoice.safeParse({...choice,sourceYearId:choice.targetYearId}).success,false);
});

test('unknown, ambiguous or invalid class references and learner form fields make zero requests',async()=>{
  const f=fixture();
  for(const query of [{...choice,learner},{...choice,targetClassId:[choice.targetClassId,choice.targetClassId]},
    {...choice,targetYearId:choice.sourceYearId},{...choice,targetYearId:'not-uuid'}]){
    await assert.rejects(f.render(query),error=>error===denied);
  }
  const repeated=form();repeated.append('confirmed','yes');
  const duplicate=form();duplicate.append('learner',learner);
  for(const data of [repeated,duplicate,form(''),form('not-uuid'),form(learner,'no'),form(learner+'\uD800')]){
    assert.equal((await f.check(data)).kind,'invalid');
  }
  assert.equal((await f.check(form(),{...scope,unknown:'unsafe'})).kind,'invalid');
  assert.equal((await f.check(form(),{...scope,targetYearId:scope.sourceYearId})).kind,'invalid');
  f.state.origin='https://foreign.invalid';
  assert.equal((await f.check()).kind,'invalid');
  assert.deepEqual(f.calls,[]);
});

test('manager capability, school scope, complete membership and session loss fail closed before any exact result',async()=>{
  for(const grant of ACADEMIC_ROLLOVER_GRANTS){
    const f=fixture();f.state.permissions=f.state.permissions.filter(value=>value!==grant);
    await assert.rejects(f.render(),error=>error===denied);
    assert.deepEqual(f.paths(),[member]);
    await assert.rejects(f.check(),error=>error===denied);
    assert.deepEqual(f.paths(),[member,member]);
    assert.deepEqual(f.redirects,[individualRolloverPath(scope)]);
  }
  const foreign=fixture();await assert.rejects(foreign.render(choice,id(99)),error=>error===denied);
  assert.deepEqual(foreign.paths(),[member]);
  const moduleOff=fixture();moduleOff.state.capabilityStatus=403;
  await assert.rejects(moduleOff.render(),error=>error===denied);
  assert.deepEqual(moduleOff.paths(),[member,capability]);
  const partial=fixture();partial.state.memberPartial=true;
  assert.equal((await partial.check()).kind,'unavailable');
  assert.deepEqual(partial.paths(),[member]);
  const revoked=fixture();revoked.state.finalPermissions=['academic_rollover.preview','academics.manage'];
  await assert.rejects(revoked.check(),error=>error===denied);
  assert.deepEqual(revoked.paths(),[member,capability,exact,member]);
  assert.deepEqual(revoked.redirects,[individualRolloverPath(scope)]);
  const lostModule=fixture();lostModule.state.finalCapabilityStatus=403;
  await assert.rejects(lostModule.check(),error=>error===denied);
  assert.deepEqual(lostModule.paths(),[member,capability,exact,member,capability]);
  const changed=fixture();changed.state.finalToken='other-session';
  const result=await changed.check();assert.equal(result.kind,'unavailable');assert.ok(!('proof'in result));
});

test('native not-ready or absent learner never fabricates a reason, proof or apply action',async()=>{
  for(const [status,kind] of [[409,'not-ready'],[404,'unavailable'],[503,'unavailable']] as const){
    const f=fixture();f.state.exactStatus=status;
    const result=await f.check();
    assert.equal(result.kind,kind);assert.ok(!('proof'in result));assert.ok(!('learner'in result));
    assert.deepEqual(f.paths(),[member,capability,exact]);
  }
  const signedOut=fixture();signedOut.state.exactStatus=401;
  await assert.rejects(signedOut.check(),error=>error===denied);
  assert.deepEqual(signedOut.redirects,['/workspace']);
});

test('strict read-only response rejects malformed or stale wire, unsupported apply and oversized streams',async()=>{
  for(const bad of [{...proof,applyAvailable:'true'},{...proof,reason:'ALREADY_PROMOTED'},
    {...proof,schoolDay:'2030-02-31'},{...proof,schoolTimezone:'bad zone'},
    {...proof,fingerprint:'cohort'}, {...proof,studentId:learner}]){
    const f=fixture();f.state.proof=bad;
    const result=await f.check();assert.equal(result.kind,'unavailable');assert.ok(!('proof'in result));
  }
  const malformed:Wire[]=[
    (body,status)=>Response.json(body,{status}),
    (body,status)=>Response.json(body,{status,headers:{'Cache-Control':'no-store, public'}}),
    (body,status)=>Response.json(body,{status,headers:{'Cache-Control':'no-store','Age':'1'}}),
    (body,status)=>Response.json(body,{status,headers:{'Cache-Control':'no-store','Content-Range':'bytes 0-1/99'}}),
    (body,status)=>Response.json(body,{status,headers:{'Cache-Control':'no-store','Content-Encoding':'gzip','Content-Length':'1'}}),
    (body,status)=>Response.json(body,{status,headers:{'Cache-Control':'no-store','Content-Encoding':'gzip'}}),
    (body,status)=>Response.json(body,{status,headers:{'Cache-Control':'no-store','Content-Encoding':'identity','Content-Length':'1'}}),
    (body,status)=>Response.json(body,{status,headers:{'Cache-Control':'no-store','Content-Length':'1'}}),
    (_body,status)=>new Response('{"fingerprint":"peer",'+JSON.stringify(proof).slice(1),{
      status,headers:{'Cache-Control':'no-store','Content-Type':'application/json'}}),
    (_body,status)=>new Response(new Uint8Array([0xff]),{status,headers:{'Cache-Control':'no-store','Content-Type':'application/json'}}),
  ];
  for(const wire of malformed){
    const f=fixture();f.state.reviewWire=wire;
    assert.equal((await f.check()).kind,'unavailable');assert.deepEqual(f.paths(),[member,capability,exact]);
  }
  const capMalformed=fixture();capMalformed.state.capabilityWire=(body,status)=>Response.json(body,{status});
  assert.equal((await capMalformed.check()).kind,'unavailable');
  assert.deepEqual(capMalformed.paths(),[member,capability]);
  const large=fixture();let cancelled=false;
  large.state.reviewWire=(body,status)=>new Response(new ReadableStream<Uint8Array>({
    start(controller){controller.enqueue(new TextEncoder().encode(JSON.stringify(body)));controller.enqueue(new Uint8Array(4097).fill(32));},
    cancel(){cancelled=true;},
  }),{status,headers:{'Cache-Control':'no-store','Content-Type':'application/json'}});
  assert.equal((await large.check()).kind,'unavailable');assert.ok(cancelled);
});

async function readyReview(f:ReturnType<typeof fixture>){
  f.state.permissions=[...ACADEMIC_ROLLOVER_GRANTS,actionGrant];
  f.state.proof={...proof,applyAvailable:true};
  const result=await f.check();
  assert.equal(result.kind,'reviewed');assert.equal(typeof result.applyTicket,'string');
  const ticket=result.applyTicket as string;assert.ok(!ticket.includes(proof.fingerprint));return ticket;
}

test('both native apply availability and complete current grant are necessary; legacy false review remains read-only',async()=>{
  for(const [hasGrant,available] of [[true,false],[false,true],[false,false]]){
    const f=fixture();f.state.proof={...proof,applyAvailable:available};
    if(hasGrant)f.state.permissions.push(actionGrant);
    const result=await f.check();assert.equal(result.kind,'reviewed');assert.ok(!('applyTicket'in result));
    assert.deepEqual(f.writes,[]);
  }
  const lost=fixture();lost.state.permissions.push(actionGrant);lost.state.proof={...proof,applyAvailable:true};
  lost.state.finalPermissions=[...ACADEMIC_ROLLOVER_GRANTS];
  const review=await lost.check();assert.equal(review.kind,'reviewed');assert.ok(!('applyTicket'in review));
  assert.deepEqual(lost.writes,[]);
});

test('explicit confirmation posts only exact fingerprint/target and verifies strict 201 plus fresh exact matching history',async()=>{
  const f=fixture(),ticket=await readyReview(f);f.calls.length=0;
  assert.equal((await f.apply(ticket,confirmation('no'))).kind,'invalid');assert.deepEqual(f.calls,[]);
  const result=await f.apply(ticket);
  assert.deepEqual(result,{kind:'recorded',receipt});
  assert.deepEqual(f.writes,[{targetYearId:scope.targetYearId,targetClassId:scope.targetClassId,fingerprint:proof.fingerprint,confirmed:true}]);
  assert.deepEqual(f.paths(),[member,capability,exact,member,capability,apply,member,capability,history,member,capability]);
  assert.equal((await f.apply(ticket)).kind,'unavailable');assert.equal(f.writes.length,1);
});

test('changed review, route scope, account session, action permission, module or canonical scope prevents POST',async()=>{
  for(const change of [
    (f:ReturnType<typeof fixture>)=>{f.state.proof={...proof,applyAvailable:true,fingerprint:'d'.repeat(64)};},
    (f:ReturnType<typeof fixture>)=>{f.state.proof={...proof,applyAvailable:true,schoolDay:'2030-01-03'};},
    (f:ReturnType<typeof fixture>)=>{f.state.proof={...proof,applyAvailable:false};},
    (f:ReturnType<typeof fixture>)=>{f.state.permissions=[...ACADEMIC_ROLLOVER_GRANTS];},
    (f:ReturnType<typeof fixture>)=>{f.state.finalToken='other-session';},
    (f:ReturnType<typeof fixture>)=>{f.state.finalCapabilityStatus=403;},
    (f:ReturnType<typeof fixture>)=>{f.state.memberPartial=true;},
  ]){
    const f=fixture(),ticket=await readyReview(f);change(f);
    assert.equal((await f.apply(ticket)).kind,'unavailable');assert.deepEqual(f.writes,[]);
  }
  const wrong=fixture(),ticket=await readyReview(wrong);
  assert.equal((await wrong.apply(ticket,confirmation(),{...scope,targetClassId:id(99)})).kind,'unavailable');
  wrong.calls.length=0;
  assert.equal((await wrong.apply(ticket,confirmation(),{...scope,school:scope.school.toUpperCase()})).kind,'invalid');
  assert.deepEqual(wrong.calls,[]);assert.deepEqual(wrong.writes,[]);
});

test('lost response or bounded readback failure remains uncertain; explicit matching target check never resends or attributes',async()=>{
  for(const lost of [true,false]){
    const f=fixture(),ticket=await readyReview(f);f.state.postThrows=lost;
    if(!lost)f.state.historyStatus=422;
    const result=await f.apply(ticket);assert.equal(result.kind,'uncertain');assert.ok(!('receipt'in result));
    assert.equal(f.writes.length,1);assert.equal(f.state.promoted,true);
    f.state.historyStatus=200;f.state.permissions=[...ACADEMIC_ROLLOVER_GRANTS];
    const manual=await f.recover(ticket);
    assert.deepEqual(manual,{kind:'matching',learner});
    assert.deepEqual(await f.known(),manual);
    assert.equal(f.writes.length,1);
  }
});

test('mismatched or malformed response, wrong historical target and lost readback authority never report recorded promotion',async()=>{
  for(const wire of [
    (body:unknown,status:number)=>Response.json({...body as object,targetClassId:id(99)},{status,headers:{'Cache-Control':'no-store'}}),
    (body:unknown,status:number)=>Response.json({...body as object,studentId:learner.toUpperCase()},{status,headers:{'Cache-Control':'no-store'}}),
    (body:unknown,status:number)=>Response.json({...body as object,promotedAt:'not-a-date'},{status,headers:{'Cache-Control':'no-store'}}),
    (body:unknown,status:number)=>Response.json(body,{status,headers:{'Cache-Control':'no-store','Content-Encoding':'gzip'}}),
    (body:unknown,status:number)=>Response.json(body,{status,headers:{'Cache-Control':'no-store','Content-Length':'1'}}),
  ]){
    const f=fixture(),ticket=await readyReview(f);f.state.postWire=wire;
    assert.equal((await f.apply(ticket)).kind,'uncertain');assert.equal(f.writes.length,1);
    assert.ok(!f.paths().includes(history));
  }
  const conflict=fixture(),r=await readyReview(conflict);conflict.state.postStatus=409;
  assert.equal((await conflict.apply(r)).kind,'unavailable');assert.equal(conflict.writes.length,1);
  assert.equal((await conflict.recover(r)).kind,'not-matching');assert.equal(conflict.writes.length,1);
  const mismatch=fixture(),t=await readyReview(mismatch);
  mismatch.state.historyWire=(_body,status)=>Response.json({reason:'OTHER_PROMOTION',canUseManualPromotion:false,snapshot:'c'.repeat(64)},
    {status,headers:{'Cache-Control':'no-store'}});
  assert.equal((await mismatch.apply(t)).kind,'uncertain');assert.equal(mismatch.writes.length,1);
  const noGrant=fixture(),s=await readyReview(noGrant);noGrant.state.finalPostPermissions=[...ACADEMIC_ROLLOVER_GRANTS];
  assert.equal((await noGrant.apply(s)).kind,'uncertain');assert.equal(noGrant.writes.length,1);
  assert.deepEqual(await noGrant.known(),{kind:'matching',learner});
});

test('known recovery is exact read-only, rejects malformed scope or learner and never treats matching target as caller attribution',async()=>{
  const f=fixture();
  const duplicated=form();duplicated.append('learner',learner);
  for(const input of [duplicated,form(learner.toUpperCase()),form('00000000-0000-0000-0000-000000000000'),form(learner+'\uD800')]){
    assert.equal((await f.known(input)).kind,'invalid');
  }
  assert.equal((await f.known(form(),{...scope,sourceClassId:scope.sourceClassId.toUpperCase()})).kind,'invalid');
  f.state.origin='https://foreign.invalid';assert.equal((await f.known()).kind,'invalid');
  assert.deepEqual(f.calls,[]);assert.deepEqual(f.writes,[]);
  const previous=fixture(),ticket=await readyReview(previous);previous.state.token='other-token';
  assert.equal((await previous.recover(ticket)).kind,'unavailable');
  assert.deepEqual(previous.writes,[]);
  previous.state.promoted=true;previous.state.permissions=[...ACADEMIC_ROLLOVER_GRANTS];
  assert.deepEqual(await previous.known(),{kind:'matching',learner});assert.deepEqual(previous.writes,[]);
});
