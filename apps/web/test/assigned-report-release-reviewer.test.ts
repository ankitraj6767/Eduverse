import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {renderToStaticMarkup} from 'react-dom/server';
import {createElement,Fragment,type ReactNode} from 'react';
import ts from 'typescript';
const external=createRequire(import.meta.url),id=(n:number)=>'afd248a5-cf00-4df7-a683-'+String(n).padStart(12,'0');
const scope={schoolId:id(1),yearId:id(2),termId:id(3),classId:id(4)},learner={...scope,studentId:id(5)},exact={...learner,cardId:id(6),currentDraftVersion:2,reviewRevision:3};
const status={...exact,approvedVersion:2,releasedVersion:1},answer={...exact,intent:'RELEASE',observedState:'MATCHES_RECORDED_STATE'};
const cohort={...scope,cursor:scope.termId+'~'+scope.classId,yearLabel:'Synthetic year',termLabel:'Synthetic term',classLabel:'Synthetic class',section:'A'};
const learnerPage={...scope,learners:[{studentId:learner.studentId,displayName:'Synthetic learner'}]};
const token='synthetic-token',key=new Uint8Array(32).fill(2),headers={'Cache-Control':'no-store'},grant='reports.cards.publish',member={id:scope.schoolId,displayName:'Synthetic school',permissions:[grant]};
const root='/api/v1/schools/'+scope.schoolId,cohorts=root+'/assigned-report-review-cohorts',learners=cohorts+'/'+scope.yearId+'/terms/'+scope.termId+'/classes/'+scope.classId+'/existing-report-learners';
const point=root+'/academic-years/'+scope.yearId+'/terms/'+scope.termId+'/classes/'+scope.classId+'/students/'+learner.studentId+'/report-review-status',preflight=point+'/preflight';
class ApiError extends Error{readonly status:number;constructor(status:number){super('API status');this.status=status;}}
function load<T>(path:string,deps:Record<string,unknown>,fetcher:typeof fetch):T{
 const url=new URL(path,import.meta.url),out=ts.transpileModule(readFileSync(url,'utf8'),{fileName:url.pathname,reportDiagnostics:true,compilerOptions:{
  module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
 assert.deepEqual(out.diagnostics,[]);const mod={exports:{}};
 compileFunction(out.outputText,['require','module','exports','fetch','process'],{filename:url.pathname})((n:string)=>Object.hasOwn(deps,n)?deps[n]:external(n),mod,mod.exports,fetcher,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
 return mod.exports as T;
}
type Options={member?:(n:number)=>typeof member[];reply?:(p:string)=>Response|undefined;current?:()=>string;};
function fixture(opts:Options={}){
 const trace:string[]=[];let memberReads=0;
 const auth={key:()=>key,sessionToken:async()=>opts.current?.()??token};
 const api={ApiError,memberships:async(t:string,o:unknown)=>{assert.equal(t,token);assert.deepEqual(o,{requireCompleteResponse:true});trace.push('membership');return opts.member?.(++memberReads)??[member];}};
 const fetcher:typeof fetch=async(input,init)=>{
  assert.ok(input instanceof URL);assert.equal(input.origin,'http://127.0.0.1:8080');assert.equal(init?.method,'GET');assert.equal(init?.body,undefined);assert.equal(init?.cache,'no-store');assert.equal(init?.redirect,'error');
  const p=input.pathname,h=new Headers(init?.headers);assert.equal(h.get('Authorization'),'Bearer '+token);
  assert.ok([cohorts,learners,point,preflight].includes(p));trace.push(p);
  if(p===cohorts||p===learners)assert.equal(input.search,'?limit=16');else assert.equal(input.search,'');
  if(p===preflight){
   assert.equal(h.get('X-Eduverse-Report-Review-Intent'),'RELEASE');assert.equal(h.get('X-Eduverse-Report-Card'),exact.cardId);
   assert.equal(h.get('X-Eduverse-Report-Version'),'2');assert.equal(h.get('X-Eduverse-Review-Revision'),'3');
  }else assert.equal(h.get('X-Eduverse-Report-Review-Intent'),null);
  return opts.reply?.(p)??Response.json(p===cohorts?[cohort]:p===learners?learnerPage:p===point?status:answer,{headers});
 };
 const helper=load<typeof import('../lib/assigned-report-release-reviewer')>('../lib/assigned-report-release-reviewer.ts',{'server-only':{},'./api':api,'./auth':auth},fetcher);
 const page=load<typeof import('../app/workspace/[schoolId]/assigned-report-release-checks/page')>('../app/workspace/[schoolId]/assigned-report-release-checks/page.tsx',{
  'next/navigation':{notFound:()=>{throw Error('not found');},redirect:()=>{throw Error('redirect');}},
  '../../../../lib/auth':auth,'../../../../lib/api':api,'../../../../lib/assigned-report-release-reviewer':helper,
  '../homework/frame':{HomeworkFrame:({beforeMain,children}:{beforeMain:ReactNode;children:ReactNode})=>createElement(Fragment,null,beforeMain,children)},
  '../my-report-cards/print-controls':{RetainedReportGuard:()=> 'retained history fixture'},
 },fetcher);
 async function render(selected?:string,school=scope.schoolId){
  return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(selected?{selected}:{})}));
 }
 const seal=(x:Parameters<typeof helper.sealReleaseReviewer>[2])=>helper.sealReleaseReviewer(key,token,x);
 return {helper,trace,render,seal};
}
const selected=(html:string,label:string)=>{
 const escaped=label.replace(/[.*+?^\${}()|[\]\\]/g,'\\$&');
 const found=html.match(new RegExp('href="[^"]+\\?selected=([^"]+)"[^>]*>'+escaped+'<'));
 assert.ok(found,label);return decodeURIComponent(found[1]);
};
test('publish-only reviewer navigates explicit scoped cohort, learner, recorded versions, then RELEASE check without report content or mutation',async()=>{
 const f=fixture(),c=await f.render();assert.match(c,/retained history fixture/);assert.match(c,/Synthetic class · A · Synthetic term · Synthetic year/);
 const l=await f.render(selected(c,'Synthetic class · A · Synthetic term · Synthetic year'));
 assert.match(l,/Synthetic learner/);
 const st=await f.render(selected(l,'Synthetic learner'));assert.match(st,/Recorded versions for the selected report/);
 assert.match(st,/Approved version/);assert.match(st,/Released version/);assert.ok(!f.trace.includes(preflight));
 const read=await f.render(selected(st,'Check recorded release intent (read only)'));
 assert.match(read,/The selected release intent matches the recorded version state/);assert.match(read,/No report was changed/);
 for(const html of [c,l,st,read]){
  assert.doesNotMatch(html,/<form|draft-preview|Approve report|Release report/);
  assert.ok(!html.includes(learner.studentId)&&!html.includes(exact.cardId)&&!html.includes(scope.classId));
 }
 assert.deepEqual(f.trace.filter(v=>v!=='membership'),[cohorts,learners,point,preflight]);
});
test('foreign opaque selection, approve-only authority, duplicate aliases, and late role or session cannot show private data',async()=>{
 const no=fixture({member:()=>[{...member,permissions:['reports.cards.approve']}]});
 await assert.rejects(no.render(),/not found/);assert.deepEqual(no.trace,['membership']);
 const f=fixture(),raw=await f.seal({step:'release',exact});assert.ok(!raw.includes(exact.studentId));
 assert.equal(await f.helper.openReleaseReviewer(key,'different',scope.schoolId,raw),null);
 assert.equal(await f.helper.openReleaseReviewer(key,token,scope.schoolId,raw+'\n'),null);
 await assert.rejects(f.render(raw,id(9)),/not found/);assert.deepEqual(f.trace,[]);
 for(const rows of [[member,{...member,id:id(9).toUpperCase()}],[member,{...member,id:'00000000-0000-0000-0000-000000000000'}],[member,member]]){
  const dup=fixture({member:()=>rows});await assert.rejects(dup.render(),/not found/);assert.deepEqual(dup.trace,['membership']);
 }
 const late=fixture({member:n=>n<3?[member]:[]});await assert.rejects(late.render(raw),/not found/);
 assert.equal(late.trace.filter(p=>p===preflight).length,1);
 let current=token;const switched=fixture({current:()=>current,reply:()=>{current='rotated';return Response.json(answer,{headers});}});
 await assert.rejects(switched.render(raw),/not found/);assert.equal(switched.trace.filter(p=>p===preflight).length,1);
});
test('exact native denied, stale, malformed, partial and extra private data remain unavailable with no fallbacks',async()=>{
 const f=fixture(),raw=await f.seal({step:'release',exact});
 for(const reply of [
  ()=>Response.json({...answer,studentId:id(9)},{headers}),
  ()=>Response.json({...answer,intent:'APPROVE'},{headers}),
  ()=>Response.json({...answer,reportContent:'private'},{headers}),
  ()=>Response.json(answer,{status:206,headers}),()=>Response.json(answer),
  ()=>Response.json(answer,{headers:{...headers,Age:'4'}}),
  ()=>new Response(JSON.stringify(answer).replace('"reviewRevision":3','"reviewRevision":3e0'),{headers:{...headers,'Content-Type':'application/json'}}),
  ()=>new Response(null,{status:409}),
 ]){
  const bad=fixture({reply});const html=await bad.render(raw);
  assert.match(html,/exact selected recorded state could not be verified/);assert.doesNotMatch(html,/matches the recorded version state|reportContent/);
  assert.deepEqual(bad.trace.filter(p=>p!=='membership'),[preflight]);
 }
 for(const code of [403,404])await assert.rejects(fixture({reply:()=>new Response(null,{status:code})}).render(raw),/not found/);
});
