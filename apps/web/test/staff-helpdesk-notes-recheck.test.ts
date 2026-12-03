import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),nodeRequire=createRequire(import.meta.url);
const id=(tail:number)=>'ae720001-0000-4000-8000-'+String(tail).padStart(12,'0');
const schoolId=id(1),ticketId=id(2),after=20;
const origin='http://127.0.0.1:8080',member='/api/v1/me/schools',api='/api/v1/schools/'+schoolId+'/helpdesk';
const ticketApi=api+'/queue/'+ticketId,notesApi=ticketApi+'/messages?limit=21&after=20';
const pagePath='/workspace/'+schoolId+'/helpdesk/queue/'+ticketId+'/messages';
const denied=new Error('Synthetic private access denied'),signedOut=new Error('Synthetic signed out');
const note={id:id(3),sequence:21,authorKind:'SUPPORT',body:'Synthetic later follow-up',createdAt:'2026-12-03T13:30:00Z'};
const complete=(records:object[]=[note])=>Response.json(records,{headers:{'Cache-Control':'private, no-store'}});
const ticket={id:ticketId,state:'IN_PROGRESS',revision:1,assignedToMe:true,categoryId:id(4),categoryLabel:'Synthetic category',
  title:'Synthetic staff ticket',body:'Synthetic parent body',resolution:null,createdAt:'2026-12-03T11:00:00Z',closedAt:null};

function fixture(initial:()=>Response,permissions=['helpdesk.queue.read','helpdesk.queue.manage']) {
  let history=initial;
  const reads:string[]=[],modules=new Map<string,Record<string,unknown>>();
  const stubFetch:typeof fetch=async(url,options)=>{
    assert(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.body,undefined);
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('authorization'),'Bearer synthetic-support');
    reads.push(url.pathname+url.search);
    if(url.pathname===member)return Response.json([{id:schoolId,slug:'synthetic-school',displayName:'Synthetic school',permissions}]);
    if(url.pathname===api+'/capabilities')return Response.json({canRead:true,canManage:true,canConfigure:false});
    if(url.pathname===ticketApi)return Response.json(ticket);
    assert.equal(url.pathname+url.search,notesApi);
    return history();
  };
  function load(file:string):Record<string,unknown> {
    const cached=modules.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(path:string)=>{assert.equal(path,'/workspace');throw signedOut;}};
      if(!name.startsWith('.'))return nodeRequire(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>'synthetic-support'};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',null,children)};
      if(name==='./form')return {StaffFollowUpForm:()=>createElement('form',{'aria-label':'Synthetic staff composer'})};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },module,module.exports,stubFetch,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/helpdesk/queue/[ticketId]/messages/page.tsx')) as
    typeof import('../app/workspace/[schoolId]/helpdesk/queue/[ticketId]/messages/page.tsx');
  return {reads,setHistory(value:()=>Response){history=value;},
    async render(query:Record<string,string>={after:String(after)}){
      reads.length=0;
      return renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId,ticketId}),searchParams:Promise.resolve(query)}));
    }};
}
const expected=[member,api+'/capabilities',ticketApi,notesApi];
const retry=(html:string)=>new URL(html.match(/href="([^"]+)"[^>]*>Retry this note page<\/a>/)?.[1]??'unspecified',origin);

test('staff can retry only the exact note page after an unverified history read and then reopen the ordinary composer',async()=>{
  for(const unavailable of [
    ()=>Response.json([note],{status:206,headers:{'Cache-Control':'no-store'}}),
    ()=>Response.json([note],{headers:{'Content-Range':'items 0-0/*','Cache-Control':'no-store'}}),
    ()=>Response.json([],{status:202,headers:{'Cache-Control':'no-store'}}),
    ()=>Response.json([note]),
    ()=>complete([{...note,sequence:22}]),
    ()=>new Response('{',{headers:{'Cache-Control':'no-store'}}),
    ()=>new Response(null,{status:503}),
    ()=>{throw new DOMException('Private upstream timeout','TimeoutError');},
  ]){
    const f=fixture(unavailable);
    const masked=await f.render();
    assert.match(masked,/Could not verify the follow-up notes for this ticket and page/);
    assert.doesNotMatch(masked,/Synthetic later follow-up|Private upstream timeout|No follow-up notes|Add a private follow-up|staff composer|First page|Next page/);
    assert.deepEqual(f.reads,expected);
    const url=retry(masked);
    assert.equal(url.pathname+url.search,pagePath+'?after=20');
    f.setHistory(()=>complete());
    const recovered=await f.render(Object.fromEntries(url.searchParams));
    assert.match(recovered,/Synthetic later follow-up|Note 21/);
    assert.match(recovered,/Synthetic staff composer/);
    assert.doesNotMatch(recovered,/Retry this note page/);
    assert.deepEqual(f.reads,expected);
  }
});

test('complete empty note page and read-only staff preserve established behavior',async()=>{
  const f=fixture(()=>complete([]),['helpdesk.queue.read']);
  const html=await f.render();
  assert.match(html,/No follow-up notes on this page/);
  assert.match(html,/First page/);
  assert.doesNotMatch(html,/Retry this note page|Synthetic staff composer/);
  assert.deepEqual(f.reads,expected);
});

test('definitive denial never falls back to note retry, and manage-only never reads history',async()=>{
  for(const status of [401,403,404]){
    const f=fixture(()=>new Response(null,{status}));
    await assert.rejects(f.render(),status===401?signedOut:denied);
    assert.deepEqual(f.reads,expected);
  }
  const writeOnly=fixture(()=>complete(),['helpdesk.queue.manage']);
  await assert.rejects(writeOnly.render(),denied);
  assert.deepEqual(writeOnly.reads.slice(0,1),[member]);
  assert(!writeOnly.reads.includes(ticketApi)&&!writeOnly.reads.includes(notesApi));
});
