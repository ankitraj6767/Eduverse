import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {test} from 'node:test';
import {compileFunction} from 'node:vm';
import {renderToStaticMarkup} from 'react-dom/server';
import type {ReactNode} from 'react';
import ts from 'typescript';
import * as recognition from '../lib/staff-recognition-contracts.ts';
import * as sports from '../lib/staff-approved-sports.ts';
import * as cache from '../lib/private-response-cache.ts';

const id=(n:number)=>'836fe27e-a88d-4222-9ecf-'+String(n).padStart(12,'0');
const scope={schoolId:id(1),studentId:id(2)},after=id(3);
const row=(n:number)=>({id:id(n),title:'Approved sport '+n,kind:'SPORT',state:'APPROVED',revision:1,
  classLabel:'Fictional class',academicYearLabel:'Fictional year',section:'A',recordedOn:'2099-09-02',releasedOn:null});
const privateHeaders={'Cache-Control':'no-store'};
const deps=createRequire(import.meta.url);
class Denial extends Error {}
function moduleFor<T>(path:string,mocks:Record<string,unknown>):T{
  const file=new URL(path,import.meta.url);
  const compiled=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{target:ts.ScriptTarget.ES2022,module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,ignoreDeprecations:'6.0'}});
  assert.deepEqual(compiled.diagnostics,[]);
  const exports={};
  compileFunction(compiled.outputText,['require','exports'])((name:string)=>{
    if(Object.hasOwn(mocks,name))return mocks[name];
    if(name==='zod'||name==='react/jsx-runtime')return deps(name);
    throw Error('Unexpected test import: '+name);
  },exports);
  return exports as T;
}

function render(reply:()=>Response,grants={canRead:true,canPublish:true}){
  const urls:string[]=[];
  const api=moduleFor<Record<string,unknown>>('../lib/staff-recognition-api.ts',{
    'server-only':{},'./api':{response:async(path:string,token:string)=>{
      assert.equal(token,'known-staff');urls.push(path);return reply();
    }},
    './staff-recognition-contracts':recognition,'./staff-approved-sports':sports,'./private-response-cache':cache,
  });
  const p=moduleFor<{default:(props:{params:Promise<typeof scope>;searchParams:Promise<Record<string,string|string[]>>})=>Promise<ReactNode>}>(
    '../app/workspace/[schoolId]/students/[studentId]/recognition/approved-sports/page.tsx',{
      'next/navigation':{notFound:()=>{throw new Denial();}},
      '../../../../../../../lib/academic-view':{academicView:(value:unknown)=>value},
      '../../../../../../../lib/api':{ApiError:class extends Error{}},
      '../../../../../../../lib/staff-recognition-api':api,
      '../../../../../../../lib/staff-recognition-contracts':recognition,
      '../../../../../../../lib/staff-approved-sports':sports,
      '../../../../homework/frame':{HomeworkFrame:({children}:{children:ReactNode})=>children},
      '../../../../homework/homework.module.css':{},
      '../access':{staffRecognitionAccess:async(school:string,grant:string)=>{
        assert.equal(school,scope.schoolId);assert.equal(grant,'canRead');
        if(!grants.canRead)throw new Denial();
        return {school:{id:school,displayName:'Fictional school'},token:'known-staff',grants};
      }},
    });
  return {urls, page:async(query:Record<string,string|string[]>={after})=>renderToStaticMarkup(await p.default({
    params:Promise.resolve(scope),searchParams:Promise.resolve(query),
  }))};
}

test('exact approved-sports list uses one bounded native query, skips the sentinel, and links to existing review only',async()=>{
  const f=render(()=>Response.json(Array.from({length:21},(_,i)=>row(i+4)),{headers:privateHeaders}));
  const html=await f.page();
  assert.deepEqual(f.urls,['/api/v1/schools/'+scope.schoolId+'/students/'+scope.studentId+
    '/recognition?view=approved-sports&limit=21&after='+after]);
  assert.match(html,/Approved sport 23/);
  assert.doesNotMatch(html,/Approved sport 24/);
  assert.ok(html.includes('href="'+sports.approvedSportsPath(scope,id(23))+'"'));
  assert.ok(html.includes('href="'+recognition.staffRecognitionPath(scope,id(4))+'"'));
  assert.match(html,/Opening a review does not release anything/);
  assert.doesNotMatch(html,/Save reviewed recognition change/);
});

test('unverified or contradictory responses show no recognition records or next link',async()=>{
  for(const response of [
    ()=>Response.json([row(4)],{status:206,headers:privateHeaders}),
    ()=>Response.json([row(4)]),
    ()=>Response.json([{...row(4),kind:'ARTS'}],{headers:privateHeaders}),
    ()=>Response.json([{...row(4),state:'DRAFT',revision:0}],{headers:privateHeaders}),
    ()=>Response.json([row(4),row(4)],{headers:privateHeaders}),
    ()=>Response.json([row(3)],{headers:privateHeaders}),
  ]){
    const f=render(response);
    const html=await f.page();
    assert.match(html,/Check this exact page again/);
    assert.doesNotMatch(html,/Approved sport [0-9]+|Next page|Open exact recognition review/);
    assert.equal(f.urls.length,1);
  }
});

test('missing either privilege and ambiguous cursor are rejected before reading discovery',async()=>{
  for(const grants of [{canRead:false,canPublish:true},{canRead:true,canPublish:false}]){
    const f=render(()=>assert.fail('No discovery follows denied exact scope'),grants);
    await assert.rejects(f.page(),Denial);
    assert.deepEqual(f.urls,[]);
  }
  const f=render(()=>assert.fail('No discovery follows bad cursor'));
  await assert.rejects(f.page({after:[id(3),id(4)]}),Denial);
  assert.deepEqual(f.urls,[]);
});
