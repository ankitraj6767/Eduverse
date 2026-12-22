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
import type {CampusGrantFlag} from '../lib/campus-grant-operation-contracts.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'67284575-428b-45cd-b2ac-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'fixture-school',displayName:'Synthetic school'},campus=id(2),grant=id(3),subject='known-account<synthetic>';
const directory='/api/v1/me/schools',base='/api/v1/schools/'+school.id+'/campuses/'+campus;
const reviewPath=base+'/access-grant-review',issuePath=base+'/access-grants',intentPath=base+'/access-grant-receipt';
const recordPath=(id:string)=>issuePath+'/'+id;
const deny=new Error('Synthetic not found'),denied=deny;
const origin='https://eduverse.invalid',apiOrigin='https://api.invalid',secret=new Uint8Array(32).fill(9);
const view='app/workspace/[schoolId]/campus-grant-operations/';
const manager='campus_access.grants.manage';
type Wire=(body:unknown,status:number)=>Response;
const issueForm=(account=subject,where=campus)=>{const f=new FormData();f.append('campus',where);f.append('subject',account);return f;};
const grantForm=(id=grant,where=campus)=>{const f=new FormData();f.append('campus',where);f.append('grant',id);return f;};
const confirm=(value='yes')=>{const f=new FormData();f.append('confirmed',value);return f;};
const fingerprint='a'.repeat(64),changedFingerprint='b'.repeat(64);
type Intent={subject:string;operationId:string;reviewFingerprint:string};
function fixture(){
  const calls:{path:string;method:string;body?:unknown}[]=[],cache=new Map<string,Record<string,unknown>>();
  const guardFailures:unknown[]=[],mutations:{method:string;body:unknown}[]=[],records=new Map<string,CampusGrantFlag>();
  const stored=new Map<string,Intent>(),reviews=new Map<string,string>();
  const state={permissions:[manager],session:'synthetic-session',signedIn:true,origin,memberPartial:false,memberDuplicate:false,
    fingerprint,reviewStatus:200,issueStatus:null as number|null,intentStatus:200,knownStatus:200,revokeStatus:200,
    reviewWire:null as Wire|null,issueWire:null as Wire|null,intentWire:null as Wire|null,knownWire:null as Wire|null,revokeWire:null as Wire|null,
    dropIssue:false,dropRevoke:false,afterWritePermissions:null as string[]|null};
  const redirects:string[]=[];
  const privateJson=(body:unknown,status=200)=>Response.json(body,{status,headers:{'Cache-Control':'no-store'}});
  const fetchFixture:typeof fetch=async(input,init)=>{
    try{
      assert.ok(input instanceof URL);assert.equal(input.origin,apiOrigin);assert.equal(input.search,'');
      assert.equal(init?.cache,'no-store');assert.equal(init?.redirect,'error');
      assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+state.session);
      const path=input.pathname,method=init?.method??'GET',body=init?.body===undefined?undefined:JSON.parse(String(init.body));
      calls.push({path,method,body});
      if(path===directory){
        assert.equal(method,'GET');assert.equal(body,undefined);
        const row={...school,permissions:mutations.length&&state.afterWritePermissions?state.afterWritePermissions:state.permissions};
        if(state.memberPartial)return Response.json([row],{status:206,headers:{'Content-Range':'items 0-0/2'}});
        return Response.json(state.memberDuplicate?[row,row]:[row]);
      }
      if(path===reviewPath){
        assert.equal(method,'POST');assert.deepEqual(Object.keys(body).sort(),['operationId','subject']);assert.equal(body.subject,subject);
        assert.match(body.operationId,/^[a-f0-9-]{36}$/);
        if(state.reviewStatus!==200)return privateJson({},state.reviewStatus);
        reviews.set(body.operationId,state.fingerprint);
        const row={reviewFingerprint:state.fingerprint};
        return state.reviewWire?state.reviewWire(row,200):privateJson(row);
      }
      if(path===issuePath||path===intentPath){
        assert.equal(method,'POST');assert.deepEqual(Object.keys(body).sort(),['operationId','reviewFingerprint','subject']);assert.equal(body.subject,subject);
        assert.match(body.operationId,/^[a-f0-9-]{36}$/);
        if(path===intentPath){
          const old=stored.get(body.operationId);
          if(!old||state.intentStatus!==200)return privateJson({},old?state.intentStatus:404);
          assert.deepEqual(body,old);const row=records.get(body.operationId)!;
          return state.intentWire?state.intentWire(row,200):privateJson(row);
        }
        mutations.push({method,body});assert.equal(body.reviewFingerprint,reviews.get(body.operationId));
        const old=records.get(body.operationId),status=state.issueStatus??(old?200:201);
        if(status>=400)return privateJson({},status);
        const row=old??{id:body.operationId,revoked:false};
        if(!old&&status===201){records.set(row.id,row);stored.set(row.id,body);}
        if(state.dropIssue)return Promise.reject(new Error('Interrupted issue response'));
        return state.issueWire?state.issueWire(row,status):privateJson(row,status);
      }
      assert.ok(path.startsWith(issuePath+'/'),'Unexpected native data or discovery request: '+path);
      const remainder=path.slice(issuePath.length+1),revocation=remainder.endsWith('/revocation');
      const grantId=revocation?remainder.slice(0,-'/revocation'.length):remainder;
      assert.match(grantId,/^[a-f0-9-]{36}$/);assert.equal(body,undefined);
      const row=records.get(grantId);
      if(!row)return privateJson({},404);
      if(revocation){
        assert.equal(method,'PUT');mutations.push({method,body});if(state.revokeStatus!==200)return privateJson({},state.revokeStatus);
        const flag={...row,revoked:true};records.set(grantId,flag);
        if(state.dropRevoke)return Promise.reject(new Error('Interrupted revoke response'));
        return state.revokeWire?state.revokeWire(flag,200):privateJson(flag);
      }
      assert.equal(method,'GET');return state.knownWire?state.knownWire(row,state.knownStatus):privateJson(row,state.knownStatus);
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
      
      if(filePath===resolve(web,'app/workspace/[schoolId]/my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      return load([filePath,filePath+'.ts',filePath+'.tsx'].find(existsSync)??filePath);
    };
    compileFunction(compiled.outputText,['require','module','exports','fetch','process'],{filename:file})(
      importer,mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:apiOrigin}});
    return mod.exports;
  }
  const actions=()=>load(resolve(web,view+'actions.ts')) as typeof import('../app/workspace/[schoolId]/campus-grant-operations/actions.ts');
  async function checked<T>(work:()=>Promise<T>){try{return await work();}finally{assert.deepEqual(guardFailures,[]);}}
  return {state,calls,mutations,records,stored,actions,checked,paths:()=>calls.map(row=>row.path),
    async render(rawSchool=school.id){
      return checked(async()=>{
        const page=load(resolve(web,view+'page.tsx')) as {default:(props:{params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string>>})=>Promise<ReactNode>};
        return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:rawSchool}),searchParams:Promise.resolve({})}));
      });
    },
    review:(data=issueForm())=>checked(()=>actions().reviewCampusIssue(school.id,data)),
    issue:(ticket:string,data=confirm(),s=school.id)=>checked(()=>actions().confirmCampusIssue(s,ticket,data)),
    recover:(ticket:string)=>checked(()=>actions().checkCampusIssueIntent(school.id,ticket)),
    known:(data=grantForm())=>checked(()=>actions().checkCampusGrantFlag(school.id,data)),
    reviewRevoke:(data=grantForm())=>checked(()=>actions().reviewCampusRevoke(school.id,data)),
    revoke:(ticket:string,data=confirm())=>checked(()=>actions().confirmCampusRevoke(school.id,ticket,data)),
    recoverRevoke:(ticket:string)=>checked(()=>actions().checkCampusRevokeReview(school.id,ticket))};
}
async function reviewed(f:ReturnType<typeof fixture>){
  const row=await f.review();assert.equal(row.kind,'reviewed');assert.equal(row.subject,subject);
  assert.ok(!row.ticket.includes(subject));return row;
}
async function reviewedRevoke(f:ReturnType<typeof fixture>){
  f.records.set(grant,{id:grant,revoked:false});
  const row=await f.reviewRevoke();assert.equal(row.kind,'reviewed');assert.equal(row.grant,grant);return row;
}

test('manager entry is exact only, initial page uses no broad campus/member/grant discovery and has no mutation control',async()=>{
  const f=fixture(),html=await f.render();
  assert.match(html,/Review grant for a known account/);assert.match(html,/Review exact known grant revocation/);
  assert.doesNotMatch(html,/Issue reviewed grant|Revoke reviewed grant/);assert.deepEqual(f.paths(),[directory]);
  const denied=fixture();denied.state.permissions=[];
  await assert.rejects(denied.render(),error=>error===deny);
  assert.deepEqual(denied.paths(),[directory]);
  assert.equal((await denied.review()).kind,'unavailable');assert.deepEqual(denied.mutations,[]);
});

test('exact eligible review then one explicit issue with matching native intent POST and known GET flag',async()=>{
  const f=fixture(),r=await reviewed(f);
  assert.deepEqual(f.paths(),[directory,reviewPath,directory]);assert.deepEqual(f.mutations,[]);
  f.calls.length=0;assert.equal((await f.issue(r.ticket,confirm('no'))).kind,'invalid');assert.deepEqual(f.calls,[]);
  assert.deepEqual(await f.issue(r.ticket),{kind:'recorded',campus,flag:{id:r.operationId,revoked:false},intentVerified:true});
  assert.deepEqual(f.mutations,[{method:'POST',body:{subject,operationId:r.operationId,reviewFingerprint:fingerprint}}]);
  assert.deepEqual(f.paths(),[directory,reviewPath,directory,issuePath,directory,intentPath,recordPath(r.operationId),directory]);
});

test('reviewed committed grant replay after terminal revocation cannot issue a new grant, fresh review uses distinct UUID',async()=>{
  const f=fixture(),r=await reviewed(f);assert.equal((await f.issue(r.ticket)).kind,'recorded');
  f.records.set(r.operationId,{id:r.operationId,revoked:true});
  assert.deepEqual(await f.issue(r.ticket),{kind:'recorded',campus,flag:{id:r.operationId,revoked:true},intentVerified:true});
  assert.equal(f.records.size,1);
  const fresh=await reviewed(f);assert.notEqual(fresh.operationId,r.operationId);
  assert.equal((await f.issue(fresh.ticket)).kind,'recorded');assert.equal(f.records.size,2);
});

test('interrupted issue never resends; intent proof is separate from recorded flag when target generation changes or campus retired',async()=>{
  const f=fixture(),r=await reviewed(f);f.state.dropIssue=true;
  assert.equal((await f.issue(r.ticket)).kind,'uncertain');assert.equal(f.mutations.length,1);
  const proof=await f.recover(r.ticket);assert.equal(proof.kind,'recorded');assert.equal(proof.intentVerified,true);
  f.state.intentStatus=409;
  assert.equal((await f.recover(r.ticket)).kind,'uncertain');
  const flag=await f.known(grantForm(r.operationId));assert.equal(flag.kind,'recorded');assert.equal(flag.intentVerified,false);
  assert.equal(f.mutations.length,1);
});

test('malformed or substituted known subject, noncanonical IDs, wrong origin, duplicates make zero request',async()=>{
  const f=fixture(),duplicate=issueForm();duplicate.append('subject',subject);
  for(const form of [duplicate,issueForm(''),issueForm(' '+subject),issueForm(subject+'\uD800'),issueForm(subject+'\uFFFD'),issueForm(subject,campus.toUpperCase())]){
    assert.equal((await f.review(form)).kind,'invalid');
  }
  assert.equal((await f.known(grantForm(grant.toUpperCase()))).kind,'invalid');
  f.state.origin='https://foreign.invalid';assert.equal((await f.review()).kind,'invalid');assert.equal((await f.known()).kind,'invalid');
  assert.deepEqual(f.calls,[]);
});

test('stale fingerprint, permission or session loss, duplicate/partial manager proof and bad native scope block writes',async()=>{
  for(const change of [
    (f:ReturnType<typeof fixture>)=>{f.state.fingerprint=changedFingerprint;},
    (f:ReturnType<typeof fixture>)=>{f.state.permissions=[];},
    (f:ReturnType<typeof fixture>)=>{f.state.session='other-session';},
    (f:ReturnType<typeof fixture>)=>{f.state.memberPartial=true;},
    (f:ReturnType<typeof fixture>)=>{f.state.memberDuplicate=true;},
    (f:ReturnType<typeof fixture>)=>{f.state.reviewStatus=403;},
    (f:ReturnType<typeof fixture>)=>{f.state.reviewStatus=404;},
  ]){
    const f=fixture(),r=await reviewed(f);change(f);
    assert.equal((await f.issue(r.ticket)).kind,'unavailable');assert.deepEqual(f.mutations,[]);
  }
  const f=fixture(),r=await reviewed(f);assert.equal((await f.issue(r.ticket,confirm(),id(99))).kind,'unavailable');
  assert.deepEqual(f.mutations,[]);
});

test('strict malformed review fingerprint or response wire never leads to confirmable issuance',async()=>{
  for(const wire of [
    (_body:unknown,status:number)=>Response.json({reviewFingerprint:fingerprint,subject},{status,headers:{'Cache-Control':'no-store'}}),
    (_body:unknown,status:number)=>Response.json({reviewFingerprint:changedFingerprint.toUpperCase()},{status,headers:{'Cache-Control':'no-store'}}),
    (body:unknown,status:number)=>Response.json(body,{status,headers:{'Cache-Control':'no-store, public'}}),
    (body:unknown,status:number)=>Response.json(body,{status,headers:{'Cache-Control':'no-store','Content-Encoding':'gzip'}}),
  ]){
    const f=fixture();f.state.reviewWire=wire;assert.equal((await f.review()).kind,'unavailable');assert.deepEqual(f.mutations,[]);
  }
});

test('strict issue and intent receipt reject wrong ID, malformed or conflicting flags and lost manager authority',async()=>{
  for(const wire of [
    (_body:unknown,status:number)=>Response.json({id:id(99),revoked:false},{status,headers:{'Cache-Control':'no-store'}}),
    (body:unknown,status:number)=>Response.json({...body as CampusGrantFlag,id:(body as CampusGrantFlag).id.toUpperCase()},{status,headers:{'Cache-Control':'no-store'}}),
    (body:unknown,status:number)=>Response.json({...body as object,subject:'peer'},{status,headers:{'Cache-Control':'no-store'}}),
    (body:unknown,status:number)=>Response.json(body,{status,headers:{'Cache-Control':'no-store','Content-Length':'1'}}),
  ]){
    for(const stage of ['issueWire','intentWire','knownWire'] as const){
      const f=fixture(),r=await reviewed(f);f.state[stage]=wire;
      assert.equal((await f.issue(r.ticket)).kind,'uncertain');assert.equal(f.mutations.length,1);
    }
  }
  const lost=fixture(),r=await reviewed(lost);lost.state.afterWritePermissions=[];
  assert.equal((await lost.issue(r.ticket)).kind,'uncertain');assert.equal(lost.mutations.length,1);
});

test('exact known grant review and explicit empty-body revoke yields strict terminal flag plus current GET',async()=>{
  const f=fixture(),r=await reviewedRevoke(f);
  assert.deepEqual(f.mutations,[]);f.calls.length=0;
  assert.deepEqual(await f.revoke(r.ticket),{kind:'recorded',campus,flag:{id:grant,revoked:true},intentVerified:false});
  assert.deepEqual(f.mutations,[{method:'PUT',body:undefined}]);
  assert.deepEqual(f.paths(),[directory,directory,recordPath(grant),directory,recordPath(grant)+'/revocation',directory,recordPath(grant),directory]);
  assert.equal((await f.reviewRevoke()).kind,'recorded');
  assert.equal((await f.revoke(r.ticket)).kind,'recorded');
  assert.equal(f.mutations.length,1);
});

test('revocation review already terminal, stale session or malformed readback cannot blindly revoke or claim success',async()=>{
  const done=fixture();done.records.set(grant,{id:grant,revoked:true});
  const observed=await done.reviewRevoke();assert.equal(observed.kind,'recorded');assert.deepEqual(done.mutations,[]);
  const stale=fixture(),r=await reviewedRevoke(stale);stale.state.session='other-session';
  assert.equal((await stale.revoke(r.ticket)).kind,'unavailable');assert.deepEqual(stale.mutations,[]);
  const f=fixture(),rv=await reviewedRevoke(f);f.state.revokeWire=(body,status)=>Response.json({...body as object,revoked:false},{
    status,headers:{'Cache-Control':'no-store'}});
  assert.equal((await f.revoke(rv.ticket)).kind,'uncertain');assert.equal(f.mutations.length,1);
  assert.equal((await f.recoverRevoke(rv.ticket)).kind,'recorded');assert.equal(f.mutations.length,1);
  const interrupted=fixture(),ri=await reviewedRevoke(interrupted);interrupted.state.dropRevoke=true;
  assert.equal((await interrupted.revoke(ri.ticket)).kind,'uncertain');
  assert.deepEqual(await interrupted.recoverRevoke(ri.ticket),{kind:'recorded',campus,flag:{id:grant,revoked:true},intentVerified:false});
  assert.equal(interrupted.mutations.length,1);
});

test('terminal receipt cannot regress and a new 201 cannot report a revoked flag; denied requests have no false success',async()=>{
  const f=fixture(),r=await reviewed(f);f.state.issueWire=(body,status)=>Response.json({...body as object,revoked:true},{
    status,headers:{'Cache-Control':'no-store'}});
  assert.equal((await f.issue(r.ticket)).kind,'uncertain');assert.equal(f.mutations.length,1);
  const replay=fixture(),prior=await reviewed(replay);assert.equal((await replay.issue(prior.ticket)).kind,'recorded');
  replay.records.set(prior.operationId,{id:prior.operationId,revoked:true});
  replay.state.knownWire=(body,status)=>Response.json({...body as object,revoked:false},{status,headers:{'Cache-Control':'no-store'}});
  assert.equal((await replay.issue(prior.ticket)).kind,'uncertain');assert.equal(replay.records.size,1);
  const rejected=fixture(),rr=await reviewed(rejected);rejected.state.issueStatus=409;
  assert.equal((await rejected.issue(rr.ticket)).kind,'unavailable');assert.equal(rejected.records.size,0);
  assert.equal((await rejected.recover(rr.ticket)).kind,'uncertain');assert.equal(rejected.mutations.length,1);
});
test('revocation cannot cross review type, current manager loss or module denial; no blind PUT',async()=>{
  const f=fixture(),r=await reviewedRevoke(f);
  assert.equal((await f.issue(r.ticket)).kind,'unavailable');
  const issue=await reviewed(f);
  assert.equal((await f.revoke(issue.ticket)).kind,'unavailable');
  f.state.knownStatus=403;assert.equal((await f.revoke(r.ticket)).kind,'unavailable');
  f.state.knownStatus=200;f.state.permissions=[];
  assert.equal((await f.revoke(r.ticket)).kind,'unavailable');
  assert.deepEqual(f.mutations,[]);
});
