import assert from 'node:assert/strict';
import test from 'node:test';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import * as memberPoint from '../lib/member-own-loan-exact.ts';

const id=(n:number)=>'878319f7-0dc6-4608-adab-0900000000'+String(n).padStart(2,'0');
const school=id(90), child=id(70), childAfter=id(68), before=id(8), loan=id(10);
const api='/api/v1/schools/'+school, list=api+'/my-library/loans', childList=list+'/children/'+child;
const app='/workspace/'+school+'/my-library/loans';
const auth='/api/v1/me/schools', caps=api+'/my-library/capability';
const links=api+'/my-children?limit=25&after='+childAfter;
const point=childList+'/'+loan;
const denial=new Error('synthetic not found');
const recorded={cursor:loan,title:'Selected synthetic loan',author:null,issuedOn:'2026-11-01',dueOn:'2026-11-21',returnedOn:'2026-11-17'};
const selection={child,childAfter,after:before};
const selectedUrl=app+'/'+loan+'?'+new URLSearchParams(selection);
const history=app+'?'+new URLSearchParams({view:'children',...selection});

test('linked loan point selects exact school, child and raw loan UUID without any history seek or fallback', () => {
  const boundary='878319f7-0dc6-4608-a000-000000000000';
  assert.equal(memberPoint.linkedMemberLoanPointPath(school,child,boundary),childList+'/'+boundary);
  const zero='00000000-0000-0000-0000-000000000000';
  assert.equal(memberPoint.linkedMemberLoanPointPath(school,child,zero),childList+'/'+zero);
  for(const invalid of ['',loan.toUpperCase(),loan+'/other',loan+'?limit=1',loan+'\n','../'+loan]){
    assert.equal(memberPoint.linkedMemberLoanPointPath(invalid,child,loan),null);
    assert.equal(memberPoint.linkedMemberLoanPointPath(school,invalid,loan),null);
    assert.equal(memberPoint.linkedMemberLoanPointPath(school,child,invalid),null);
  }
});

test('native linked loan point refuses old list frames, nearby rows and extra private fields',async()=>{
  const headers={'Cache-Control':'no-store'};
  assert.deepEqual(await memberPoint.readLinkedMemberLoanPoint(Response.json(recorded,{headers}),loan),recorded);
  const open={...recorded,returnedOn:null};
  assert.deepEqual(await memberPoint.readLinkedMemberLoanPoint(Response.json(open,{headers}),loan),open);
  const {returnedOn,...missing}=recorded;
  assert.equal(returnedOn,recorded.returnedOn);
  for(const bad of [[],[recorded],null,{...recorded,cursor:id(11)},missing,{...recorded,studentId:child},{...recorded,borrower:'private'}]){
    await assert.rejects(()=>memberPoint.readLinkedMemberLoanPoint(Response.json(bad,{headers}),loan));
  }
});
test('native linked loan point preserves exact private bounded framing and rejects malformed bytes',async()=>{
  const headers={'Cache-Control':'no-store','Content-Type':'application/json'};
  const raw=JSON.stringify(recorded);
  for(const bad of [
    new Response(null,{status:404,headers}),
    new Response(raw,{status:206,headers}),
    new Response(raw,{headers:{...headers,'Content-Range':'0-1/2'}}),
    new Response(raw,{headers:{...headers,'Cache-Control':'public, no-store'}}),
    new Response(raw,{headers:{'Content-Type':'application/json'}}),
    new Response(new Uint8Array([0xff]),{headers}),
    new Response('{',{headers}),
  ])await assert.rejects(()=>memberPoint.readLinkedMemberLoanPoint(bad,loan));
  let cancelled=false;
  const stream=new ReadableStream<Uint8Array>({start(c){c.enqueue(new Uint8Array(4097).fill(32));},cancel(){cancelled=true;}});
  await assert.rejects(()=>memberPoint.readLinkedMemberLoanPoint(new Response(stream,{headers}),loan));
  assert.equal(cancelled,true);
});

function setup({learner=false}:{learner?:boolean}={}) {
  const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
  const token='fictional-private-library-session';
  const calls:string[]=[];
  let mode='whole', linkReads=0;
  const set=(value:string)=>{mode=value;linkReads=0;calls.length=0;};
  const json=(body:unknown,init:ResponseInit={})=>Response.json(body,{
    ...init,headers:{'Cache-Control':'no-store',...init.headers},
  });
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,'http://127.0.0.1:8080');
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname+url.search;
    calls.push(path);
    if(path===auth)return json([{id:school,slug:'synthetic-school',displayName:'Fixture school'}]);
    if(path===caps)return json({enabled:true});
    if(path===api+'/my-student'){
      assert.ok(learner,'Guardian must not probe own student history');
      return json({displayName:'Current own learner'});
    }
    if(path===links){
      assert.ok(!learner);
      linkReads++;
      return json(mode==='revoked' || (linkReads>1 && ['revoked-after','empty-revoked-after'].includes(mode)) ?
        [{studentId:id(71),displayName:'Other child'}] : [{studentId:child,displayName:'Selected child'}],
        mode==='partial-link' || (linkReads>1 && mode==='partial-link-after') ? {status:206} : {});
    }
    if(path===(learner?list:childList)+'?limit=25&after='+before){
      if(mode==='history-denied')return new Response(null,{status:403});
      if(mode==='history-busy')return new Response(null,{status:503});
      if(mode==='history-timeout')throw new DOMException('Synthetic read timeout','TimeoutError');
      if(mode==='history-fragment-empty')return json([],{status:206});
      if(mode==='history-fragment-rows')return json([recorded],{status:206});
      if(mode==='history-range')return json([recorded],{headers:{'Content-Range':'items 0-0/4'}});
      return json(['history-empty','empty-revoked-after'].includes(mode)?[]:[{...recorded,returnedOn:null}]);
    }
    if(path===list+'/'+loan){
      assert.ok(learner);
      return json(recorded);
    }
    assert.ok(!learner);
    assert.equal(path,point);
    if(mode==='native-denied')return new Response(null,{status:404});
    if(mode==='native-busy')return new Response(null,{status:503});
    if(mode==='native-timeout')throw new DOMException('Synthetic point timeout','TimeoutError');
    return json(mode==='empty'?[]:mode==='legacy-list'?[recorded]:mode==='nearby'?{...recorded,cursor:id(11),title:'No sibling or next loan'}:
      mode==='open'?{...recorded,returnedOn:null}:recorded,
      mode==='partial'?{status:206}: mode==='range'?{headers:{'Content-Range':'bytes 0-100/*'}}:
      mode==='public-cache'?{headers:{'Cache-Control':'public'}}:{});
  };
  const modules=new Map<string,Record<string,unknown>>();
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};
    modules.set(file,mod.exports);
    const requireFixture=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound(){throw denial;},redirect(){throw denial;}};
      if(name==='next/link')return ({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children);
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      requireFixture,mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return mod.exports;
  }
  const {default:Point}=load(resolve(web,'app/workspace/[schoolId]/my-library/loans/[loanCursor]/page.tsx')) as
    typeof import('../app/workspace/[schoolId]/my-library/loans/[loanCursor]/page.tsx');
  const {default:History}=load(resolve(web,'app/workspace/[schoolId]/my-library/loans/page.tsx')) as
    typeof import('../app/workspace/[schoolId]/my-library/loans/page.tsx');
  return {
    calls,set,
    point:(query:Record<string,string|string[]|undefined>=selection) =>
      Point({params:Promise.resolve({schoolId:school,loanCursor:loan}),searchParams:Promise.resolve(query)}).then(renderToStaticMarkup),
    history:(query:Record<string,string|string[]|undefined>=learner?{view:'self',after:before}:{view:'children',...selection}) =>
      History({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(query)}).then(renderToStaticMarkup),
  };
}

const escaped=(url:string)=>url.replaceAll('&','&amp;');
test('ordinary guardian opens a selected row and sees only a freshly recorded return, with exact retry and original page back',async()=>{
  const web=setup();
  const start=await web.history();
  assert.ok(start.includes('href="'+escaped(selectedUrl)+'"'));
  assert.match(start,/No return recorded/);
  assert.deepEqual(web.calls,[auth,caps,links,childList+'?limit=25&after='+before,links]);
  web.set('whole');
  const detail=await web.point();
  assert.ok(detail.includes('href="'+escaped(history)+'"'));
  assert.ok(detail.includes('href="'+escaped(selectedUrl)+'"'));
  assert.match(detail,/<dt>Returned<\/dt><dd><time dateTime="2026-11-17">2026-11-17/);
  assert.doesNotMatch(detail,/No return recorded|Other child/);
  assert.deepEqual(web.calls,[auth,caps,links,point,links]);
  web.set('open');
  assert.match(await web.point(),/<dt>Returned<\/dt><dd>No return recorded/);
  assert.deepEqual(web.calls,[auth,caps,links,point,links]);
});

test('missing, nearby, partial or ranged exact result stays unavailable; only the original selection can be retried',async()=>{
  const web=setup();
  for(const mode of ['empty','legacy-list','nearby','partial','range','public-cache','native-busy','native-timeout','partial-link']){
    web.set(mode);
    const html=await web.point();
    assert.match(html,/Loan status unavailable/);
    assert.doesNotMatch(html,/Selected synthetic loan|No sibling or next loan|No return recorded|Never borrowed|2026-11-17/);
    assert.ok(html.includes('href="'+escaped(selectedUrl)+'"'));
    assert.deepEqual(web.calls,mode==='partial-link'?[auth,caps,links]:[auth,caps,links,point]);
  }
});

test('revocation before, from, or after the native point denies the page; different scope is not queried',async()=>{
  const web=setup();
  for(const [mode,expected] of [
    ['revoked',[auth,caps,links]], ['native-denied',[auth,caps,links,point]], ['revoked-after',[auth,caps,links,point,links]],
  ] as const){
    web.set(mode);
    await assert.rejects(web.point(),denial);
    assert.deepEqual(web.calls,expected);
  }
  for(const input of [{...selection,childAfter:id(71)},{...selection,view:'self'},{...selection,after:loan},{...selection,child:[child,id(71)]}]){
    web.set('whole');
    await assert.rejects(web.point(input),denial);
    assert.deepEqual(web.calls,[]);
  }
});

test('own learner still uses the exact native point and can return to their original history page',async()=>{
  const web=setup({learner:true});
  const html=await web.point({after:before});
  assert.match(html,/Selected synthetic loan/);
  assert.ok(html.includes('href="'+escaped(app+'?view=self&after='+before)+'"'));
  assert.ok(html.includes('href="'+app+'/'+loan+'?after='+before+'"'));
  assert.deepEqual(web.calls,[auth,caps,api+'/my-student',list+'/'+loan]);
});

test('a partial or interrupted linked-child loan page offers only a deliberate exact-page retry',async()=>{
  const web=setup();
  const exactPage=childList+'?limit=25&after='+before;
  for(const mode of ['history-fragment-empty','history-fragment-rows','history-range','history-busy','history-timeout']){
    web.set(mode);
    const failed=await web.history();
    assert.match(failed,/This loan history page could not be verified/);
    assert.doesNotMatch(failed,/Selected synthetic loan|No additional loans|No library loans|No return recorded|Check due and return status|Library loan pages/);
    assert.deepEqual(web.calls,[auth,caps,links,exactPage]);
    const retry=failed.match(/href="([^"]+)"[^>]*>Retry this loan history page<\/a>/)?.[1]?.replaceAll('&amp;','&');
    assert.equal(retry,history);
    assert.ok(retry);
    const retryQuery=Object.fromEntries(new URL(retry,'https://fixture.example.test').searchParams);
    web.set('whole');
    const recovered=await web.history(retryQuery);
    assert.match(recovered,/Selected synthetic loan/);
    assert.ok(recovered.includes('href="'+escaped(selectedUrl)+'"'));
    assert.doesNotMatch(recovered,/Retry this loan history page/);
    assert.deepEqual(web.calls,[auth,caps,links,exactPage,links]);
  }
  web.set('history-empty');
  assert.match(await web.history(),/No additional loans are recorded on this page/);
  assert.deepEqual(web.calls,[auth,caps,links,exactPage,links]);
});

test('unlinked children and denied native history stay denied; own history keeps its scope',async()=>{
  const guardian=setup();
  guardian.set('revoked');
  await assert.rejects(guardian.history(),denial);
  assert.deepEqual(guardian.calls,[auth,caps,links]);
  guardian.set('history-denied');
  await assert.rejects(guardian.history(),denial);
  assert.deepEqual(guardian.calls,[auth,caps,links,childList+'?limit=25&after='+before]);

  const learner=setup({learner:true});
  assert.match(await learner.history(),/Selected synthetic loan/);
  assert.deepEqual(learner.calls,[auth,caps,api+'/my-student',list+'?limit=25&after='+before]);
  learner.set('history-fragment-empty');
  const unavailable=await learner.history();
  assert.match(unavailable,/This loan history page could not be verified/);
  assert.ok(unavailable.includes('href="'+escaped(app+'?view=self&after='+before)+'"'));
  assert.doesNotMatch(unavailable,/No additional loans|Selected synthetic loan/);
  assert.deepEqual(learner.calls,[auth,caps,api+'/my-student',list+'?limit=25&after='+before]);
});


test('guardian history hides both rows and empty claims when the exact link cannot be reproved',async()=>{
  const web=setup();
  const exactPage=childList+'?limit=25&after='+before;
  for(const [mode,reads] of [
    ['partial-link',[auth,caps,links]],
    ['partial-link-after',[auth,caps,links,exactPage,links]],
  ] as const){
    web.set(mode);
    const pending=await web.history();
    assert.match(pending,/This loan history page could not be verified/);
    assert.ok(pending.includes('href="'+escaped(history)+'"'));
    assert.doesNotMatch(pending,/Selected child|Selected synthetic loan|No additional loans|No library loans|Check due and return status/);
    assert.deepEqual(web.calls,reads);
  }
  for(const mode of ['revoked-after','empty-revoked-after']){
    web.set(mode);
    await assert.rejects(web.history(),denial);
    assert.deepEqual(web.calls,[auth,caps,links,exactPage,links]);
  }
  web.set('whole');
  const restored=await web.history();
  assert.match(restored,/Loans for Selected child/);
  assert.ok(restored.includes('href="'+escaped(selectedUrl)+'"'));
  assert.deepEqual(web.calls,[auth,caps,links,exactPage,links]);
});

test('failed exact native linked point never retries a list or another child and a deliberate recheck uses only the point',async()=>{
  const web=setup();
  for(const mode of ['native-busy','native-timeout','legacy-list','public-cache']){
    web.set(mode);const html=await web.point();
    assert.match(html,/Loan status unavailable/);
    assert.ok(html.includes('href="'+escaped(history)+'"'));
    assert.ok(html.includes('href="'+escaped(selectedUrl)+'"'));
    assert.deepEqual(web.calls,[auth,caps,links,point]);
    web.set('whole');
    const detail=await web.point();
    assert.match(detail,/Selected synthetic loan/);
    assert.deepEqual(web.calls,[auth,caps,links,point,links]);
  }
});
