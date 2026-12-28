import assert from 'node:assert/strict';
import test from 'node:test';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import type {ProfilePair,ProfilePrepared,ProfileOutcome,ProfileView,ProfileObservation} from '../lib/institution-profile-contracts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id='1e410bc0-df03-4dc6-ad1f-9a7fd86eed01',peer='1e410bc0-df03-4dc6-ad1f-9a7fd86eed02';
const origin='http://127.0.0.1:8080',token='synthetic-profile-session',memberPath='/api/v1/me/schools',path='/api/v1/schools/'+id+'/institution-profile';
const blank:ProfileView={schoolId:id,revision:0,institutionCategory:null,curriculumFramework:null};
const desired:ProfilePair={institutionCategory:'INTERNATIONAL',curriculumFramework:'IB'};
const filled:ProfileView={schoolId:id,revision:1,...desired};
const cleared:ProfilePair={institutionCategory:null,curriculumFramework:null};
const missing=new Error('not-found'),signedOut=new Error('sign-in');
const json=(body:unknown,status=200)=>Response.json(body,{status,headers:{'Cache-Control':'no-store'}});
function fixture({start=blank,grant=true,module=true,wrongReceipt=false,loseResponse=false,writeStatus=200,race=false,
  denyAt=0,wire,requestOrigin=origin}:{
  start?:ProfileView;grant?:boolean;module?:boolean;wrongReceipt?:boolean;loseResponse?:boolean;writeStatus?:number;race?:boolean;
  denyAt?:number;wire?:(kind:'member'|'read'|'write',body:unknown)=>Response|undefined;requestOrigin?:string;
}={}){
  let current=start,tokenValue=token,reads=0,writes=0,mutations=0,moduleOn=module;
  let release!:()=>void;const queued=new Promise<void>(resolve=>{release=resolve;});const calls:string[]=[],bodies:unknown[]=[];
  const cache=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,origin);assert.equal(url.search,'');
    assert.equal(options?.cache,'no-store');assert.equal(options?.redirect,'error');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+tokenValue);
    calls.push(options?.method+' '+url.pathname);
    if(url.pathname===memberPath){
      assert.equal(options?.method,'GET');reads++;
      const rows=[{id,slug:'synthetic-one',displayName:'Synthetic school',permissions:grant&&reads!==denyAt?['schools.profile.configure']:['schools.brand.configure','academics.manage']},
        {id:peer,slug:'synthetic-peer',displayName:'Other school',permissions:['schools.profile.configure']}];
      return wire?.('member',rows)??json(rows);
    }
    assert.equal(url.pathname,path);
    if(!moduleOn)return json({},403);
    if(options?.method==='GET')return wire?.('read',current)??json(current);
    assert.equal(options?.method,'PUT');writes++;
    const body=JSON.parse(String(options?.body));bodies.push(body);
    if(writeStatus!==200)return json({},writeStatus);
    if(race){if(writes===2)release();await queued;}
    if(body.expectedRevision!==current.revision||body.expectedInstitutionCategory!==current.institutionCategory||
      body.expectedCurriculumFramework!==current.curriculumFramework)return json({},409);
    current={schoolId:id,revision:current.revision+1,institutionCategory:body.institutionCategory,curriculumFramework:body.curriculumFramework};
    mutations++;
    if(loseResponse)throw new TypeError('Synthetic lost receipt');
    const receipt=wrongReceipt?{...current,schoolId:peer}:current;
    return wire?.('write',receipt)??json(receipt);
  };
  function load(file:string):Record<string,unknown>{
    const found=cache.get(file);if(found)return found;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);const m={exports:{}};cache.set(file,m.exports);
    const importer=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/headers')return {headers:async()=>new Headers({origin:requestOrigin})};
      if(name==='next/navigation')return {notFound:()=>{throw missing;},redirect:()=>{throw signedOut;}};
      if(name==='next/link')return ({children,href}:{children:ReactNode;href:string})=>createElement('a',{href},children);
      if(!name.startsWith('.'))return external(name);
      const target=resolve(dirname(file),name);
      if(target===resolve(web,'lib/auth'))return {sessionToken:async()=>tokenValue,appOrigin:()=>origin,key:()=>new Uint8Array(32).fill(17)};
      return load([target,target+'.ts',target+'.tsx'].find(existsSync)??target);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(importer,m,m.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return m.exports;
  }
  const dir=resolve(web,'app/workspace/[schoolId]/institution-profile');
  const actions=load(resolve(dir,'actions.ts')) as {prepareProfileReview:(x:unknown)=>Promise<ProfilePrepared>;confirmProfileReview:(x:unknown)=>Promise<ProfileOutcome>;observeReviewedProfile:(x:unknown)=>Promise<ProfileObservation>};
  const Page=load(resolve(dir,'page.tsx')).default as (x:{params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string>>})=>Promise<ReactNode>;
  return {calls,bodies,writes:()=>writes,mutations:()=>mutations,stored:()=>current,rotate:()=>{tokenValue='new-synthetic-session';},set:(v:ProfileView)=>{current=v;},disableModule:()=>{moduleOn=false;},
    render:(schoolId=id,query:Record<string,string>={})=>Page({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(query)}).then(renderToStaticMarkup),
    prepare:(before=start,target=desired,school=id)=>actions.prepareProfileReview({school,selection:{before,desired:target}}),
    confirm:(ticket:string,school=id,confirmed=true)=>actions.confirmProfileReview({school,ticket,confirmed}),
    observe:(ticket:string,school=id,confirmed=true)=>actions.observeReviewedProfile({school,ticket,confirmed}),
  };
}
async function ticket(f:ReturnType<typeof fixture>,before?:ProfileView,target?:ProfilePair){
  const result=await f.prepare(before,target);assert.equal(result.kind,'review');
  if(result.kind!=='review')throw Error('Expected private exact review');
  return result.ticket;
}
test('default-off module and unrelated school or grant never disclose profile or construct review',async()=>{
  for(const opts of [{grant:false},{module:false}]){
    const f=fixture(opts);await assert.rejects(f.render(),missing);assert.equal((await f.prepare()).kind,'unavailable');assert.equal(f.writes(),0);
    if(!opts.grant&&opts.module!==false)assert.ok(!f.calls.includes('GET '+path));
  }
  const f=fixture();await assert.rejects(f.render(id,{category:'IB'}),missing);assert.equal(f.calls.length,0);
  assert.equal((await f.prepare(blank,desired,peer)).kind,'unavailable');assert.equal(f.calls.length,0);
});
test('private exact page renders revision zero as not configured and hydration-disabled reviewed controls',async()=>{
  const f=fixture(),html=await f.render();
  assert.match(html,/Revision 0/);assert.match(html,/Not configured/);assert.match(html,/Review exact change/);
  assert.doesNotMatch(html,/Other school|new-synthetic-session|Confirm reviewed profile change/);
  assert.deepEqual(f.calls,['GET '+memberPath,'GET '+path,'GET '+memberPath]);assert.equal(f.writes(),0);
});
test('selection and explicit confirmation do not auto-change anything; exact PUT echoes both old and target values',async()=>{
  const f=fixture(),sealed=await ticket(f);assert.equal(f.writes(),0);
  assert.equal((await f.confirm(sealed,id,false)).kind,'unavailable');assert.equal(f.writes(),0);
  assert.equal((await f.confirm(sealed,peer)).kind,'stale');assert.equal(f.writes(),0);
  const result=await f.confirm(sealed);
  assert.deepEqual(result,{kind:'recorded',view:filled});assert.equal(f.writes(),1);
  assert.deepEqual(f.bodies,[{expectedRevision:0,expectedInstitutionCategory:null,expectedCurriculumFramework:null,...desired}]);
  assert.equal((await f.confirm(sealed)).kind,'stale');assert.equal(f.writes(),1);
});
test('clearing both recorded choices is separately reviewed, revision advances, mixed pairs and no-op rejected',async()=>{
  const f=fixture({start:filled});
  assert.equal((await f.prepare(filled,desired)).kind,'unavailable');
  assert.equal((await f.prepare(filled,{institutionCategory:null,curriculumFramework:'IB'})).kind,'unavailable');
  const sealed=await ticket(f,filled,cleared);
  assert.deepEqual(await f.confirm(sealed),{kind:'recorded',view:{schoolId:id,revision:2,...cleared}});
  assert.equal(f.writes(),1);
  assert.deepEqual(f.bodies,[{expectedRevision:1,expectedInstitutionCategory:'INTERNATIONAL',expectedCurriculumFramework:'IB',...cleared}]);
});
test('stale review, altered ticket, wrong origin and rotated session never dispatch a write',async()=>{
  const f=fixture(),sealed=await ticket(f);
  assert.equal((await f.confirm(sealed+'x')).kind,'stale');
  f.set({...filled,revision:2});assert.equal((await f.confirm(sealed)).kind,'stale');assert.equal(f.writes(),0);
  const rotate=fixture(),old=await ticket(rotate);rotate.rotate();assert.equal((await rotate.confirm(old)).kind,'stale');assert.equal(rotate.writes(),0);
  const wrong=fixture({requestOrigin:'http://127.0.0.1:9999'});assert.equal((await wrong.prepare()).kind,'unavailable');assert.equal(wrong.calls.length,0);
});
test('late current grant loss before and after dispatch never yields private success',async()=>{
  const before=fixture({denyAt:4}),one=await ticket(before);
  assert.equal((await before.confirm(one)).kind,'unavailable');assert.equal(before.writes(),0);
  const later=fixture({denyAt:5}),two=await ticket(later);
  assert.equal((await later.confirm(two)).kind,'uncertain');assert.equal(later.writes(),1);
});
test('unknown receipt, wrong school or 409 never auto-retries; fresh GET is state only',async()=>{
  for(const opt of [{wrongReceipt:true},{loseResponse:true},{writeStatus:409},{writeStatus:202}]){
    const f=fixture(opt),sealed=await ticket(f);
    const result=await f.confirm(sealed);
    assert.equal(result.kind,opt.writeStatus===409?'stale':'uncertain');assert.equal(f.writes(),1);
    await f.render();assert.equal(f.writes(),1);
  }
});
test('strict private native wire refuses missing or contradictory cache, duplicate fields, partial and foreign profile',async()=>{
  const cases=[
    (body:unknown)=>Response.json(body),
    (body:unknown)=>Response.json(body,{headers:{'Cache-Control':'no-store, public'}}),
    (body:unknown)=>Response.json(body,{headers:{'Cache-Control':'no-store, no-store'}}),
    (body:unknown)=>Response.json(body,{status:206,headers:{'Cache-Control':'no-store'}}),
    (body:unknown)=>new Response(JSON.stringify(body).replace('"revision":0','"revision":0,"revision":0'),{headers:{'Content-Type':'application/json','Cache-Control':'no-store'}}),
    ()=>json({...blank,schoolId:peer}),
    ()=>json({...blank,revision:0,institutionCategory:'K12',curriculumFramework:'CBSE'}),
  ];
  for(const bad of cases){
    const f=fixture({wire:(kind,body)=>kind==='read'?bad(body):undefined});
    assert.equal((await f.prepare()).kind,'unavailable');assert.equal(f.writes(),0);
  }
  const duplicate=fixture({wire:(kind,body)=>kind==='member'&&Array.isArray(body)?json([body[0],body[0]]):undefined});
  assert.equal((await duplicate.prepare()).kind,'unavailable');assert.equal(duplicate.writes(),0);
});

test('concurrent same-session stateless review can dispatch twice but native exact CAS records at most one mutation',{timeout:5000},async()=>{
  const f=fixture({race:true}),sealed=await ticket(f);
  const outcomes=await Promise.all([f.confirm(sealed),f.confirm(sealed)]);
  assert.deepEqual(outcomes.map(x=>x.kind).sort(),['recorded','stale']);
  assert.equal(f.writes(),2);
  assert.equal(f.mutations(),1);
  assert.deepEqual(f.stored(),filled);
  // A later replay of that old ticket fails preflight without a third PUT.
  assert.equal((await f.confirm(sealed)).kind,'stale');
  assert.equal(f.writes(),2);assert.equal(f.mutations(),1);
});
test('lost response after committed CAS creates no automatic retry and current GET makes no causal claim',async()=>{
  const f=fixture({loseResponse:true}),sealed=await ticket(f);
  assert.deepEqual(await f.confirm(sealed),{kind:'uncertain'});
  assert.equal(f.writes(),1);assert.equal(f.mutations(),1);
  const calls=f.calls.length,html=await f.render();
  assert.deepEqual(f.calls.slice(calls),['GET '+memberPath,'GET '+path,'GET '+memberPath]);
  assert.match(html,/Revision 1/);assert.doesNotMatch(html,/Exact current metadata verified at revision/);
  assert.equal(f.writes(),1);assert.equal(f.mutations(),1);
});

test('explicit original observation after lost receipt checks exactly one current read and never causes a second PUT',async()=>{
  const f=fixture({loseResponse:true}),sealed=await ticket(f);
  assert.deepEqual(await f.confirm(sealed),{kind:'uncertain'});
  const calls=f.calls.length;
  assert.deepEqual(await f.observe(sealed),{kind:'matching',view:filled});
  assert.deepEqual(f.calls.slice(calls),['GET '+memberPath,'GET '+path,'GET '+memberPath]);
  assert.equal(f.writes(),1);assert.equal(f.mutations(),1);
});
test('observation cannot claim a previous, different pair or later revision, even if matching pair returns later',async()=>{
  const f=fixture({loseResponse:true}),sealed=await ticket(f);
  await f.confirm(sealed);
  for(const current of [blank,{...filled,curriculumFramework:'CBSE' as const},{...filled,revision:2}]){
    f.set(current);
    const calls=f.calls.length;
    assert.deepEqual(await f.observe(sealed),{kind:'unavailable'});
    assert.deepEqual(f.calls.slice(calls),['GET '+memberPath,'GET '+path,'GET '+memberPath]);
  }
  assert.equal(f.writes(),1);assert.equal(f.mutations(),1);
});
test('observation does not read for invalid input, altered/foreign ticket, wrong origin or rotated session',async()=>{
  const f=fixture(),sealed=await ticket(f),calls=f.calls.length;
  for(const [value,school,confirmed] of [[sealed,id,false],[sealed+'x',id,true],[sealed,peer,true]] as const)
    assert.deepEqual(await f.observe(value,school,confirmed),{kind:'unavailable'});
  f.rotate();assert.deepEqual(await f.observe(sealed),{kind:'unavailable'});
  assert.equal(f.calls.length,calls);assert.equal(f.writes(),0);
  const wrong=fixture({requestOrigin:'http://127.0.0.1:9999'});
  assert.deepEqual(await wrong.observe(sealed),{kind:'unavailable'});assert.equal(wrong.calls.length,0);
});
test('observation denies revoked membership before or after the exact read and rejects non-private/partial wire',async()=>{
  for(const denyAt of [5,6]){
    const f=fixture({loseResponse:true,denyAt}),sealed=await ticket(f);
    await f.confirm(sealed);const calls=f.calls.length;
    assert.deepEqual(await f.observe(sealed),{kind:'unavailable'});
    assert.deepEqual(f.calls.slice(calls),denyAt===5?['GET '+memberPath]:['GET '+memberPath,'GET '+path,'GET '+memberPath]);
    assert.equal(f.writes(),1);
  }
  let malformed=false;
  const f=fixture({loseResponse:true,wire:(kind,body)=>kind==='read'&&malformed?Response.json(body):undefined}),sealed=await ticket(f);
  await f.confirm(sealed);malformed=true;
  assert.deepEqual(await f.observe(sealed),{kind:'unavailable'});assert.equal(f.writes(),1);
});
test('original observation expires before or during read; late match never releases private state',async(t)=>{
  t.mock.timers.enable({apis:['Date'],now:Date.now()});
  const f=fixture({loseResponse:true}),sealed=await ticket(f);await f.confirm(sealed);
  t.mock.timers.tick(601000);const calls=f.calls.length;
  assert.deepEqual(await f.observe(sealed),{kind:'unavailable'});assert.equal(f.calls.length,calls);
  let expire=false;
  const g=fixture({loseResponse:true,wire:(kind)=>{if(kind==='read'&&expire)t.mock.timers.tick(601000);return undefined;}}),second=await ticket(g);
  await g.confirm(second);expire=true;
  const before=g.calls.length;
  assert.deepEqual(await g.observe(second),{kind:'unavailable'});
  assert.deepEqual(g.calls.slice(before),['GET '+memberPath,'GET '+path,'GET '+memberPath]);assert.equal(g.writes(),1);
});

test('observation rechecks native default-off module, and rotated bearer during private read is not disclosed',async()=>{
  const f=fixture({loseResponse:true}),sealed=await ticket(f);await f.confirm(sealed);f.disableModule();
  const before=f.calls.length;
  assert.deepEqual(await f.observe(sealed),{kind:'unavailable'});
  assert.deepEqual(f.calls.slice(before),['GET '+memberPath,'GET '+path]);assert.equal(f.writes(),1);
  let rotate=false;
  const g=fixture({loseResponse:true,wire:(kind)=>{if(kind==='read'&&rotate)g.rotate();return undefined;}}),second=await ticket(g);
  await g.confirm(second);rotate=true;
  assert.deepEqual(await g.observe(second),{kind:'unavailable'});assert.equal(g.writes(),1);
});
