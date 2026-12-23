import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {compileFunction} from 'node:vm';
import {createRequire} from 'node:module';
import {renderToStaticMarkup} from 'react-dom/server';
import React from 'react';
import ts from 'typescript';
const ext=createRequire(import.meta.url),id=(n:number)=>'afd248a5-cf00-4df7-a683-'+String(n).padStart(12,'0');
const x={schoolId:id(1),yearId:id(2)},token='synthetic-academic-manager',secret=new Uint8Array(32).fill(9),headers={'Cache-Control':'no-store'};
const school={id:x.schoolId,displayName:'Synthetic school',permissions:['academics.read','academics.manage']};
const input={code:'SCI_1',label:'Synthetic subject'};
const yearRoot='/api/v1/schools/'+x.schoolId+'/academic-years',root=yearRoot+'/'+x.yearId+'/subjects';
const year={id:x.yearId,label:'Synthetic year',startsOn:'2026-01-01',endsOn:'2026-12-31'};
class ApiError extends Error{readonly status:number;constructor(status:number){super('API status');this.status=status;}}
function load<T>(path:string,deps:Record<string,unknown>):T{
 const url=new URL(path,import.meta.url),out=ts.transpileModule(readFileSync(url,'utf8'),{fileName:url.pathname,reportDiagnostics:true,compilerOptions:{
  module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
 assert.deepEqual(out.diagnostics,[]);const mod={exports:{}};
 compileFunction(out.outputText,['require','module','exports'],{filename:url.pathname})((n:string)=>Object.hasOwn(deps,n)?deps[n]:ext(n),mod,mod.exports);return mod.exports as T;
}
type Options={year?:()=>Response;member?:(n:number)=>typeof school[];review?:(body:typeof input)=>Response;create?:(body:typeof input)=>Response;observe?:(body:typeof input)=>Response;current?:()=>string};
function fixture(o:Options={}){
 const trace:string[]=[];let active=token,m=0;
 const auth={sessionToken:async()=>o.current?.()??active,key:()=>secret,appOrigin:()=> 'https://synthetic.invalid'};
 const api={ApiError,memberships:async(t:string,opts:unknown)=>{assert.equal(t,await auth.sessionToken());assert.deepEqual(opts,{requireCompleteResponse:true});trace.push('membership');return o.member?.(++m)??[school];},
 response:async(path:string,t:string,body:typeof input,method='GET')=>{
  assert.equal(t,await auth.sessionToken());trace.push(path);
  if(path===yearRoot){assert.equal(method,'GET');assert.equal(body,undefined);const r=o.year?.()??Response.json([year]);if(!r.ok)throw new ApiError(r.status);return r;}
  assert.equal(method,'POST');assert.deepEqual(Object.keys(body).sort(),['code','label']);
  let r:Response;
  if(path===root+'/creation-review')r=o.review?.(body)??Response.json({...x,...body,observation:'UNUSED_AT_REVIEW'},{headers});
  else if(path===root)r=o.create?.(body)??Response.json({id:id(2),...body},{status:201,headers});
  else if(path===root+'/creation-observation')r=o.observe?.(body)??Response.json({id:id(2),...body},{headers});
  else throw Error('Unexpected route');
  if(!r.ok)throw new ApiError(r.status);return r;
 }};
 const helper=load<typeof import('../lib/reviewed-academic-subject-creation')>('../lib/reviewed-academic-subject-creation.ts',{'server-only':{},'./api':api,'./auth':auth});
 const prefix='../../../../../../lib/';
 const actions=load<typeof import('../app/workspace/[schoolId]/curriculum/[yearId]/reviewed-subject/actions')>('../app/workspace/[schoolId]/curriculum/[yearId]/reviewed-subject/actions.ts',{
  'next/headers':{headers:async()=>new Headers({origin:'https://synthetic.invalid'})},[prefix+'auth']:auth,[prefix+'reviewed-academic-subject-creation']:helper});
 const page=load<typeof import('../app/workspace/[schoolId]/curriculum/[yearId]/reviewed-subject/page')>('../app/workspace/[schoolId]/curriculum/[yearId]/reviewed-subject/page.tsx',{
  'next/navigation':{notFound:()=>{throw Error('not found');},redirect:()=>{throw Error('redirect');}},[prefix+'auth']:auth,[prefix+'reviewed-academic-subject-creation']:helper,
  '../../../homework/frame':{HomeworkFrame:({children,beforeMain}:{children:React.ReactNode;beforeMain?:React.ReactNode})=>React.createElement('main',null,beforeMain,children)},
  '../../../my-report-cards/print-controls':{RetainedReportGuard:()=> 'retained guard fixture'},
  './form':{ReviewedSubjectForm:()=> 'explicit subject form'},
 });
 function form(p=input){const f=new FormData();f.set('code',p.code.toLowerCase());f.set('label','  '+p.label+'  ');f.set('confirmed','yes');return f;}
 const confirm=()=>{const f=new FormData();f.set('confirmed','yes');return f;};
 async function reviewed(p=input){const v=await actions.reviewedSubjectAction(x,await helper.sealSubjectCreation(secret,active,x,year),'review',form(p));if(v.kind!=='reviewed')throw Error('No review');return v.review;}
 return {trace,helper,actions,reviewed,form,confirm,rotate:()=>{active='rotated synthetic bearer';},render:async(q:Record<string,string|string[]|undefined>={})=>renderToStaticMarkup(await page.default({params:Promise.resolve(x),searchParams:Promise.resolve(q)}))};
}
test('explicit reviewed canonical code and native label, one native create and exact independent observation, no broad list',async()=>{
 const f=fixture(),html=await f.render();assert.match(html,/retained guard fixture/);assert.match(html,/explicit subject form/);assert.match(html,/does not reserve a code/);assert.match(html,/Synthetic year/);
 assert.ok(f.trace.every(v=>v==='membership'||v===yearRoot));
 const r=await f.reviewed();assert.equal(r.code,input.code);assert.equal(r.label,input.label);
 assert.equal(await f.helper.openSubjectCreation(secret,'another bearer',x,r.ticket),null);
 assert.equal(await f.helper.openSubjectCreation(secret,token,{...x,schoolId:id(9)},r.ticket),null);
 assert.equal((await f.actions.reviewedSubjectAction(x,r.ticket,'confirm',f.confirm())).kind,'observed');
 assert.equal((await f.actions.reviewedSubjectAction(x,r.ticket,'confirm',f.confirm())).kind,'unknown');
 assert.equal((await f.actions.reviewedSubjectAction(x,r.ticket,'check',new FormData())).kind,'observed');
 assert.equal(f.trace.filter(v=>v===root).length,1);
 assert.equal(f.trace.filter(v=>v===root+'/creation-observation').length,2);
});
test('same school/year and canonical code fence spans alternate labels and bearer rotation after ambiguity',async()=>{
 const f=fixture({create:()=>{throw Error('lost reply');}}),first=await f.reviewed();
 assert.equal((await f.actions.reviewedSubjectAction(x,first.ticket,'confirm',f.confirm())).kind,'unknown');
 f.rotate();
 const changed=await f.reviewed({...input,label:'Changed label'});
 assert.equal((await f.actions.reviewedSubjectAction(x,changed.ticket,'confirm',f.confirm())).kind,'unknown');
 assert.equal(f.trace.filter(v=>v===root).length,1);
 assert.equal(f.trace.filter(v=>v===root+'/creation-observation').length,0);
 // A distinct explicitly reviewed code may use the same label.
 const another=await f.reviewed({...input,code:'SCI_2'});
 await f.actions.reviewedSubjectAction(x,another.ticket,'confirm',f.confirm());
 assert.equal(f.trace.filter(v=>v===root).length,2);
});
test('review conflicts, peer, malformed private responses and invalid codes never dispatch creation',async()=>{
 for(const review of [
  ()=>new Response(null,{status:409,headers}),()=>Response.json({...x,...input,schoolId:id(9),observation:'UNUSED_AT_REVIEW'},{headers}),
  ()=>Response.json({...x,...input,observation:'UNUSED_AT_REVIEW'}),()=>Response.json({...x,...input,observation:'UNUSED_AT_REVIEW'},{status:206,headers}),
  ()=>Response.json({...x,...input,observation:'UNUSED_AT_REVIEW',extra:'not exposed'},{headers}),
 ]){
  const f=fixture({review}),initial=await f.helper.sealSubjectCreation(secret,token,x,year);
  assert.equal((await f.actions.reviewedSubjectAction(x,initial,'review',f.form())).kind,'unavailable');
  assert.equal(f.trace.filter(v=>v===root).length,0);
 }
 const f=fixture(),initial=await f.helper.sealSubjectCreation(secret,token,x,year);
 for(const code of ['SCI_1\n','SCI_1\r','é','Ａ','A A'])assert.equal((await f.actions.reviewedSubjectAction(x,initial,'review',f.form({...input,code}))).kind,'unavailable');
 assert.equal(f.trace.length,0);
});
test('same bearer and both current grants reproof; malformed receipt or wrong observation never confirms or resends',async()=>{
 for(const member of [()=>[school,school],()=>[school,{...school,id:id(9).toUpperCase()}],()=>[{...school,permissions:['academics.manage']}]]){const f=fixture({member});await assert.rejects(f.render(),/not found/);assert.deepEqual(f.trace,['membership']);}
 let granted=true;const revoked=fixture({member:()=>[{...school,permissions:granted?school.permissions:[]}],review:body=>{granted=false;return Response.json({...x,...body,observation:'UNUSED_AT_REVIEW'},{headers});}});
 const first=await revoked.helper.sealSubjectCreation(secret,token,x,year);
 assert.equal((await revoked.actions.reviewedSubjectAction(x,first,'review',revoked.form())).kind,'unavailable');
 assert.equal(revoked.trace.filter(v=>v===root).length,0);
 for(const opt of [
  {create:(body:typeof input)=>Response.json({id:id(2),...body},{status:201})},
  {observe:(body:typeof input)=>Response.json({id:id(9),...body},{headers})},
  {observe:()=>new Response(null,{status:404,headers})},
 ]){
  const f=fixture(opt),r=await f.reviewed();
  assert.equal((await f.actions.reviewedSubjectAction(x,r.ticket,'confirm',f.confirm())).kind,'unknown');
  await f.actions.reviewedSubjectAction(x,r.ticket,'confirm',f.confirm());
  assert.equal(f.trace.filter(v=>v===root).length,1);
 }
});

test('selected exact year identity reproof before and after native review and before confirm; later observation remains noncausal',async()=>{
 const outside=fixture({year:()=>Response.json([{...year,id:id(9)}])}),initial=await outside.helper.sealSubjectCreation(secret,token,x,year);
 assert.equal((await outside.actions.reviewedSubjectAction(x,initial,'review',outside.form())).kind,'unavailable');
 assert.equal(outside.trace.filter(v=>v===root+'/creation-review'||v===root).length,0);
 let narrowed=false;
 const drift=fixture({year:()=>Response.json([narrowed?{...year,endsOn:'2026-05-31'}:year]),
  review:body=>{narrowed=true;return Response.json({...x,...body,observation:'UNUSED_AT_REVIEW'},{headers});}});
 const state=await drift.helper.sealSubjectCreation(secret,token,x,year);
 assert.equal((await drift.actions.reviewedSubjectAction(x,state,'review',drift.form())).kind,'unavailable');
 assert.equal(drift.trace.filter(v=>v===root).length,0);
 narrowed=false;
 const f=fixture({year:()=>Response.json([narrowed?{...year,endsOn:'2026-05-31'}:year])});
 const r=await f.reviewed(),before=f.trace.filter(v=>v===root+'/creation-review').length;
 narrowed=true;
 assert.equal((await f.actions.reviewedSubjectAction(x,r.ticket,'confirm',f.confirm())).kind,'unknown');
 assert.equal(f.trace.filter(v=>v===root+'/creation-review').length,before);
 assert.equal(f.trace.filter(v=>v===root).length,0);
 assert.equal((await f.actions.reviewedSubjectAction(x,r.ticket,'check',new FormData())).kind,'observed');
 assert.equal(f.trace.filter(v=>v===root+'/creation-observation').length,1);
 const missing=fixture({year:()=>Response.json([])});await assert.rejects(missing.render(),/not found/);
 const duplicate=fixture({year:()=>Response.json([year,year])});await assert.rejects(duplicate.render(),/not found/);
});
