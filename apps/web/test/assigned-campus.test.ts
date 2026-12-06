import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {test} from 'node:test';
import {compileFunction} from 'node:vm';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as campusContracts from '../lib/campus-directory-contracts.ts';

const login='synthetic-current-staff';
const school='c07f6910-0c06-44e1-a973-000000000100';
const otherSchool='c07f6910-0c06-44e1-a973-000000000101';
const campus='c07f6910-0c06-44e1-a973-000000000120';
const differentCampus='c07f6910-0c06-44e1-a973-000000000121';
const data={id:campus,code:'SYNTHETIC-001',label:'Fictional Assigned Campus'};
const app='/workspace/'+school+'/my-campus-access';
const native='/api/v1/schools/'+school+'/my-campus-access/'+campus;
const noStore={'Cache-Control':'no-store'};
const external=createRequire(import.meta.url);
const denied=new Error('Synthetic school or permission denied');
class ApiError extends Error {
  readonly status:number;
  constructor(status:number){super('Synthetic API error');this.status=status;}
}
function load<T>(path:string,deps:Record<string,unknown>):T {
  const source=new URL(path,import.meta.url);
  const js=ts.transpileModule(readFileSync(source,'utf8'),{fileName:source.pathname,
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX}}).outputText;
  const exports={};
  compileFunction(js,['require','exports'])((name:string)=>Object.hasOwn(deps,name)?deps[name]:external(name),exports);
  return exports as T;
}

function setup(reply:()=>Response,permissions=['campus_access.assigned.read']){
  const calls:string[]=[];
  const api={
    ApiError,
    async response(path:string,token:string,...rest:unknown[]){
      assert.equal(token,login);
      assert.deepEqual(rest,[]);
      calls.push(path);
      return reply();
    },
  };
  const helper=load<typeof import('../lib/assigned-campus-api.ts')>('../lib/assigned-campus-api.ts',{
    'server-only':{},'./api':api,'./campus-directory-contracts':campusContracts,
  });
  const page=load<typeof import('../app/workspace/[schoolId]/my-campus-access/page')>(
    '../app/workspace/[schoolId]/my-campus-access/page.tsx',{
      'next/navigation':{notFound(){throw denied;}},
      '../../../../lib/api':api,'../../../../lib/assigned-campus-api':helper,
      '../../../../lib/academic-view':{
        academicView: (task:Promise<unknown>)=>task,
        async signedSchool(id:string){
          if(id!==school)throw denied;
          return {school:{id,displayName:'Fictional School',permissions},token:login};
        },
      },
      '../homework/frame':{HomeworkFrame:({children}:{children:unknown})=>children},
      '../my-report-cards/print-controls':{RevalidatePrivatePage:()=>null},
    }).default;
  return {calls,show:async(query:Record<string,string|string[]|undefined>={},schoolId=school)=>
    renderToStaticMarkup(await page({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(query)}))};
}

test('known assigned campus opens from a deliberately submitted private form and returns only the exact catalogue metadata',async()=>{
  const f=setup(()=>Response.json(data,{headers:noStore}));
  const home=await f.show();
  assert.ok(home.includes('action="'+app+'"'));
  assert.match(home,/Check a known assigned campus/);
  assert.doesNotMatch(home,/Fictional Assigned Campus|SYNTHETIC-001|Recorded assigned campus/);
  assert.deepEqual(f.calls,[]);
  const record=await f.show({campus:'  '+campus.toUpperCase()+'  '});
  assert.match(record,/Recorded assigned campus/);
  assert.match(record,/Fictional Assigned Campus/);
  assert.match(record,/SYNTHETIC-001/);
  assert.doesNotMatch(record,/access-grants|campus-directory|Check this campus again/);
  assert.deepEqual(f.calls,[native]);
});

test('wrong school, directory-only authority, nil UUID, and ambiguous selection cannot query an assigned campus',async()=>{
  for(const permissions of [[],['campuses.directory.read'],['campus_access.grants.manage']]){
    const f=setup(()=>Response.json(data,{headers:noStore}),permissions);
    await assert.rejects(f.show({campus}),denied);
    assert.deepEqual(f.calls,[]);
  }
  const f=setup(()=>Response.json(data,{headers:noStore}));
  await assert.rejects(f.show({campus},otherSchool),denied);
  await assert.rejects(f.show({campus:[campus,differentCampus]}),denied);
  for(const invalid of ['malformed','00000000-0000-0000-0000-000000000000']){
    assert.match(await f.show({campus:invalid}),/No campus was checked/);
  }
  assert.deepEqual(f.calls,[]);
});

test('fresh native revocation, expiry, or unavailable modules drop previous metadata without directory fallback',async()=>{
  for(const status of [403,404]){
    let allowed=true;
    const f=setup(()=>{
      if(!allowed)throw new ApiError(status);
      return Response.json(data,{headers:noStore});
    });
    assert.match(await f.show({campus}),/Fictional Assigned Campus/);
    allowed=false;
    const result=await f.show({campus});
    assert.match(result,/This campus is not available to your account in this school/);
    assert.doesNotMatch(result,/Fictional Assigned Campus|SYNTHETIC-001|Check this campus again/);
    assert.deepEqual(f.calls,[native,native]);
  }
  for(const status of [401,429]){
    const f=setup(()=>{throw new ApiError(status);});
    await assert.rejects(f.show({campus}),ApiError);
    assert.deepEqual(f.calls,[native]);
  }
});

test('inexact, cacheable, malformed or partial replies provide only deliberate recheck of the same campus',async()=>{
  for(const reply of [
    ()=>Response.json({...data,id:differentCampus},{headers:noStore}),
    ()=>Response.json({...data,private:'private-synthetic-student'},{headers:noStore}),
    ()=>Response.json(data),
    ()=>Response.json(data,{headers:{'Cache-Control':'public, max-age=60'}}),
    ()=>Response.json(data,{headers:noStore,status:206}),
    ()=>Response.json(data,{headers:{...noStore,'Content-Range':'items 0-0/1'}}),
    ()=>new Response('{',{headers:{...noStore,'Content-Type':'application/json'}}),
    ()=>new Response(JSON.stringify(data),{headers:noStore}),
    ()=>{throw new ApiError(503);},
    ()=>{throw new DOMException('Synthetic timeout','TimeoutError');},
    ()=>{throw new TypeError('Synthetic transport failure');},
  ]){
    const f=setup(reply);
    const body=await f.show({campus});
    assert.match(body,/Current assigned campus information could not be verified/);
    assert.doesNotMatch(body,/Fictional Assigned Campus|SYNTHETIC-001|private-synthetic-student/);
    assert.ok(body.includes('href="'+app+'?campus='+campus+'">Check this campus again</a>'));
    assert.deepEqual(f.calls,[native]);
  }
});

function chunkedCampus(chunks:Uint8Array[]){
  const counts={pulls:0,cancels:0};
  const body=new ReadableStream<Uint8Array>({
    pull(controller){
      const chunk=chunks[counts.pulls++];
      if(chunk)controller.enqueue(chunk);
      else controller.close();
    },
    cancel(){counts.cancels++;},
  },{highWaterMark:0});
  return {counts,body,reply:new Response(body,{headers:{...noStore,'Content-Type':'application/json'}})};
}

test('an exact assigned campus can contain UTF-8 characters split between native chunks',async()=>{
  const label='École 東京';
  const bytes=new TextEncoder().encode(JSON.stringify({...data,label}));
  const split=bytes.indexOf(0xc3)+1;
  assert.ok(split>0);
  const source=chunkedCampus([bytes.subarray(0,split),bytes.subarray(split)]);
  const f=setup(()=>source.reply);
  const result=await f.show({campus});
  assert.match(result,/Recorded assigned campus/);
  assert.ok(result.includes(label));
  assert.deepEqual(f.calls,[native]);
  assert.deepEqual(source.counts,{pulls:3,cancels:0});
  assert.equal(source.body.locked,false);
});

test('oversized padding and broken UTF-8 stop the stream, show no details and permit only manual exact retry',async()=>{
  const encode=(text:string)=>new TextEncoder().encode(text);
  const wire=encode(JSON.stringify(data));
  const prefix=encode(JSON.stringify({...data,label:'ASCII'}).split('ASCII')[0]);
  for(const chunks of [
    [wire,new Uint8Array(2048).fill(0x20)],
    [Uint8Array.from([...prefix,0xc3]),Uint8Array.from([0x28,...encode('"}')])],
  ]){
    const source=chunkedCampus(chunks);
    let fresh=false;
    const f=setup(()=>fresh?Response.json(data,{headers:noStore}):source.reply);
    const unavailable=await f.show({campus});
    assert.match(unavailable,/Current assigned campus information could not be verified/);
    assert.doesNotMatch(unavailable,/Fictional Assigned Campus|SYNTHETIC-001|Recorded assigned campus/);
    assert.ok(unavailable.includes('href="'+app+'?campus='+campus+'">Check this campus again</a>'));
    assert.deepEqual(f.calls,[native]);
    assert.deepEqual(source.counts,{pulls:2,cancels:1});
    assert.equal(source.body.locked,false);
    fresh=true;
    assert.match(await f.show({campus}),/Fictional Assigned Campus/);
    assert.deepEqual(f.calls,[native,native]);
  }
});
