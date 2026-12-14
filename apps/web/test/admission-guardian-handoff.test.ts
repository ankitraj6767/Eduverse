import assert from 'node:assert/strict';
import test from 'node:test';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {Children,createElement,isValidElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url),origin='http://127.0.0.1:8080';
const id=(n:number)=>'8bf764f4-dc8a-475d-8dd5-'+n.toString(16).padStart(12,'0');
const school=id(1),caseId=id(2),studentId=id(3),pipelineId=id(4),caseListAfter=id(5),other=id(6);
const token='synthetic-admission-guardian-session',returnContext={caseId,caseListAfter,revisionAfter:0};
const denied=new Error('not-found'),signedOut=new Error('sign-in'),guardianRedirect=new Error('guardian handoff redirect');
const year=id(8),classroom=id(9);
const recordedEntryContext={school,student:studentId,year,classId:classroom,source:returnContext};
const prefix='/api/v1/schools/'+school,casePath=prefix+'/admission-cases/'+caseId,studentPath=prefix+'/students/'+studentId;
const enrollmentPath=casePath+'/enrollment',guardianPath=studentPath+'/guardians?limit=25',invitePath=studentPath+'/guardian-invites';
const enrolledAt='2090-05-01T23:15:00-02:00';
const applicant={id:caseId,pipelineId,reference:'CASE-A',applicantName:'Synthetic applicant',stageKey:'approved',stageLabel:'Approved',outcome:'ADMITTED',revision:2};
const enrolled={caseId,studentId,studentNumber:'STUDENT-A',enrolledAt};
const student={id:studentId,studentNumber:'STUDENT-A',displayName:'Synthetic enrolled student',revision:1};
const rawJwtKey=Buffer.alloc(32,45);
const savedCode='A'.repeat(43),grants=['admissions.read','students.read','students.guardians.manage'];
const placementGrants=[...grants,'academics.read','academics.manage'];
const placementPath=studentPath+'/placements';
const recordedPlacement={yearId:year,classId:classroom,classLabel:'Synthetic class',section:'A'};
const bridgeReads=['GET /api/v1/me/schools','GET '+casePath,'GET '+enrollmentPath,'GET '+placementPath,'GET /api/v1/me/schools'];
const reads=['GET /api/v1/me/schools','GET '+casePath,'GET '+enrollmentPath,'GET '+studentPath,'GET '+guardianPath];
const paths:Record<string,unknown>={
  [casePath]:applicant,[enrollmentPath]:enrolled,[studentPath]:student,
  [guardianPath]:[{subject:'private-guardian-identity',verifiedAt:enrolledAt}],
  [placementPath]:[recordedPlacement],
};
function fixture({permissions=grants,payload={},session=token,headerOrigin=origin,unconfirmedForm=false,
  pauseGuardian=false,finalMembership,inviteReplies,revokeReply}:{
  pauseGuardian?:boolean;finalMembership?:()=>Response;
  inviteReplies?:readonly (()=>Response)[];revokeReply?:(id:string)=>Response|Promise<Response>;
  permissions?:string[];payload?:Record<string,unknown>;session?:string;headerOrigin?:string;unconfirmedForm?:boolean;
}={}){
  const trace:string[]=[], cache=new Map<string,Record<string,unknown>>();
  let currentPermissions=permissions, membershipReads=0, issued=0;
  let requestedGuardian=()=>{}, releaseGuardian=()=>{};
  const guardianRequested=new Promise<void>(resolve=>{requestedGuardian=resolve;});
  const heldGuardian=new Promise<void>(resolve=>{releaseGuardian=resolve;});
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,origin);
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+session);
    const path=url.pathname+url.search;trace.push(options?.method+' '+path);
    if(path==='/api/v1/me/schools'){
      if(++membershipReads>1&&finalMembership)return finalMembership();
      return Response.json([{id:school,slug:'synthetic-admissions',displayName:'Synthetic School',permissions:currentPermissions}]);
    }
    if(path===guardianPath&&pauseGuardian){
      requestedGuardian();
      await heldGuardian;
    }
    if(path===invitePath){
      assert.equal(options?.method,'POST');
      assert.deepEqual(JSON.parse(String(options.body)),{email:'verified.guardian@example.test'});
      const reply=inviteReplies?.[issued++];
      if(reply)return reply();
      if(payload[path] instanceof Error)throw payload[path];
      if(payload[path] instanceof Response)return payload[path];
      return Response.json({id:id(7),expiresAt:'2090-06-01T00:00:00Z',token:savedCode},{status:201,headers:{'Cache-Control':'no-store'}});
    }
    if(path.startsWith(invitePath+'/')&&revokeReply){
      assert.equal(options?.method,'DELETE');
      assert.equal(options?.body,undefined);
      return revokeReply(path.slice(invitePath.length+1));
    }
    assert.equal(options?.method,'GET');
    if(payload[path] instanceof Error)throw payload[path];
    if(payload[path] instanceof Response)return payload[path];
    assert.ok(path in payload||path in paths,'unexpected '+path);
    return Response.json(payload[path]??paths[path]);
  };
  let actionIndex=0,hookIndex=0;
  const slots:unknown[]=[];
  const lifecycleActions:((fields:FormData)=>Promise<void>)[]=[];
  const hook=(initial:unknown)=>{
    const index=hookIndex++;
    if(!Object.hasOwn(slots,index))slots[index]=initial;
    return index;
  };
  const redirects:string[]=[];
  function load(file:string):Record<string,unknown>{
    const memoized=cache.get(file);
    if(memoized)return memoized;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};cache.set(file,module.exports);
    const lookup=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(path:string)=>{
        if(path==='/workspace')throw signedOut;
        redirects.push(path);throw guardianRedirect;
      }};
      if(name==='next/headers')return {headers:async()=>new Headers({origin:headerOrigin})};
      if(name==='next/cache')return {revalidatePath:()=>{}};
      if(name==='next/link')return ({children,href}:{children:ReactNode;href:string})=>createElement('a',{href},children);
      if(name.endsWith('/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(name==='react'&&inviteReplies&&file.endsWith('/guardians/forms.tsx'))return {...external(name),
        useSyncExternalStore:()=>true,
        useRef:(initial:unknown)=>slots[hook({current:initial})],
        useState:(initial:unknown)=>{
          const index=hook(initial);
          return [slots[index],(value:unknown)=>{
            slots[index]=typeof value==='function'?value(slots[index]):value;
          }];
        },
        useActionState:(callback:(state:unknown,fields:FormData)=>Promise<unknown>,initial:unknown)=>{
          const index=hook(initial);
          const action=async(fields:FormData)=>{slots[index]=await callback(slots[index],fields);};
          lifecycleActions.push(action);
          return [slots[index],action,false];
        },
      };
      if(name==='react'&&unconfirmedForm)return {...external(name),useActionState:(_action:unknown,initial:unknown)=>{
        const issue=initial&&typeof initial==='object'&&'kind' in initial&&initial.kind==='idle'&&++actionIndex===1;
        return [issue?{kind:'unconfirmed',message:'Could not confirm invitation'}:initial,()=>{},false];
      }};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>session,key:()=>rawJwtKey,appOrigin:()=>origin};
      return load([path+'.ts',path+'.tsx',path].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      lookup,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const {sealAdmissionGuardianHandoff,sealRecordedPlacementGuardianEntry}=load(resolve(web,'lib/admission-guardian-handoff.ts')) as typeof import('../lib/admission-guardian-handoff');
  const route=resolve(web,'app/workspace/[schoolId]/admissions/[caseId]');
  const {default:Page}=load(resolve(route,'guardian-access/page.tsx')) as typeof import('../app/workspace/[schoolId]/admissions/[caseId]/guardian-access/page');
  const {default:Case}=load(resolve(route,'page.tsx')) as typeof import('../app/workspace/[schoolId]/admissions/[caseId]/page');
  const {changeGuardianAccess}=load(resolve(web,'app/workspace/[schoolId]/students/[studentId]/guardians/actions.ts')) as
    typeof import('../app/workspace/[schoolId]/students/[studentId]/guardians/actions');
  const {GuardianInviteForm}=load(resolve(web,'app/workspace/[schoolId]/students/[studentId]/guardians/forms.tsx')) as
    typeof import('../app/workspace/[schoolId]/students/[studentId]/guardians/forms');
  const seal=(owner=token,student=studentId)=>sealAdmissionGuardianHandoff(rawJwtKey,owner,{
    school,student,source:returnContext,caseRevision:2,enrolledAt,
  });
  return {trace,seal,redirects,guardianRequested,releaseGuardian,setPermissions:(value:string[])=>{currentPermissions=value;},
    lifecycle(selection:string){
      hookIndex=0;
      lifecycleActions.length=0;
      const retry='/workspace/'+school+'/admissions/'+caseId+'/guardian-access?selection='+selection;
      const tree=GuardianInviteForm({schoolId:school,studentId,admission:{selection,retry}});
      const html=renderToStaticMarkup(tree);
      function hideControl(node:ReactNode):(()=>void)|undefined{
        if(!isValidElement<{children?:ReactNode;onClick?:()=>void}>(node))return;
        if(node.type==='button'&&node.props.children==='Hide code')return node.props.onClick;
        return Children.toArray(node.props.children).map(hideControl).find(Boolean);
      }
      return {html,retry,issue:lifecycleActions[0]!,revoke:lifecycleActions[1]!,hide:hideControl(tree)};
    },
    renderRecoveryForm(admission?:{selection:string;retry:string}){
    actionIndex=0;
    return renderToStaticMarkup(createElement(GuardianInviteForm,{schoolId:school,studentId,...(admission?{admission}:{})}));
  },async render(selection?:string,requestedCase=caseId){
    return renderToStaticMarkup(await Page({params:Promise.resolve({schoolId:school,caseId:requestedCase}),
      searchParams:Promise.resolve({selection:selection??await seal()})}));
  },async placementEntry(scope=recordedEntryContext,owner=token){
    return sealRecordedPlacementGuardianEntry(rawJwtKey,owner,scope);
  },async renderFromPlacement(recordedPlacement:string,requestedCase=caseId){
    return renderToStaticMarkup(await Page({params:Promise.resolve({schoolId:school,caseId:requestedCase}),
      searchParams:Promise.resolve({recordedPlacement})}));
  },async renderCase(){
    return renderToStaticMarkup(await Case({params:Promise.resolve({schoolId:school,caseId}),
      searchParams:Promise.resolve({caseListAfter,revisionAfter:'0'})}));
  },async submit({selection,confirmed=true,student=studentId,ordinary=false}:{
    selection?:string;confirmed?:boolean;student?:string;ordinary?:boolean;
  }={}){
    const form=new FormData();form.set('email','verified.guardian@example.test');
    if(confirmed)form.set('confirmEnrollment','yes');
    return changeGuardianAccess({schoolId:school,studentId:student,...(ordinary?{}:{admission:selection??await seal()})},{kind:'invite'},form);
  }};
}
const caseEvidence={
  [prefix+'/admission-pipelines/'+pipelineId]:{id:pipelineId,label:'Fictional workflow',createdAt:enrolledAt,
    stages:[{key:'received',label:'Received',entryPoint:true,outcome:'OPEN'},{key:'approved',label:'Approved',entryPoint:false,outcome:'ADMITTED'}],
    transitions:[{fromStage:'received',toStage:'approved'}]},
  [casePath+'/history?limit=25&after=0']:[{previousStage:'received',nextStage:'approved',revision:2,occurredAt:enrolledAt}],
  [casePath+'/form-answers']:new Response(null,{status:404}),
};
test('approved case offers a first-class guardian handoff without academic rights and preserves private queue/history origin',async()=>{
  const f=fixture({payload:caseEvidence});
  const html=await f.renderCase();
  assert.doesNotMatch(html,/Continue to class placement/);
  const link=html.match(/href="([^"]+)"[^>]*>Set up guardian access for this enrolled student/)?.[1];
  assert.ok(link);
  const landing=new URL(link,origin),ticket=landing.searchParams.get('selection');
  assert.equal(landing.pathname,'/workspace/'+school+'/admissions/'+caseId+'/guardian-access');
  assert.ok(ticket);
  assert.doesNotMatch(ticket,new RegExp(studentId));
  f.trace.length=0;
  const continued=await f.render(ticket);
  assert.match(continued,/Synthetic enrolled student/);
  assert.match(continued,/1 active guardian account was returned/);
  assert.match(continued,/does not determine legal custody/);
  assert.match(continued,/2090-05-02 UTC/);
  assert.match(continued,/confirmEnrollment/);
  assert.ok(continued.includes('caseListAfter='+caseListAfter+'&amp;revisionAfter=0'));
  assert.doesNotMatch(continued,/private-guardian-identity|verified.guardian@example.test|Private invitation code/);
  assert.deepEqual(f.trace,[...reads,reads[0]]);
});

test('view refuses untrusted, stale, expired-role, or wrong-context selections before showing any guardian control',async()=>{
  const no=fixture({permissions:['admissions.read','students.read']});
  await assert.rejects(no.render(),denied);
  assert.deepEqual(no.trace,reads.slice(0,1));
  const otherActor=fixture();
  await assert.rejects(otherActor.render(await otherActor.seal('another-owner')),denied);
  await assert.rejects(otherActor.render(await otherActor.seal(),other),denied);
  assert.deepEqual(otherActor.trace,[reads[0],reads[0]]);
  for(const payload of [
    {[casePath]:{...applicant,outcome:'OPEN'}},{[enrollmentPath]:{...enrolled,studentId:other}},
    {[studentPath]:{...student,studentNumber:'UNRELATED'}},
  ]){
    const f=fixture({payload});
    await assert.rejects(f.render(),denied);
    assert.doesNotMatch(f.trace.join(' '),/guardians\?/);
  }
});

test('an incomplete approved case or guardian list cannot imply no links or offer an invitation',async()=>{
  for(const payload of [{[casePath]:Response.json(applicant,{status:206})},
    {[enrollmentPath]:Response.json(enrolled,{headers:{'Content-Range':'items 0-0/2'}})},
    {[guardianPath]:new Response(null,{status:503})},
  ]){
    const f=fixture({payload});
    const html=await f.render();
    assert.match(html,/Could not verify the exact enrollment or current guardian access/);
    assert.match(html,/Check this guardian setup again/);
    assert.doesNotMatch(html,/Synthetic enrolled student|No active guardian accounts were returned|Issue guardian invitation|confirmEnrollment/);
  }
});

function interruptedRead(code='UND_ERR_SOCKET'){
  return new TypeError('fetch failed',{cause:Object.assign(new Error('synthetic upstream connection'),{code})});
}

test('an interrupted read can retry the same guardian setup only after every exact proof is fresh',async()=>{
  for(const [path,read] of [
    [casePath,1],[enrollmentPath,2],[studentPath,3],[guardianPath,4],
  ] as const){
    const payload:Record<string,unknown>={[path]:interruptedRead()};
    const f=fixture({payload});
    const selection=await f.seal();
    const unavailable=await f.render(selection);
    assert.match(unavailable,/Could not verify the exact enrollment or current guardian access/);
    assert.match(unavailable,/Check this guardian setup again/);
    assert.ok(unavailable.includes('selection='+selection));
    assert.ok(unavailable.includes('caseListAfter='+caseListAfter+'&amp;revisionAfter=0'));
    assert.doesNotMatch(unavailable,/Synthetic enrolled student|Synthetic applicant|STUDENT-A|private-guardian-identity|active guardian account|Issue guardian invitation|confirmEnrollment|Open the full Guardian Access/);
    assert.deepEqual(f.trace,reads.slice(0,read+1));
    delete payload[path];
    const fresh=await f.render(selection);
    assert.match(fresh,/Synthetic enrolled student/);
    assert.match(fresh,/1 active guardian account was returned for this student/);
    assert.match(fresh,/confirmEnrollment/);
    assert.doesNotMatch(fresh,/private-guardian-identity|Private invitation code/);
    assert.deepEqual(f.trace,[...reads.slice(0,read+1),...reads,reads[0]]);
    assert.ok(f.trace.every(call=>call.startsWith('GET ')));
  }
});

test('guardian read recovery does not consume hard denials or unrelated programming errors',async()=>{
  for(const [path,read] of [[casePath,1],[guardianPath,4]] as const){
    for(const status of [401,403,404]){
      const f=fixture({payload:{[path]:new Response(null,{status})}});
      await assert.rejects(f.render(),status===401?signedOut:denied);
      assert.deepEqual(f.trace,reads.slice(0,read+1));
    }
    for(const fault of [
      new TypeError('application bug'),
      new TypeError('fetch failed'),
      interruptedRead('CERT_HAS_EXPIRED'),
    ]){
      const f=fixture({payload:{[path]:fault}});
      await assert.rejects(f.render(),error=>error===fault);
      assert.deepEqual(f.trace,reads.slice(0,read+1));
    }
  }
  const fault=new TypeError('internal mapping bug');
  const late=fixture({finalMembership:()=>{throw fault;}});
  await assert.rejects(late.render(),error=>error===fault);
  assert.deepEqual(late.trace,[...reads,reads[0]]);
});

test('the ordinary handoff hides the previously verified student when a required role changes during the guardian read',async()=>{
  for(const lost of grants){
    const f=fixture({pauseGuardian:true});
    const pending=f.render();
    // Install the expected rejection before unblocking the response.
    const discarded=assert.rejects(pending,denied);
    await f.guardianRequested;
    f.setPermissions(grants.filter(grant=>grant!==lost));
    f.releaseGuardian();
    await discarded;
    assert.deepEqual(f.trace,[...reads,reads[0]]);
    assert.ok(f.trace.every(call=>call.startsWith('GET ')));
  }
});

test('a different school or contradictory matching membership cannot supply final authority',async()=>{
  const membership={id:school,slug:'synthetic-admissions',displayName:'Synthetic School',permissions:grants};
  for(const rows of [
    [{...membership,id:other,slug:'other-school'}],
    [membership,{...membership,permissions:[]}],
  ]){
    const f=fixture({finalMembership:()=>Response.json(rows)});
    await assert.rejects(f.render(),denied);
    assert.deepEqual(f.trace,[...reads,reads[0]]);
  }
  const empty=fixture({payload:{[guardianPath]:[]}});
  assert.match(await empty.render(),/No active guardian accounts were returned for this student/);
  assert.deepEqual(empty.trace,[...reads,reads[0]]);
});

test('post-guardian authority uncertainty preserves only same-selection read-only recovery',async()=>{
  for(const finalMembership of [
    ()=>new Response(null,{status:503}),
    ()=>Response.json([{id:school,slug:'synthetic-admissions',displayName:'Synthetic School',permissions:grants}],{status:206}),
    ()=>{throw interruptedRead('ECONNRESET');},
  ]){
    const f=fixture({finalMembership});
    const ticket=await f.seal();
    const result=await f.render(ticket);
    assert.match(result,/Could not verify the exact enrollment or current guardian access/);
    assert.match(result,/Check this guardian setup again/);
    assert.ok(result.includes('selection='+ticket));
    assert.doesNotMatch(result,/Synthetic enrolled student|STUDENT-A|active guardian account was returned|Issue guardian invitation|confirmEnrollment|Open the full Guardian Access/);
    assert.deepEqual(f.trace,[...reads,reads[0]]);
  }
  const signedOutDuringRead=fixture({finalMembership:()=>new Response(null,{status:401})});
  await assert.rejects(signedOutDuringRead.render(),signedOut);
  assert.deepEqual(signedOutDuringRead.trace,[...reads,reads[0]]);
});

test('exact action requires explicit current review and sends one native student-specific invitation only',async()=>{
  const f=fixture();
  assert.equal((await f.submit({confirmed:false})).kind,'error');
  assert.deepEqual(f.trace,reads.slice(0,1));
  f.trace.length=0;
  assert.equal((await f.submit({student:other})).kind,'error');
  assert.deepEqual(f.trace,reads.slice(0,1));
  f.trace.length=0;
  const issued=await f.submit();
  assert.equal(issued.kind,'success');
  assert.equal(issued.invite?.token,savedCode);
  assert.deepEqual(f.trace,[...reads,'POST '+invitePath]);
  const ordinary=fixture({permissions:['students.read','students.guardians.manage']});
  assert.equal((await ordinary.submit({confirmed:false,ordinary:true})).kind,'success');
  assert.deepEqual(ordinary.trace,[reads[0],'POST '+invitePath]);
});

test('revoked admission rights, unavailable evidence and an incomplete write never produce a receipt',async()=>{
  const revoked=fixture({permissions:['students.read','students.guardians.manage']});
  assert.equal((await revoked.submit()).kind,'error');
  assert.deepEqual(revoked.trace,reads.slice(0,1));
  const unavailable=fixture({payload:{[guardianPath]:new DOMException('late','TimeoutError')}});
  assert.equal((await unavailable.submit()).kind,'error');
  assert.deepEqual(unavailable.trace,reads);
  for(const lost of [new Response(null,{status:503}),Response.json({id:id(7),expiresAt:enrolledAt,token:savedCode},{status:201,headers:{'Content-Range':'0-0/2'}})]){
    const f=fixture({payload:{[invitePath]:lost}});
    const result=await f.submit();
    assert.equal(result.kind,'unconfirmed');
    assert.equal(result.invite,undefined);
    assert.doesNotMatch(JSON.stringify(result),new RegExp(savedCode));
    assert.deepEqual(f.trace,[...reads,'POST '+invitePath]);
  }
});

test('both authorized invite entry points withhold the code from an incomplete or cacheable receipt and do not resend',async()=>{
  for(const ordinary of [false,true]){
    const permitted=ordinary?grants.slice(1):grants;
    for(const headers of [
      {'Cache-Control':'public,max-age=60'},{'Cache-Control':'no-store','Content-Range':'0-0/2'},{}
    ]){
      const response=Response.json({id:id(7),expiresAt:enrolledAt,token:savedCode},{status:201,headers:headers as Record<string,string>});
      const f=fixture({permissions:permitted,payload:{[invitePath]:response}});
      const result=await f.submit({ordinary,confirmed:!ordinary});
      assert.equal(result.kind,'unconfirmed');
      assert.equal(result.invite,undefined);
      assert.doesNotMatch(JSON.stringify(result),new RegExp(savedCode));
      assert.deepEqual(f.trace,[...(ordinary?reads.slice(0,1):reads),'POST '+invitePath]);
    }
  }
});
test('uncertain ordinary or admissions issue renders only the scoped readback action, not another create form',()=>{
  const f=fixture({unconfirmedForm:true});
  const ordinary=f.renderRecoveryForm();
  assert.match(ordinary,/Check current guardian access for this student/);
  assert.ok(ordinary.includes('/workspace/'+school+'/students/'+studentId+'/guardians'));
  assert.doesNotMatch(ordinary,/Issue guardian invitation|Private invitation code/);
  const followup='/workspace/'+school+'/admissions/'+caseId+'/guardian-access?selection=test';
  const admissions=f.renderRecoveryForm({selection:'test',retry:followup});
  assert.match(admissions,/Check this enrollment and current guardian access/);
  assert.ok(admissions.includes(followup));
  assert.doesNotMatch(admissions,/Issue guardian invitation|Private invitation code/);
  assert.deepEqual(f.trace,[]);
});

const revokeText='Pending invitation revoked.';
function issueFields(){
  const fields=new FormData();
  fields.set('email','verified.guardian@example.test');
  fields.set('confirmEnrollment','yes');
  return fields;
}
function revokeFields(){
  const fields=new FormData();
  fields.set('confirm','on');
  return fields;
}
const secondCode='B'.repeat(43);
function issuedInvite(inviteId:string,code:string){
  return Response.json({id:inviteId,expiresAt:'2090-06-01T00:00:00Z',token:code},
    {status:201,headers:{'Cache-Control':'no-store'}});
}
for(const outcome of ['confirmed','unconfirmed'] as const)
  test('a previous invitation revocation cannot describe a later '+outcome+' admission issuance',async()=>{
    const f=fixture({inviteReplies:[()=>issuedInvite(id(7),savedCode),()=>outcome==='confirmed'
      ?issuedInvite(id(8),secondCode):new Response(null,{status:503})],
      revokeReply:inviteId=>{
        assert.equal(inviteId,id(7));
        return new Response(null,{status:204});
      }});
    const selection=await f.seal();
    await f.lifecycle(selection).issue(issueFields());
    const first=f.lifecycle(selection);
    assert.ok(first.html.includes(savedCode));
    await first.revoke(revokeFields());
    const retired=f.lifecycle(selection);
    assert.ok(retired.html.includes(revokeText));
    assert.ok(!retired.html.includes(savedCode));
    await retired.issue(issueFields());
    const latest=f.lifecycle(selection);
    assert.ok(!latest.html.includes(savedCode));
    if(outcome==='confirmed'){
      assert.ok(latest.html.includes(secondCode));
      assert.match(latest.html,/Invitation created. Share the one-time code privately/);
    }else{
      assert.ok(!latest.html.includes(secondCode));
      assert.match(latest.html,/Invitation creation could not be confirmed/);
      assert.ok(latest.html.includes(latest.retry));
      assert.doesNotMatch(latest.html,/Issue guardian invitation|Private invitation code/);
    }
    assert.ok(!latest.html.includes(revokeText));
    assert.deepEqual(f.trace.filter(entry=>/^(POST|DELETE) /.test(entry)),[
      'POST '+invitePath,'DELETE '+invitePath+'/'+id(7),'POST '+invitePath,
    ]);
  });

test('a pending revoke that settles after a newer deliberate issue cannot clear its exact code',async()=>{
  let requested=()=>{},release=()=>{};
  const revokeStarted=new Promise<void>(resolve=>{requested=resolve;});
  const held=new Promise<void>(resolve=>{release=resolve;});
  const f=fixture({inviteReplies:[()=>issuedInvite(id(7),savedCode),()=>issuedInvite(id(8),secondCode)],
    revokeReply:async inviteId=>{
      assert.equal(inviteId,id(7));
      requested();
      await held;
      return new Response(null,{status:204});
    }});
  const selection=await f.seal();
  await f.lifecycle(selection).issue(issueFields());
  const first=f.lifecycle(selection);
  const revocation=first.revoke(revokeFields());
  try {
    await Promise.race([revokeStarted,revocation.then(()=>assert.fail('Exact revoke did not reach the synthetic API'))]);
    assert.ok(first.hide);
    first.hide();
    await f.lifecycle(selection).issue(issueFields());
    assert.ok(f.lifecycle(selection).html.includes(secondCode));
  } finally {
    release();
    await revocation;
  }
  const final=f.lifecycle(selection).html;
  assert.ok(final.includes(secondCode));
  assert.ok(!final.includes(savedCode));
  assert.ok(!final.includes(revokeText));
  assert.deepEqual(f.trace.filter(entry=>/^(POST|DELETE) /.test(entry)),[
    'POST '+invitePath,'DELETE '+invitePath+'/'+id(7),'POST '+invitePath,
  ]);
});

test('placement entry rechecks the recorded class and same enrolled learner before opening ordinary guardian setup',async()=>{
  const f=fixture({permissions:placementGrants});
  const entry=await f.placementEntry();
  await assert.rejects(f.renderFromPlacement(entry),guardianRedirect);
  assert.deepEqual(f.trace,bridgeReads);
  assert.equal(f.redirects.length,1);
  const target=new URL(f.redirects[0],origin);
  assert.equal(target.pathname,'/workspace/'+school+'/admissions/'+caseId+'/guardian-access');
  assert.deepEqual([...target.searchParams.keys()],['selection']);
  const ticket=target.searchParams.get('selection')!;
  assert.notEqual(ticket,entry);
  assert.ok(!ticket.includes(studentId)&&!ticket.includes(classroom)&&!ticket.includes(caseListAfter));
  f.trace.length=0;
  const html=await f.render(ticket);
  assert.match(html,/Synthetic enrolled student/);
  assert.ok(html.includes('caseListAfter='+caseListAfter+'&amp;revisionAfter=0'));
  assert.deepEqual(f.trace,[...reads,'GET /api/v1/me/schools']);
});

test('recorded placement entry stops before guardian access on a wrong origin, student, class or current grant',async()=>{
  const source=fixture({permissions:placementGrants}),entry=await source.placementEntry();
  for(const [f,selection,requestedCase,expected] of [
    [fixture({permissions:placementGrants}),entry,other,bridgeReads.slice(0,1)],
    [fixture({permissions:placementGrants}),await source.placementEntry(recordedEntryContext,'another synthetic session'),caseId,bridgeReads.slice(0,1)],
    [fixture({permissions:placementGrants}),await source.placementEntry({...recordedEntryContext,school:other}),caseId,bridgeReads.slice(0,1)],
    [fixture({permissions:placementGrants}),await source.seal(),caseId,bridgeReads.slice(0,1)],
    [fixture({permissions:grants}),entry,caseId,bridgeReads.slice(0,1)],
    [fixture({permissions:placementGrants,payload:{[casePath]:{...applicant,id:other}}}),entry,caseId,bridgeReads.slice(0,2)],
    [fixture({permissions:placementGrants,payload:{[enrollmentPath]:{...enrolled,studentId:other}}}),entry,caseId,bridgeReads.slice(0,3)],
    [fixture({permissions:placementGrants,payload:{[placementPath]:[{...recordedPlacement,classId:other}]}}),entry,caseId,bridgeReads.slice(0,4)],
    [fixture({permissions:placementGrants,payload:{[placementPath]:new Response(null,{status:403})}}),entry,caseId,bridgeReads.slice(0,4)],
    [fixture({permissions:placementGrants,finalMembership:()=>Response.json([
      {id:school,slug:'synthetic-admissions',displayName:'Synthetic School',permissions:grants},
    ])}),entry,caseId,bridgeReads],
    [fixture({permissions:placementGrants,finalMembership:()=>Response.json([
      {id:school,slug:'synthetic-admissions',displayName:'Synthetic School',
        permissions:placementGrants.filter(grant=>grant!=='students.guardians.manage')},
    ])}),entry,caseId,bridgeReads],
  ] as const){
    await assert.rejects(f.renderFromPlacement(selection,requestedCase),denied);
    assert.deepEqual(f.trace,expected);
    assert.deepEqual(f.redirects,[]);
  }
});

test('incomplete placement read offers a same-entry retry without learner or guardian details',async()=>{
  const f=fixture({permissions:placementGrants,payload:{[placementPath]:Response.json([recordedPlacement],{status:206})}});
  const entry=await f.placementEntry();
  const html=await f.renderFromPlacement(entry);
  assert.match(html,/Check this placement handoff again/);
  assert.ok(html.includes('recordedPlacement='+entry));
  assert.ok(html.includes('caseListAfter='+caseListAfter+'&amp;revisionAfter=0'));
  assert.doesNotMatch(html,/Synthetic enrolled student|Synthetic class|active guardian accounts|Issue guardian invitation/);
  assert.deepEqual(f.trace,bridgeReads.slice(0,4));
  assert.deepEqual(f.redirects,[]);
});

test('the destination independently rejects a changed enrollment after the placement handoff',async()=>{
  const payload:Record<string,unknown>={};
  const f=fixture({permissions:placementGrants,payload});
  await assert.rejects(f.renderFromPlacement(await f.placementEntry()),guardianRedirect);
  const selection=new URL(f.redirects[0],origin).searchParams.get('selection')!;
  payload[enrollmentPath]={...enrolled,studentId:other};
  f.trace.length=0;
  await assert.rejects(f.render(selection),denied);
  assert.deepEqual(f.trace,reads.slice(0,3));
});
