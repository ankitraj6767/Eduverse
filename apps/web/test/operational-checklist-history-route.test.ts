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

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const school='a7000010-0000-4000-8000-000000000002', kind='OPENING', day='2090-04-03';
const origin='http://127.0.0.1:8080', token='synthetic-checklist-history-reader';
const code='SHARED_AREAS_READY', id='a7000010-0000-4000-8000-000000000001';
const privateDay='/workspace/'+school+'/operational-checklists/'+kind+'/'+day;
const member='/api/v1/me/schools',api='/api/v1/schools/'+school+'/operational-checklists';
const cap=api+'/capabilities',daily=api+'/templates/'+kind+'/days/'+day,history=daily+'/history';
const ready={canRead:true,canConfigure:false,canComplete:false,canClose:false,schoolToday:day};
const row={id,kind,day,templateVersion:1,state:'OPEN',revision:2,items:[{code,checked:true}]};
const completeHistory={id,kind,day,templateVersion:1,state:'OPEN',revision:2,
  changes:[{revision:2,code,checked:true}],nextAfter:null};
const unavailable=/The item changes for this exact routine could not be verified/;
const denied=new Error('synthetic missing scope'),signIn=new Error('synthetic sign-in');
const noStore=(value:unknown,status=200,header:Record<string,string>={})=>
  Response.json(value,{status,headers:{'Cache-Control':'no-store',...header}});
type Query=Record<string,string|string[]|undefined>;
function fixture({capability=()=>noStore(ready),dayReply=()=>noStore(row),permissions=['operational_checklists.read'],isMember=true}:
  {capability?:()=>Response;dayReply?:()=>Response;permissions?:string[];isMember?:boolean}={}) {
  const cache=new Map<string,Record<string,unknown>>();
  const calls:Array<[path:string,query:string]>=[];
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.redirect,'error');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push([url.pathname,url.search]);
    if(url.pathname===member)return Response.json(isMember?
      [{id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions}]:[]);
    if(url.pathname===cap)return capability();
    if(url.pathname===daily)return dayReply();
    assert.equal(url.pathname,history);
    return noStore(completeHistory);
  };
  function load(file:string):Record<string,unknown>{
    const existing=cache.get(file);
    if(existing)return existing;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    cache.set(file,module.exports);
    function importPath(name:string):unknown{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw signIn;}};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      // Only chrome/hydration are substituted; ordinary strict route/transport
      // contracts, access checks and private item histories still execute.
      if(path.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',null,children)};
      if(path.endsWith('/my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    }
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const {default:Page}=load(resolve(web,'app/workspace/[schoolId]/operational-checklists/[kind]/[day]/history/page.tsx')) as {
    default:(props:{params:Promise<{schoolId:string;kind:string;day:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
  };
  return {calls,render:(search:Query={})=>Page({params:Promise.resolve({schoolId:school,kind,day}),
    searchParams:Promise.resolve(search)}).then(renderToStaticMarkup)};
}
const capOnly=[[member,''],[cap,'']];

test('incomplete capability never opens a checklist day or history, then the same explicit full read restores them',async()=>{
  for(const partial of [
    ()=>noStore(ready,206),()=>noStore(ready,200,{'Content-Range':'bytes 0-30/80'}),
    ()=>noStore({...ready,untrustedOwner:'must not render'}),()=>Response.json(ready),
    ()=>new Response(null,{status:503}),
  ]){
    let attempts=0;
    const f=fixture({capability:()=>++attempts===1?partial():noStore(ready)});
    const html=await f.render();
    assert.match(html,unavailable);
    assert.ok(html.includes('href="'+privateDay+'/history"'));
    assert.doesNotMatch(html,/Shared areas ready|Verified item changes|untrustedOwner/);
    assert.deepEqual(f.calls,capOnly);
    f.calls.length=0;
    const restored=await f.render();
    assert.match(restored,/Shared areas ready: Checked/);
    assert.doesNotMatch(restored,unavailable);
    assert.deepEqual(f.calls,[...capOnly,[daily,''],[history,'?run='+id+'&revision=2']]);
  }
});

test('actual scope denial, incomplete day, and stale continuation remain distinct without a history fetch',async()=>{
  for(const [status,error] of [[401,signIn],[403,denied],[404,denied]] as const){
    const f=fixture({capability:()=>new Response(null,{status})});
    await assert.rejects(f.render(),e=>e===error);
    assert.deepEqual(f.calls,capOnly);
  }
  for(const f of [fixture({permissions:['operational_checklists.complete']}),
    fixture({capability:()=>noStore({...ready,canRead:false})}),
    fixture({capability:()=>noStore({...ready,schoolToday:'2090-04-02'})})]){
    await assert.rejects(f.render(),denied);
    assert.deepEqual(f.calls,capOnly);
  }
  const wrong=fixture({isMember:false});
  await assert.rejects(wrong.render(),denied);
  assert.deepEqual(wrong.calls,[[member,'']]);
  const partial=fixture({dayReply:()=>noStore(row,206)});
  const stale=fixture();
  assert.match(await partial.render(),unavailable);
  assert.match(await stale.render({after:'13',revision:'15'}),unavailable);
  for(const f of [partial,stale])assert.deepEqual(f.calls,[...capOnly,[daily,'']]);
});
