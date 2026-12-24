import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {compileFunction} from 'node:vm';
import {createRequire} from 'node:module';
import {renderToStaticMarkup} from 'react-dom/server';
import React from 'react';
import ts from 'typescript';
const ext=createRequire(import.meta.url),id=(n:number)=>'afd241a5-cf00-4df7-a683-'+String(n).padStart(12,'0');
const secret=new Uint8Array(32).fill(7),headers={'Cache-Control':'no-store'},grants=['students.read','academics.read','academics.manage'];
const bearer='synthetic-placement-manager';
class ApiError extends Error{readonly status:number;constructor(status:number){super('API status');this.status=status;}}
function load<T>(path:string,deps:Record<string,unknown>):T{
 const url=new URL(path,import.meta.url),out=ts.transpileModule(readFileSync(url,'utf8'),{fileName:url.pathname,reportDiagnostics:true,compilerOptions:{
  module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
 assert.deepEqual(out.diagnostics,[]);const mod={exports:{}};
 compileFunction(out.outputText,['require','module','exports'],{filename:url.pathname})((n:string)=>Object.hasOwn(deps,n)?deps[n]:ext(n),mod,mod.exports);return mod.exports as T;
}
let sequence=100;
type Options={schoolPermissions?:()=>string[];student?:()=>Record<string,unknown>|null;badReview?:(value:Record<string,unknown>)=>Response;
 put?:(value:Record<string,unknown>)=>Response|Promise<Response>;observe?:(value:Record<string,unknown>)=>Response;
 initialRecorded?:boolean;badYears?:()=>Response;origin?:string;membershipDrift?:boolean};
function fixture(o:Options={}){
 const n=sequence+=10,x={schoolId:id(n),studentId:id(n+1)},y={id:id(n+2),label:'Synthetic year',startsOn:'2026-06-01',endsOn:'2027-05-31'},
  cls={id:id(n+3),yearId:y.id,label:'Synthetic class A',section:'A'},alt={id:id(n+4),yearId:y.id,label:'Synthetic class B',section:'B'};
 const student={id:x.studentId,studentNumber:'SYN-PLACEMENT',displayName:'Synthetic learner',revision:2};
 const school={id:x.schoolId,slug:'synthetic-school',displayName:'Synthetic school',permissions:grants};
 const root='/api/v1/schools/'+x.schoolId,base=root+'/academic-years/'+y.id+'/students/'+x.studentId+'/placement';
 const trace:string[]=[];let active=bearer,recorded=o.initialRecorded?cls.id:'',forcedStudent=student,forcedPermissions=grants;
 const auth={sessionToken:async()=>active,key:()=>secret,appOrigin:()=> 'https://synthetic.invalid'};
 const api={ApiError,memberships:async(t:string,opts:unknown)=>{assert.equal(t,active);assert.deepEqual(opts,{requireCompleteResponse:true});trace.push('membership');
  const row={...school,permissions:o.schoolPermissions?.()??forcedPermissions};return o.membershipDrift?[row,{...row,id:row.id.toUpperCase()}]:[row];},
 response:async(path:string,t:string,body:unknown,method='GET')=>{
  assert.equal(t,active);trace.push(method+' '+path);let value:Response;
  if(path===root+'/students/'+x.studentId){assert.equal(method,'GET');value=Response.json(o.student?.()??forcedStudent,{headers});}
  else if(path===root+'/academic-years'){assert.equal(method,'GET');value=o.badYears?.()??Response.json([y],{headers});}
  else if(path===root+'/academic-years/'+y.id+'/classes'){assert.equal(method,'GET');value=Response.json([cls,alt],{headers});}
  else{
   assert.ok([base,base+'/review',base+'/recorded-observation'].includes(path));
   const b=body as {classId:string};const c=[cls,alt].find(v=>v.id===b.classId);assert.ok(c);assert.deepEqual(Object.keys(b),['classId']);
   const receipt={studentId:x.studentId,yearId:y.id,classId:c.id};
   if(path===base+'/review'){
    assert.equal(method,'POST');
    const review={...x,yearId:y.id,yearLabel:y.label,startsOn:y.startsOn,endsOn:y.endsOn,classId:c.id,classLabel:c.label,section:c.section,
     observation:recorded===c.id?'SAME_CLASS_RECORDED':'ABSENT_AT_REVIEW'};
    value=recorded&&recorded!==c.id?new Response(null,{status:409,headers}):o.badReview?.(review)??Response.json(review,{headers});
   }else if(path===base){
    assert.equal(method,'PUT');
    if(o.put)value=await o.put(receipt);else{recorded=c.id;value=Response.json(receipt,{headers});}
   }else{
    assert.equal(method,'POST');
    value=o.observe?.(receipt)??(recorded===c.id?Response.json(receipt,{headers}):new Response(null,{status:404,headers}));
   }
  }
  if(!value.ok)throw new ApiError(value.status);return value;
 }};
 const reload=()=>load<typeof import('../lib/reviewed-manual-placement')>('../lib/reviewed-manual-placement.ts',{'server-only':{},'./api':api,'./auth':auth});
 const helper=reload();
 const prefix='../../../../../../../lib/';
 const actions=load<typeof import('../app/workspace/[schoolId]/students/[studentId]/placements/reviewed/actions')>('../app/workspace/[schoolId]/students/[studentId]/placements/reviewed/actions.ts',{
  'next/headers':{headers:async()=>new Headers({origin:o.origin??'https://synthetic.invalid'})},[prefix+'auth']:auth,[prefix+'reviewed-manual-placement']:helper});
 const actualForm=load<typeof import('../app/workspace/[schoolId]/students/[studentId]/placements/reviewed/form')>('../app/workspace/[schoolId]/students/[studentId]/placements/reviewed/form.tsx',{'./actions':actions});
 const page=load<typeof import('../app/workspace/[schoolId]/students/[studentId]/placements/reviewed/page')>('../app/workspace/[schoolId]/students/[studentId]/placements/reviewed/page.tsx',{
  'next/navigation':{notFound:()=>{throw Error('not found');},redirect:()=>{throw Error('redirect');}},[prefix+'auth']:auth,[prefix+'reviewed-manual-placement']:helper,
  '../../../../homework/frame':{HomeworkFrame:({children,beforeMain}:{children:React.ReactNode;beforeMain?:React.ReactNode})=>React.createElement('main',null,beforeMain,children)},
  '../../../../my-report-cards/print-controls':{RetainedReportGuard:()=> 'retained guard fixture'},'./form':actualForm,
 });
 const initial=()=>helper.sealInitialPlacement(secret,active,x,student);
 function form(classId=cls.id){const f=new FormData();f.set('yearId',y.id);f.set('classId',classId);f.set('confirmed','yes');return f;}
 const confirm=()=>{const f=new FormData();f.set('confirmed','yes');return f;};
 async function reviewed(classId=cls.id){
  const result=await actions.reviewedPlacementAction(x,await initial(),'review',form(classId));
  if(result.kind!=='reviewed')throw Error('No exact review');return result.review;
 }
 return {x,y,cls,alt,student,base,trace,helper,reload,actions,initial,reviewed,form,confirm,
  setRecord:(value:string)=>{recorded=value;},rotate:()=>{active='rotated synthetic placement bearer';},lose:()=>{forcedPermissions=[];},
  rename:()=>{forcedStudent={...student,displayName:'Changed synthetic learner',revision:3};},
  count:(method:string,path=base)=>trace.filter(v=>v===method+' '+path).length,
  render:async(q:Record<string,string|string[]|undefined>={})=>renderToStaticMarkup(await page.default({params:Promise.resolve(x),searchParams:Promise.resolve(q)}))};
}
test('actual known learner route begins without catalogue or writes; explicit year/class review then one PUT and exact read-only observation',async()=>{
 const f=fixture(),html=await f.render();assert.match(html,/retained guard fixture/);assert.match(html,/Synthetic learner/);assert.match(html,/Load academic years/);
 assert.doesNotMatch(html,/Record reviewed placement/);assert.ok(f.trace.every(v=>v==='membership'||v.endsWith('/students/'+f.x.studentId)));
 const initial=await f.initial();
 const years=await f.actions.reviewedPlacementAction(f.x,initial,'years',new FormData());
 assert.deepEqual(years,{kind:'years',years:[f.y]});
 const loadClass=new FormData();loadClass.set('yearId',f.y.id);
 const classes=await f.actions.reviewedPlacementAction(f.x,initial,'classes',loadClass);
 assert.equal(classes.kind,'classes');
 if(classes.kind!=='classes')throw Error('No classes');assert.deepEqual(classes.classes,[f.cls,f.alt]);
 const r=await f.reviewed();assert.equal(r.yearLabel,f.y.label);assert.equal(r.classLabel,f.cls.label);assert.equal(r.canConfirm,true);
 assert.equal(await f.helper.openPlacement(secret,'wrong bearer',f.x,r.ticket),null);
 assert.equal(await f.helper.openPlacement(secret,bearer,{...f.x,studentId:id(9)},r.ticket),null);
 assert.equal((await f.actions.reviewedPlacementAction(f.x,r.ticket,'confirm',new FormData())).kind,'unknown');assert.equal(f.count('PUT'),0);
 assert.equal((await f.actions.reviewedPlacementAction(f.x,r.ticket,'confirm',f.confirm())).kind,'observed');
 assert.equal((await f.actions.reviewedPlacementAction(f.x,r.ticket,'check',new FormData())).kind,'observed');
 assert.equal(f.count('PUT'),1);assert.equal(f.count('POST',f.base+'/recorded-observation'),2);
});
test('already recorded is read-only; fresh same-class observation between review and confirm never causes a second write',async()=>{
 const f=fixture({initialRecorded:true}),r=await f.reviewed();assert.equal(r.observation,'SAME_CLASS_RECORDED');assert.equal(r.canConfirm,false);
 assert.equal((await f.actions.reviewedPlacementAction(f.x,r.ticket,'confirm',f.confirm())).kind,'unknown');
 assert.equal((await f.actions.reviewedPlacementAction(f.x,r.ticket,'check',new FormData())).kind,'observed');assert.equal(f.count('PUT'),0);
 const g=fixture(),s=await g.reviewed();g.setRecord(g.cls.id);
 assert.equal((await g.actions.reviewedPlacementAction(g.x,s.ticket,'confirm',g.confirm())).kind,'observed');assert.equal(g.count('PUT'),0);
 assert.equal((await g.actions.reviewedPlacementAction(g.x,await g.initial(),'review',g.form(g.alt.id))).kind,'unavailable');
});
test('unknown dispatch fences same student/year across competing confirms, alternative class and rotation; only exact observation follows',async()=>{
 let entered!:()=>void,release!:()=>void;
 const started=new Promise<void>(resolve=>{entered=resolve;}),held=new Promise<void>(resolve=>{release=resolve;});
 const f=fixture({put:async()=>{entered();await held;throw Error('lost transport');},observe:v=>Response.json(v,{headers})});
 const r=await f.reviewed(),first=f.actions.reviewedPlacementAction(f.x,r.ticket,'confirm',f.confirm());await started;
 try{
  const second=await f.actions.reviewedPlacementAction(f.x,r.ticket,'confirm',f.confirm());assert.equal(second.kind,'unknown');assert.equal(f.count('PUT'),1);
  const another=f.reload();assert.notEqual(another.confirmPlacement,f.helper.confirmPlacement);
  const retained=await another.openPlacement(secret,bearer,f.x,r.ticket);assert.ok(retained);
  await assert.rejects(another.confirmPlacement(bearer,f.x,retained));assert.equal(f.count('PUT'),1);
 }finally{release();}
 assert.equal((await first).kind,'unknown');
 assert.equal((await f.actions.reviewedPlacementAction(f.x,r.ticket,'check',new FormData())).kind,'observed');
 f.rotate();const alt=await f.reviewed(f.alt.id);assert.equal(alt.canConfirm,false);
 assert.equal((await f.actions.reviewedPlacementAction(f.x,alt.ticket,'confirm',f.confirm())).kind,'unknown');assert.equal(f.count('PUT'),1);
});
test('foreign, duplicate membership, wrong origin, invalid selection, changed learner and malformed private envelopes never dispatch',async()=>{
 for(const opts of [{membershipDrift:true},{schoolPermissions:()=>['students.read','academics.read']}]){
  const f=fixture(opts);await assert.rejects(f.render(),/not found/);assert.deepEqual(f.trace,['membership']);
 }
 const f=fixture();await assert.rejects(f.render({year:'bad'}),/not found/);
 const initial=await f.initial();const invalid=f.form(id(9));assert.equal((await f.actions.reviewedPlacementAction(f.x,initial,'review',invalid)).kind,'unavailable');assert.equal(f.count('PUT'),0);
 const wrong=fixture({origin:'https://other.invalid'});assert.equal((await wrong.actions.reviewedPlacementAction(wrong.x,await wrong.initial(),'review',wrong.form())).kind,'unavailable');assert.equal(wrong.trace.length,0);
 for(const badReview of [(v:Record<string,unknown>)=>Response.json({...v,classId:id(9)},{headers}),(v:Record<string,unknown>)=>Response.json(v),(v:Record<string,unknown>)=>Response.json({...v,extra:'forbidden'},{headers}),
  (v:Record<string,unknown>)=>new Response(JSON.stringify(v).replace('"classId":','"classId":"duplicate","classId":'),{headers:{...headers,'Content-Type':'application/json'}})]){
  const g=fixture({badReview});assert.equal((await g.actions.reviewedPlacementAction(g.x,await g.initial(),'review',g.form())).kind,'unavailable');assert.equal(g.count('PUT'),0);
 }
 const renamed=fixture(),r=await renamed.reviewed();renamed.rename();
 assert.equal((await renamed.actions.reviewedPlacementAction(renamed.x,r.ticket,'confirm',renamed.confirm())).kind,'unknown');assert.equal(renamed.count('PUT'),0);
});
test('late permission loss and untrusted placement receipt never cause a second send or expose a result',async()=>{
 let onReview=false;
 const revoked=fixture({schoolPermissions:()=>onReview?[]:grants,badReview:v=>{onReview=true;return Response.json(v,{headers});}});
 assert.equal((await revoked.actions.reviewedPlacementAction(revoked.x,await revoked.initial(),'review',revoked.form())).kind,'unavailable');assert.equal(revoked.count('PUT'),0);
 for(const put of [(v:Record<string,unknown>)=>Response.json({...v,classId:id(9)},{headers}),(v:Record<string,unknown>)=>Response.json(v),(v:Record<string,unknown>)=>Response.json(v,{headers,status:201})]){
  const f=fixture({put,observe:v=>Response.json(v,{headers})}),r=await f.reviewed();
  assert.equal((await f.actions.reviewedPlacementAction(f.x,r.ticket,'confirm',f.confirm())).kind,'unknown');
  assert.equal((await f.actions.reviewedPlacementAction(f.x,r.ticket,'confirm',f.confirm())).kind,'unknown');assert.equal(f.count('PUT'),1);
  assert.equal((await f.actions.reviewedPlacementAction(f.x,r.ticket,'check',new FormData())).kind,'observed');
 }
});
