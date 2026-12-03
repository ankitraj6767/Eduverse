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
const reservationRows=Array.from({length:22},(_,i)=>({id:id(i+110),studentId:id(i+210),cursor:i+5,position:i+1,state:i===20?'READY':'WAITING',
  expiresOn:'2026-12-01',revision:0}));
const queueAnchor=reservationRows[19]!.cursor;
const noAccess=new Error('Synthetic unavailable');

function fixture({libraryRead=true,libraryManage=false,queueRead=true,queueManage=false,queueStatus=200,
  copyReply,queueReply,bookStatus=200}:{
  libraryRead?:boolean;libraryManage?:boolean;queueRead?:boolean;queueManage?:boolean;queueStatus?:number;
  copyReply?:()=>Response;queueReply?:(rows:typeof reservationRows)=>Response;bookStatus?:number;
}={}){
  const received:{path:string;query:Record<string,string>}[]=[];
  const writes:{path:string;body:unknown}[]=[];
  const modules=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer synthetic-librarian');
    const path=url.pathname,query=Object.fromEntries(url.searchParams);
    if(options?.method==='PUT'){
      const expected=reservationRows[20]!.id;
      assert.equal(path,queueApi+'/'+expected+'/cancellation');
      assert.ok(queueManage);
      writes.push({path,body:JSON.parse(String(options.body))});
      return Response.json({id:expected,revision:1});
    }
    assert.equal(options?.method,'GET');
    assert.equal(options?.body,undefined);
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
    const rows=reservationRows.filter(row=>row.cursor>Number(query.after??0)).slice(0,21);
    return queueReply?queueReply(rows):queueStatus===200?Response.json(rows):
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
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(name==='next/cache')return {revalidatePath:()=>{}};
      if(name==='next/navigation')return {notFound:()=>{throw noAccess;},redirect:()=>{throw noAccess;}};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>'synthetic-librarian',appOrigin:()=>origin};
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
  async function cancelReviewed(){
    const action=load(resolve(web,view,'library-reservations/actions.ts')).cancelReviewedStaffReservation as
      (scope:unknown,guide:unknown,form:FormData)=>Promise<{kind:string;message?:string}>;
    const form=new FormData();
    form.set('confirmed','yes');
    return action({school:schoolId,book:bookId},{row:reservationRows[20],after:queueAnchor},form);
  }
  return {received,render,writes,cancelReviewed};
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

test('an incomplete exact staff queue hides borrower references, readiness and cancellation until manual same-page retry',async()=>{
  for(const status of [202,206,200]){
    let calls=0;
    const f=fixture({queueManage:true,queueReply:rows=>++calls===1
      ? Response.json(status===202?[]:rows,{status,headers:status===200?{'Content-Range':'items 0-1/20'}:{}})
      : Response.json(rows)});
    const query={after:String(queueAnchor),copyAfter:copyAnchor};
    const unavailable=await f.render(queue,query);
    assert.match(unavailable,/This reservation queue page could not be verified/);
    assert.doesNotMatch(unavailable,/Borrower reference|Position [0-9]|Review cancellation|No eligible live reservations|Exact book reservation pages|Back to this book record/);
    const retry=href(unavailable,'Retry this reservation queue page');
    assert.deepEqual(retry,{path:queue,query});
    const current=await f.render(retry.path,retry.query);
    assert.match(current,/Position 21[^<]*Ready/);
    assert.match(current,/Review cancellation/);
    assert.deepEqual(href(current,'Back to this book record'),{path:library,query:{after:copyAnchor}});
    assert.equal(calls,2);
    assert.deepEqual(f.received.filter(({path})=>path===queueApi),[
      {path:queueApi,query:{limit:'21',after:String(queueAnchor)}},
      {path:queueApi,query:{limit:'21',after:String(queueAnchor)}},
    ]);
  }
});

test('only a complete empty queue shows no eligible holds and does not grant manage-only queue read',async()=>{
  const empty=fixture({queueReply:()=>Response.json([])});
  assert.match(await empty.render(queue),/No eligible live reservations on this page/);
  const manage=fixture({libraryRead:false,queueRead:false,queueManage:true,
    queueReply:()=>{throw new Error('Cancellation-only staff cannot load queue rows');}});
  const html=await manage.render(queue,{copyAfter:copyAnchor});
  assert.match(html,/Cancel a known reservation/);
  assert.doesNotMatch(html,/Borrower reference|Retry this reservation queue page|Back to this book record/);
  const queueOnly=fixture({libraryRead:false,queueReply:rows=>Response.json(rows,{status:206})});
  const partial=await queueOnly.render(queue,{copyAfter:copyAnchor});
  assert.deepEqual(href(partial,'Retry this reservation queue page'),{path:queue,query:{}});
});

test('a stale open cancellation form cannot dispatch from a partial queue preflight',async()=>{
  for(const status of [202,206,200]){
    const f=fixture({queueManage:true,queueReply:rows=>Response.json(rows,
      {status,headers:status===200?{'Content-Range':'items 0-1/20'}:{}})});
    assert.deepEqual(await f.cancelReviewed(),{kind:'error',message:'The exact queue entry could not be rechecked. Nothing was submitted.'});
    assert.deepEqual(f.writes,[]);
    assert.deepEqual(f.received.map(({path})=>path),[member,resCap,queueApi]);
  }
  const complete=fixture({queueManage:true});
  assert.equal((await complete.cancelReviewed()).kind,'saved');
  assert.deepEqual(complete.writes,[{path:queueApi+'/'+reservationRows[20]!.id+'/cancellation',body:{expectedRevision:0}}]);
});
