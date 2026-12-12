import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url));
const external=createRequire(import.meta.url);
const id=(n:number)=>'a5070ca3-8aeb-41fe-aaf6-'+String(n).padStart(12,'0');
const [school,student,after,route,stop,assignment]=Array.from({length:6},(_,i)=>id(i+1));
const origin='http://127.0.0.1:8080';
const token='synthetic-assignment-staff';
const studentApi='/api/v1/schools/'+school+'/students/'+student;
const transport='/api/v1/schools/'+school+'/transport';
const exact=transport+'/students/'+student+'/assignment';
const base='/workspace/'+school+'/students/'+student+'/transport';
const preflight=['GET /api/v1/me/schools','GET '+transport+'/assignment-capabilities','GET '+studentApi,
  'GET '+exact+'-options','GET '+exact];
const reads=[...preflight,'GET '+transport+'/assignment-route-options?limit=21&after='+after,
  'GET '+transport+'/assignment-route-options/'+route+'/stops'];
const write='POST '+exact;
const routeOption={id:route,code:'SYNTHETIC',label:'Synthetic route'};
const stopOption={id:stop,position:1,label:'Synthetic stop',pickup:'07:20',dropOff:null};
const record={id:assignment,routeId:route,stopId:stop,routeLabel:routeOption.label,stopLabel:stopOption.label,
  pickup:stopOption.pickup,dropOff:null,timezone:'Asia/Kolkata',assignedOn:'2026-12-07',active:true};
const unconfirmed={kind:'stale',
  message:'The change could not be confirmed. Reload the exact student’s assignment before trying again.'};
const native=(body:unknown,status=200)=>Response.json(body,{status,headers:{'Cache-Control':'no-store'}});

// Exercise the actual action, scope check and assignment adapter with one synthetic school/learner.
function fixture({ack=()=>native(record,201),current=()=>native({},404),granted=true}:
  {ack?:()=>Response;current?:()=>Response;granted?:boolean}={}){
  const modules=new Map<string,Record<string,unknown>>();
  const calls:string[]=[],invalidated:string[]=[];
  const transportErrors:unknown[]=[];
  const fetchFixture:typeof fetch=async(url,request)=>{
    try{
      assert.ok(url instanceof URL);
      assert.equal(url.origin,origin);
      assert.equal(request?.cache,'no-store');
      assert.equal(request?.redirect,'error');
      const headers=new Headers(request?.headers);
      assert.equal(headers.get('authorization'),'Bearer '+token);
      const key=request?.method+' '+url.pathname+url.search;
      calls.push(key);
      if(key===write){
        assert.equal(headers.get('content-type'),'application/json');
        assert.deepEqual(JSON.parse(String(request?.body)),{routeId:route,stopId:stop});
        return ack();
      }
      assert.equal(request?.body,undefined);
      if(key===reads[0])return native([{id:school,slug:'synthetic-school',displayName:'Synthetic school',
        permissions:granted?['students.read','transport.assignments.manage']:['students.read']}]);
      if(key===reads[1])return native({canManage:true});
      if(key===reads[2])return native({id:student,displayName:'Synthetic learner',studentNumber:'TEST-1',revision:0});
      if(key===reads[3])return native({eligible:true});
      if(key===reads[4])return current();
      if(key===reads[5])return native([routeOption]);
      if(key===reads[6])return native([stopOption]);
      throw new Error('Unexpected transport: '+key);
    }catch(error){transportErrors.push(error);throw error;}
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
      fileName:file,reportDiagnostics:true,compilerOptions:{
        module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0',
      },
    });
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    const from=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(name==='next/cache')return {revalidatePath:(path:string)=>invalidated.push(path)};
      if(name==='next/link')return {__esModule:true,default:({prefetch,...props}:{prefetch?:boolean})=>createElement('a',props)};
      if(name.endsWith('.module.css'))return {panel:'panel',items:'items'};
      if(name==='next/navigation')return {
        notFound:()=>{throw new Error('Fixture refused scope');},
        redirect:()=>{throw new Error('Fixture requires sign-in');},
      };
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,appOrigin:()=>origin};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      from,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const actions=load(resolve(web,'app/workspace/[schoolId]/students/[studentId]/transport/actions.ts')) as
    typeof import('../app/workspace/[schoolId]/students/[studentId]/transport/actions.ts');
  return {calls,invalidated,render:async(searchParams:Record<string,string|string[]|undefined>={})=>{
    const view=load(resolve(web,'app/workspace/[schoolId]/students/[studentId]/transport/page.tsx')) as
      typeof import('../app/workspace/[schoolId]/students/[studentId]/transport/page.tsx');
    try{return renderToStaticMarkup(await view.default({params:Promise.resolve({schoolId:school,studentId:student}),
      searchParams:Promise.resolve(searchParams)}));}
    finally{assert.deepEqual(transportErrors,[]);}
  },run:async(confirmed=true)=>{
    const form=new FormData();
    if(confirmed)form.set('confirmed','yes');
    form.set('stopId',stop);
    try{return await actions.assignStudentTransport(school,student,route,after,form);}
    finally{assert.deepEqual(transportErrors,[]);}
  }};
}

for(const [problem,headers] of [
  ['non-JSON',{'Content-Type':'text/plain'}],
  ['missing media',{}],
  ['a range',{'Content-Type':'application/json','Content-Range':'bytes 0-10/100'}],
] as const){
  test('a plausible 201 with '+problem+' does not confirm or refresh an assignment',async()=>{
    const f=fixture({ack:()=>new Response(Buffer.from(JSON.stringify(record)),{status:201,
      headers:{'Cache-Control':'no-store',...headers}})});
    assert.deepEqual(await f.run(),unconfirmed);
    assert.deepEqual(f.calls,[...reads,write]);
    assert.deepEqual(f.invalidated,[]);
  });
}
test('canonical parameterized JSON 201 confirms the exact assignment and refreshes only its page',async()=>{
  const f=fixture({ack:()=>Response.json(record,{status:201,headers:{
    'Cache-Control':'no-store','Content-Type':'application/json; charset=utf-8',
  }})});
  assert.equal((await f.run()).kind,'success');
  assert.deepEqual(f.calls,[...reads,write]);
  assert.deepEqual(f.invalidated,[base]);
});
test('an unconfirmed write does not replay when exact readback already sees the assignment',async()=>{
  let saved=false;
  const f=fixture({
    ack:()=>{saved=true;return Response.json(record,{status:201,headers:{'Content-Type':'text/plain'}});},
    current:()=>saved?native(record):native({},404),
  });
  assert.deepEqual(await f.run(),unconfirmed);
  assert.deepEqual(f.calls,[...reads,write]);
  assert.equal((await f.run()).kind,'stale');
  assert.deepEqual(f.calls,[...reads,write,...preflight]);
  assert.deepEqual(f.invalidated,[]);
});
test('review, scoped grant, exact stop and canonical status remain required',async()=>{
  const unreviewed=fixture();
  assert.equal((await unreviewed.run(false)).kind,'error');
  assert.deepEqual(unreviewed.calls,[]);
  const denied=fixture({granted:false});
  await assert.rejects(denied.run(),/Fixture refused scope/);
  assert.deepEqual(denied.calls,preflight.slice(0,1));
  for(const ack of [()=>native({...record,stopId:id(8)},201),()=>native(record,200),()=>native(record,206)]){
    const f=fixture({ack});
    assert.deepEqual(await f.run(),unconfirmed);
    assert.deepEqual(f.calls,[...reads,write]);
    assert.deepEqual(f.invalidated,[]);
  }
});


test('partial current transport assignment keeps only a same-student read-only retry',async()=>{
  for(const unverifiedResponse of [
    ()=>native(record,206),
    ()=>Response.json(record,{status:200,headers:{'Cache-Control':'no-store','Content-Range':'bytes 0-33/80'}}),
    ()=>Response.json(record),
    ()=>native({},503),
  ]){
    const f=fixture({current:unverifiedResponse});
    const html=await f.render({after,route});
    assert.match(html,/Current assignment not verified/);
    assert.match(html,/Retry this exact assignment/);
    assert(html.includes('href="'+base+'?after='+after+'&amp;route='+route+'"'));
    assert.doesNotMatch(html,/Synthetic route|Synthetic stop|No active transport assignment|Choose a published route|Review revocation/);
    assert.deepEqual(f.calls,[...preflight.slice(0,3),'GET '+exact]);
    assert.deepEqual(f.invalidated,[]);
  }
});

test('an ordinary active assignment and genuine absence preserve the original workflows',async()=>{
  const active=fixture({current:()=>Response.json(record,{headers:{
    'Content-Type':'Application/JSON; charset="utf-8"','Cache-Control':'private, no-store',
  }})});
  const rendered=await active.render();
  assert.match(rendered,/Synthetic route/);
  assert.match(rendered,/Synthetic stop/);
  assert.match(rendered,/Review revocation/);
  assert.doesNotMatch(rendered,/Current assignment not verified|Choose a published route/);
  assert.deepEqual(active.calls,[...preflight.slice(0,3),'GET '+exact,'GET '+exact+'-options']);
  assert.deepEqual(active.invalidated,[]);
  const absent=fixture();
  const selection=await absent.render({after,route});
  assert.match(selection,/No active transport assignment for this student/);
  assert.match(selection,/Choose a published route/);
  assert.doesNotMatch(selection,/Current assignment not verified|Review revocation/);
  assert.deepEqual(absent.calls,[...preflight.slice(0,3),'GET '+exact,'GET '+exact+'-options',...reads.slice(5)]);
  assert.deepEqual(absent.invalidated,[]);
});

test('the current transport page preserves definite sign-in and authority failures',async()=>{
  for(const [status,message] of [[401,/Fixture requires sign-in/],[403,/Fixture refused scope/]] as const){
    const f=fixture({current:()=>native(null,status)});
    await assert.rejects(f.render({after,route}),message);
    assert.deepEqual(f.calls,[...preflight.slice(0,3),'GET '+exact]);
    assert.deepEqual(f.invalidated,[]);
  }
});
