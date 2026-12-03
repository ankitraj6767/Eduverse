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

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const origin='http://127.0.0.1:8080';
const id=(n:number)=>'adafbe10-0ca9-4020-9c1f-'+String(n).padStart(12,'0');
const schoolId=id(11),ticketId=id(31),after=id(20),otherSchool=id(95);
const queuePath='/workspace/'+schoolId+'/helpdesk/queue',ticketPath=queuePath+'/'+ticketId;
const raw={state:'IN_PROGRESS',after};
const context='?'+new URLSearchParams(raw);
const api='/api/v1/schools/'+schoolId+'/helpdesk',queueApi=api+'/queue?limit=21&'+new URLSearchParams(raw),ticketApi=api+'/queue/'+ticketId;
const member='/api/v1/me/schools',caps=api+'/capabilities';
const denied=new Error('Synthetic private route unavailable'),signedOut=new Error('Synthetic sign in required');
const ticket={id:ticketId,state:'IN_PROGRESS',revision:1,assignedToMe:false,categoryId:id(1),categoryLabel:'Synthetic category',
  title:'Synthetic later-page ticket',body:'Synthetic private exact body',resolution:null,createdAt:'2026-12-03T09:00:00Z',closedAt:null};
const resolved={...ticket,state:'RESOLVED',revision:2,resolution:'Synthetic recorded resolution',closedAt:'2026-12-03T10:00:00Z'};

function fixture(){
  const reads:string[]=[],mods=new Map<string,Record<string,unknown>>();
  let queueRows:object[]=[ticket],exact=()=>Response.json(ticket),allowed=true;
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.body,undefined);
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('authorization'),'Bearer synthetic-queue-reader');
    reads.push(url.pathname+url.search);
    if(url.pathname===member)return Response.json([{id:schoolId,slug:'synthetic-school',displayName:'Synthetic school',
      permissions:['helpdesk.queue.read']}]);
    if(url.pathname===caps)return Response.json({canRead:allowed,canManage:false,canConfigure:false});
    if(url.pathname===ticketApi) {assert.equal(url.search,'');return exact();}
    assert.equal(url.pathname+url.search,queueApi);
    return Response.json(queueRows,{headers:{'Cache-Control':'no-store'}});
  };
  function load(file:string):Record<string,unknown>{
    const cached=mods.get(file);if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};
    mods.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(to:string)=>{
        assert.equal(to,'/workspace');throw signedOut;
      }};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>'synthetic-queue-reader'};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({title,children}:{title:string;children:ReactNode})=>
        createElement('main',null,createElement('h1',null,title),children)};
      if(name==='../../forms')return {HelpdeskActionForm:()=>assert.fail('Read-only fixture must not show a write review')};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const queue=load(resolve(web,'app/workspace/[schoolId]/helpdesk/queue/page.tsx')) as
    typeof import('../app/workspace/[schoolId]/helpdesk/queue/page.tsx');
  const detail=load(resolve(web,'app/workspace/[schoolId]/helpdesk/queue/[ticketId]/page.tsx')) as
    typeof import('../app/workspace/[schoolId]/helpdesk/queue/[ticketId]/page.tsx');
  return {reads,removeQueueResult(){queueRows=[];},setExact(next:()=>Response){exact=next;},denyQueue(){allowed=false;},
    async renderQueue(query=raw){
      reads.length=0;
      return renderToStaticMarkup(await queue.default({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(query)}));
    },
    async renderDetail(query?:Record<string,string|string[]|undefined>,selectedSchool=schoolId){
      reads.length=0;
      // The old deep direct entry deliberately also works with no browse state.
      const params={params:Promise.resolve({schoolId:selectedSchool,ticketId}),...(query?{searchParams:Promise.resolve(query)}:{})};
      return renderToStaticMarkup(await detail.default(params));
    }};
}
function link(html:string,label:string){
  const href=html.match(new RegExp('href="([^"]+)"[^>]*>'+label+'</a>'))?.[1];
  assert.ok(href,label);
  return new URL(href.replaceAll('&amp;','&'),origin);
}
const query=(url:URL)=>Object.fromEntries(url.searchParams);

test('a later filtered queue page returns to its exact original cursor after this ticket changes state',async()=>{
  const f=fixture(),queue=await f.renderQueue();
  const opened=link(queue,ticket.title);
  assert.equal(opened.pathname+opened.search,ticketPath+context);
  assert.deepEqual(f.reads,[member,caps,queueApi]);
  f.setExact(()=>Response.json(resolved));
  const detail=await f.renderDetail(query(opened));
  assert.match(detail,/Synthetic recorded resolution/);
  assert.equal(link(detail,'View follow-up notes').search,'');
  assert.deepEqual(f.reads,[member,caps,ticketApi]);
  const back=link(detail,'Back to private queue');
  assert.equal(back.pathname+back.search,queuePath+context);
  f.removeQueueResult();
  assert.match(await f.renderQueue({state:back.searchParams.get('state')!,after:back.searchParams.get('after')!}),
    /No tickets match this state on this page/);
  assert.deepEqual(f.reads,[member,caps,queueApi]);
});

test('temporary exact-ticket retry preserves only its same-school queue context and never softens denial',async()=>{
  const f=fixture();
  f.setExact(()=>new Response(null,{status:503}));
  const unavailable=await f.renderDetail(raw);
  assert.doesNotMatch(unavailable,/Synthetic private exact body|View follow-up notes|Review and confirm/);
  assert.equal(link(unavailable,'Back to private queue').pathname+link(unavailable,'Back to private queue').search,queuePath+context);
  const retry=link(unavailable,'Retry this ticket');
  assert.equal(retry.pathname+retry.search,ticketPath+context);
  assert.deepEqual(f.reads,[member,caps,ticketApi]);
  f.setExact(()=>Response.json(ticket));
  assert.match(await f.renderDetail(query(retry)),/Synthetic private exact body/);
  assert.deepEqual(f.reads,[member,caps,ticketApi]);
  for(const status of [401,403,404]){
    f.setExact(()=>new Response(null,{status}));
    await assert.rejects(f.renderDetail(raw),status===401?signedOut:denied);
    assert.deepEqual(f.reads,[member,caps,ticketApi]);
  }
  f.denyQueue();
  await assert.rejects(f.renderDetail(raw),denied);
  assert.deepEqual(f.reads,[member,caps]);
});

test('invalid, repeated or cross-school navigation hints do not redirect or affect exact ticket authorization',async()=>{
  for(const s of [undefined,{state:['OPEN','IN_PROGRESS'],after},{state:'IN_PROGRESS',after:'https://synthetic.invalid'},
    {...raw,schoolId:otherSchool},{state:'unsupported',after},{state:'IN_PROGRESS',after:[after,after]}]){
    const f=fixture(),rendered=await f.renderDetail(s);
    const back=link(rendered,'Back to private queue');
    assert.equal(back.pathname+back.search,queuePath);
    assert.match(rendered,/Synthetic private exact body/);
    assert.deepEqual(f.reads,[member,caps,ticketApi]);
  }
  const f=fixture();
  await assert.rejects(f.renderDetail(raw,otherSchool),denied);
  assert.deepEqual(f.reads,[member]);
});
