import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {hostelTransferCheckPath,hostelTransferPath} from '../lib/hostel-transfer-contracts.ts';
import {readPrivateHostelTransferJson} from '../lib/hostel-transfer-wire.ts';

type Actions=typeof import('../app/workspace/[schoolId]/students/[studentId]/hostel/transfer/actions.ts');
type Page=typeof import('../app/workspace/[schoolId]/students/[studentId]/hostel/transfer/page.tsx');
type RuntimeState=Awaited<ReturnType<Actions['transferReviewedHostelBed']>>;
type Check=typeof import('../app/workspace/[schoolId]/students/[studentId]/hostel/transfer/check/page.tsx');
const web=fileURLToPath(new URL('../',import.meta.url)),nativeRequire=createRequire(import.meta.url);
const prefix='app/workspace/[schoolId]/students/[studentId]/hostel/transfer';
const id=(n:number)=>'a410f4f6-4d25-4811-835b-'+String(n).padStart(12,'0');
const origin='http://127.0.0.1:8080';
const school={id:id(101),displayName:'Synthetic School',slug:'synthetic-school'};
const learner={displayName:'Synthetic Learner',studentNumber:'FIX-001',revision:7};
const student={id:id(102),...learner};
const source={id:id(103),buildingId:id(104),roomId:id(105),bedId:id(106),buildingLabel:'North Hall',roomLabel:'Room Ten',
  bedCode:'A-4',allocatedOn:'2026-12-02',releasedOn:null,active:true};
const bed={buildingId:source.buildingId,roomId:id(108),bedId:id(109),buildingLabel:'North Hall',roomLabel:'Room Twenty',bedCode:'B-5'};
const oldRoomBed={...bed,roomId:source.roomId,bedId:id(107),roomLabel:source.roomLabel,bedCode:'A-5'};
const {buildingId,roomId,bedId}=bed;
const record={...bed,id:id(110),allocatedOn:'2026-12-03',releasedOn:null,active:true};
const api='/api/v1/schools/'+school.id;
const currentRoute=api+'/hostel/students/'+student.id+'/allocation';
const writeRoute=currentRoute+'/'+source.id+'/transfer';
const attendanceCapabilityRoute=api+'/hostel/buildings/'+buildingId+'/rooms/'+roomId+'/attendance/capabilities';
const attendanceHref='/workspace/'+school.id+'/hostel-attendance/'+buildingId+'/'+roomId;
const attendanceRole='hostel.attendance.read';
const attendanceLabel='Open attendance for this recorded destination room';
const attendancePacket={canRead:true,canManage:false,schoolToday:'2026-12-03',earliestDay:'2026-11-03',timezone:'Asia/Kolkata'};
const query={source:source.id,buildingId,roomId,bedId};
const checkHref=hostelTransferCheckPath(school.id,student.id,query);
const notFound=new Error('Exact record not found');
const signedOut=new Error('Sign in required');
const json=(data:unknown,status=200)=>Response.json(data,{status,headers:{'cache-control':'no-store'}});
const malformed=(data:unknown,status:number,headers:Record<string,string>={})=>
  Response.json(data,{status,headers:{'cache-control':'no-store',...headers}});

function fixture({permissions=['students.read','hostel.allocations.manage'],capability=()=>true,studentId=student.id,
  eligible=()=>true,signed=()=>true,originHeader=origin,current=()=>json(source),hydrateForm=false,
  beds=()=>json([oldRoomBed,bed]),write=()=>json(record,201),attendance=()=>json(attendancePacket)}:{
  permissions?:string[];capability?:()=>boolean;studentId?:string;eligible?:()=>boolean;signed?:()=>boolean;
  originHeader?:string;current?:()=>Response;beds?:()=>Response;write?:()=>Response;hydrateForm?:boolean;
  attendance?:()=>Response;
}={}){
  const calls:{method:string;path:string;body:unknown}[]=[],invalidations:string[]=[],modules=new Map<string,Record<string,unknown>>();
  let queued:((previous:RuntimeState,data:FormData)=>Promise<RuntimeState>)|undefined;
  const writes=()=>calls.filter(x=>x.method!=='GET');
  const stubFetch:typeof fetch=async(url,options)=>{
    assert(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.redirect,'error');
    assert.equal(new Headers(options?.headers).get('authorization'),'Bearer synthetic-only');
    const method=options?.method??'GET',path=url.pathname,body=options?.body?JSON.parse(String(options.body)):undefined;
    calls.push({method,path,body});
    if(method!=='GET'){
      assert.equal(method,'POST');
      assert.equal(path,writeRoute);
      assert.deepEqual(body,{buildingId,roomId,bedId});
      assert.equal(url.search,'');
      return write();
    }
    if(path==='/api/v1/me/schools')return json([{...school,permissions}]);
    if(path===api+'/hostel/allocation-capabilities')return json({canManage:capability()});
    if(path===api+'/students/'+student.id)return json({...student,id:studentId});
    if(path===currentRoute)return current();
    if(path===attendanceCapabilityRoute){assert.equal(url.search,'');return attendance();}
    if(path===currentRoute+'-options')return json({eligible:eligible()});
    if(path===api+'/hostel/available-beds'){
      assert.equal(url.searchParams.get('limit'),'21');
      return beds();
    }
    throw Error('Unexpected native request '+path);
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
      fileName:file,reportDiagnostics:true,compilerOptions:{
        module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
        esModuleInterop:true,ignoreDeprecations:'6.0',
      },
    });
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/headers')return {headers:async()=>new Headers({origin:originHeader})};
      if(name==='next/cache')return {revalidatePath:(path:string)=>invalidations.push(path)};
      if(name==='next/navigation')return {notFound:()=>{throw notFound;},redirect:()=>{throw signedOut;}};
      if(name==='react'&&file.endsWith('/form.tsx')&&hydrateForm)return {
        useState:()=>[true,()=>{}],useEffect:()=>{},
        useActionState:(callback:typeof queued)=>{queued=callback;return [{kind:'idle'},()=>{},false];},
      };
      if(name.endsWith('.module.css'))return {panel:'panel',form:'form'};
      if(!name.startsWith('.'))return nativeRequire(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>signed()?'synthetic-only':null,appOrigin:()=>origin};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,stubFetch,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const params={schoolId:school.id,studentId:student.id};
  async function submit({confirmation='yes',rawSource=source,rawBed=bed,rawLearner=learner}:{
    confirmation?:string;rawSource?:unknown;rawBed?:unknown;rawLearner?:unknown;
  }={}){
    const action=load(resolve(web,prefix,'actions.ts')) as Actions,form=new FormData();
    form.set('confirmed',confirmation);
    return action.transferReviewedHostelBed(school.id,student.id,rawLearner,rawSource,rawBed,undefined,form);
  }
  async function chooser(selected:Record<string,string|string[]|undefined>={source:source.id}){
    const page=load(resolve(web,prefix,'page.tsx')) as Page;
    return renderToStaticMarkup(await page.default({params:Promise.resolve(params),searchParams:Promise.resolve(selected)}));
  }
  async function recover(selected:Record<string,string|string[]|undefined>=query){
    const page=load(resolve(web,prefix,'check/page.tsx')) as Check;
    return renderToStaticMarkup(await page.default({params:Promise.resolve(params),searchParams:Promise.resolve(selected)}));
  }
  async function actionFromHydratedReview(previous:RuntimeState){
    assert(hydrateForm,'Use the hydrated form fixture');
    const view=load(resolve(web,prefix,'form.tsx')) as typeof import('../app/workspace/[schoolId]/students/[studentId]/hostel/transfer/form.tsx');
    renderToStaticMarkup(createElement(view.ReviewedHostelTransfer,{school:school.id,student:student.id,learner,source,bed,refreshHref:'/safe'}));
    assert(queued);
    const data=new FormData();data.set('confirmed','yes');
    return queued(previous,data);
  }
  return {submit,chooser,recover,actionFromHydratedReview,calls,writes,invalidations};
}

test('strict private JSON rejects partial, redirect-shaped, mislabeled, malformed, oversized or duplicate fields',async()=>{
  assert.deepEqual(await readPrivateHostelTransferJson(json({label:'Room "1": }'}),200,256),{label:'Room "1": }'});
  assert.deepEqual(await readPrivateHostelTransferJson(json([{id:1},{id:2}]),200,256),[{id:1},{id:2}]);
  const headers={'content-type':'application/json','cache-control':'no-store'};
  for(const reply of [
    Response.redirect('https://example.invalid/'),malformed(record,206),malformed(record,202),malformed(record,200,{'content-range':'bytes 0-1/99'}),
    malformed(record,200,{'cache-control':'public, no-store'}),malformed(record,200,{'content-type':'text/html'}),
    malformed(record,200,{'content-length':'400'}),json({large:'X'.repeat(500)}),
    new Response('{"id":1,"\\u0069d":2}',{headers}),new Response('{"id":1}{}',{headers}),
  ]){
    await assert.rejects(readPrivateHostelTransferJson(reply,200,256));
  }
});

test('review explicitly pins the current source and a different room only, without any writes',async()=>{
  const f=fixture();
  const html=await f.chooser({source:source.id,bed:bed.bedId});
  assert.match(html,/Review the exact transfer/);
  assert.match(html,/From:<\/strong> North Hall · Room Ten · A-4/);
  assert.match(html,/To:<\/strong> North Hall · Room Twenty · B-5/);
  assert.match(html,/<fieldset disabled=""/);
  assert.doesNotMatch(html,/Allocation was released|Release reviewed bed|A-5/);
  assert.match(html,new RegExp(hostelTransferPath(school.id,student.id,{source:source.id,bed:bed.bedId}).replace('?','\\?').replace('&','&amp;')));
  assert.deepEqual(f.writes(),[]);
  const old=fixture();
  assert.match(await old.chooser({source:id(199),bed:bed.bedId}),/source allocation cannot be verified/);
  assert(!old.calls.some(call=>call.path.endsWith('/available-beds')));
  const same=fixture();
  assert.doesNotMatch(await same.chooser({source:source.id,bed:oldRoomBed.bedId}),/Confirm exact hostel room transfer/);
});

test('one atomic POST with exact reviewed identities, private receipt and independent current proof',async()=>{
  let changed=false;
  const f=fixture({current:()=>json(changed?record:source),write:()=>{changed=true;return json(record,201);}});
  const result=await f.submit();
  assert.equal(result.kind,'saved');
  assert.match(result.message??'',/does not confirm a physical move/);
  assert.deepEqual(f.writes(),[{method:'POST',path:writeRoute,body:{buildingId,roomId,bedId}}]);
  const post=f.calls.findIndex(row=>row.method==='POST');
  assert(f.calls.slice(post+1).some(row=>row.method==='GET'&&row.path===currentRoute));
  assert.equal(f.invalidations.length,1);
});

test('an identity-encoded transfer receipt must match its byte count before any success readback',async()=>{
  const payload=JSON.stringify(record),length=new TextEncoder().encode(payload).byteLength;
  for(const encoding of ['identity',' IDENTITY ','']){
    let written=false;
    const f=fixture({hydrateForm:true,current:()=>json(written?record:source),write:()=>{
      written=true;
      return malformed(record,201,{'content-encoding':encoding,'content-length':String(length+1)});
    }});
    const result=await f.submit();
    assert.equal(result.kind,'unconfirmed');
    assert.equal(result.checkHref,checkHref);
    assert.match(result.message??'',/without resending/);
    assert.deepEqual(f.writes(),[{method:'POST',path:writeRoute,body:{buildingId,roomId,bedId}}]);
    const post=f.calls.findIndex(row=>row.method==='POST');
    assert.deepEqual(f.calls.slice(post+1),[]);
    assert.deepEqual(f.invalidations,[]);
    assert.deepEqual(await f.actionFromHydratedReview(result),result);
    assert.deepEqual(f.calls.slice(post+1),[]);
    const current=await f.recover();
    assert.match(current,/currently assigned to the reviewed destination bed/);
    assert.match(current,/does not prove that an earlier request changed the assignment/);
    assert.match(current,/No transfer was resent/);
    assert.equal(f.calls.slice(post+1).filter(call=>call.path===currentRoute&&call.method==='GET').length,1);
    assert.equal(f.writes().length,1);
  }

  let written=false;
  const intact=fixture({current:()=>json(written?record:source),write:()=>{
    written=true;
    return malformed(record,201,{'content-encoding':'IDENTITY','content-length':String(length)});
  }});
  assert.equal((await intact.submit()).kind,'saved');
  const post=intact.calls.findIndex(row=>row.method==='POST');
  assert.equal(intact.calls.slice(post+1).filter(call=>call.path===currentRoute&&call.method==='GET').length,1);
  assert.equal(intact.writes().length,1);
  assert.equal(intact.invalidations.length,1);
});

test('no POST for unconfirmed, cross origin, missing grant, stale source, partial inventory or wrong record',async()=>{
  const cross=fixture({originHeader:'https://example.invalid'});
  assert.equal((await cross.submit()).kind,'error');
  assert.deepEqual(cross.calls,[]);
  const unchecked=fixture();
  assert.equal((await unchecked.submit({confirmation:'no'})).kind,'error');
  assert.deepEqual(unchecked.calls,[]);
  for(const denied of [fixture({permissions:['students.read']}),fixture({capability:()=>false})]){
    await assert.rejects(denied.submit(),notFound);
    assert.deepEqual(denied.writes(),[]);
  }
  const unknown=fixture({studentId:id(151)});
  await assert.rejects(unknown.submit(),/Unexpected exact learner/);
  assert.deepEqual(unknown.writes(),[]);
  for(const denied of [fixture({current:()=>json({...source,id:id(151)})}),fixture({eligible:()=>false}),
    fixture({current:()=>malformed(source,200,{'content-range':'bytes 0-1/99'})}),
    fixture({beds:()=>malformed([bed],206)}),fixture({beds:()=>json([{...bed,bedCode:'OTHER'}])})]){
    assert.equal((await denied.submit()).kind,'stale');
    assert.deepEqual(denied.writes(),[]);
  }
  const same=fixture();
  assert.equal((await same.submit({rawBed:oldRoomBed})).kind,'stale');
  assert.deepEqual(same.calls,[]);
});

test('unknown, malformed or stale post outcome offers only a read-only status check',async()=>{
  for(const write of [
    ()=>{throw new DOMException('Do not expose details','TimeoutError');},()=>json(null,409),
    ()=>malformed(record,202),()=>malformed(record,201,{'content-range':'bytes 0-1/99'}),
    ()=>json({...record,id:source.id},201),()=>json({...record,bedId:id(151)},201),
    ()=>malformed(record,201,{'cache-control':'private'}),()=>json(record,201),
  ]){
    const f=fixture({write});
    const result=await f.submit();
    assert.equal(result.kind,'unconfirmed');
    assert.equal(result.checkHref,checkHref);
    assert.match(result.message??'',/without resending/);
    assert.doesNotMatch(result.message??'',/Do not expose/);
    assert.equal(f.writes().length,1);
    assert.deepEqual(f.invalidations,[]);
  }
});

test('a queued form action cannot re-submit after any prior outcome',async()=>{
  const f=fixture({hydrateForm:true});
  for(const kind of ['saved','unconfirmed','stale','error'] as const){
    const previous={kind,message:'Prior result'};
    assert.deepEqual(await f.actionFromHydratedReview(previous),previous);
  }
  assert.deepEqual(f.calls,[]);
});

test('permission loss following the POST suppresses success and protected readback',async()=>{
  let open=true;
  const f=fixture({capability:()=>open,write:()=>{open=false;return json(record,201);}});
  const result=await f.submit();
  assert.equal(result.kind,'unconfirmed');
  const post=f.calls.findIndex(row=>row.method==='POST');
  assert.equal(f.calls.slice(post+1).some(row=>row.path===currentRoute),false);
  assert.equal(f.writes().length,1);
  await assert.rejects(f.recover(),notFound);
});

test('manual status is exact and noncausal; no write even after foreign, absent or partial reads',async()=>{
  for(const [current,expected] of [
    [()=>json(source),/original reviewed allocation is still active/],
    [()=>json(record),/currently assigned to the reviewed destination/],
    [()=>json({...record,id:id(150),bedId:id(151)}),/different allocation is currently active/],
    [()=>new Response(null,{status:404}),/current allocation could not be verified/],
    [()=>malformed(record,200,{'content-range':'bytes 0-1/99'}),/current allocation could not be verified/],
  ] as const){
    const f=fixture({current});
    const html=await f.recover();
    assert.match(html,expected);
    assert.match(html,/does not prove that an earlier request/);
    assert.match(html,/No transfer was resent/);
    assert.deepEqual(f.writes(),[]);
  }
  const invalid=fixture();
  await assert.rejects(invalid.recover({...query,bedId:[bedId,id(151)]}),notFound);
  assert.deepEqual(invalid.calls,[]);
});


test('observed transfer destination links only to that exact independently readable room',async()=>{
  const f=fixture({permissions:['students.read','hostel.allocations.manage',attendanceRole],current:()=>json(record)});
  const html=await f.recover();
  assert.match(html,/currently assigned to the reviewed destination bed/);
  const link=html.match(/<a [^>]*>Open attendance for this recorded destination room<\/a>/)?.[0];
  assert(link,'The verified destination must offer its already-authorized room attendance');
  assert(link.includes('href="'+attendanceHref+'"'));
  assert(link.includes('referrerPolicy="no-referrer"')||link.includes('referrerpolicy="no-referrer"'));
  for(const forbidden of [student.id,source.id,bedId,record.id,'?','2026-12-03'])assert(!link.includes(forbidden));
  assert.deepEqual(f.calls.map(call=>call.path),[
    '/api/v1/me/schools',api+'/hostel/allocation-capabilities',api+'/students/'+student.id,currentRoute,
    attendanceCapabilityRoute,
    '/api/v1/me/schools',api+'/hostel/allocation-capabilities',api+'/students/'+student.id,
  ]);
  assert.deepEqual(f.writes(),[]);
  assert.deepEqual(f.invalidations,[]);
});

test('a room handoff is attempted only after observing the reviewed active destination and separate read',async()=>{
  const allocations=[
    {body:()=>json(source),status:/original reviewed allocation is still active/},
    {body:()=>json({...record,roomId:id(201),bedId:id(202)}),status:/different allocation is currently active/},
    {body:()=>json(null,404),status:/current allocation could not be verified/},
    {body:()=>malformed(record,206),status:/current allocation could not be verified/},
  ];
  for(const {body,status} of allocations){
    const f=fixture({permissions:['students.read','hostel.allocations.manage',attendanceRole],current:body});
    const html=await f.recover();
    assert.match(html,status);
    assert(!html.includes(attendanceLabel));
    assert(!f.calls.some(call=>call.path===attendanceCapabilityRoute));
    assert.deepEqual(f.writes(),[]);
  }
  const manageOnly=fixture({permissions:['students.read','hostel.allocations.manage','hostel.attendance.manage'],current:()=>json(record)});
  assert(!(await manageOnly.recover()).includes(attendanceLabel));
  assert(!manageOnly.calls.some(call=>call.path===attendanceCapabilityRoute));
});

test('a missing, ambiguous or revoked room read never produces a handoff or changes the transfer observation',async()=>{
  for(const attendance of [
    ()=>json({error:'temporary'},503),()=>json({error:'gone'},404),()=>json({error:'denied'},403),
    ()=>json({...attendancePacket,canRead:false,canManage:true}),
    ()=>malformed(attendancePacket,206),()=>malformed(attendancePacket,200,{'content-range':'bytes 0-15/50'}),
    ()=>malformed(attendancePacket,200,{'cache-control':'public, no-store'}),
    ()=>malformed(attendancePacket,200,{'content-type':'text/html'}),
  ]){
    const f=fixture({permissions:['students.read','hostel.allocations.manage',attendanceRole],current:()=>json(record),attendance});
    const html=await f.recover();
    assert.match(html,/currently assigned to the reviewed destination bed/);
    assert(!html.includes(attendanceLabel));
    assert.equal(f.calls.filter(call=>call.path===attendanceCapabilityRoute).length,1);
    assert.deepEqual(f.writes(),[]);
  }
  const permissions=['students.read','hostel.allocations.manage',attendanceRole];
  const revoked=fixture({permissions,current:()=>json(record),attendance:()=>{
    permissions.pop();
    return json(attendancePacket);
  }});
  assert(!(await revoked.recover()).includes(attendanceLabel));
  assert.equal(revoked.calls.filter(call=>call.path===attendanceCapabilityRoute).length,1);
  assert.deepEqual(revoked.writes(),[]);
  const signedOutDuring=fixture({permissions:['students.read','hostel.allocations.manage',attendanceRole],
    current:()=>json(record),attendance:()=>json(null,401)});
  await assert.rejects(signedOutDuring.recover(),signedOut);
  assert.deepEqual(signedOutDuring.writes(),[]);
});
