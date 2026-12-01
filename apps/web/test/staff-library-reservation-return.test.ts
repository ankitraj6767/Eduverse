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

type Query=Record<string,string|string[]|undefined>;
const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'a3970ca3-8aeb-41fe-aaf6-'+String(n).padStart(12,'0');
const origin='http://127.0.0.1:8080',schoolId=id(1),bookId=id(2);
const base='/workspace/'+schoolId,library=base+'/library/'+bookId,queue=base+'/library-reservations/'+bookId,view='app/workspace/[schoolId]';
const schoolApi='/api/v1/schools/'+schoolId;
const member='/api/v1/me/schools',libCap=schoolApi+'/my-library/capability',resCap=schoolApi+'/library/reservation-capabilities';
const exactBook=schoolApi+'/library/books/'+bookId,copyApi=exactBook+'/copies',queueApi=exactBook+'/reservations';
const copies=Array.from({length:25},(_,i)=>({id:id(i+50),accessionCode:'SYNTHETIC-COPY-'+(i+1),status:'ACTIVE',revision:0}));
const copyAnchor=copies[23]!.id;
const reservationRows=Array.from({length:21},(_,i)=>({id:id(i+110),studentId:id(i+210),cursor:i+5,position:i+1,state:'WAITING',
  expiresOn:'2026-12-01',revision:0}));
const queueAnchor=reservationRows[19]!.cursor;
const noAccess=new Error('Synthetic unavailable');

function fixture({libraryRead=true,libraryManage=false,queueRead=true,queueManage=false,queueStatus=200,
  copyReply,bookStatus=200}:{
  libraryRead?:boolean;libraryManage?:boolean;queueRead?:boolean;queueManage?:boolean;queueStatus?:number;
  copyReply?:()=>Response;bookStatus?:number;
}={}){
  const received:{path:string;query:Record<string,string>}[]=[];
  const modules=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer synthetic-librarian');
    const path=url.pathname,query=Object.fromEntries(url.searchParams);
    received.push({path,query});
    if(path===member)return Response.json([{id:schoolId,slug:'synthetic-school',displayName:'Synthetic school',
      permissions:[...(libraryRead?['library.read']:[]),...(libraryManage?['library.manage']:[]),...(queueRead?['library_reservations.staff.read']:[]),
        ...(queueManage?['library_reservations.staff.manage']:[])]}]);
    if(path===libCap)return Response.json({enabled:true});
    if(path===resCap)return Response.json({canRead:queueRead,canManage:queueManage});
    if(path===exactBook)return bookStatus===200?
      Response.json({id:bookId,title:'Synthetic book',author:null,isbn:null,state:'PUBLISHED',revision:1,activeCopies:25}):
      new Response(null,{status:bookStatus});
    if(path===copyApi){
      assert.deepEqual(query,{limit:'25',...(query.after?{after:copyAnchor}:{})});
      return copyReply?copyReply():Response.json(copies.filter(row=>row.id>(query.after??'')));
    }
    assert.equal(path,queueApi);
    assert.deepEqual(query,{limit:'21',...(query.after?{after:String(queueAnchor)}:{})});
    return queueStatus===200?Response.json(reservationRows.filter(row=>row.cursor>Number(query.after??0))):
      new Response(null,{status:queueStatus});
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};modules.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw noAccess;},redirect:()=>{throw noAccess;}};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>'synthetic-librarian'};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  async function render(route:string,query:Query={}){
    assert.ok([library,queue].includes(route));
    const page=load(resolve(web,view,route===library?'library/[bookId]/page.tsx':'library-reservations/[bookId]/page.tsx')) as {
      default:(request:{params:Promise<{schoolId:string;bookId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
    };
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId,bookId}),searchParams:Promise.resolve(query)}));
  }
  return {received,render};
}

function href(html:string,label:string){
  const link=Array.from(html.matchAll(/<a ([^>]*)>([^<]+)<[/]a>/g)).find(([, ,text])=>text===label);
  assert.ok(link,label);
  const path=link[1]!.match(/href="([^"]+)"/)?.[1];
  assert.ok(path);
  const url=new URL(path.replaceAll('&amp;','&'),origin);
  assert.equal(url.origin,origin);
  return {path:url.pathname,query:Object.fromEntries(url.searchParams)};
}

test('read-only catalogue and queue keep separate page cursors for the same exact book',async()=>{
  const f=fixture(), first=await f.render(library);
  const copiesNext=href(first,'Next page');
  assert.deepEqual(copiesNext,{path:library,query:{after:copyAnchor}});
  const laterCopies=await f.render(copiesNext.path,copiesNext.query);
  const reservation=href(laterCopies,'Open exact book reservations');
  assert.deepEqual(reservation,{path:queue,query:{copyAfter:copyAnchor}});
  const start=f.received.length;
  const firstQueue=await f.render(reservation.path,reservation.query);
  assert.match(firstQueue,/Current eligible reservation queue/);
  assert.doesNotMatch(firstQueue,/Review cancellation/);
  assert.deepEqual(href(firstQueue,'Back to this book record'),copiesNext);
  const more=href(firstQueue,'Next page');
  assert.deepEqual(more,{path:queue,query:{after:String(queueAnchor),copyAfter:copyAnchor}});
  const selected=await f.render(more.path,more.query);
  assert.deepEqual(href(selected,'Back to this book record'),copiesNext);
  assert.deepEqual(href(selected,'First page'),reservation);
  assert.deepEqual(f.received.slice(start),[
    {path:member,query:{}},{path:resCap,query:{}},{path:queueApi,query:{limit:'21'}},
    {path:member,query:{}},{path:resCap,query:{}},{path:queueApi,query:{limit:'21',after:String(queueAnchor)}},
  ]);
  assert.match(await f.render(copiesNext.path,copiesNext.query),/SYNTHETIC-COPY-25/);
});

test('queue-only and cancellation-only roles do not get a catalogue return and invalid hints fall back',async()=>{
  for(const copyAfter of [undefined,'//foreign.example',[copyAnchor,copyAnchor]]){
    const librarian=fixture();
    const html=await librarian.render(queue,{copyAfter});
    assert.deepEqual(href(html,'Back to this book record'),{path:library,query:{}});
    assert.deepEqual(href(html,'Next page'),{path:queue,query:{after:String(queueAnchor)}});
  }
  const reader=fixture({libraryRead:false});
  const queueOnly=await reader.render(queue,{copyAfter:copyAnchor});
  assert.doesNotMatch(queueOnly,/Back to this book record/);
  assert.deepEqual(href(queueOnly,'Next page'),{path:queue,query:{after:String(queueAnchor)}});
  await assert.rejects(reader.render(library,{after:copyAnchor}),noAccess);
  assert.deepEqual(reader.received.map(({path})=>path),[member,resCap,queueApi,member]);
  const manager=fixture({queueRead:false,queueManage:true});
  assert.deepEqual(href(await manager.render(library,{after:copyAnchor}),'Open exact book reservations'),{path:queue,query:{}});
  const blind=await manager.render(queue,{copyAfter:copyAnchor});
  assert.doesNotMatch(blind,/Back to this book record|Borrower reference/);
  assert.match(blind,/Cancel a known reservation/);
  assert.ok(!manager.received.some(({path})=>path===queueApi));
  await assert.rejects(manager.render(queue,{after:String(queueAnchor),copyAfter:copyAnchor}),noAccess);
  const denied=fixture({queueStatus:403});
  await assert.rejects(denied.render(queue,{copyAfter:copyAnchor}),noAccess);
  assert.deepEqual(denied.received.map(({path})=>path),[member,resCap,queueApi]);
});


test('a verified staff book stays visible when only its exact copy page is temporarily unavailable',async()=>{
  for(const reply of [502,503,504].map(status=>()=>new Response(null,{status})).concat([()=>{
    throw new DOMException('Synthetic inventory timeout','TimeoutError');
  }])){
    const f=fixture({libraryManage:true,queueRead:false,copyReply:reply});
    const html=await f.render(library,{after:copyAnchor});
    assert.match(html,/Synthetic book/);
    assert.match(html,/Physical copies could not be checked/);
    assert.doesNotMatch(html,/No physical copies|SYNTHETIC-COPY-|Add a physical copy|Change book state|Retire this copy|Physical copy pages/);
    assert.deepEqual(href(html,'Reload this copy page'),{path:library,query:{after:copyAnchor}});
    assert.deepEqual(f.received,[
      {path:member,query:{}},{path:libCap,query:{}},{path:exactBook,query:{}},{path:copyApi,query:{limit:'25',after:copyAnchor}},
    ]);
  }
  const f=fixture({libraryManage:true,queueRead:false});
  const healthy=await f.render(library,{after:copyAnchor});
  assert.match(healthy,/SYNTHETIC-COPY-25/);
  assert.match(healthy,/Add a physical copy/);
  assert.match(healthy,/Change book state/);
  assert.doesNotMatch(healthy,/Physical copies could not be checked/);
  const empty=fixture({libraryManage:true,queueRead:false,copyReply:()=>Response.json([])});
  assert.match(await empty.render(library,{after:copyAnchor}),/No physical copies on this page/);
});

test('copy-page recovery does not downgrade exact book refusal, copy refusal or malformed inventory',async()=>{
  const missing=fixture({queueRead:false,bookStatus:404});
  await assert.rejects(missing.render(library),noAccess);
  assert.deepEqual(missing.received.map(({path})=>path),[member,libCap,exactBook]);
  for(const status of [401,403,404,429]){
    const f=fixture({queueRead:false,copyReply:()=>new Response(null,{status})});
    await assert.rejects(f.render(library),status===429?{status}:noAccess);
    assert.deepEqual(f.received.map(({path})=>path),[member,libCap,exactBook,copyApi]);
  }
  const malformed=fixture({queueRead:false,copyReply:()=>Response.json([{accessionCode:'bad'}])});
  await assert.rejects(malformed.render(library),{name:'ZodError'});
});
