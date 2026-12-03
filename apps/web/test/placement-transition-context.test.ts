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
import {sealPlacementTransition} from '../lib/placement-transition-context-ticket.ts';
import {sealPlacementProvenance} from '../lib/placement-provenance-ticket.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'5e333ea9-00c4-4e90-b041-'+String(n).padStart(12,'0');
const school=id(1),otherSchool=id(9),year=id(2),cls=id(3),student=id(75);
const origin='http://127.0.0.1:8080',token='synthetic-transition-staff',key=new Uint8Array(32).fill(112);
const membership='/api/v1/me/schools',api='/api/v1/schools/'+school,years=api+'/academic-years',classes=years+'/'+year+'/classes';
const roster=classes+'/'+cls+'/students',exact=roster+'/'+student+'/placement-transition-context';
const root='/workspace/'+school+'/academics',route=root+'/placement-transition-context',after='P034';
const selected={id:student,studentNumber:'P035',displayName:'Synthetic selected learner'};
const rosterRows=[...Array.from({length:24},(_,i)=>({id:id(i+30),studentNumber:'P'+String(i+11).padStart(3,'0'),displayName:'Synthetic earlier learner'})),selected];
const facts={schoolToday:'2026-12-01',timezone:'Asia/Kolkata',sourceYearContainsSchoolToday:false,
  hasExactOutgoingPromotion:false,otherPlacementYearIncludesSchoolToday:true,hasLaterDatedPlacementYear:true};
const grants=['academics.read','academics.manage','students.read','placement_lifecycle.preview'];
const denied=new Error('Synthetic not found'),renew=new Error('Synthetic workspace renewal');
type Query=Record<string,string|undefined>;

function fixture({permissions=grants,actor=token}:{permissions?:string[];actor?:string}={}){
  const modules=new Map<string,Record<string,unknown>>(),calls:string[]=[];
  let reply:()=>Response=()=>Response.json(facts,{headers:{'cache-control':'no-store'}});
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+actor);
    calls.push(url.pathname+url.search);
    if(url.pathname===membership)return Response.json([
      {id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions},
      {id:otherSchool,slug:'other-synthetic-school',displayName:'Other synthetic school',permissions},
    ]);
    if(url.pathname===years)return Response.json([{id:year,label:'Synthetic year',startsOn:'2025-01-01',endsOn:'2025-12-31'}]);
    if(url.pathname===classes)return Response.json([{id:cls,yearId:year,label:'Synthetic classroom',section:'A'}]);
    if(url.pathname===api+'/students')return Response.json([]);
    if(url.pathname===roster){
      assert.equal(url.searchParams.get('limit'),'25');
      const cursor=url.searchParams.get('after')??'';
      return Response.json(rosterRows.filter(row=>row.studentNumber>cursor).slice(0,25));
    }
    assert.equal(url.pathname,exact,'No unrelated student/placement lookup is allowed');
    assert.equal(url.search,'');
    return reply();
  };
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file); if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}}; modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(path:string)=>{assert.equal(path,'/workspace');throw renew;}};
      if(name==='next/link')return ({children,href}:{children:ReactNode;href:string})=>createElement('a',{href},children);
      if(name.endsWith('.module.css'))return {};
      if(!name.startsWith('.'))return external(name);
      if(name==='./form')return {AcademicForm:()=>null};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',{},children)};
      if(name.endsWith('/print-controls'))return {RevalidatePrivatePage:()=>null};
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>actor,key:()=>key};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const folder=resolve(web,'app/workspace/[schoolId]/academics');
  return {calls,setReply(value:()=>Response){reply=value;},async render(mode:'roster'|'exact',search:Query={},schoolId=school){
    type Page=(input:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
    const page=load(resolve(folder,(mode==='roster'?'':'placement-transition-context/')+'page.tsx')).default as Page;
    calls.length=0;
    return renderToStaticMarkup(await page({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(search)}));
  }};
}
function link(html:string,label:string){
  const href=[...html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<\/a>/g)].find(([, ,text])=>text===label)?.[1];
  assert.ok(href,'Missing '+label);
  const url=new URL(href.replaceAll('&amp;','&'),origin);
  return {url,query:Object.fromEntries(url.searchParams)};
}
const lookup='View placement transition context';

test('opted-in staff can open only the exact displayed roster placement and return to the same authorized page',async()=>{
  const f=fixture();
  const later=link(await f.render('roster',{year,class:cls}),'Next roster page');
  assert.deepEqual(later.query,{year,class:cls,after});
  const html=await f.render('roster',later.query);
  assert.match(html,/Synthetic selected learner/);
  assert.doesNotMatch(html,/Synthetic earlier learner|View placement provenance/);
  assert.ok(f.calls.every(call=>!call.endsWith('/placement-transition-context')));
  const entry=link(html,lookup);
  assert.equal(entry.url.pathname,route);
  assert.deepEqual([...entry.url.searchParams.keys()],['selection']);
  for(const value of [year,cls,student,after])assert.ok(!entry.url.href.includes(value));
  const view=await f.render('exact',entry.query);
  assert.deepEqual(f.calls,[membership,exact]);
  assert.match(view,/School date at lookup.*2026-12-01.*Asia\/Kolkata/);
  assert.match(view,/Outgoing promotion recorded for this placement<\/dt><dd>No/);
  assert.match(view,/Another recorded placement year starts later<\/dt><dd>Yes/);
  assert.match(view,/do not establish current enrollment, eligibility/);
  assert.doesNotMatch(view,/Synthetic selected learner|Approve|Enroll|Withdraw student/);
  const back=link(view,'Back to selected class roster');
  assert.equal(back.url.pathname,root);
  assert.deepEqual(back.query,later.query);
  assert.match(await f.render('roster',back.query),/Synthetic selected learner/);
});

test('scope tickets, current effective permissions, exact API denial and incomplete results cannot disclose transition facts',async()=>{
  const f=fixture();
  const target={selection:await sealPlacementTransition(key,token,{school,year,cls,student},after)};
  for(const missing of ['academics.manage','students.read','placement_lifecycle.preview']){
    const scoped=fixture({permissions:grants.filter(grant=>grant!==missing)});
    assert.doesNotMatch(await scoped.render('roster',{year,class:cls,after}),/View placement transition context/);
    await assert.rejects(scoped.render('exact',target),e=>e===denied);
    assert.deepEqual(scoped.calls,[membership]);
  }
  const switched=fixture({actor:'Unrelated synthetic member'});
  await assert.rejects(switched.render('exact',target),e=>e===denied);
  assert.deepEqual(switched.calls,[membership]);
  await assert.rejects(f.render('exact',target,otherSchool),e=>e===denied);
  assert.deepEqual(f.calls,[membership]);
  const wrongPurpose=await sealPlacementProvenance(key,token,{school,year,cls,student});
  await assert.rejects(f.render('exact',{selection:wrongPurpose}),e=>e===denied);
  assert.deepEqual(f.calls,[membership]);
  for(const status of [401,403,404]){
    f.setReply(()=>new Response(null,{status}));
    await assert.rejects(f.render('exact',target),e=>e===(status===401?renew:denied));
    assert.deepEqual(f.calls,[membership,exact]);
  }
  f.setReply(()=>Response.json({...facts,studentName:'private field should not surface'},{headers:{'cache-control':'no-store'}}));
  await assert.rejects(f.render('exact',target),{name:'ZodError'});
});

test('an unverified exact placement check keeps its sealed selection and original roster cursor without showing facts',async()=>{
  const f=fixture();
  const target={selection:await sealPlacementTransition(key,token,{school,year,cls,student},after)};
  for(const reply of [
    ...[202,206].map(status=>()=>Response.json(facts,{status,headers:{'cache-control':'no-store'}})),
    ()=>Response.json(facts),
    ()=>Response.json(facts,{headers:{'cache-control':'no-store','content-range':'bytes 0-4/10'}}),
    ...[502,503,504].map(status=>()=>new Response(null,{status})),
    ()=>{throw new DOMException('Synthetic timeout','TimeoutError');},
  ]){
    f.setReply(reply);
    const html=await f.render('exact',target);
    assert.match(html,/Placement transition context could not be verified/);
    assert.match(html,/No placement or promotion facts are shown/);
    assert.doesNotMatch(html,/School date at lookup|Outgoing promotion recorded for this placement|<dd>|<form|Approve|Enroll|Withdraw student/);
    assert.deepEqual(f.calls,[membership,exact]);
    const retry=link(html,'Check this placement context again');
    assert.equal(retry.url.pathname,route);
    assert.deepEqual(retry.query,target);
    assert.deepEqual(link(html,'Back to selected class roster').query,{year,class:cls,after});
  }
  f.setReply(()=>Response.json(facts,{headers:{'cache-control':'no-store'}}));
  assert.match(await f.render('exact',target),/School date at lookup.*2026-12-01.*Asia\/Kolkata/);
  assert.deepEqual(f.calls,[membership,exact]);
});
