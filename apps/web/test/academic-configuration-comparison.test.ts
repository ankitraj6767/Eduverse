import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import test from 'node:test';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {configurationComparison,configurationComparisonChoice,canCompareAcademicConfiguration,
  academicConfigurationComparisonPath,matchesConfigurationComparison} from '../lib/academic-configuration-comparison-contracts.ts';

const id=(n:number)=>'ac129000-0000-4000-8000-'+String(n).padStart(12,'0');
const school=id(1),otherSchool=id(2),sourceYearId=id(3),targetYearId=id(4);
const choice={sourceYearId,targetYearId},scope={school,...choice};
const route='app/workspace/[schoolId]/academic-configuration-comparison/page.tsx';
const membership='/api/v1/me/schools',years='/api/v1/schools/'+school+'/academic-years';
const exact=years+'/'+sourceYearId+'/configuration-comparison?targetYearId='+targetYearId;
const source={id:sourceYearId,label:'Synthetic source year',startsOn:'2030-01-01',endsOn:'2030-12-31'};
const target={id:targetYearId,label:'Synthetic target year',startsOn:'2031-01-01',endsOn:'2031-12-31'};
const comparison={schoolId:school,source,target,
  classes:[{label:'Synthetic class',section:'A',status:'MATCHED'},{label:'Synthetic class',section:'B',status:'SOURCE_ONLY'},
    {label:'Synthetic target class',section:'A',status:'TARGET_ONLY'}],
  subjects:[{code:'ART',sourceLabel:null,targetLabel:'Synthetic art',status:'TARGET_ONLY'},
    {code:'MATH',sourceLabel:'Synthetic mathematics',targetLabel:'Synthetic advanced mathematics',status:'DIFFERENT'}],
  terms:[{label:'Synthetic term',sourceStartsOn:'2030-01-01',sourceEndsOn:'2030-06-30',
    targetStartsOn:'2031-02-01',targetEndsOn:'2031-07-15',status:'DIFFERENT'}]};
const grants=['academics.read','academics.manage'];
const noStore={'Cache-Control':'no-store'};
const gone=new Error('Synthetic notFound'),signedOut=new Error('Synthetic sign-in');
const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);

type Options={grants?:string[];finalGrants?:string[];actor?:string|null;yearReply?:()=>Response;
  comparisonReply?:()=>Response|Promise<Response>;membersReply?:()=>Response};
type Query=Record<string,string|string[]|undefined>;

function fixture(options:Options={}){
  const calls:string[]=[],guardFailures:unknown[]=[],modules=new Map<string,Record<string,unknown>>();
  let memberCalls=0;
  const actor=options.actor===undefined?'synthetic-comparison-actor':options.actor;
  const fetcher:typeof fetch=async(input,init)=>{
    try {
      assert.ok(input instanceof URL);assert.equal(input.origin,'http://127.0.0.1:8080');
      assert.equal(init?.method,'GET');assert.equal(init?.body,undefined);assert.equal(init?.cache,'no-store');
      assert.equal(init?.redirect,'error');assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+actor);
      const path=input.pathname+input.search;calls.push(path);
      if(path===membership){
        memberCalls++;
        return options.membersReply?.()??Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',
          permissions:memberCalls>1?(options.finalGrants??options.grants??grants):(options.grants??grants)}]);
      }
      if(path===years)return options.yearReply?.()??Response.json([source,target],{headers:{'Cache-Control':'no-cache, no-store, max-age=0, must-revalidate'}});
      if(path===exact)return options.comparisonReply?.()??Response.json(comparison,{headers:noStore});
      throw new Error('Unexpected upstream path '+path);
    }catch(error){
      guardFailures.push(error);
      throw error;
    }
  };
  function load(file:string):Record<string,unknown>{
    if(file.endsWith('/lib/auth.ts'))return {sessionToken:async()=>actor};
    const cached=modules.get(file);if(cached)return cached;
    const output=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,compilerOptions:{
      module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0',
    }});
    assert.deepEqual(output.diagnostics,[]);
    const mod={exports:{}};modules.set(file,mod.exports);
    compileFunction(output.outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/headers')return {headers:async()=>new Headers()};
      if(name==='next/navigation')return {notFound:()=>{throw gone;},redirect:()=>{throw signedOut;}};
      if(name==='next/link')return ({children,...attrs}:{children?:ReactNode;href:string})=>createElement('a',attrs,children);
      if(name.endsWith('.module.css'))return new Proxy({},{get:(_target,prop)=>prop==='__esModule'?false:prop});
      if(!name.startsWith('.'))return external(name);
      const local=resolve(dirname(file),name);
      for(const path of [local,local+'.ts',local+'.tsx'])if(existsSync(path)){
        if(path.endsWith('.ts')||path.endsWith('.tsx'))return load(path);
      }
      throw new Error('Unexpected local module '+name);
    },mod,mod.exports,fetcher,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return mod.exports;
  }
  const page=load(resolve(web,route)).default as (props:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
  async function render(query:Query=choice,rawSchool=school){
    try{return renderToStaticMarkup(await page({params:Promise.resolve({schoolId:rawSchool}),searchParams:Promise.resolve(query)}));}
    finally{assert.deepEqual(guardFailures,[]);}
  }
  return {render,calls};
}
test('typed comparison rejects unsafe scope, duplicates, order, semantic mismatches and per-side bounds',()=>{
  assert.equal(canCompareAcademicConfiguration(grants),true);
  for(const grant of grants)assert.equal(canCompareAcademicConfiguration([grant]),false);
  assert.equal(configurationComparisonChoice.safeParse({sourceYearId,targetYearId:sourceYearId}).success,false);
  assert.equal(configurationComparisonChoice.safeParse({...choice,after:'private'}).success,false);
  const value=configurationComparison.parse(comparison);
  assert.equal(matchesConfigurationComparison(scope,value),true);
  assert.equal(matchesConfigurationComparison({...scope,school:otherSchool},value),false);
  assert.equal(matchesConfigurationComparison({...scope,targetYearId:sourceYearId},value),false);
  assert.equal(academicConfigurationComparisonPath(school,choice),'/workspace/'+school+'/academic-configuration-comparison?'+new URLSearchParams(choice));
  const cases=[
    {...comparison,studentId:id(99)},
    {...comparison,classes:[...comparison.classes].reverse()},
    {...comparison,classes:[comparison.classes[0],comparison.classes[0]]},
    {...comparison,subjects:[{...comparison.subjects[1],status:'MATCHED'}]},
    {...comparison,subjects:[{...comparison.subjects[0],sourceLabel:'Unexpected source'}]},
    {...comparison,terms:[{...comparison.terms[0],targetStartsOn:null}]},
    {...comparison,terms:[{...comparison.terms[0],status:'MATCHED'}]},
    {...comparison,classes:Array.from({length:401},(_,n)=>({label:String(n).padStart(4,'0'),section:'A',status:'SOURCE_ONLY'}))},
  ];
  for(const bad of cases)assert.equal(configurationComparison.safeParse(bad).success,false);
});
test('exact read-only route renders current comparison and actual stored term dates',async()=>{
  const f=fixture();
  const html=await f.render();
  assert.match(html,/Academic year configuration comparison/);
  assert.match(html,/Synthetic advanced mathematics/);
  assert.match(html,/Source year only/);
  assert.match(html,/Target year only/);
  assert.match(html,/Different stored values/);
  assert.match(html,/2030-01-01/);
  assert.match(html,/2031-07-15/);
  assert.match(html,/Nothing is copied, date-shifted, approved or reserved/);
  assert.doesNotMatch(html,/<button[^>]*>[^<]*(Copy|Apply|Promote)/i);
  assert.deepEqual(f.calls,[membership,years,exact,membership]);
});
test('no comparison read for missing, duplicated or injected query fields',async()=>{
  for(const query of [{},{...choice,targetYearId:sourceYearId},{...choice,targetYearId:[targetYearId,targetYearId]},{...choice,school:otherSchool}]){
    const f=fixture();
    const html=await f.render(query);
    assert.doesNotMatch(html,/Synthetic advanced mathematics/);
    assert.deepEqual(f.calls,[membership,years,membership]);
  }
});
test('denied scope or lost grants never render the comparison',async()=>{
  for(const options of [{grants:['academics.read']},{grants:['academics.manage']},{finalGrants:['academics.read']}]){
    const f=fixture(options);
    await assert.rejects(()=>f.render(),error=>error===gone);
    if(options.grants)assert.deepEqual(f.calls,[membership]);
  }
  const foreign=fixture();await assert.rejects(()=>foreign.render(choice,otherSchool),error=>error===gone);
  const loggedOut=fixture({actor:null});await assert.rejects(()=>loggedOut.render(),error=>error===signedOut);
  for(const status of [403,404]){
    const f=fixture({comparisonReply:()=>new Response('must not disclose',{status})});
    await assert.rejects(()=>f.render(),error=>error===gone);
  }
});
test('incomplete, foreign, stale and oversized comparison responses fail closed',async()=>{
  const malformed=[
    ()=>Response.json(comparison),
    ()=>Response.json(comparison,{headers:{'Cache-Control':'public, no-store'}}),
    ()=>Response.json(comparison,{headers:{...noStore,'Content-Range':'bytes 0-10/20'}}),
    ()=>Response.json(comparison,{status:206,headers:noStore}),
    ()=>Response.json({...comparison,schoolId:otherSchool},{headers:noStore}),
    ()=>Response.json({...comparison,target:{...target,id:id(5)}},{headers:noStore}),
    ()=>new Response(JSON.stringify(comparison),{headers:{...noStore,'Content-Type':'text/plain'}}),
    ()=>new Response(JSON.stringify(comparison).replace('"schoolId":','"schoolId":"'+otherSchool+'","schoolId":'),{headers:{...noStore,'Content-Type':'application/json'}}),
    ()=>new Response(JSON.stringify(comparison),{headers:{...noStore,'Content-Type':'application/json','Content-Length':'1'}}),
    ()=>new Response(new Uint8Array([0xff]),{headers:{...noStore,'Content-Type':'application/json'}}),
    ()=>new Response(JSON.stringify(comparison).padEnd(2_000_001),{headers:{...noStore,'Content-Type':'application/json'}}),
  ];
  for(const reply of malformed){
    const f=fixture({comparisonReply:reply});
    const html=await f.render();
    assert.match(html,/Comparison temporarily unavailable/);
    assert.doesNotMatch(html,/Synthetic advanced mathematics/);
    assert.deepEqual(f.calls,[membership,years,exact,membership]);
  }
  for(const [status,message] of [[409,/Comparison needs a fresh request/],[422,/Comparison exceeds the supported limit/]] as const){
    const f=fixture({comparisonReply:()=>new Response(null,{status})});
    const html=await f.render();
    assert.match(html,message);assert.doesNotMatch(html,/Synthetic advanced mathematics/);
  }
});
test('known exact year IDs remain available when the directory is unavailable',async()=>{
  const f=fixture({yearReply:()=>new Response(null,{status:503})});
  const html=await f.render();
  assert.match(html,/Academic year options could not be verified/);
  assert.match(html,/Synthetic advanced mathematics/);
  assert.deepEqual(f.calls,[membership,years,exact,membership]);
});
