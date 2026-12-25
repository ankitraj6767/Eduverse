import assert from 'node:assert/strict';
import test from 'node:test';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import type {MarkMetadataObservation} from '../lib/exam-mark-session-metadata-contracts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'e86c5c15-13d2-4b47-987a-'+String(n).padStart(12,'0');
const school=id(1),exam=id(2),foreign=id(3),origin='http://127.0.0.1:8080',token='synthetic-mark-metadata';
const membership='/api/v1/me/schools',point='/api/v1/schools/'+school+'/exam-mark-sessions/'+exam;
const scope={school,exam},value={id:exam,title:'Synthetic exact exam',examOn:'2092-01-02',classLabel:'Class 9',section:'A',subjectLabel:'Mathematics',state:'PUBLISHED',maximumPoints:12.35};
const privateHeaders={'Cache-Control':'no-store'};
const json=(body:unknown,status=200)=>Response.json(body,{status,headers:privateHeaders});
const missing=new Error('not-found'),signedOut=new Error('sign-in');
function fixture({permissions=['exams.manage'],afterPermissions,pointResponse,tokenAt=0,requestOrigin=origin}:{
  permissions?:string[];afterPermissions?:string[];pointResponse?:()=>Response;tokenAt?:number;requestOrigin?:string;
}={}){
  const calls:string[]=[],cache=new Map<string,Record<string,unknown>>();let members=0,sessions=0;
  const transport:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,origin);assert.equal(url.search,'');assert.equal(options?.method,'GET');
    assert.equal(options?.body,undefined);assert.equal(options.cache,'no-store');assert.equal(options.redirect,'error');
    assert.equal(new Headers(options.headers).get('Authorization'),'Bearer '+token);calls.push(url.pathname);
    if(url.pathname===membership){
      members++;
      return json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions:members>1&&afterPermissions?afterPermissions:permissions},
        {id:foreign,slug:'foreign-school',displayName:'Other school',permissions:['exams.manage']}]);
    }
    assert.equal(url.pathname,point);
    return pointResponse?.()??json(value);
  };
  function load(file:string):Record<string,unknown>{
    const found=cache.get(file);if(found)return found;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);const m={exports:{}};cache.set(file,m.exports);
    const importer=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/headers')return {headers:async()=>new Headers({origin:requestOrigin})};
      if(name==='next/navigation')return {notFound:()=>{throw missing;},redirect:()=>{throw signedOut;}};
      if(name==='next/link')return ({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children);
      if(!name.startsWith('.'))return external(name);
      const target=resolve(dirname(file),name);
      if(target===resolve(web,'lib/auth'))return {sessionToken:async()=>++sessions===tokenAt?'other-session':token,appOrigin:()=>origin};
      return load([target,target+'.ts',target+'.tsx'].find(existsSync)??target);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(importer,m,m.exports,transport,{env:{EDUVERSE_API_ORIGIN:origin}});
    return m.exports;
  }
  const dir=resolve(web,'app/workspace/[schoolId]/exam-marks/session-check');
  const check=load(resolve(dir,'actions.ts')).checkMarkSession as (raw:unknown)=>Promise<MarkMetadataObservation>;
  const Page=load(resolve(dir,'page.tsx')).default as (args:{params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string>>})=>Promise<ReactNode>;
  return {calls,check:(raw:unknown=scope)=>check(raw),render:(query:Record<string,string>={})=>Page({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(query)}).then(renderToStaticMarkup)};
}
test('manager-only or assigned mark operator can check exact known metadata without any session list, roster or mark read',async()=>{
  for(const permissions of [['exams.manage'],['exams.marks.enter'],['exams.marks.approve'],['exams.marks.publish']]){
    const f=fixture({permissions});assert.deepEqual(await f.check(),{kind:'found',value});
    assert.deepEqual(f.calls,[membership,point,membership]);
  }
  const empty=fixture({pointResponse:()=>json({...value,maximumPoints:null})});
  assert.deepEqual(await empty.check(),{kind:'found',value:{...value,maximumPoints:null}});
});
test('metadata does not inherit read-only or role labels, native denies peer/disabled and wrong selected ID',async()=>{
  for(const permissions of [['exams.read'],['owner'],['academics.manage'],[]]){
    const f=fixture({permissions});assert.deepEqual(await f.check(),{kind:'unavailable'});assert.deepEqual(f.calls,[membership]);
  }
  for(const status of [403,404,503]){
    const f=fixture({pointResponse:()=>json({},status)});assert.deepEqual(await f.check(),{kind:'unavailable'});assert.deepEqual(f.calls,[membership,point]);
  }
  const wrong=fixture({pointResponse:()=>json({...value,id:foreign})});assert.deepEqual(await wrong.check(),{kind:'unavailable'});
});
test('exact private decimal maximum supports two places and null; excessive precision or exponent cannot be rounded into accepted evidence',async()=>{
  for(const decimal of ['0.01','12.30','999999.99','100','null']){
    const f=fixture({pointResponse:()=>new Response(JSON.stringify(value).replace('12.35',decimal),{headers:{...privateHeaders,'Content-Type':'application/json'}})});
    assert.equal((await f.check()).kind,'found');
  }
  for(const decimal of ['0','0.001','12.3500000000000000001','1e1','-1','1000000','999999.999']){
    const f=fixture({pointResponse:()=>new Response(JSON.stringify(value).replace('12.35',decimal),{headers:{...privateHeaders,'Content-Type':'application/json'}})});
    assert.deepEqual(await f.check(),{kind:'unavailable'});
  }
});
test('closed exact metadata refuses private wire contradictions, duplicate fields and extra protected data',async()=>{
  for(const pointResponse of [
    ()=>Response.json(value),
    ()=>Response.json(value,{headers:{'Cache-Control':'no-store, public'}}),
    ()=>Response.json(value,{headers:{'Cache-Control':'no-store, no-store'}}),
    ()=>Response.json(value,{status:206,headers:privateHeaders}),
    ()=>Response.json({...value,studentName:'Do not render',points:4},{headers:privateHeaders}),
    ()=>new Response(JSON.stringify(value).replace('"maximumPoints":','"maximumPoints":12.35,"maximumPoints":'),{headers:{...privateHeaders,'Content-Type':'application/json'}}),
    ()=>Response.json(value,{headers:{...privateHeaders,Age:'1'}}),
    ()=>Response.json(value,{headers:{...privateHeaders,'Content-Range':'bytes 0-99/500'}}),
  ]){
    const f=fixture({pointResponse});assert.deepEqual(await f.check(),{kind:'unavailable'});
  }
});
test('late membership loss, different literal replacement grant, session rotation and bad origin withhold metadata',async()=>{
  for(const afterPermissions of [[],['exams.read'],['exams.marks.enter']]){
    const f=fixture({afterPermissions});assert.deepEqual(await f.check(),{kind:'unavailable'});assert.deepEqual(f.calls,[membership,point,membership]);
  }
  const rotate=fixture({tokenAt:4});assert.deepEqual(await rotate.check(),{kind:'unavailable'});
  const bad=fixture({requestOrigin:'http://127.0.0.1:9999'});assert.deepEqual(await bad.check(),{kind:'unavailable'});assert.equal(bad.calls.length,0);
  const invalid=fixture();assert.deepEqual(await invalid.check({...scope,exam:'bad'}),{kind:'unavailable'});assert.equal(invalid.calls.length,0);
});
test('private exact check page renders only deliberate known ID form without fetching sessions or exposing marks',async()=>{
  const f=fixture(),html=await f.render();
  assert.match(html,/Check exact examination session/);assert.match(html,/Known examination session ID/);
  assert.match(html,/Check exact session metadata only/);assert.match(html,/<fieldset[^>]*disabled/);
  assert.doesNotMatch(html,/Synthetic exact exam|Other school|MarkEditor|First mark candidates|Open marks/);
  assert.deepEqual(f.calls,[membership]);
  const no=fixture({permissions:['exams.read']});await assert.rejects(no.render(),missing);
  const query=fixture();await assert.rejects(query.render({exam}),missing);assert.equal(query.calls.length,0);
});
