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
import {CLASS_STAFF_INSPECTION_GRANTS} from '../lib/class-staff-inspection-contracts.ts';
import type {ClassStaffChangeReceipt,StoredClassStaffState} from '../lib/class-staff-reviewed-contracts.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'67284575-428b-45cd-b2ac-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-class-school',displayName:'Synthetic school'};
const year={id:id(2),label:'Synthetic academic year',startsOn:'2031-01-01',endsOn:'2031-12-31'};
const cls={id:id(3),yearId:year.id,label:'Synthetic class',section:'A'};
const scope={school:school.id,year:year.id,cls:cls.id};
const directory='/api/v1/me/schools',years='/api/v1/schools/'+school.id+'/academic-years',classes=years+'/'+year.id+'/classes';
const endpoint=classes+'/'+cls.id+'/staff',exact=endpoint+'/inspection';
const academicPage='/workspace/'+school.id+'/academics';
const view='app/workspace/[schoolId]/academics/class-staff/';
const origin='https://eduverse.invalid',apiOrigin='https://api.invalid';
const secret=new Uint8Array(32).fill(8);
const denied=new Error('Synthetic not found');
const account='synthetic-known<account>';
type Query=Record<string,string|string[]|undefined>;
type Check={kind:string;subject?:string;message?:string;record?:unknown};
type Wire=(body:unknown,status:number)=>Response;
const form=(subject=account)=>{const data=new FormData();data.append('subject',subject);return data;};
const assignment=(n:number)=>({subject:'synthetic-staff-'+String(n).padStart(2,'0'),canMarkAttendance:n%2===0});
const defaultPage=[assignment(1),assignment(2)];

const reviewed=endpoint+'/reviewed',inspection=reviewed+'/inspection';
const grants=[...CLASS_STAFF_INSPECTION_GRANTS,'students.read','attendance.read','attendance.manage'];
const input=(name:string,value:string)=>{const data=new FormData();data.append(name,value);return data;};
const desired=(state:StoredClassStaffState)=>input('desired',state);
const confirm=input('confirmed','yes');

function fixture(){
  const calls:{path:string;method:string;query:Record<string,string>;body?:unknown}[]=[],cache=new Map<string,Record<string,unknown>>();
  const guardFailures:unknown[]=[],operations=new Map<string,ClassStaffChangeReceipt>();
  const state={permissions:[...grants],session:'synthetic-session',signedIn:true,origin,enabled:true,expectedSubject:account,receiptStatus:200,
    snapshot:{revision:0,state:'ABSENT' as StoredClassStaffState},dropPost:false,
    memberPartial:false,memberDuplicate:false,partialAfterPost:false,duplicateAfterPost:false,
    inspectWire:null as Wire|null,postWire:null as Wire|null,receiptWire:null as Wire|null};
  const redirects:string[]=[];
  const privateJson=(body:unknown,status=200)=>Response.json(body,{status,headers:{'Cache-Control':'no-store'}});
  const fetchFixture:typeof fetch=async(input,init)=>{
    try{
      assert.ok(input instanceof URL);assert.equal(input.origin,apiOrigin);
      assert.equal(init?.cache,'no-store');assert.equal(init?.redirect,'error');
      assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+state.session);
      const path=input.pathname,query=Object.fromEntries(input.searchParams),method=init?.method??'GET';
      const body=method==='POST'?JSON.parse(String(init?.body)):undefined;
      if(method==='GET')assert.equal(init?.body,undefined);
      calls.push({path,method,query,body});
      if(path===directory){
        assert.equal(method,'GET');
        const member={...school,permissions:state.permissions};
        if(state.memberPartial||(state.partialAfterPost&&operations.size))return Response.json([member],{
          status:206,headers:{'Content-Range':'items 0-0/2'}});
        return Response.json(state.memberDuplicate||(state.duplicateAfterPost&&operations.size)?[member,member]:[member]);
      }
      if(path===years){assert.equal(method,'GET');return Response.json([year]);}
      if(path===classes){assert.equal(method,'GET');return Response.json([cls]);}
      if(path===endpoint){assert.equal(method,'GET');assert.deepEqual(query,{limit:'25'});return privateJson(defaultPage);}
      if(path===exact){assert.equal(method,'GET');assert.deepEqual(query,{subject:account});return privateJson({assigned:false,canMarkAttendance:false});}
      if(path===inspection){
        assert.equal(method,'GET');assert.deepEqual(query,{subject:state.expectedSubject});
        if(!state.enabled)return privateJson({},404);
        return state.inspectWire?state.inspectWire(state.snapshot,200):privateJson(state.snapshot);
      }
      if(path===reviewed){
        assert.equal(method,'POST');assert.deepEqual(query,{});
        assert.equal(body.subject,state.expectedSubject);assert.match(body.operationId,/^[a-f0-9-]{36}$/);
        const row=operations.get(body.operationId);
        if(row)return privateJson(row);
        assert.deepEqual(body,{operationId:body.operationId,subject:state.expectedSubject,expectedRevision:state.snapshot.revision,
          expectedState:state.snapshot.state,desiredState:body.desiredState});
        assert.notEqual(body.expectedState,body.desiredState);
        const receipt:ClassStaffChangeReceipt={...body,resultRevision:body.expectedRevision+1};
        operations.set(body.operationId,receipt);
        state.snapshot={state:receipt.desiredState,revision:receipt.resultRevision};
        if(state.dropPost)return Promise.reject(new Error('Interrupted after commit'));
        return state.postWire?state.postWire(receipt,201):privateJson(receipt,201);
      }
      assert.ok(path.startsWith(reviewed+'/'),'Unexpected request: '+path);
      assert.equal(method,'GET');assert.deepEqual(query,{});
      const operation=operations.get(path.slice(reviewed.length+1));
      if(!operation||!state.enabled)return privateJson({},404);
      if(state.receiptStatus!==200)return privateJson({},state.receiptStatus);
      return state.receiptWire?state.receiptWire(operation,200):privateJson(operation);
    }catch(cause){guardFailures.push(cause);throw cause;}
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);if(cached)return cached;
    const compiled=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,
        ignoreDeprecations:'6.0'}});
    assert.deepEqual(compiled.diagnostics,[]);
    const mod={exports:{}};cache.set(file,mod.exports);
    const importer=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(to:string)=>{redirects.push(to);throw denied;}};
      if(name==='next/headers')return {headers:async()=>new Headers({origin:state.origin})};
      if(name==='next/link')return ({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children);
      if(name.endsWith('.module.css'))return {};
      if(!name.startsWith('.'))return external(name);
      const filePath=resolve(dirname(file),name);
      if(filePath===resolve(web,'lib/auth'))return {sessionToken:async()=>state.signedIn?state.session:undefined,appOrigin:()=>origin,key:()=>secret};
      if(filePath===resolve(web,'app/workspace/[schoolId]/academics/form'))return {AcademicForm:()=>null};
      if(filePath===resolve(web,'app/workspace/[schoolId]/my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      return load([filePath,filePath+'.ts',filePath+'.tsx'].find(existsSync)??filePath);
    };
    compileFunction(compiled.outputText,['require','module','exports','fetch','process'],{filename:file})(
      importer,mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:apiOrigin}});
    return mod.exports;
  }
  const actions=()=>load(resolve(web,view+'reviewed-actions.ts')) as typeof import('../app/workspace/[schoolId]/academics/class-staff/reviewed-actions.ts');
  return {state,calls,operations,guardFailures,actions,
    posts:()=>calls.filter(row=>row.method==='POST'),
    async render(){
      const page=load(resolve(web,view+'page.tsx')) as {
        default:(props:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
      };
      return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:school.id}),
        searchParams:Promise.resolve({year:year.id,class:cls.id})}));
    },
    probe:(data=form())=>actions().probeReviewedClassStaff(scope,data),
    async review(next:StoredClassStaffState='VIEW'){
      const a=await actions().probeReviewedClassStaff(scope,form());assert.equal(a.kind,'inspected');
      const b=await actions().reviewClassStaffChange(scope,a.ticket,desired(next));assert.equal(b.kind,'reviewed');return b;
    }};
}

test('default disabled shows only read-only checks and never a write or broad account discovery',async()=>{
  const f=fixture();f.state.enabled=false;
  const html=await f.render();
  assert.match(html,/Check a known account/);
  assert.match(html,/Check reviewed assignment/);
  assert.doesNotMatch(html,/Apply reviewed change|Review selected change|Desired recorded state/);
  assert.equal((await f.probe()).kind,'unavailable');
  assert.equal(f.posts().length,0);assert.deepEqual(f.guardFailures,[]);
});

test('exact active-member proof presents only actual non-no-op permission-bounded choices',async()=>{
  const f=fixture();const a=await f.probe();assert.equal(a.kind,'inspected');
  assert.deepEqual(a.choices,['VIEW','MARK']);assert.deepEqual(a.snapshot,{revision:0,state:'ABSENT'});
  f.state.permissions=f.state.permissions.filter(g=>g!=='attendance.manage');
  const b=await f.probe();assert.equal(b.kind,'inspected');assert.deepEqual(b.choices,['VIEW']);
  f.state.snapshot={revision:8,state:'VIEW'};f.state.permissions=f.state.permissions.filter(g=>g!=='attendance.read');
  const c=await f.probe();assert.equal(c.kind,'inspected');assert.deepEqual(c.choices,['ABSENT']);
  assert.equal(f.posts().length,0);assert.deepEqual(f.guardFailures,[]);
});

test('manual malformed identifiers or foreign origin never query another account or API',async()=>{
  const f=fixture();const repeated=form();repeated.append('subject',account);
  for(const bad of [repeated,form(''),form(account+'\uD800'),form(account+'\uFFFD'),form(' '+account)]){
    assert.equal((await f.probe(bad)).kind,'invalid');
  }
  f.state.origin='https://foreign.invalid';assert.equal((await f.probe()).kind,'invalid');
  assert.deepEqual(f.calls,[]);assert.deepEqual(f.guardFailures,[]);
});

test('exact reviewed assign then revoke creates distinct historical revisions and manual recovery never mutates',async()=>{
  const f=fixture(),r=await f.review('MARK');
  const a=await f.actions().confirmClassStaffChange(scope,r.ticket,confirm);
  assert.equal(a.kind,'recorded');assert.deepEqual(a.receipt,{operationId:r.operationId,subject:account,expectedRevision:0,
    expectedState:'ABSENT',desiredState:'MARK',resultRevision:1});
  const next=await f.review('ABSENT');assert.notEqual(next.operationId,r.operationId);
  const b=await f.actions().confirmClassStaffChange(scope,next.ticket,confirm);
  assert.equal(b.kind,'recorded');assert.equal(b.receipt.resultRevision,2);assert.equal(b.receipt.desiredState,'ABSENT');
  const old=await f.actions().checkKnownClassStaffOperation(scope,input('operation',r.operationId));
  assert.deepEqual(old,a);assert.equal(f.posts().length,2);assert.deepEqual(f.guardFailures,[]);
});

test('stale revision even when state appears unchanged never triggers POST or silently refreshes review',async()=>{
  const f=fixture(),r=await f.review();f.state.snapshot={revision:2,state:'ABSENT'};
  assert.equal((await f.actions().confirmClassStaffChange(scope,r.ticket,confirm)).kind,'unavailable');
  assert.equal(f.posts().length,0);assert.deepEqual(f.guardFailures,[]);
});

test('loss of current manager or action grant, wrong scope/session proof and missing confirmation fail before POST',async()=>{
  for(const permission of ['schools.roles.manage','attendance.read']){
    const f=fixture(),r=await f.review();
    f.state.permissions=f.state.permissions.filter(g=>g!==permission);
    assert.equal((await f.actions().confirmClassStaffChange(scope,r.ticket,confirm)).kind,'unavailable');
    assert.equal(f.posts().length,0);assert.deepEqual(f.guardFailures,[]);
  }
  const f=fixture(),r=await f.review();
  assert.equal((await f.actions().confirmClassStaffChange(scope,r.ticket,new FormData())).kind,'invalid');
  const before=f.calls.length;
  assert.equal((await f.actions().confirmClassStaffChange({...scope,school:school.id.toUpperCase()},r.ticket,confirm)).kind,'invalid');
  assert.equal(f.calls.length,before);
  assert.equal((await f.actions().confirmClassStaffChange({...scope,cls:id(99)},r.ticket,confirm)).kind,'unavailable');
  f.state.session='other-session';assert.equal((await f.actions().confirmClassStaffChange(scope,r.ticket,confirm)).kind,'unavailable');
  assert.equal(f.posts().length,0);assert.deepEqual(f.guardFailures,[]);
});

test('interrupted commit returns uncertainty; same ticket manual and known-id GET recover without resend',async()=>{
  const f=fixture(),r=await f.review();f.state.dropPost=true;
  assert.equal((await f.actions().confirmClassStaffChange(scope,r.ticket,confirm)).kind,'uncertain');
  assert.equal(f.posts().length,1);
  const a=await f.actions().checkReviewedClassStaff(scope,r.ticket);
  assert.equal(a.kind,'recorded');
  const b=await f.actions().checkKnownClassStaffOperation(scope,input('operation',r.operationId));
  assert.deepEqual(b,a);
  assert.equal(f.posts().length,1);assert.deepEqual(f.guardFailures,[]);
});

test('wrong state/revision, mismatched or cached receipt is never positive, no automatic resend',async()=>{
  for(const wire of [
    (body:unknown,status:number)=>privateWire({...body as ClassStaffChangeReceipt,resultRevision:99},status),
    (body:unknown,status:number)=>privateWire({...body as ClassStaffChangeReceipt,subject:'peer'},status),
    (body:unknown,status:number)=>Response.json(body,{status,headers:{'Cache-Control':'no-store, public'}}),
    (body:unknown,status:number)=>Response.json(body,{status,headers:{'Cache-Control':'no-store','Content-Encoding':'gzip'}}),
    (body:unknown,status:number)=>Response.json(body,{status,headers:{'Cache-Control':'no-store','Content-Encoding':'identity','Content-Length':'1'}}),
    (body:unknown,status:number)=>Response.json(body,{status,headers:{'Cache-Control':'no-store','Content-Length':'1'}}),
  ]){
    for(const stage of ['postWire','receiptWire'] as const){
      const f=fixture(),r=await f.review();f.state[stage]=wire;
      assert.equal((await f.actions().confirmClassStaffChange(scope,r.ticket,confirm)).kind,'uncertain');
      assert.equal(f.posts().length,1);assert.deepEqual(f.guardFailures,[]);
    }
  }
});
function privateWire(value:unknown,status:number){return Response.json(value,{status,headers:{'Cache-Control':'no-store'}});}

test('invalid capability inspection cannot expose choices or issue a write',async()=>{
  for(const wire of [
    (_body:unknown,status:number)=>privateWire({revision:0,state:'ABSENT',subject:'peer'},status),
    (_body:unknown,status:number)=>new Response('{"revision":0,"revision":2,"state":"ABSENT"}',{status,headers:{'Content-Type':'application/json','Cache-Control':'no-store'}}),
    (body:unknown,status:number)=>Response.json(body,{status,headers:{'Cache-Control':'no-store, public'}}),
    (body:unknown,status:number)=>Response.json(body,{status,headers:{'Cache-Control':'no-store','Content-Encoding':'gzip','Content-Length':'1'}}),
    (body:unknown,status:number)=>Response.json(body,{status,headers:{'Cache-Control':'no-store','Content-Encoding':'gzip'}}),
    (body:unknown,status:number)=>Response.json(body,{status,headers:{'Cache-Control':'no-store','Content-Encoding':'identity','Content-Length':'1'}}),
    (body:unknown,status:number)=>Response.json(body,{status,headers:{'Cache-Control':'no-store','Content-Length':'1'}}),
  ]){
    const f=fixture();f.state.inspectWire=wire;
    assert.equal((await f.probe()).kind,'unavailable');assert.equal(f.posts().length,0);assert.deepEqual(f.guardFailures,[]);
  }
});

test('noncanonical or nil scope and uppercase operation identifiers make no reviewed request',async()=>{
  const f=fixture();
  for(const raw of [{...scope,school:scope.school.toUpperCase()},{...scope,year:scope.year.toUpperCase()},
    {...scope,cls:scope.cls.toUpperCase()},{...scope,cls:'00000000-0000-0000-0000-000000000000'}]){
    assert.equal((await f.actions().probeReviewedClassStaff(raw,form())).kind,'invalid');
    assert.equal((await f.actions().confirmClassStaffChange(raw,'untrusted-ticket',confirm)).kind,'invalid');
    assert.equal((await f.actions().checkKnownClassStaffOperation(raw,input('operation',id(4)))).kind,'invalid');
  }
  assert.equal((await f.actions().checkKnownClassStaffOperation(scope,input('operation',id(4).toUpperCase()))).kind,'invalid');
  assert.equal((await f.actions().checkKnownClassStaffOperation(scope,input('operation','00000000-0000-0000-0000-000000000000'))).kind,'invalid');
  assert.deepEqual(f.calls,[]);assert.deepEqual(f.guardFailures,[]);
});

test('partial or duplicate current membership cannot authorize reads or writes and cannot report a receipt',async()=>{
  for(const field of ['memberPartial','memberDuplicate'] as const){
    const f=fixture(),r=await f.review();f.state[field]=true;f.calls.length=0;
    assert.equal((await f.probe()).kind,'unavailable');
    assert.equal((await f.actions().confirmClassStaffChange(scope,r.ticket,confirm)).kind,'unavailable');
    const found=await f.actions().checkKnownClassStaffOperation(scope,input('operation',r.operationId));
    assert.equal(found.kind,'unavailable');assert.ok(!('receipt'in found));
    assert.deepEqual(f.calls.map(row=>row.path),[directory,directory,directory]);
    assert.equal(f.posts().length,0);assert.deepEqual(f.guardFailures,[]);
  }
  for(const field of ['partialAfterPost','duplicateAfterPost'] as const){
    const f=fixture(),r=await f.review();f.state[field]=true;
    const result=await f.actions().confirmClassStaffChange(scope,r.ticket,confirm);
    assert.equal(result.kind,'uncertain');assert.ok(!('receipt'in result));
    assert.equal(f.posts().length,1);assert.equal(f.operations.size,1);
    assert.ok(!f.calls.some(row=>row.path===reviewed+'/'+r.operationId));assert.deepEqual(f.guardFailures,[]);
  }
});

test('literal replacement character is a distinct recorded historical subject only, never a manual input alias or matched review',async()=>{
  const f=fixture(),r=await f.review();
  f.state.receiptWire=(body,status)=>privateWire({...body as ClassStaffChangeReceipt,subject:account+'\uFFFD'},status);
  const result=await f.actions().confirmClassStaffChange(scope,r.ticket,confirm);
  assert.equal(result.kind,'uncertain');assert.equal(f.posts().length,1);
  assert.equal((await f.actions().checkReviewedClassStaff(scope,r.ticket)).kind,'uncertain');
  const literal:ClassStaffChangeReceipt={operationId:id(88),subject:account+'\uFFFD',expectedRevision:0,
    expectedState:'ABSENT',desiredState:'VIEW',resultRevision:1};
  f.operations.set(literal.operationId,literal);f.state.receiptWire=null;
  assert.deepEqual(await f.actions().checkKnownClassStaffOperation(scope,input('operation',literal.operationId)),
    {kind:'recorded',receipt:literal});
  f.calls.length=0;
  assert.equal((await f.probe(form(account+'\uD800'))).kind,'invalid');
  assert.equal((await f.probe(form(account+'\uFFFD'))).kind,'invalid');
  assert.deepEqual(f.calls,[]);assert.deepEqual(f.guardFailures,[]);
});

test('strict identity DTO with exact declared UTF-8 length is accepted throughout',async()=>{
  const valid:Wire=(body,status)=>{
    const raw=JSON.stringify(body);
    return new Response(raw,{status,headers:{'Cache-Control':'no-store','Content-Type':'application/json',
      'Content-Encoding':'identity','Content-Length':String(new TextEncoder().encode(raw).length)}});
  };
  const f=fixture();f.state.inspectWire=valid;f.state.postWire=valid;f.state.receiptWire=valid;
  const r=await f.review();assert.equal((await f.actions().confirmClassStaffChange(scope,r.ticket,confirm)).kind,'recorded');
  assert.equal(f.posts().length,1);assert.deepEqual(f.guardFailures,[]);
});

test('literal question-mark subject is exact; malformed UTF-16 FormData cannot alias that valid account',async()=>{
  const f=fixture(),literal=account+'?';f.state.expectedSubject=literal;
  const malformed=form(account+'\uD800');
  assert.equal(malformed.get('subject'),account+'\uFFFD');
  assert.equal((await f.probe(malformed)).kind,'invalid');
  assert.equal((await f.probe(form(account+'\uFFFD'))).kind,'invalid');
  assert.deepEqual(f.calls,[]);
  const seen=await f.probe(form(literal));assert.equal(seen.kind,'inspected');assert.equal(seen.subject,literal);
  const selected=await f.actions().reviewClassStaffChange(scope,seen.ticket,desired('VIEW'));
  assert.equal(selected.kind,'reviewed');assert.equal(selected.subject,literal);
  const result=await f.actions().confirmClassStaffChange(scope,selected.ticket,confirm);
  assert.equal(result.kind,'recorded');assert.equal(result.receipt.subject,literal);
  assert.equal(f.posts().length,1);assert.deepEqual(f.guardFailures,[]);
});

test('no-op is not reviewable and a committed review cannot POST again merely because its historical receipt exists',async()=>{
  const f=fixture(),seen=await f.probe();assert.equal(seen.kind,'inspected');
  assert.equal((await f.actions().reviewClassStaffChange(scope,seen.ticket,desired('ABSENT'))).kind,'unavailable');
  assert.deepEqual(f.posts(),[]);
  const reviewed=await f.actions().reviewClassStaffChange(scope,seen.ticket,desired('VIEW'));assert.equal(reviewed.kind,'reviewed');
  const recorded=await f.actions().confirmClassStaffChange(scope,reviewed.ticket,confirm);assert.equal(recorded.kind,'recorded');
  assert.equal((await f.actions().confirmClassStaffChange(scope,reviewed.ticket,confirm)).kind,'unavailable');
  assert.equal(f.posts().length,1);
  assert.deepEqual(await f.actions().checkReviewedClassStaff(scope,reviewed.ticket),recorded);
  assert.deepEqual(await f.actions().checkKnownClassStaffOperation(scope,input('operation',reviewed.operationId)),recorded);
  assert.equal(f.posts().length,1);assert.deepEqual(f.guardFailures,[]);
});

test('exact operation denied or wrong receipt operation never reveals a historical transition or resends a change',async()=>{
  const f=fixture(),r=await f.review();
  const first=await f.actions().confirmClassStaffChange(scope,r.ticket,confirm);assert.equal(first.kind,'recorded');
  for(const status of [403,404]){
    f.state.receiptStatus=status;
    for(const check of [()=>f.actions().checkReviewedClassStaff(scope,r.ticket),()=>f.actions().checkKnownClassStaffOperation(scope,input('operation',r.operationId))]){
      const result=await check();assert.equal(result.kind,'uncertain');assert.ok(!('receipt'in result));
    }
  }
  f.state.receiptStatus=200;
  f.state.receiptWire=(body,status)=>privateWire({...body as ClassStaffChangeReceipt,operationId:id(99)},status);
  const wrong=await f.actions().checkKnownClassStaffOperation(scope,input('operation',r.operationId));
  assert.equal(wrong.kind,'uncertain');assert.ok(!('receipt'in wrong));
  f.state.receiptWire=null;
  assert.deepEqual(await f.actions().checkKnownClassStaffOperation(scope,input('operation',r.operationId)),first);
  assert.equal(f.posts().length,1);assert.deepEqual(f.guardFailures,[]);
});
