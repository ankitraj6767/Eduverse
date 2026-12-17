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

const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const id=(n:number)=>'87b77a0b-20a8-486d-803f-'+String(n).padStart(12,'0');
const school=id(1), child=id(10), other=id(20), childAfter=id(5), year=id(40), day='2026-12-02';
const actor='synthetic-guardian', origin='https://guardian-attendance.invalid';
const member='/api/v1/me/schools', linked='/api/v1/schools/'+school+'/my-children?limit=25&after='+childAfter;
const parent='/api/v1/schools/'+school+'/my-attendance/children/'+child;
const range=parent+'?from=2026-12-01&to=2026-12-03&limit=25';
const point=parent+'?'+new URLSearchParams({from:day,to:day,limit:'1',after:day+'~'+id(41)});
const page='/workspace/'+school+'/my-attendance';
const markPath=page+'/children/'+child+'/'+day+'/'+year;
const current={cursor:day+'~'+year,date:day,status:'ABSENT',classLabel:'Grade 5',section:'B',yearLabel:'2026–27',
  absenceReason:'SYNTHETIC-PROTECTED-REASON',correctionApproved:true};
const sibling={studentId:other,displayName:'Different synthetic child'};
const selected={studentId:child,displayName:'Selected synthetic learner'};
const denied=new Error('Synthetic not-found'),signIn=new Error('Synthetic sign-in');

type Query=Record<string,string|string[]|undefined>;
function linkedAttendanceHistory() {
  type Listener=(event:Pick<PageTransitionEvent,'persisted'>)=>void;
  const listeners=new Map<string,Listener>(),effects:(()=>void|(()=>void))[]=[];
  const styles=new Map<string,[string,string]>();
  const content={hidden:false,inert:false,style:{setProperty:(name:string,value:string,priority:string)=>styles.set(name,[value,priority])}};
  const status={hidden:true};
  let reloads=0;
  const concealed=()=>{
    assert.equal(content.hidden,true);
    assert.equal(content.inert,true);
    assert.equal(status.hidden,false);
    assert.deepEqual(styles.get('display'),['none','important']);
  };
  return {content,status,listeners,effects,concealed,reloads:()=>reloads,
    event:(name:string,persisted:boolean)=>listeners.get(name)?.({persisted}),
    doc:{getElementById:(name:string)=>name==='content'?content:name==='checking-current-attendance-access'?status:null},
    win:{
      addEventListener:(name:string,fn:Listener)=>{assert.equal(listeners.has(name),false);listeners.set(name,fn);},
      removeEventListener:(name:string,fn:Listener)=>{if(listeners.get(name)===fn)listeners.delete(name);},
      location:{reload:()=>{concealed();reloads++;}},
    }};
}

function fixture(browserHistory?:ReturnType<typeof linkedAttendanceHistory>) {
  const modules=new Map<string,Record<string,unknown>>(),calls:string[]=[];
  const state={linkReply:()=>Response.json([selected,sibling]),markReply:()=>Response.json([current])};
  const fetchFixture:typeof fetch=async(url,init)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,origin);
    assert.equal(init?.method,'GET');assert.equal(init?.body,undefined);
    assert.equal(init?.cache,'no-store');assert.equal(init?.redirect,'error');
    assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+actor);
    const path=url.pathname+url.search;calls.push(path);
    if(path===member)return Response.json([{id:school,slug:'synthetic',displayName:'Synthetic school',permissions:[]}]);
    if(path===linked)return state.linkReply();
    if(path===range)return Response.json([current]);
    assert.equal(path,point,'The recheck may not use self, another child, another date, or a range');
    return state.markReply();
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}};modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process','window','document'])((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(url:string)=>{assert.equal(url,'/workspace');throw signIn;}};
      if(name.endsWith('.module.css'))return {};
      if(name==='next/link')return ({children,href,className}:{children?:ReactNode;href:string;className?:string})=>createElement('a',{href,className},children);
      if(name==='react'&&browserHistory&&file.endsWith('/my-attendance/history-guard.tsx'))
        return {...external(name),useLayoutEffect:(effect:()=>void|(()=>void))=>browserHistory.effects.push(effect)};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>actor};
      if(path===resolve(web,'lib/student-homework-api'))return {ownStudent:()=>assert.fail('No self resolution in a guardian flow')};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}},browserHistory?.win,browserHistory?.doc);
    return mod.exports;
  }
  const directory=resolve(web,'app/workspace/[schoolId]/my-attendance');
  const history=load(resolve(directory,'page.tsx')).default as typeof import('../app/workspace/[schoolId]/my-attendance/page').default;
  const target=load(resolve(directory,'children/[child]/[date]/[year]/page.tsx')).default as typeof import(
    '../app/workspace/[schoolId]/my-attendance/children/[child]/[date]/[year]/page').default;
  const defaults={schoolId:school,child,date:day,year};
  return {calls,state,async list(){
    calls.length=0;
    return renderToStaticMarkup(await history({params:Promise.resolve({schoolId:school}),
      searchParams:Promise.resolve({mode:'children',child,childAfter,from:'2026-12-01',to:'2026-12-03'})}));
  },async render(search:Query={childAfter},params:Partial<typeof defaults>={}){
    calls.length=0;
    return renderToStaticMarkup(await target({params:Promise.resolve({...defaults,...params}),searchParams:Promise.resolve(search)}));
  }};
}

function href(html:string,label:string) {
  const value=[...html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<\/a>/g)].find(([, ,text])=>text.trim()===label)?.[1];
  assert.ok(value,'Missing '+label);
  return new URL(value.replaceAll('&amp;','&'),origin);
}

test('ordinary linked-child attendance lists an explicit same-child and exact recorded mark link',async()=>{
  const f=fixture(),html=await f.list();
  const link=href(html,'Check this mark');
  assert.equal(link.pathname,markPath);
  assert.deepEqual(Object.fromEntries(link.searchParams),{childAfter});
  assert.match(html,/aria-label="Check recorded attendance for Selected synthetic learner, 2026-12-02, 2026–27"/);
  assert.match(html,/<th scope="col">Academic year<\/th><th scope="col">Mark details<\/th>/);
  assert.match(html,/<td>2026–27<\/td><td><a[^>]*aria-label="Check recorded attendance for Selected synthetic learner, 2026-12-02, 2026–27"/);
  assert.doesNotMatch(html,/Different synthetic child|SYNTHETIC-PROTECTED-REASON/);
  assert.deepEqual(f.calls,[member,linked,range],'History must not prefetch the exact mark');
});

test('the selected guardian can recheck a changed mark without inferring a correction or reason',async()=>{
  const f=fixture(),first=await f.render();
  assert.match(first,/Linked child<\/dt><dd>Selected synthetic learner/);
  assert.match(first,/<dd>Absent<\/dd>/);
  assert.match(first,/not an absence reason, a correction decision, or a change to a report/);
  assert.doesNotMatch(first,/Different synthetic child|SYNTHETIC-PROTECTED-REASON|Correction approved/);
  assert.deepEqual(f.calls,[member,linked,point,linked]);
  const check=href(first,'Check current mark again');
  assert.equal(check.pathname,markPath);
  assert.deepEqual(Object.fromEntries(check.searchParams),{childAfter});
  const back=href(first,'Back to linked-child attendance for this date');
  assert.equal(back.pathname,page);
  assert.deepEqual(Object.fromEntries(back.searchParams),{mode:'children',child,childAfter,from:day,to:day});
  f.state.markReply=()=>Response.json([{...current,status:'EXCUSED'}]);
  const changed=await f.render(Object.fromEntries(check.searchParams));
  assert.match(changed,/<dd>Excused<\/dd>/);
  assert.doesNotMatch(changed,/<dd>Absent<\/dd>|SYNTHETIC-PROTECTED-REASON/);
  assert.deepEqual(f.calls,[member,linked,point,linked]);
});

test('retained exact linked-child attendance stays concealed until the same URL is checked again',async()=>{
  const history=linkedAttendanceHistory(), f=fixture(history);
  const before=await f.render();
  assert.match(before,/<p id="checking-current-attendance-access"[^>]*role="status" hidden="">Checking current attendance access…<\/p>\s*<main id="content"/);
  assert.match(before,/Linked child<\/dt><dd>Selected synthetic learner/);
  assert.match(before,/<dd>Absent<\/dd>/);
  assert.deepEqual(f.calls,[member,linked,point,linked]);
  assert.equal(history.effects.length,1);
  const cleanup=history.effects[0]!();

  history.event('pagehide',false);
  history.event('pageshow',false);
  assert.equal(history.content.hidden,false);
  assert.equal(history.content.inert,false);
  assert.equal(history.status.hidden,true);
  assert.equal(history.reloads(),0);
  history.event('pagehide',true);
  history.concealed();
  assert.equal(history.reloads(),0);

  f.state.linkReply=()=>Response.json([sibling]);
  history.event('pageshow',true);
  history.event('pageshow',true);
  history.concealed();
  assert.equal(history.reloads(),1);
  assert.deepEqual(f.calls,[member,linked,point,linked],'the guard issues no background scope or mark read');
  assert.equal(typeof cleanup,'function');
  cleanup?.();
  assert.equal(history.listeners.size,0);

  await assert.rejects(f.render(),denied);
  assert.deepEqual(f.calls,[member,linked],'the current exact scope denies before any attendance read');
  assert.equal(history.effects.length,1,'no private view mounts after denial');
});

test('incomplete exact marks never show child or mark data, and retry preserves the selected point',async()=>{
  const f=fixture();
  for(const reply of [
    ()=>Response.json([current],{status:206}),
    ()=>Response.json([current],{headers:{'Content-Range':'items 0-0/1'}}),
    ()=>new Response(JSON.stringify([current]),{headers:{'Content-Type':'text/plain'}}),
    ()=>Response.json([],{status:503}),
    ()=>Response.json([current,current]),
  ]){
    f.state.markReply=reply;
    const html=await f.render();
    assert.match(html,/Attendance mark unavailable/);
    assert.doesNotMatch(html,/Selected synthetic learner|Different synthetic child|<dd>Absent|Grade 5|2026–27/);
    const retry=href(html,'Retry this exact mark');
    assert.equal(retry.pathname,markPath);
    assert.deepEqual(Object.fromEntries(retry.searchParams),{childAfter});
    assert.deepEqual(f.calls,[member,linked,point]);
  }
});

test('fresh guardian link read blocks stale, duplicate and partial child selections before attendance',async()=>{
  const f=fixture();
  for(const rows of [[sibling],[selected,selected],[...Array.from({length:24},(_,n)=>({studentId:id(n+51),displayName:'Synthetic row'})),selected]]){
    f.state.linkReply=()=>Response.json(rows);
    await assert.rejects(f.render(),denied);
    assert.deepEqual(f.calls,[member,linked]);
  }
  f.state.linkReply=()=>Response.json([selected],{status:206});
  assert.match(await f.render(),/Attendance mark unavailable/);
  assert.deepEqual(f.calls,[member,linked]);
});

test('final native denial or wrong date/year cannot be rendered as the selected mark',async()=>{
  const f=fixture();
  for(const reply of [
    ()=>new Response(null,{status:403}),
    ()=>new Response(null,{status:404}),
    ()=>Response.json([]),
    ()=>Response.json([{...current,cursor:day+'~'+id(39)}]),
    ()=>Response.json([{...current,cursor:'2026-12-01~'+year,date:'2026-12-01'}]),
  ]){
    f.state.markReply=reply;
    await assert.rejects(f.render(),denied);
    assert.deepEqual(f.calls,[member,linked,point]);
  }
  f.state.markReply=()=>new Response(null,{status:401});
  await assert.rejects(f.render(),signIn);
  assert.deepEqual(f.calls,[member,linked,point]);
});

test('a complete late link read alone decides whether the already-read exact mark can render',async()=>{
  const f=fixture();
  f.state.markReply=()=>{
    f.state.linkReply=()=>Response.json([{...selected,displayName:'Newly confirmed synthetic learner'},sibling]);
    return Response.json([current]);
  };
  const renamed=await f.render();
  assert.match(renamed,/Newly confirmed synthetic learner/);
  assert.match(renamed,/<dd>Absent<\/dd>/);
  assert.doesNotMatch(renamed,/Selected synthetic learner|Different synthetic child/);
  assert.deepEqual(f.calls,[member,linked,point,linked]);

  for(const reply of [
    ()=>Response.json([sibling]),
    ()=>Response.json([selected,selected]),
    ()=>new Response(null,{status:404}),
  ]){
    const f=fixture();
    f.state.markReply=()=>{f.state.linkReply=reply;return Response.json([current]);};
    await assert.rejects(f.render(),denied);
    assert.deepEqual(f.calls,[member,linked,point,linked]);
  }
  for(const reply of [
    ()=>new Response(null,{status:503}),
    ()=>Response.json([selected],{status:206}),
    ()=>Response.json([selected],{headers:{'Content-Range':'items 0-0/1'}}),
  ]){
    const f=fixture();
    f.state.markReply=()=>{f.state.linkReply=reply;return Response.json([current]);};
    const html=await f.render();
    assert.match(html,/Attendance mark unavailable/);
    assert.doesNotMatch(html,/Selected synthetic learner|Different synthetic child|<dd>Absent|Grade 5|2026–27/);
    const retry=href(html,'Retry this exact mark');
    assert.equal(retry.pathname,markPath);
    assert.deepEqual(Object.fromEntries(retry.searchParams),{childAfter});
    assert.deepEqual(f.calls,[member,linked,point,linked]);
  }
});

test('malformed point URLs do not fetch a profile, child link, or attendance record',async()=>{
  const f=fixture();
  for(const [query,params] of [
    [{childAfter:[childAfter,childAfter]},{}],
    [{childAfter,mode:'student'},{}],
    [{childAfter},{child:'not-a-child'}],
    [{childAfter},{date:'2026-02-30'}],
    [{childAfter},{year:'not-a-year'}],
  ] as const) {
    await assert.rejects(f.render(query as Query,params),denied);
    assert.deepEqual(f.calls,[]);
  }
});
