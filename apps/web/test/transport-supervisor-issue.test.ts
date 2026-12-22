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
import {activeIssueReceipt,canIssueTransportSupervisor,canReadTransportSupervisorOperation,knownIssueSubject,issueOperationId,
  type RecordedIssueReceipt} from '../lib/transport-supervisor-issue.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'67284575-428b-45cd-b2ac-'+String(n).padStart(12,'0');
const school=id(1),route=id(2),grant=id(4),subject='synthetic-known-supervisor';
const manager='transport.supervisors.manage',read='transport.routes.read',assigned='transport.routes.assigned';
const prefix='/api/v1/schools/'+school+'/transport/routes/'+route,endpoint=prefix+'/supervisors',issues=prefix+'/supervisor-issues';
const directory='/api/v1/me/schools';
const appOrigin='https://eduverse.invalid',secret=new Uint8Array(32).fill(9);
const denied=new Error('Synthetic not found'),signedOut=new Error('Synthetic sign-in required');
const path='app/workspace/[schoolId]/transport-routes/[routeId]/supervisors/';
const known=(value:unknown=subject)=>{const f=new FormData();f.append('subject',String(value));return f;};
const confirmation=(value='yes')=>{const f=new FormData();f.append('confirmed',value);return f;};
const operationForm=(operation:string)=>{const f=new FormData();f.append('operation',operation);return f;};
type Query=Record<string,string|string[]|undefined>;
type Review={kind:string;ticket?:string;operationId?:string;subject?:string;message?:string};
type Result={kind:string;message?:string;receipt?:RecordedIssueReceipt};
type Wire=(body:unknown,status:number)=>Response;
type Intent={operationId:string;subject:string;expectedRouteRevision:number};
const legacyReceipt={id:grant,subject,active:true};
const intent=(operationId:string):Intent=>({operationId,subject,expectedRouteRevision:3});
const operationPath=(operation:string)=>issues+'/'+operation;

function fixture(){
  const calls:string[]=[],writes:Intent[]=[],cache=new Map<string,Record<string,unknown>>();
  const records=new Map<string,RecordedIssueReceipt>(),guardFailures:unknown[]=[];
  const state={permissions:[manager,read],origin:appOrigin,token:'synthetic-session',signedIn:true,
    memberPartial:false,memberDuplicate:false,revision:3,routeState:'PUBLISHED',routeId:route,postStatus:null as number|null,
    postTransform:null as ((row:RecordedIssueReceipt)=>unknown)|null,
    readbackTransform:null as ((row:RecordedIssueReceipt)=>unknown)|null,
    readbackStatus:200,readbackNoStore:true,postNoStore:true,managerStatus:200,
    afterWritePermissions:null as string[]|null,preflightPermissions:null as string[]|null,postThrows:false,readbackThrows:false,
    routeWire:null as Wire|null,postWire:null as Wire|null,readbackWire:null as Wire|null,managerWire:null as Wire|null};
  const reply=(body:unknown,status=200,noStore=true)=>Response.json(body,{status,headers:noStore?{'Cache-Control':'no-store'}:{}});
  const fetchFixture:typeof fetch=async(input,init)=>{
    try{
      assert.ok(input instanceof URL);
      assert.equal(input.origin,'https://transport.invalid');
      assert.equal(init?.cache,'no-store');
      assert.equal(init?.redirect,'error');
      assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+state.token);
      const full=input.pathname+input.search;
      calls.push(full);
      if(full===directory){
        assert.equal(init?.method,'GET');
        const row={id:school,slug:'synthetic-school',displayName:'Synthetic school',
          permissions:writes.length&&state.afterWritePermissions?state.afterWritePermissions:
            (state.preflightPermissions&&calls.includes(prefix)&&calls.includes(endpoint+'?limit=1')?state.preflightPermissions:state.permissions)};
        return state.memberPartial?Response.json([row],{status:206,headers:{'Content-Range':'items 0-0/2'}}):
          reply(state.memberDuplicate?[row,row]:[row]);
      }
      if(full===prefix){
        assert.equal(init?.method,'GET');
        const body={route:{id:state.routeId,code:'SCHOOL_BUS',label:'Synthetic published route',
          state:state.routeState,revision:state.revision},stops:[]};
        return state.routeWire?state.routeWire(body,200):reply(body);
      }
      if(full===endpoint+'?limit=1'||full===endpoint+'?limit=25'){
        assert.equal(init?.method,'GET');assert.equal(init?.body,undefined);
        return state.managerWire?state.managerWire([],state.managerStatus):reply([],state.managerStatus);
      }
      if(full===issues){
        assert.equal(init?.method,'POST');
        const body=JSON.parse(String(init.body)) as Intent;
        assert.deepEqual(Object.keys(body).sort(),['expectedRouteRevision','operationId','subject']);
        assert.ok(issueOperationId.safeParse(body.operationId).success);
        writes.push(body);
        const old=records.get(body.operationId);
        const status=state.postStatus??(old?200:201);
        if(status>=400)return reply({},status);
        const row=old??{operationId:body.operationId,grantId:id(4+records.size),subject:body.subject,
          expectedRouteRevision:body.expectedRouteRevision,revoked:false};
        if(!old&&status===201)records.set(row.operationId,row);
        if(state.postThrows)return Promise.reject(new Error('Synthetic lost response'));
        const wireBody=state.postTransform?state.postTransform(row):row;
        return state.postWire?state.postWire(wireBody,status):reply(wireBody,status,state.postNoStore);
      }
      assert.ok(input.pathname.startsWith(issues+'/'),'Unapproved route/member API request');
      assert.equal(input.search,'');assert.equal(init?.method,'GET');assert.equal(init?.body,undefined);
      const operation=input.pathname.slice(issues.length+1);
      assert.ok(issueOperationId.safeParse(operation).success);
      if(state.readbackThrows)return Promise.reject(new Error('Synthetic failed readback'));
      const row=records.get(operation);
      if(!row||state.readbackStatus!==200)return reply({},row?state.readbackStatus:404);
      const body=state.readbackTransform?state.readbackTransform(row):row;
      return state.readbackWire?state.readbackWire(body,200):reply(body,200,state.readbackNoStore);
    }catch(error){guardFailures.push(error);throw error;}
  };
  function load(file:string):Record<string,unknown>{
    const existing=cache.get(file);if(existing)return existing;
    const compiled=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(compiled.diagnostics,[]);
    const mod={exports:{}};cache.set(file,mod.exports);
    const importer=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(to:string)=>{assert.equal(to,'/workspace');throw signedOut;}};
      if(name==='next/headers')return {headers:async()=>new Headers({origin:state.origin})};
      if(name==='next/link')return ({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children);
      if(name.endsWith('.module.css'))return {panel:'panel',items:'items',item:'item'};
      if(!name.startsWith('.'))return external(name);
      const filePath=resolve(dirname(file),name);
      if(filePath===resolve(web,'lib/auth'))return {sessionToken:async()=>state.signedIn?state.token:undefined,
        appOrigin:()=>appOrigin,key:()=>secret};
      if(filePath===resolve(web,'app/workspace/[schoolId]/my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      return load([filePath,filePath+'.ts',filePath+'.tsx'].find(existsSync)??filePath);
    };
    compileFunction(compiled.outputText,['require','module','exports','fetch','process'],{filename:file})(
      importer,mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'https://transport.invalid'}});
    return mod.exports;
  }
  const actions=()=>load(resolve(web,path+'issue/actions.ts')) as {
    reviewRouteSupervisorIssue:(s:string,r:string,f:FormData)=>Promise<Review>;
    issueReviewedSupervisorGrant:(s:string,r:string,t:string,f:FormData)=>Promise<Result>;
    checkReviewedSupervisorIssue:(s:string,r:string,t:string)=>Promise<Result>;
    checkKnownSupervisorIssue:(s:string,r:string,f:FormData)=>Promise<Result>;
  };
  async function guarded<T>(run:()=>Promise<T>):Promise<T>{try{return await run();}finally{assert.deepEqual(guardFailures,[]);}}
  return {calls,writes,state,records,
    review:(data=known(),s=school,r=route)=>guarded(()=>actions().reviewRouteSupervisorIssue(s,r,data)),
    confirm:(ticket:string,data=confirmation(),s=school,r=route)=>guarded(()=>actions().issueReviewedSupervisorGrant(s,r,ticket,data)),
    check:(ticket:string,s=school,r=route)=>guarded(()=>actions().checkReviewedSupervisorIssue(s,r,ticket)),
    lookup:(operation:string,s=school,r=route)=>guarded(()=>actions().checkKnownSupervisorIssue(s,r,operationForm(operation))),
    async render(issue=true,query:Query={}){
      return guarded(async()=>{
        const screen=load(resolve(web,path+(issue?'issue/':'')+'page.tsx')) as {
          default:(props:{params:Promise<{schoolId:string;routeId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
        };
        return renderToStaticMarkup(await screen.default({params:Promise.resolve({schoolId:school,routeId:route}),searchParams:Promise.resolve(query)}));
      });
    }};
}

async function reviewed(f:ReturnType<typeof fixture>){
  const review=await f.review();
  assert.equal(review.kind,'review');
  assert.equal(review.subject,subject);
  assert.ok(review.ticket);
  assert.ok(review.operationId);
  assert.ok(issueOperationId.safeParse(review.operationId).success);
  return {ticket:review.ticket,operationId:review.operationId};
}

test('issuance requires both exact supervisor authority and ordinary route scope, never lists members',async()=>{
  assert.ok(canIssueTransportSupervisor([manager,read]));
  assert.ok(canIssueTransportSupervisor([manager,'transport.routes.manage']));
  assert.ok(!canIssueTransportSupervisor([manager,assigned]));
  assert.ok(canReadTransportSupervisorOperation([manager,assigned]));
  assert.ok(!canReadTransportSupervisorOperation([read,assigned]));
  assert.ok(!canIssueTransportSupervisor([read,assigned]));
  const f=fixture();
  assert.match(await f.render(false),/Review or check a supervisor issuance operation/);
  const html=await f.render();
  assert.match(html,/Published route/);
  assert.match(html,/Exact account identifier/);
  assert.match(html,/Check known operation/);
  assert.doesNotMatch(html,/Grant supervisor access/);
  assert.deepEqual(f.calls,[directory,endpoint+'?limit=25',directory,endpoint+'?limit=1',prefix,directory]);
  const archived=fixture();archived.state.routeState='ARCHIVED';
  const recovery=await archived.render();
  assert.match(recovery,/New issuance unavailable/);assert.match(recovery,/Check known operation/);
  assert.doesNotMatch(recovery,/Exact account identifier/);
  const deniedFixture=fixture();deniedFixture.state.permissions=[manager,assigned];
  assert.match(await deniedFixture.render(false),/Review or check a supervisor issuance operation/);
  deniedFixture.calls.length=0;
  const managerOnly=await deniedFixture.render();
  assert.match(managerOnly,/New issuance unavailable/);assert.match(managerOnly,/Check known operation/);
  assert.doesNotMatch(managerOnly,/Synthetic published route|Exact account identifier|Grant supervisor access|Return to current grants/);
  assert.deepEqual(deniedFixture.calls,[directory]);
  const notManager=fixture();notManager.state.permissions=[read];
  await assert.rejects(notManager.render(),error=>error===denied);
  assert.equal((await deniedFixture.review()).kind,'stale');
  assert.deepEqual(deniedFixture.writes,[]);
  await assert.rejects(f.render(true,{subject:'not-in-url'}),error=>error===denied);
});

test('review mints exact operation and confirms one POST plus current issuer-bound GET',async()=>{
  const f=fixture(),{ticket,operationId}=await reviewed(f);
  assert.deepEqual(f.calls,[directory,prefix,endpoint+'?limit=1',directory]);
  assert.deepEqual(f.writes,[]);
  assert.ok(!ticket.includes(subject));
  f.calls.length=0;
  assert.equal((await f.confirm(ticket,confirmation('no'))).kind,'invalid');
  assert.deepEqual(f.calls,[]);
  assert.deepEqual(await f.confirm(ticket),{kind:'recorded',receipt:f.records.get(operationId)});
  assert.deepEqual(f.writes,[intent(operationId)]);
  assert.deepEqual(f.calls,[directory,prefix,endpoint+'?limit=1',directory,issues,
    directory,operationPath(operationId),directory]);
});

test('lost POST response is recovered by explicit exact read-only check; archive preserves known operation lookup',async()=>{
  const f=fixture(),{ticket,operationId}=await reviewed(f);
  f.state.postThrows=true;
  assert.equal((await f.confirm(ticket)).kind,'uncertain');
  assert.equal(f.records.size,1);
  assert.deepEqual(f.writes,[intent(operationId)]);
  f.calls.length=0;
  assert.deepEqual(await f.check(ticket),{kind:'recorded',receipt:f.records.get(operationId)});
  assert.deepEqual(f.calls,[directory,directory,operationPath(operationId),directory]);
  assert.equal(f.writes.length,1);
  const old=f.records.get(operationId)!;f.records.set(operationId,{...old,revoked:true});
  f.state.routeState='ARCHIVED';f.state.revision=4;
  f.calls.length=0;
  assert.deepEqual(await f.lookup(operationId),{kind:'recorded',receipt:{...old,revoked:true}});
  assert.deepEqual(f.calls,[directory,directory,operationPath(operationId),directory]);
  assert.equal(f.writes.length,1);
  assert.equal((await f.lookup(id(99))).kind,'uncertain');
  assert.equal(f.writes.length,1);
});

test('explicit old committed operation replay returns terminal recorded revocation, never claims a new grant',async()=>{
  const f=fixture(),{ticket,operationId}=await reviewed(f);
  assert.equal((await f.confirm(ticket)).kind,'recorded');
  const old=f.records.get(operationId)!;f.records.set(operationId,{...old,revoked:true});
  assert.deepEqual(await f.confirm(ticket),{kind:'recorded',receipt:{...old,revoked:true}});
  assert.deepEqual(f.writes,[intent(operationId),intent(operationId)]);
  assert.equal(f.records.size,1);
  const fresh=await reviewed(f);
  assert.notEqual(fresh.operationId,operationId);
  assert.equal((await f.confirm(fresh.ticket)).kind,'recorded');
  assert.equal(f.records.size,2);
  assert.notEqual(f.records.get(fresh.operationId)!.grantId,old.grantId);
  assert.deepEqual(await f.lookup(operationId),{kind:'recorded',receipt:{...old,revoked:true}});
});

test('invalid exact subjects, operations, duplicated fields and foreign origin make no API call',async()=>{
  assert.equal(known(subject+'\uD800').get('subject'),subject+'\uFFFD');
  assert.ok(activeIssueReceipt.safeParse({...legacyReceipt,subject:subject+'\uFFFD'}).success);
  for(const raw of ['', ' '+subject,subject+'\n',subject+'\u0000',subject+'\uD800',subject+'\u200F',subject+'\uFFFD']){
    assert.equal(knownIssueSubject.safeParse(raw).success,false);
    const f=fixture();assert.equal((await f.review(known(raw))).kind,'invalid');assert.deepEqual(f.calls,[]);
  }
  const f=fixture(),double=known();double.append('subject',subject);
  assert.equal((await f.review(double)).kind,'invalid');
  assert.equal((await f.lookup('not-an-operation')).kind,'invalid');
  assert.equal((await f.lookup(id(99).toUpperCase())).kind,'invalid');
  assert.equal((await f.lookup(id(99),school,route.toUpperCase())).kind,'invalid');
  assert.equal((await f.review(known(),school.toUpperCase(),route)).kind,'invalid');
  f.state.origin='https://foreign.invalid';
  assert.equal((await f.review()).kind,'invalid');
  assert.equal((await f.lookup(id(99))).kind,'invalid');
  assert.deepEqual(f.calls,[]);
});

test('lost authority, token transfer, stale or foreign route prevent POST; known recovery stays scope-bound',async()=>{
  for(const alter of [
    (f:ReturnType<typeof fixture>)=>{f.state.permissions=[read,assigned];},
    (f:ReturnType<typeof fixture>)=>{f.state.permissions=[manager,assigned];},
    (f:ReturnType<typeof fixture>)=>{f.state.token='new-session';},
    (f:ReturnType<typeof fixture>)=>{f.state.revision+=1;},
    (f:ReturnType<typeof fixture>)=>{f.state.routeState='ARCHIVED';},
    (f:ReturnType<typeof fixture>)=>{f.state.routeId=id(99);},
    (f:ReturnType<typeof fixture>)=>{f.state.managerStatus=403;},
  ]){
    const f=fixture(),{ticket}=await reviewed(f);alter(f);
    assert.equal((await f.confirm(ticket)).kind,'stale');
    assert.deepEqual(f.writes,[]);
  }
  const f=fixture(),{ticket,operationId}=await reviewed(f);
  assert.equal((await f.confirm(ticket,confirmation(),school,id(99))).kind,'stale');
  await assert.rejects(f.confirm(ticket,confirmation(),id(99),route),error=>error===denied);
  assert.deepEqual(f.writes,[]);
  assert.equal((await f.check(ticket,school,id(99))).kind,'stale');
  f.state.permissions=[read];
  assert.equal((await f.lookup(operationId)).kind,'stale');
  assert.deepEqual(f.writes,[]);
});

test('denied, uncommitted operation gives no receipt or automatic resend',async()=>{
  for(const status of [400,403,404,409]){
    const f=fixture(),{ticket,operationId}=await reviewed(f);f.state.postStatus=status;
    assert.equal((await f.confirm(ticket)).kind,'stale');
    assert.deepEqual(f.writes,[intent(operationId)]);
    assert.ok(!f.calls.includes(operationPath(operationId)));
    assert.equal((await f.check(ticket)).kind,'uncertain');
    assert.equal(f.records.size,0);assert.equal(f.writes.length,1);
  }
});

test('wrong operation, receipt subject, revision, grant ID or terminal regression never reports recorded success',async()=>{
  for(const alter of [
    (f:ReturnType<typeof fixture>)=>{f.state.postStatus=202;},
    (f:ReturnType<typeof fixture>)=>{f.state.postNoStore=false;},
    (f:ReturnType<typeof fixture>)=>{f.state.postTransform=row=>({...row,subject:'peer-account'});},
    (f:ReturnType<typeof fixture>)=>{f.state.postTransform=row=>({...row,operationId:row.operationId.toUpperCase()});},
    (f:ReturnType<typeof fixture>)=>{f.state.postTransform=row=>({...row,grantId:row.grantId.toUpperCase()});},
    (f:ReturnType<typeof fixture>)=>{f.state.postTransform=row=>({...row,operationId:id(99)});},
    (f:ReturnType<typeof fixture>)=>{f.state.postTransform=row=>({...row,expectedRouteRevision:4});},
    (f:ReturnType<typeof fixture>)=>{f.state.postTransform=row=>({...row,revoked:true});},
    (f:ReturnType<typeof fixture>)=>{f.state.postTransform=row=>({...row,extra:'unexpected'});},
    (f:ReturnType<typeof fixture>)=>{f.state.afterWritePermissions=[read];},
    (f:ReturnType<typeof fixture>)=>{f.state.readbackStatus=404;},
    (f:ReturnType<typeof fixture>)=>{f.state.readbackTransform=row=>({...row,grantId:row.grantId.toUpperCase()});},
    (f:ReturnType<typeof fixture>)=>{f.state.readbackTransform=row=>({...row,operationId:row.operationId.toUpperCase()});},
    (f:ReturnType<typeof fixture>)=>{f.state.readbackTransform=row=>({...row,grantId:id(99)});},
    (f:ReturnType<typeof fixture>)=>{f.state.readbackTransform=row=>({...row,operationId:id(99)});},
    (f:ReturnType<typeof fixture>)=>{f.state.readbackTransform=row=>({...row,subject:'peer-account'});},
    (f:ReturnType<typeof fixture>)=>{f.state.readbackTransform=row=>({...row,expectedRouteRevision:4});},
    (f:ReturnType<typeof fixture>)=>{f.state.readbackNoStore=false;},
    (f:ReturnType<typeof fixture>)=>{f.state.readbackThrows=true;},
  ]){
    const f=fixture(),{ticket,operationId}=await reviewed(f);alter(f);
    assert.equal((await f.confirm(ticket)).kind,'uncertain');
    assert.deepEqual(f.writes,[intent(operationId)]);
  }
  const f=fixture(),{ticket,operationId}=await reviewed(f);
  assert.equal((await f.confirm(ticket)).kind,'recorded');
  f.records.set(operationId,{...f.records.get(operationId)!,revoked:true});
  f.state.readbackTransform=row=>({...row,revoked:false});
  assert.equal((await f.confirm(ticket)).kind,'uncertain');
  assert.equal(f.records.size,1);
});

const customHeader=(headers:Record<string,string>):Wire=>(body,status)=>
  Response.json(body,{status,headers:{'Cache-Control':'no-store',...headers}});
const invalidCache=[
  'no-store, public','private="no-store"','private="field,no-store,field"',
  'no-store, s-maxage=0','no-store, max-age=60','no-store, stale-if-error=60',
  'no-store, no-store','no-store,','no-store, private, private','no-store, max-age="0"',
];
function oversizedWire(max:number,cancelled:()=>void):Wire{
  return (body,status)=>new Response(new ReadableStream<Uint8Array>({
    start(controller){
      controller.enqueue(new TextEncoder().encode(JSON.stringify(body)));
      controller.enqueue(new Uint8Array(max+1).fill(32));
    },
    cancel(){cancelled();},
  }),{status,headers:{'Cache-Control':'no-store','Content-Type':'application/json'}});
}
const invalidUtf8:Wire=(_body,status)=>new Response(new Uint8Array([0x7b,0x22,0xff]),{
  status,headers:{'Cache-Control':'no-store','Content-Type':'application/json'},
});
const duplicateField=(name:string,first:unknown):Wire=>(body,status)=>new Response(
  '{'+JSON.stringify(name)+':'+JSON.stringify(first)+','+JSON.stringify(body).slice(1),{
  status,headers:{'Cache-Control':'no-store','Content-Type':'application/json'},
});
const allowedPrivate=customHeader({'Cache-Control':'private, no-store, no-cache, max-age=0, must-revalidate','Age':'0'});

test('route and manager preflight reject ambiguous cache directives and malformed bounded JSON before any POST',async()=>{
  for(const cache of invalidCache){
    const f=fixture(),{ticket}=await reviewed(f);
    f.state.routeWire=customHeader({'Cache-Control':cache});
    assert.equal((await f.confirm(ticket)).kind,'stale');
    assert.deepEqual(f.writes,[]);
  }
  for(const wire of [customHeader({'Age':'12'}),customHeader({'Content-Length':'65537'}),
    customHeader({'Content-Encoding':'gzip'}),customHeader({'Content-Encoding':'identity','Content-Length':'1'}),
    customHeader({'Content-Range':'bytes 0-9/20'}),
    customHeader({'Content-Type':'application/json; charset=iso-8859-1'}),invalidUtf8,duplicateField('route',{})]){
    const f=fixture(),{ticket}=await reviewed(f);f.state.routeWire=wire;
    assert.equal((await f.confirm(ticket)).kind,'stale');
    assert.deepEqual(f.writes,[]);
  }
  const large=fixture(),{ticket}=await reviewed(large);let cancelled=false;
  large.state.routeWire=oversizedWire(65536,()=>{cancelled=true;});
  assert.equal((await large.confirm(ticket)).kind,'stale');
  assert.ok(cancelled);
  assert.deepEqual(large.writes,[]);
  const blocked=fixture(),review=await reviewed(blocked);
  blocked.state.managerWire=customHeader({'Cache-Control':'no-store, public'});
  assert.equal((await blocked.confirm(review.ticket)).kind,'stale');
  assert.deepEqual(blocked.writes,[]);
});

test('receipt and scoped readback reject malformed private wire data after exactly one attempted POST',async()=>{
  const malformed=[...invalidCache.map(cache=>customHeader({'Cache-Control':cache})),
    customHeader({'Age':'1'}),customHeader({'Content-Length':'4097'}),
    customHeader({'Content-Length':'1'}),customHeader({'Content-Range':'bytes 0-9/20'}),invalidUtf8,
    duplicateField('subject','peer')];
  for(const wire of malformed){
    const f=fixture(),review=await reviewed(f);f.state.postWire=wire;
    assert.equal((await f.confirm(review.ticket)).kind,'uncertain');
    assert.deepEqual(f.writes,[intent(review.operationId)]);
    assert.ok(!f.calls.includes(operationPath(review.operationId)));
    const after=fixture(),r=await reviewed(after);after.state.readbackWire=wire;
    assert.equal((await after.confirm(r.ticket)).kind,'uncertain');
    assert.deepEqual(after.writes,[intent(r.operationId)]);
    assert.ok(after.calls.includes(operationPath(r.operationId)));
  }
  for(const stage of ['postWire','readbackWire'] as const){
    const f=fixture(),review=await reviewed(f);let cancelled=false;
    f.state[stage]=oversizedWire(4096,()=>{cancelled=true;});
    assert.equal((await f.confirm(review.ticket)).kind,'uncertain');
    assert.ok(cancelled);
    assert.deepEqual(f.writes,[intent(review.operationId)]);
  }
  const f=fixture();f.state.routeWire=allowedPrivate;f.state.managerWire=allowedPrivate;
  f.state.postWire=allowedPrivate;f.state.readbackWire=allowedPrivate;
  const review=await reviewed(f);
  assert.equal((await f.confirm(review.ticket)).kind,'recorded');
  assert.deepEqual(f.writes,[intent(review.operationId)]);
});

test('manager-only issuer recovery after route read revoked or archived does not discover routes or grant list',async()=>{
  const f=fixture(),{ticket,operationId}=await reviewed(f);
  assert.equal((await f.confirm(ticket)).kind,'recorded');
  const old=f.records.get(operationId)!;
  f.records.set(operationId,{...old,revoked:true});
  f.state.permissions=[manager];f.state.routeState='ARCHIVED';f.calls.length=0;
  const recovery=await f.render();
  assert.match(recovery,/Check known operation/);
  assert.doesNotMatch(recovery,/Synthetic published route|Exact account identifier|Grant supervisor access/);
  assert.deepEqual(f.calls,[directory]);
  f.calls.length=0;
  assert.deepEqual(await f.check(ticket),{kind:'recorded',receipt:{...old,revoked:true}});
  assert.deepEqual(f.calls,[directory,directory,operationPath(operationId),directory]);
  f.calls.length=0;
  assert.deepEqual(await f.lookup(operationId),{kind:'recorded',receipt:{...old,revoked:true}});
  assert.deepEqual(f.calls,[directory,directory,operationPath(operationId),directory]);
  f.state.readbackStatus=403;f.calls.length=0;
  const deniedResult=await f.lookup(operationId);
  assert.equal(deniedResult.kind,'uncertain');assert.ok(!('receipt'in deniedResult));
  assert.deepEqual(f.calls,[directory,directory,operationPath(operationId)]);
  f.state.readbackStatus=200;
  assert.equal((await f.lookup(id(99))).kind,'uncertain');
  await assert.rejects(f.lookup(operationId,id(99),route),error=>error===denied);
  assert.equal((await f.confirm(ticket)).kind,'stale');
  assert.equal(f.writes.length,1);
});
test('strict canonical route and nested stop proof rejects uppercase identifiers and unknown fields before POST',async()=>{
  const stop={id:id(88),position:1,label:'Synthetic stop',pickup:'08:00',dropOff:null};
  const valid=fixture();valid.state.routeWire=(body,status)=>Response.json({...body as object,stops:[stop]},{status,headers:{'Cache-Control':'no-store'}});
  const good=await reviewed(valid);assert.equal((await valid.confirm(good.ticket)).kind,'recorded');
  assert.equal(valid.writes.length,1);
  for(const wire of [
    (body:unknown,status:number)=>Response.json({...body as {route:Record<string,unknown>},route:{...(body as {route:Record<string,unknown>}).route,id:route.toUpperCase()}},{status,headers:{'Cache-Control':'no-store'}}),
    (body:unknown,status:number)=>Response.json({...body as object,stops:[{...stop,id:stop.id.toUpperCase()}]},{status,headers:{'Cache-Control':'no-store'}}),
    (body:unknown,status:number)=>Response.json({...body as object,stops:[{...stop,unexpected:'private'}]},{status,headers:{'Cache-Control':'no-store'}}),
  ]){
    const f=fixture(),{ticket}=await reviewed(f);f.state.routeWire=wire;
    assert.equal((await f.confirm(ticket)).kind,'stale');assert.deepEqual(f.writes,[]);
  }
});

test('ordinary route read loss during final new issuance preflight prevents POST; loss after commit keeps recovery available',async()=>{
  const f=fixture(),{ticket}=await reviewed(f);
  f.calls.length=0;f.state.preflightPermissions=[manager];
  assert.equal((await f.confirm(ticket)).kind,'stale');assert.deepEqual(f.writes,[]);
  assert.deepEqual(f.calls,[directory,prefix,endpoint+'?limit=1',directory]);
  const committed=fixture(),review=await reviewed(committed);committed.state.afterWritePermissions=[manager];
  assert.deepEqual(await committed.confirm(review.ticket),{kind:'recorded',receipt:committed.records.get(review.operationId)});
  assert.equal(committed.writes.length,1);
});

test('partial or duplicate current membership is not a receipt or issuance authority',async()=>{
  for(const field of ['memberPartial','memberDuplicate'] as const){
    const f=fixture();f.state[field]=true;
    await assert.rejects(f.render(),error=>error===denied);
    await assert.rejects(f.lookup(id(99)),error=>error===denied);
    await assert.rejects(f.review(),error=>error===denied);
    assert.deepEqual(f.calls,[directory,directory,directory]);
    assert.deepEqual(f.writes,[]);
  }
});
