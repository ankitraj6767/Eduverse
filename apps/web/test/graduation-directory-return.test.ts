import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';

import {openGraduation,sealGraduation} from '../lib/graduation-ticket.ts';

type Query=Record<string,string|string[]>;
const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const school='7f570ebd-28a6-4515-9e46-1349de366801',student='7f570ebd-28a6-4515-9e46-1349de366802';
const origin='http://127.0.0.1:8080', workspace='/workspace/'+school, profile=workspace+'/students/'+student;
const graduation=profile+'/graduation', member='/api/v1/me/schools', allocation='/api/v1/schools/'+school+'/students/'+student;
const schoolRoot='/api/v1/schools/'+school, capability=schoolRoot+'/graduation/capabilities', records=allocation+'/graduation';
const view='app/workspace/[schoolId]/students/[studentId]';
const key=Buffer.alloc(32, 21), actor='synthetic-registrar', date='2026-12-01';
const cursor='SYNTH.024';
const released={
  id:'7f570ebd-28a6-4515-9e46-1349de366810',academicYearId:'7f570ebd-28a6-4515-9e46-1349de366811',
  classId:'7f570ebd-28a6-4515-9e46-1349de366812',academicYearLabel:'Fictional academic year',
  classLabel:'Fictional class',section:'A',draftedOn:'2026-11-29',releasedOn:date,state:'RELEASED',revision:2,
};
const notFound=new Error('Synthetic not found'), signIn=new Error('Synthetic sign-in');
const registrar=['students.read','graduation.read'];

function fixture({permissions=registrar, status=200, signed=true, available=true, writable=false, canDraft=false, currentReply, exactReply, receiptReply}: {
  permissions?:string[];status?:number;signed?:boolean;available?:boolean;writable?:boolean;
  canDraft?:boolean;currentReply?:()=>Response;exactReply?:()=>Response;receiptReply?:()=>Response;
}={}) {
  const calls:{path:string;query:Record<string,string>}[]=[];
  const writes:{path:string;body:unknown}[]=[];
  const modules=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,request)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(request?.cache,'no-store');
    assert.equal(new Headers(request?.headers).get('Authorization'),'Bearer '+actor);
    const path=url.pathname,query=Object.fromEntries(url.searchParams);
    calls.push({path,query});
    if(request?.method==='POST'){
      assert.ok(writable&&receiptReply);
      assert.equal(path,records+'/'+released.id+'/release');
      assert.deepEqual(query,{});
      writes.push({path,body:JSON.parse(String(request.body))});
      return receiptReply();
    }
    assert.equal(request?.method,'GET');
    assert.equal(request?.body,undefined);
    if(path===member)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions}]);
    if(path===allocation){
      assert.deepEqual(query,{});
      return Response.json({id:student,studentNumber:'SYNTH.025',displayName:'Synthetic current learner',revision:0});
    }
    assert.deepEqual(query,{});
    if(path===capability)return Response.json({canRead:available,canDraft,canRelease:writable,schoolToday:date});
    if(writable&&path===records+'/'+released.id+'/actions')
      return Response.json({canRelease:true,canCancel:false,schoolToday:date,timezone:'Asia/Kolkata'});
    assert.ok([records,records+'/'+released.id].includes(path),'no action or extra data request');
    if(path===records+'/'+released.id&&exactReply)return exactReply();
    if(path===records&&currentReply)return currentReply();
    return status===200?Response.json(released):new Response(null,{status});
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};modules.set(file,module.exports);
    const importer=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw notFound;},redirect:(dest:string)=>{assert.equal(dest,'/workspace');throw signIn;}};
      if(name==='next/headers')return {headers:async()=>new Headers({Origin:'https://synthetic.test'})};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>signed?actor:null,key:()=>key,appOrigin:()=>'https://synthetic.test'};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importer,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  async function render(path:string,query:Query={}){
    assert.ok([profile,graduation].includes(path));
    const page=load(resolve(web,view,path===profile?'page.tsx':'graduation/page.tsx')) as {
      default:(props:{params:Promise<{schoolId:string;studentId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
    };
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:school,studentId:student}),
      searchParams:Promise.resolve(query)}));
  }
  return {calls,writes,render,async submit(ticket:string){
    const action=load(resolve(web,view,'graduation/actions.ts')) as typeof import('../app/workspace/[schoolId]/students/[studentId]/graduation/actions');
    return action.submitReviewedGraduation({schoolId:school,studentId:student},ticket,true);
  }};
}

function click(html:string,text:string){
  const href=Array.from(html.matchAll(/<a ([^>]*)>([^<]*)/g)).find(([, ,label])=>label.trim()===text)?.[1]
    .match(/href="([^"]+)"/)?.[1];
  assert.ok(href,'Missing '+text);
  const url=new URL(href.replaceAll('&amp;','&'),origin);
  assert.equal(url.origin,origin);
  return {path:url.pathname,query:Object.fromEntries(url.searchParams)};
}


test('a read-only released graduation visit returns to the exact student and original directory page',async()=>{
  const f=fixture();
  const studentPage=await f.render(profile,{from:cursor});
  const priorDirectory=click(studentPage,'Student directory');
  assert.deepEqual(priorDirectory,{path:workspace,query:{after:cursor}});
  const overviewEntry=click(studentPage,'Graduation record');
  const overview=await f.render(overviewEntry.path,overviewEntry.query);
  assert.match(overview,/Current graduation record/);
  const exactEntry=click(overview,'Review exact graduation record');
  const exact=await f.render(exactEntry.path,exactEntry.query);
  assert.match(exact,/Released internally/);
  assert.match(exact,/This record is terminal and read-only/);
  assert.doesNotMatch(exact,/Confirm private graduation change|Synthetic current learner/);
  const backToStudent=click(exact,'Back to student record');
  assert.deepEqual(backToStudent,{path:profile,query:{from:cursor}});
  assert.deepEqual(click(await f.render(backToStudent.path,backToStudent.query),'Student directory'),priorDirectory);
  assert.deepEqual(overviewEntry,{path:graduation,query:{from:cursor}});
  assert.equal(exactEntry.query.from,cursor);
  assert.deepEqual(await openGraduation(key,actor,{schoolId:school,studentId:student},exactEntry.query.selection!),
    {kind:'record',id:released.id});
  assert.deepEqual(click(exact,'Graduation overview'),overviewEntry);
  assert.deepEqual(f.calls.map(({path})=>path),[
    member,allocation,capability, member,capability,allocation,records,
    member,capability,allocation,records+'/'+released.id, member,allocation,capability,
  ]);
  assert.ok(f.calls.every(({query})=>Object.keys(query).length===0));
});

test('optional invalid graduation directory hints fall back without replacing exact read authority',async()=>{
  const selection=await sealGraduation(key,actor,{schoolId:school,studentId:student},{kind:'record',id:released.id});
  for(const from of [undefined,[cursor,cursor],'//foreign.example','x'.repeat(41)]){
    const f=fixture();
    const exact=await f.render(graduation,{selection,...(from?{from}:{})});
    assert.match(exact,/Released internally/);
    assert.deepEqual(click(exact,'Back to student record'),{path:profile,query:{}});
    assert.deepEqual(click(exact,'Graduation overview'),{path:graduation,query:{}});
    assert.deepEqual(f.calls.map(({path})=>path),[member,capability,allocation,records+'/'+released.id]);
    assert.ok(f.calls.every(({query})=>Object.keys(query).length===0));
  }
  for(const options of [{permissions:['students.read']},{available:false},{status:403},{status:404}]){
    const f=fixture(options);
    await assert.rejects(f.render(graduation,{from:cursor,selection}),notFound);
    assert.deepEqual(f.calls.map(({path})=>path),options.permissions?[member]:
      options.available===false?[member,capability]:[member,capability,allocation,records+'/'+released.id]);
  }
  const anonymous=fixture({signed:false});
  await assert.rejects(anonymous.render(graduation,{from:cursor,selection}),signIn);
  assert.deepEqual(anonymous.calls,[]);
});


const exactScope={schoolId:school,studentId:student};
const exactRecord=records+'/'+released.id;
const clock={expectedSchoolDay:date,expectedTimezone:'Asia/Kolkata'};
const releaseRoles=[...registrar,'academics.read','graduation.release'];
const draft={...released,state:'DRAFT',revision:1,releasedOn:null};
const releaseReceipt={id:released.id,state:'RELEASED',revision:2};
const releaseTicket=()=>sealGraduation(key,actor,exactScope,{kind:'release',id:released.id,revision:1,clock});

test('a ranged terminal reply is unconfirmed even when its revision, identity and state match',async()=>{
  for(const reply of [{status:200,headers:{'Content-Range':'bytes 0-63/128'}},{status:202},{status:206}]){
    let releasedInFixture=false;
    const f=fixture({permissions:releaseRoles,writable:true,exactReply:()=>Response.json(releasedInFixture?released:draft),
      receiptReply:()=>{releasedInFixture=true;return Response.json(releaseReceipt,reply);}});
    const result=await f.submit(await releaseTicket());
    assert.equal(result.kind,'unconfirmed');
    assert.doesNotMatch(result.message,/was released|could be confirmed/);
    assert.equal('href' in result,false);
    assert.deepEqual(f.calls.map(({path})=>path),[member,capability,exactRecord,exactRecord+'/actions',exactRecord+'/release']);
    assert.deepEqual(f.writes,[{path:exactRecord+'/release',body:{expectedRevision:1,...clock}}]);
    const selection=await sealGraduation(key,actor,exactScope,{kind:'record',id:released.id});
    const readback=await f.render(graduation,{from:cursor,selection});
    assert.match(readback,/Released internally/);
    assert.match(readback,/This record is terminal and read-only/);
    assert.deepEqual(f.calls.slice(5).map(({path})=>path),[member,capability,allocation,exactRecord]);
    assert.equal(f.writes.length,1);
  }
  const f=fixture({permissions:releaseRoles,writable:true,exactReply:()=>Response.json(draft),
    receiptReply:()=>Response.json(releaseReceipt)});
  const result=await f.submit(await releaseTicket());
  assert.equal(result.kind,'saved');
  assert.equal(f.writes.length,1);
});

test('an incomplete dated exact read cannot confirm release and retains the same authorized opaque retry',async()=>{
  const selection=await sealGraduation(key,actor,exactScope,{kind:'record',id:released.id});
  for(const reply of [{status:202},{status:206},{status:200,headers:{'Content-Range':'bytes 0-63/128'}}]){
    let complete=false;
    const f=fixture({exactReply:()=>Response.json(released,complete?{}:reply)});
    const unavailable=await f.render(graduation,{from:cursor,selection});
    assert.match(unavailable,/Exact graduation record could not be verified/);
    assert.doesNotMatch(unavailable,/Released internally|Fictional class|2026-11-29|No current draft|Confirm private graduation change/);
    const retry=click(unavailable,'Retry this exact record');
    assert.deepEqual(retry,{path:graduation,query:{selection,from:cursor}});
    assert.deepEqual(f.calls.map(({path})=>path),[member,capability,allocation,exactRecord]);
    complete=true;
    const verified=await f.render(retry.path,retry.query);
    assert.match(verified,/Released internally/);
    assert.deepEqual(f.calls.slice(4).map(({path})=>path),[member,capability,allocation,exactRecord]);
    assert.equal(f.writes.length,0);

    const preflight=fixture({permissions:releaseRoles,writable:true,exactReply:()=>Response.json(draft,reply),
      receiptReply:()=>assert.fail('No release is allowed after an incomplete exact preflight')});
    assert.equal((await preflight.submit(await releaseTicket())).kind,'reload');
    assert.deepEqual(preflight.calls.map(({path})=>path),[member,capability,exactRecord]);
    assert.equal(preflight.writes.length,0);
  }
});

test('a provisional or incomplete graduation overview cannot report a historical release or open a new draft',async()=>{
  const options:ResponseInit[]=[
    {status:202},{status:206},{headers:{'Content-Range':'bytes 0-63/128'}},
    {headers:{'Content-Type':'text/plain'}},
  ];
  for(const init of options){
    let complete=false;
    const f=fixture({permissions:[...registrar,'graduation.draft'],canDraft:true,currentReply:()=>new Response(JSON.stringify(released),complete?
      {headers:{'Content-Type':'Application/JSON; charset=UTF-8'}}:{...init,headers:{'Content-Type':'application/json',...init.headers}})});
    const unavailable=await f.render(graduation,{from:cursor});
    assert.match(unavailable,/Current graduation record could not be verified/);
    assert.doesNotMatch(unavailable,/Released internally|Fictional class|2026-11-29|No current draft|Choose the exact current placement|Review exact graduation record/);
    assert.deepEqual(click(unavailable,'Back to student record'),{path:profile,query:{from:cursor}});
    const retry=click(unavailable,'Retry this student’s graduation overview');
    assert.deepEqual(retry,{path:graduation,query:{from:cursor}});
    assert.deepEqual(f.calls.map(({path})=>path),[member,capability,allocation,records]);
    complete=true;
    const verified=await f.render(retry.path,retry.query);
    assert.match(verified,/Released internally/);
    assert.match(verified,/Review exact graduation record/);
    assert.deepEqual(f.calls.slice(4).map(({path})=>path),[member,capability,allocation,records]);
    assert.equal(f.writes.length,0);
  }
});

test('an authorized absent graduation record remains distinct from partial data and denied authority',async()=>{
  const missing=fixture({status:404});
  const html=await missing.render(graduation,{from:cursor});
  assert.match(html,/No current draft or released record is available/);
  assert.doesNotMatch(html,/Current graduation record could not be verified/);
  assert.deepEqual(missing.calls.map(({path})=>path),[member,capability,allocation,records]);
  const denied=fixture({status:403});
  await assert.rejects(denied.render(graduation,{from:cursor}),notFound);
  assert.deepEqual(denied.calls.map(({path})=>path),[member,capability,allocation,records]);
});
