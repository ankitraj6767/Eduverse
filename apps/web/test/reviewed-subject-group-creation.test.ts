import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {compileFunction} from 'node:vm';
import {createRequire} from 'node:module';
import {renderToStaticMarkup} from 'react-dom/server';
import React from 'react';
import ts from 'typescript';
const ext=createRequire(import.meta.url),id=(n:number)=>'afd248a5-cf00-4df7-a683-'+String(n).padStart(12,'0');
const x={schoolId:id(1),yearId:id(2)},token='synthetic-group-owner',secret=new Uint8Array(32).fill(9),headers={'Cache-Control':'no-store'};
const school={id:x.schoolId,displayName:'Synthetic school',permissions:['academics.read','academics.manage','subject_groups.read','subject_groups.manage']};
const year={id:x.yearId,label:'Synthetic year',startsOn:'2026-01-01',endsOn:'2026-12-31'};
const rows=[{id:id(3),code:'SCI',label:'Science'},{id:id(4),code:'MTH',label:'Math'}];
const p={code:'GROUP-A',label:'Café subjects',subjectIds:[rows[1].id,rows[0].id]};
const review={...x,code:p.code,label:p.label,subjects:[rows[1],rows[0]],expectedRevision:0,observation:'UNUSED_AT_REVIEW'};
const receipt={code:p.code,label:p.label,state:'ACTIVE',revision:1};
const detail={...receipt,subjects:review.subjects};
const root='/api/v1/schools/'+x.schoolId+'/academic-years',path=root+'/'+x.yearId+'/subject-groups/'+p.code;
class ApiError extends Error{readonly status:number;constructor(status:number){super('API');this.status=status;}}
function load<T>(path:string,deps:Record<string,unknown>):T{
 const url=new URL(path,import.meta.url),out=ts.transpileModule(readFileSync(url,'utf8'),{fileName:url.pathname,reportDiagnostics:true,compilerOptions:{
  module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
 assert.deepEqual(out.diagnostics,[]);const mod={exports:{}};
 compileFunction(out.outputText,['require','module','exports'],{filename:url.pathname})((n:string)=>Object.hasOwn(deps,n)?deps[n]:ext(n),mod,mod.exports);return mod.exports as T;
}
type Options={member?:()=>typeof school[];catalog?:()=>Response;nativeReview?:()=>Response;put?:()=>Response;point?:()=>Response;current?:()=>string};
function fixture(o:Options={}){
 const trace:string[]=[];const auth={sessionToken:async()=>o.current?.()??token,key:()=>secret,appOrigin:()=> 'https://synthetic.invalid'};
 const api={ApiError,memberships:async(t:string,opts:unknown)=>{assert.equal(t,token);assert.deepEqual(opts,{requireCompleteResponse:true});trace.push('member');return o.member?.()??[school];},
 response:async(url:string,t:string,body?:unknown,method='GET')=>{
  assert.equal(t,token);trace.push(method+' '+url);
  let r:Response;
  if(method==='GET'&&url===root)r=Response.json([year]);
  else if(method==='GET'&&url===root+'/'+x.yearId+'/subjects')r=o.catalog?.()??Response.json(rows);
  else if(method==='POST'&&url===path+'/creation-review'){
   assert.deepEqual(body,{expectedRevision:0,label:p.label,subjectIds:p.subjectIds});r=o.nativeReview?.()??Response.json(review,{headers});
  }else if(method==='PUT'&&url===path){
   assert.deepEqual(body,{expectedRevision:0,label:p.label,subjectIds:p.subjectIds});r=o.put?.()??Response.json(receipt,{status:201,headers});
  }else if(method==='GET'&&url===path){assert.equal(body,undefined);r=o.point?.()??Response.json(detail,{headers});}
  else throw Error('Unapproved route '+method+' '+url);
  if(!r.ok)throw new ApiError(r.status);return r;
 }};
 const curriculum=load<typeof import('../lib/curriculum-contracts')>('../lib/curriculum-contracts.ts',{});
 const contracts=load<typeof import('../lib/subject-group-contracts')>('../lib/subject-group-contracts.ts',{'./curriculum-contracts.ts':curriculum});
 const helper=load<typeof import('../lib/reviewed-subject-group-creation')>('../lib/reviewed-subject-group-creation.ts',{'server-only':{},'./api':api,'./auth':auth,'./subject-group-contracts':contracts});
 const prefix='../../../../../../lib/';
 const actions=load<typeof import('../app/workspace/[schoolId]/subject-groups/[yearId]/reviewed-new/actions')>('../app/workspace/[schoolId]/subject-groups/[yearId]/reviewed-new/actions.ts',{
  'next/headers':{headers:async()=>new Headers({origin:'https://synthetic.invalid'})},[prefix+'auth']:auth,[prefix+'reviewed-subject-group-creation']:helper});
 const page=load<typeof import('../app/workspace/[schoolId]/subject-groups/[yearId]/reviewed-new/page')>('../app/workspace/[schoolId]/subject-groups/[yearId]/reviewed-new/page.tsx',{
  'next/navigation':{notFound:()=>{throw Error('not found');},redirect:()=>{throw Error('redirect');}},[prefix+'auth']:auth,
  [prefix+'reviewed-subject-group-creation']:helper,[prefix+'subject-group-contracts']:contracts,
  '../../../homework/frame':{HomeworkFrame:({children,beforeMain}:{children:React.ReactNode;beforeMain?:React.ReactNode})=>React.createElement('main',null,beforeMain,children)},
  '../../../my-report-cards/print-controls':{RetainedReportGuard:()=> 'retained guard fixture'},
  './form':{ReviewedGroupCreationForm:()=> 'explicit ordered group form'},
 });
 const form=()=>{const f=new FormData();f.set('code','group-a');f.set('label','  Cafe\u0301 subjects  ');p.subjectIds.forEach(i=>f.append('subjectId',i));f.set('confirmed','yes');return f;};
 const confirm=()=>{const f=new FormData();f.set('confirmed','yes');return f;};
 async function initial(){const c=await helper.groupCreationCatalogue(token,x);return helper.sealGroupCreation(secret,token,x,c.basis);}
 async function reviewed(){const v=await actions.reviewedGroupAction(x,await initial(),'review',form());if(v.kind!=='reviewed')throw Error('No review');return v.review;}
 return {trace,helper,actions,initial,reviewed,form,confirm,render:async(q:Record<string,string|string[]|undefined>={})=>renderToStaticMarkup(await page.default({params:Promise.resolve(x),searchParams:Promise.resolve(q)}))};
}
test('authorized explicit review normalizes native label and order, exact current rev0 PUT once then fresh point, GET-only check',async()=>{
 const f=fixture(),v=await f.reviewed();
 assert.equal(v.code,p.code);assert.equal(v.label,p.label);assert.deepEqual(v.subjects,review.subjects);
 assert.equal(f.trace.filter(v=>v.startsWith('PUT')).length,0);
 assert.equal(await f.helper.openGroupCreation(secret,'wrong bearer',x,v.ticket),null);
 assert.equal(await f.helper.openGroupCreation(secret,token,{...x,yearId:id(9)},v.ticket),null);
 const saved=await f.actions.reviewedGroupAction(x,v.ticket,'confirm',f.confirm());assert.equal(saved.kind,'observed');
 const repeated=await f.actions.reviewedGroupAction(x,v.ticket,'confirm',f.confirm());assert.equal(repeated.kind,'unknown');
 const checked=await f.actions.reviewedGroupAction(x,v.ticket,'check',new FormData());assert.equal(checked.kind,'observed');
 assert.equal(f.trace.filter(v=>v==='PUT '+path).length,1);
 assert.equal(f.trace.filter(v=>v==='GET '+path).length,2);
 assert.ok(f.trace.filter(v=>v==='POST '+path+'/creation-review').length>=2);
});
test('read-only page, four grants/current canonical membership and exact catalogue before native review',async()=>{
 const f=fixture(),html=await f.render();
 assert.match(html,/retained guard fixture/);assert.match(html,/explicit ordered group form/);assert.match(html,/not a reservation/);
 assert.ok(f.trace.every(v=>!v.startsWith('POST')&&!v.startsWith('PUT')));
 for(const member of [()=>[school,school],()=>[school,{...school,id:id(9).toUpperCase()}],()=>[{...school,permissions:school.permissions.slice(0,3)}]]){
  const denied=fixture({member});await assert.rejects(denied.render(),/not found/);assert.deepEqual(denied.trace,['member']);
 }
 const bad=fixture();await assert.rejects(bad.render({code:'OTHER'}),/not found/);assert.equal(bad.trace.length,0);
 const duplicates=fixture({catalog:()=>Response.json([rows[0],{...rows[1],code:rows[0].code}])});
 await assert.rejects(duplicates.initial());
 assert.equal(duplicates.trace.filter(v=>v.startsWith('POST')||v.startsWith('PUT')).length,0);
 const invalid=fixture(),body=invalid.form();body.append('subjectId',rows[0].id);
 const t=await invalid.initial(),out=await invalid.actions.reviewedGroupAction(x,t,'review',body);assert.equal(out.kind,'unavailable');
 assert.ok(invalid.trace.every(v=>!v.startsWith('POST')&&!v.startsWith('PUT')));
});
test('failed/malformed native review, catalog drift during review, received peer or partial do not authorize creation',async()=>{
 for(const nativeReview of [
  ()=>new Response(null,{status:409,headers}),()=>new Response(null,{status:404,headers}),
  ()=>Response.json({...review,yearId:id(9)},{headers}),()=>Response.json({...review,subjects:rows},{headers}),
  ()=>Response.json({...review,subjects:[review.subjects[0],{...review.subjects[1],code:review.subjects[0].code}]},{headers}),
  ()=>Response.json(review),()=>Response.json(review,{status:206,headers}),
  ()=>new Response(JSON.stringify(review).replace('"expectedRevision":0','"expectedRevision":0e0'),{headers:{...headers,'Content-Type':'application/json'}}),
 ]){
  const f=fixture({nativeReview}),out=await f.actions.reviewedGroupAction(x,await f.initial(),'review',f.form());
  assert.equal(out.kind,'unavailable');assert.equal(f.trace.filter(v=>v.startsWith('PUT')).length,0);
 }
 let changed=false;
 const drift=fixture({catalog:()=>Response.json(changed?[...rows.slice(0,1),{...rows[1],label:'Changed'}]:rows),
  nativeReview:()=>{changed=true;return Response.json(review,{headers});}});
 assert.equal((await drift.actions.reviewedGroupAction(x,await drift.initial(),'review',drift.form())).kind,'unavailable');
 assert.equal(drift.trace.filter(v=>v.startsWith('PUT')).length,0);
});
test('unknown native write and wrong current record permit GET-only check, never automatic resend',async()=>{
 for(const opt of [
  {put:()=>{throw Error('lost native write reply');}},
  {put:()=>Response.json({...receipt,revision:2},{status:201,headers})},
  {point:()=>Response.json({...detail,subjects:rows},{headers})},
 ]){
  const f=fixture(opt),r=await f.reviewed();
  const a=await f.actions.reviewedGroupAction(x,r.ticket,'confirm',f.confirm());assert.equal(a.kind,'unknown');
  await f.actions.reviewedGroupAction(x,r.ticket,'confirm',f.confirm());
  await f.actions.reviewedGroupAction(x,r.ticket,'check',new FormData());
  assert.equal(f.trace.filter(v=>v==='PUT '+path).length,1);
 }
});

test('duplicate subject code appearing before confirmation prevents native review and PUT',async()=>{
 let duplicate=false;
 const f=fixture({catalog:()=>Response.json(duplicate?[rows[0],{...rows[1],code:rows[0].code}]:rows)});
 const r=await f.reviewed(),prior=f.trace.filter(v=>v.startsWith('POST')).length;
 duplicate=true;
 assert.equal((await f.actions.reviewedGroupAction(x,r.ticket,'confirm',f.confirm())).kind,'unknown');
 assert.equal(f.trace.filter(v=>v.startsWith('POST')).length,prior);
 assert.equal(f.trace.filter(v=>v.startsWith('PUT')).length,0);
});
