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
const id=(n:number)=>'afd248a5-cf00-4df7-a683-'+String(n).padStart(12,'0');
const school=id(1),after=id(30),request=id(31),categoryId=id(3);
const origin='http://127.0.0.1:8080',token='synthetic-leave-reviewer',member='/api/v1/me/schools';
const api='/api/v1/schools/'+school+'/staff-leave',review=api+'/review';
const root='/workspace/'+school+'/staff-leave/review',detail=root+'/'+request;
const denied=new Error('Synthetic not found');
type Query=Record<string,string|string[]|undefined>;
const pending={id:request,categoryId,categoryLabel:'Synthetic leave',staffLabel:'Synthetic reviewer row',
  startsOn:'2026-12-04',endsOn:'2026-12-04',state:'PENDING',revision:0};
const queue=[...Array.from({length:20},(_,i)=>({...pending,id:id(i+11),staffLabel:'Earlier synthetic row'})),pending];

function fixture(){
  const modules=new Map<string,Record<string,unknown>>(),calls:string[]=[];
  let canReview=true,exactStatus=200,queueStatus=200,queueHeaders:HeadersInit={},queuePayload:unknown;
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname+url.search);
    if(url.pathname===member)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions:['leave.review']}]);
    if(url.pathname===api+'/capabilities')return Response.json({canRequest:false,canReview,canConfigure:false,schoolToday:'2026-12-01'});
    if(url.pathname===review){
      assert.equal(url.searchParams.get('limit'),'21');
      const cursor=url.searchParams.get('after')??'';
      return Response.json(queuePayload??queue.filter(row=>row.id>cursor).slice(0,21),
        {status:queueStatus,headers:queueHeaders});
    }
    assert.equal(url.pathname,review+'/'+request);
    assert.equal(url.search,'','Queue cursors must never reach the exact record API');
    return exactStatus===200?Response.json(pending):new Response(null,{status:exactStatus});
  };
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file); if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}}; modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name.endsWith('.module.css'))return {};
      if(!name.startsWith('.'))return external(name);
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',{},children)};
      if(name==='../../forms')return {LeaveDecisionForm:({school,id,row}:{school:string;id?:string;row:typeof pending})=>{
        assert.equal(school,pendingSchool); assert.equal(id,undefined);
        assert.deepEqual(row,pending);
        return createElement('p',null,'Synthetic existing decision control');
      }};
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const pendingSchool=school;
  type Page=(args:{params:Promise<{schoolId:string;leaveId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
  const folder=resolve(web,'app/workspace/[schoolId]/staff-leave/review');
  const list=load(resolve(folder,'page.tsx')).default as Page;
  const record=load(resolve(folder,'[leaveId]/page.tsx')).default as Page;
  return {calls,dropReview(){canReview=false;},setDetailStatus(status:number){exactStatus=status;},
    setQueueResponse(status:number,headers:HeadersInit={},payload?:unknown){
      queueStatus=status;queueHeaders=headers;queuePayload=payload;
    },
    async render(mode:'list'|'detail',search:Query={}){
      calls.length=0;
      return renderToStaticMarkup(await (mode==='list'?list:record)({
        params:Promise.resolve({schoolId:school,leaveId:request}),searchParams:Promise.resolve(search),
      }));
    }};
}
function link(markup:string,label:string){
  const href=[...markup.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<\/a>/g)].find(([, ,text])=>text===label)?.[1];
  assert.ok(href,'Missing '+label);
  return new URL(href.replaceAll('&amp;','&'),origin);
}
const query=(url:URL)=>Object.fromEntries(url.searchParams);
const authorised=[member,api+'/capabilities'];

test('an exact staff leave review returns to the same pending queue page without changing GET scope or reviewer context',async()=>{
  const f=fixture(),first=await f.render('list');
  const next=link(first,'Next page');
  assert.equal(next.pathname,root);
  assert.deepEqual(query(next),{after});
  const later=await f.render('list',query(next));
  const selection=link(later,'Synthetic reviewer row · Synthetic leave');
  assert.equal(selection.pathname,detail);
  const exact=await f.render('detail',query(selection));
  assert.match(exact,/Synthetic existing decision control/);
  assert.deepEqual(f.calls,[...authorised,review+'/'+request]);
  const back=link(exact,'Back to pending requests');
  assert.equal(back.pathname,root);
  assert.deepEqual(query(back),{after});
  assert.deepEqual(query(selection),{queueAfter:after});
  const restored=await f.render('list',query(back));
  assert.match(restored,/Synthetic reviewer row/);
  assert.doesNotMatch(restored,/Earlier synthetic row/);
  assert.deepEqual(f.calls,[...authorised,review+'?limit=21&after='+after]);
  const canonical=link(await f.render('detail',{queueAfter:after.toUpperCase()}),'Back to pending requests');
  // Accepted navigation UUIDs use the same canonical lower-case comparison as the queue.
  assert.deepEqual(query(canonical),{after});
  f.dropReview();
  await assert.rejects(f.render('detail',query(selection)),err=>err===denied);
  assert.deepEqual(f.calls,authorised);
  await assert.rejects(f.render('list',query(back)),err=>err===denied);
  assert.deepEqual(f.calls,authorised);
});

test('missing, malformed, repeated, equal or later navigation hints do not block an exact review',async()=>{
  const f=fixture();
  for(const hint of [undefined,'not-a-cursor',[after,after],request,id(32)]){
    const exact=await f.render('detail',{queueAfter:hint});
    assert.match(exact,/Synthetic reviewer row/);
    const back=link(exact,'Back to pending requests');
    assert.equal(back.pathname,root);
    assert.deepEqual(query(back),{});
    assert.deepEqual(f.calls,[...authorised,review+'/'+request]);
  }
  f.setDetailStatus(404);
  await assert.rejects(f.render('detail',{queueAfter:after}),err=>err===denied);
  assert.deepEqual(f.calls,[...authorised,review+'/'+request]);
});

test('partial staff leave queue responses expose neither absence, rows nor decision navigation',async()=>{
  const f=fixture();
  for(const [status,headers,payload] of [
    [202,{},[]],
    [206,{},[pending]],
    [200,{'Content-Range':'items 0-0/2'},[pending]],
    [200,{'Content-Range':'items */2'},[]],
  ] as const){
    f.setQueueResponse(status,headers as HeadersInit,payload);
    const markup=await f.render('list',{after:after.toUpperCase()});
    assert.match(markup,/Pending requests could not be verified/);
    assert.doesNotMatch(markup,/No pending requests on this page|Synthetic reviewer row|Next page|existing decision control/);
    assert.ok(!markup.includes(detail),'An incomplete page must not link to an exact request');
    const retry=link(markup,'Retry this page');
    assert.equal(retry.pathname,root);
    assert.deepEqual(query(retry),{after});
    assert.deepEqual(f.calls,[...authorised,review+'?limit=21&after='+after]);
  }

  f.setQueueResponse(200,{},[]);
  const empty=await f.render('list',{after});
  assert.match(empty,/No pending requests on this page/);
  assert.doesNotMatch(empty,/Retry this page|could not be verified/);
});

test('the same explicit queue retry rechecks reviewer access and never changes cursor',async()=>{
  const f=fixture();
  f.setQueueResponse(206,{},[pending]);
  const initial=await f.render('list');
  assert.deepEqual(query(link(initial,'Retry this page')),{});
  const later=await f.render('list',{after});
  const retry=query(link(later,'Retry this page'));
  f.setQueueResponse(200);
  assert.match(await f.render('list',retry),/Synthetic reviewer row/);
  assert.deepEqual(f.calls,[...authorised,review+'?limit=21&after='+after]);
  f.dropReview();
  await assert.rejects(f.render('list',retry),err=>err===denied);
  assert.deepEqual(f.calls,authorised);
});
