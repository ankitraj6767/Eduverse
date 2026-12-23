import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {renderToStaticMarkup} from 'react-dom/server';
import {createElement,Fragment,type ReactNode} from 'react';
import {EncryptJWT} from 'jose';
import {createHash} from 'node:crypto';
import ts from 'typescript';

const external=createRequire(import.meta.url),id=(n:number)=>'afd248a5-cf00-4df7-a683-'+String(n).padStart(12,'0');
const exact={schoolId:id(1),yearId:id(2),termId:id(3),classId:id(4),studentId:id(5),cardId:id(6),currentDraftVersion:2,reviewRevision:3};
const scope={...exact,intent:'APPROVE' as const};
const approval='reports.cards.approve',release='reports.cards.publish',token='synthetic-token',key=new Uint8Array(32).fill(3);
const responseBody={...scope,observedState:'MATCHES_RECORDED_STATE'};
const base='/api/v1/schools/'+exact.schoolId+'/academic-years/'+exact.yearId+'/terms/'+exact.termId+'/classes/'+exact.classId+'/students/'+exact.studentId+'/report-review-status/preflight';
const headers={'Cache-Control':'no-store'};
class ApiError extends Error{readonly status:number;constructor(status:number){super('API status');this.status=status;}}
function load<T>(path:string,dependencies:Record<string,unknown>,fetcher:typeof fetch):T{
 const url=new URL(path,import.meta.url),compiled=ts.transpileModule(readFileSync(url,'utf8'),{
  fileName:url.pathname,reportDiagnostics:true,compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
 assert.deepEqual(compiled.diagnostics,[]);
 const mod={exports:{}};
 compileFunction(compiled.outputText,['exports','module','require','fetch','process'],{filename:url.pathname})(mod.exports,mod,(name:string)=>{
  if(Object.hasOwn(dependencies,name))return dependencies[name];
  return external(name);
 },fetcher,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
 return mod.exports as T;
}
type Options={member?:(n:number)=>{id:string;displayName:string;permissions:string[]}[];reply?:()=>Response;current?:()=>string};
function fixture(options:Options={}){
 const trace:string[]=[],row={id:exact.schoolId,displayName:'Synthetic school',permissions:[approval,release]};let reads=0;
 const fetcher:typeof fetch=async(url,init)=>{
  assert.ok(url instanceof URL);assert.equal(url.origin,'http://127.0.0.1:8080');assert.equal(url.pathname,base);assert.equal(url.search,'');
  assert.equal(init?.method,'GET');assert.equal(init?.body,undefined);assert.equal(init?.cache,'no-store');assert.equal(init?.redirect,'error');
  const h=new Headers(init?.headers);assert.equal(h.get('Authorization'),'Bearer '+token);
  assert.equal(h.get('X-Eduverse-Report-Card'),exact.cardId);assert.equal(h.get('X-Eduverse-Report-Version'),'2');assert.equal(h.get('X-Eduverse-Review-Revision'),'3');
  assert.ok(['APPROVE','RELEASE'].includes(h.get('X-Eduverse-Report-Review-Intent')??''));
  trace.push('exact GET');return options.reply?.()??Response.json(responseBody,{headers});
 };
 const auth={key:()=>key,sessionToken:async()=>options.current?.()??token};
 const api={ApiError,memberships:async(t:string,mode:unknown)=>{
  assert.equal(t,token);assert.deepEqual(mode,{requireCompleteResponse:true});
  trace.push('membership');return options.member?.(++reads)??[row];
 }};
 const helper=load<typeof import('../lib/assigned-report-review-preflight.ts')>('../lib/assigned-report-review-preflight.ts',{
  'server-only':{},'./auth':auth,'./api':api},fetcher);
 const page=load<typeof import('../app/workspace/[schoolId]/assigned-report-drafts/preflight/page.tsx')>('../app/workspace/[schoolId]/assigned-report-drafts/preflight/page.tsx',{
  'next/navigation':{notFound:()=>{throw Error('not found');},redirect:()=>{throw Error('redirect');}},
  '../../../../../lib/api':api,'../../../../../lib/auth':auth,'../../../../../lib/assigned-report-review-preflight':helper,
  '../../homework/frame':{HomeworkFrame:({beforeMain,children}:{beforeMain:ReactNode;children:ReactNode})=>createElement(Fragment,null,beforeMain,children)},
  '../../my-report-cards/print-controls':{RetainedReportGuard:()=> 'Fixture retained guard only'},
 },fetcher);
 async function render(kind:'APPROVE'|'RELEASE'='APPROVE',override?:string,otherSchool=exact.schoolId){
  const selected=override??await helper.sealAssignedReviewPreflight(key,token,exact,kind);
  return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:otherSchool}),searchParams:Promise.resolve({selected})}));
 }
 return {helper,trace,row,render};
}
test('exact opaque purpose and current bearer/school/intent, no native read while sealing',async()=>{
 const f=fixture(),sealed=await f.helper.sealAssignedReviewPreflight(key,token,exact,'APPROVE');
 assert.deepEqual(await f.helper.openAssignedReviewPreflight(key,token,exact.schoolId,sealed),scope);
 assert.equal(await f.helper.openAssignedReviewPreflight(key,token,id(2),sealed),null);
 assert.equal(await f.helper.openAssignedReviewPreflight(key,'changed',exact.schoolId,sealed),null);
 assert.equal(await f.helper.openAssignedReviewPreflight(key,token,exact.schoolId,sealed+'\n'),null);
 assert.ok(!sealed.includes(exact.studentId));assert.deepEqual(f.trace,[]);
 const now=Math.floor(Date.now()/1000),binding=createHash('sha256').update(token).digest('hex');
 for(const extra of ['wrong-header','extra-claim','array-audience','long-ttl','expired']){
  const jwt=new EncryptJWT({binding,selection:scope,...(extra==='extra-claim'?{extra:true}:{})})
   .setProtectedHeader({alg:'dir',enc:'A256GCM',...(extra==='wrong-header'?{typ:'JWT'}:{})})
   .setIssuer('eduverse-web').setAudience(extra==='array-audience'?['eduverse-assigned-report-recorded-intent-v1']:'eduverse-assigned-report-recorded-intent-v1')
   .setIssuedAt(extra==='expired'?now-100:now).setExpirationTime(extra==='expired'?now-1:extra==='long-ttl'?now+481:now+60);
  assert.equal(await f.helper.openAssignedReviewPreflight(key,token,exact.schoolId,await jwt.encrypt(key)),null);
 }
});
test('explicit read only, exact recorded state with no approval or release claim or private IDs',async()=>{
 const f=fixture(),html=await f.render();
 assert.match(html,/The exact requested intent matches the recorded version state/);
 assert.match(html,/not a permission to act/);assert.match(html,/No report was changed/);
 assert.match(html,/Fixture retained guard only/);
 assert.doesNotMatch(html,/Save reviewed|<form|studentId|cardId/);assert.ok(!html.includes(exact.studentId)&&!html.includes(exact.cardId));
 assert.deepEqual(f.trace,['membership','exact GET','membership']);
 const no=fixture({reply:()=>Response.json({...responseBody,intent:'RELEASE',observedState:'DOES_NOT_MATCH_RECORDED_STATE'},{headers})});
 assert.match(await no.render('RELEASE'),/does not match the recorded version state/);
});
test('missing intent grant, foreign school, duplicate other case aliases and late authority deny',async()=>{
 const wrong=fixture({member:()=>[{id:exact.schoolId,displayName:'Synthetic school',permissions:[approval]}]});
 await assert.rejects(wrong.render('RELEASE'),/not found/);assert.deepEqual(wrong.trace,['membership']);
 const foreign=fixture();await assert.rejects(foreign.render('APPROVE',undefined,id(8)),/not found/);assert.deepEqual(foreign.trace,[]);
 const duplicate=fixture({member:()=>[{id:exact.schoolId,displayName:'Synthetic school',permissions:[approval]},
  {id:id(8),displayName:'Other',permissions:[]},{id:id(8).toUpperCase(),displayName:'Other',permissions:[]}]});
 await assert.rejects(duplicate.render(),/not found/);assert.deepEqual(duplicate.trace,['membership']);
 for(const malformed of [id(8).toUpperCase(),'00000000-0000-0000-0000-000000000000']){
  const bad=fixture({member:()=>[{id:exact.schoolId,displayName:'Synthetic school',permissions:[approval]},
   {id:malformed,displayName:'Other',permissions:[]}]});
  await assert.rejects(bad.render(),/not found/);assert.deepEqual(bad.trace,['membership']);
 }
 const late=fixture({member:n=>n===1?[{id:exact.schoolId,displayName:'Synthetic school',permissions:[approval]}]:[]});
 await assert.rejects(late.render(),/not found/);assert.deepEqual(late.trace,['membership','exact GET','membership']);
 let t=token;const changed=fixture({current:()=>t,reply:()=>{t='rotated';return Response.json(responseBody,{headers});}});
 await assert.rejects(changed.render(),/not found/);assert.deepEqual(changed.trace,['membership','exact GET']);
});
test('malformed, stale, nonprivate and partial observation remains neutral, no implied version match',async()=>{
 for(const reply of [
  ()=>Response.json({...responseBody,classId:id(8)},{headers}),
  ()=>Response.json({...responseBody,studentId:id(8)},{headers}),
  ()=>Response.json({...responseBody,cardId:id(8)},{headers}),
  ()=>Response.json({...responseBody,reviewRevision:4},{headers}),
  ()=>Response.json({...responseBody,intent:'RELEASE'},{headers}),
  ()=>Response.json({...responseBody,author:'private'},{headers}),
  ()=>Response.json(responseBody,{status:206,headers}),
  ()=>Response.json(responseBody,{headers:{'Cache-Control':'public,no-store'}}),
  ()=>Response.json(responseBody,{headers:{...headers,Age:'8'}}),
  ()=>Response.json(responseBody,{headers:{...headers,'Content-Length':'1'}}),
  ()=>new Response(JSON.stringify(responseBody).replace('"reviewRevision":3','"reviewRevision":3e0'),{headers:{...headers,'Content-Type':'application/json'}}),
  ()=>new Response(JSON.stringify(responseBody).replace('"reviewRevision":3','"reviewRevision":2,"reviewRevision":3'),{headers:{...headers,'Content-Type':'application/json'}}),
  ()=>new Response(null,{status:409}),
 ]){
  const f=fixture({reply});const html=await f.render();
  assert.match(html,/The exact recorded state could not be verified/);assert.doesNotMatch(html,/The exact requested intent matches|author|<form/);
  assert.deepEqual(f.trace,['membership','exact GET','membership']);
 }
 for(const status of [403,404])await assert.rejects(fixture({reply:()=>new Response(null,{status})}).render(),/not found/);
});
