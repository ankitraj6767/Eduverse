import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync,existsSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import ts from 'typescript';
import {sealOriginalLesson,openOriginalLesson} from '../lib/original-lesson-ticket.ts';
import {sealLessonSelection} from '../lib/dated-lesson-plan-ticket.ts';
import {EncryptJWT} from 'jose';
import {createHash} from 'node:crypto';

const id=(n:number)=>'a1400000-0000-4000-8000-'+String(n).padStart(12,'0');
const scope={school:id(1),year:id(2),cls:id(3),term:id(4),period:id(5),lessonOn:'2027-01-04'},token='synthetic-original-teacher';
const clock={expectedRevision:0,expectedSchoolDay:'2026-12-20',expectedTimezone:'Asia/Kolkata'},body={objective:'Compare sets',activities:['Sort shapes'],wrapUp:null};
const context={lessonOn:scope.lessonOn,startsAt:'09:00',endsAt:'09:45',timezone:clock.expectedTimezone,schoolToday:clock.expectedSchoolDay,classLabel:'Synthetic class',subjectLabel:'Geometry',closed:false,canDraft:true};
const receipt={snapshotId:id(8),revision:1},stored={...receipt,lessonOn:scope.lessonOn,plannedTimezone:clock.expectedTimezone,...body};
const base='/api/v1/schools/'+scope.school+'/academic-years/'+scope.year+'/classes/'+scope.cls+'/terms/'+scope.term+'/timetable/'+scope.period+'/lesson-plans/'+scope.lessonOn;
const path=base+'?originalAssignmentOnly=true',contextPath=base+'/context?originalAssignmentOnly=true',members='/api/v1/me/schools',assignments='/api/v1/schools/'+scope.school+'/my-classes';
const secret=new Uint8Array(32).fill(3),origin='https://eduverse.test',headers={'Cache-Control':'no-store'};
const originalHeaders={...headers,'X-Eduverse-Lesson-Write-Scope':'original-v1'};
const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const member={id:scope.school,slug:'synthetic-school',displayName:'Synthetic school',permissions:['lesson_plans.assigned']};
const group={yearId:scope.year,yearLabel:'Synthetic year',startsOn:'2027-01-01',endsOn:'2027-12-31',classId:scope.cls,label:'Synthetic class',section:'A',attendanceAvailable:false,canMarkAttendance:false};
type Options={member?:(n:number)=>Response;classes?:(n:number)=>Response;context?:(n:number)=>Response;put?:()=>Response;readback?:()=>Response;current?:()=>string};
function fixture(opts:Options={}){
 const calls:{method:string;path:string}[]=[],modules=new Map<string,Record<string,unknown>>();let membershipReads=0,assignmentReads=0,contexts=0,sent=false;
 const fetcher:typeof fetch=async(input,init)=>{
   assert.ok(input instanceof URL);assert.equal(input.origin,'http://127.0.0.1:8080');
   assert.equal(init?.cache,'no-store');assert.equal(init?.redirect,'error');assert.equal(new Headers(init?.headers).get('authorization'),'Bearer '+token);
   const p=input.pathname+input.search,method=init?.method??'GET';calls.push({method,path:p});
   if(p===members)return opts.member?.(++membershipReads)??Response.json([member]);
   if(p===assignments)return opts.classes?.(++assignmentReads)??Response.json([group]);
   if(p===contextPath){assert.equal(method,'GET');return opts.context?.(++contexts)??Response.json(context,{headers:originalHeaders});}
   assert.equal(p,path);
   if(method==='PUT'){assert.equal(sent,false);assert.deepEqual(JSON.parse(String(init?.body)),{...clock,...body});sent=true;return opts.put?.()??Response.json(receipt,{headers:originalHeaders});}
   assert.equal(method,'GET');return sent?opts.readback?.()??Response.json(stored,{headers}):new Response(null,{status:404});
 };
 function load(file:string):Record<string,unknown>{
   if(file.endsWith('/lib/auth.ts'))return {sessionToken:async()=>opts.current?.()??token,key:()=>secret,appOrigin:()=>origin};
   const cached=modules.get(file);if(cached)return cached;
   const out=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,compilerOptions:{module:ts.ModuleKind.CommonJS,
     jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
   assert.deepEqual(out.diagnostics,[]);const mod={exports:{}};modules.set(file,mod.exports);
   compileFunction(out.outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
     if(name==='server-only')return {};
     if(name==='next/headers')return {headers:async()=>new Headers({origin})};
     if(!name.startsWith('.'))return external(name);
     const local=resolve(dirname(file),name);
     for(const p of [local,local+'.ts',local+'.tsx'])if(existsSync(p)&&(p.endsWith('.ts')||p.endsWith('.tsx')))return load(p);
     throw Error('Unexpected dependency '+name);
   },mod,mod.exports,fetcher,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
   return mod.exports;
 }
 const {saveOriginalReviewedLesson}=load(resolve(web,'app/workspace/[schoolId]/my-regular-timetable/lesson-plan/actions.ts')) as typeof import('../app/workspace/[schoolId]/my-regular-timetable/lesson-plan/actions');
 return {calls,async save(ticket?:string){return saveOriginalReviewedLesson(scope.school,ticket??await sealOriginalLesson(secret,token,{kind:'review',scope,clock,prior:null}),body,true);}};
}
test('original-only selection is mode/audience and session bound; legacy broad review cannot open',async()=>{
 const pick={kind:'review' as const,scope,clock,prior:null};
 const ticket=await sealOriginalLesson(secret,token,pick);
 assert.deepEqual(await openOriginalLesson(secret,token,scope.school,ticket),pick);
 assert.equal(await openOriginalLesson(secret,'other',scope.school,ticket),null);
 assert.equal(await openOriginalLesson(secret,token,id(9),ticket),null);
 const broad=await sealLessonSelection(secret,token,{kind:'review',scope,clock});
 assert.equal(await openOriginalLesson(secret,token,scope.school,broad),null);
 const now=Math.floor(Date.now()/1000),fingerprint=createHash('sha256').update(token).digest('hex');
 const malformed=await new EncryptJWT({mode:'original-assignment-only',fingerprint,selection:pick}).setProtectedHeader({alg:'dir',enc:'A256GCM'})
  .setIssuer('eduverse-web').setAudience(['eduverse-original-assigned-lesson-v1']).setIssuedAt(now).setExpirationTime(now+540).encrypt(secret);
 assert.equal(await openOriginalLesson(secret,token,scope.school,malformed),null);
});
test('one original-only PUT confirmed only by fresh exact snapshot, revision and canonical text readback',async()=>{
 const f=fixture();assert.equal((await f.save()).kind,'saved');
 assert.equal(f.calls.filter(c=>c.method==='PUT').length,1);
 assert.ok(f.calls.filter(c=>c.path.startsWith(base)).every(c=>c.path===path||c.path===contextPath));
 assert.equal(f.calls.filter(c=>c.path===path&&c.method==='GET').length,2);
 for(const readback of [
  ()=>Response.json({...stored,snapshotId:id(9)},{headers}),
  ()=>Response.json({...stored,objective:' Compare sets'},{headers}),
  ()=>Response.json({...stored,revision:2},{headers}),
  ()=>Response.json(stored),
  ()=>Response.json(stored,{status:206,headers}),
  ()=>new Response(JSON.stringify(stored).replace('"revision":1','"revision":1e0'),{headers:{...headers,'Content-Type':'application/json'}}),
  ()=>new Response(null,{status:404}),
 ]){
  const f=fixture({readback});assert.equal((await f.save()).kind,'uncertain');assert.equal(f.calls.filter(c=>c.method==='PUT').length,1);
 }
});
test('no original-only write with broad fallback, revoked assignment, stale review or poisoned context',async()=>{
 const broad=fixture({member:()=>Response.json([{...member,permissions:['academics.read','lesson_plans.draft']}])});
 assert.equal((await broad.save()).kind,'reload');assert.equal(broad.calls.filter(c=>c.method==='PUT').length,0);
 const revoked=fixture({classes:n=>Response.json(n===1?[group]:[])});
 assert.equal((await revoked.save()).kind,'reload');assert.equal(revoked.calls.filter(c=>c.method==='PUT').length,0);
 const changed=fixture({context:n=>Response.json(n===1?context:{...context,schoolToday:'2026-12-21'},{headers:originalHeaders})});
 assert.equal((await changed.save()).kind,'reload');assert.equal(changed.calls.filter(c=>c.method==='PUT').length,0);
 const poisoned=fixture({context:()=>Response.json(context)});
 assert.equal((await poisoned.save()).kind,'reload');assert.equal(poisoned.calls.filter(c=>c.method==='PUT').length,0);
 const legacy=fixture(),ticket=await sealLessonSelection(secret,token,{kind:'review',scope,clock});
 assert.equal((await legacy.save(ticket)).kind,'reload');assert.deepEqual(legacy.calls,[]);
});
test('session or grant loss after dispatch is uncertain and does not retry',async()=>{
 let current=token;
 const swapped=fixture({current:()=>current,put:()=>{current='different';return Response.json(receipt,{headers:originalHeaders});}});
 assert.equal((await swapped.save()).kind,'uncertain');assert.equal(swapped.calls.at(-1)?.method,'PUT');
 const lost=fixture({member:n=>Response.json(n<=2?[member]:[])});
 assert.equal((await lost.save()).kind,'uncertain');assert.equal(lost.calls.filter(c=>c.method==='PUT').length,1);
});

test('old native or malformed original-only context capability marker prevents any write',async()=>{
 const duplicate=new Headers(originalHeaders);duplicate.append('X-Eduverse-Lesson-Write-Scope','original-v1');
 for(const wire of [headers,{...headers,'X-Eduverse-Lesson-Write-Scope':'broad'},duplicate]){
   for(const late of [false,true]){
    const f=fixture({context:n=>Response.json(context,{headers:late&&n===1?originalHeaders:wire})});
    assert.equal((await f.save()).kind,'reload');assert.equal(f.calls.filter(c=>c.method==='PUT').length,0);
   }
 }
});
test('missing, wrong or duplicated native write marker cannot confirm a one-send receipt',async()=>{
 const duplicate=new Headers(originalHeaders);duplicate.append('X-Eduverse-Lesson-Write-Scope','original-v1');
 for(const wire of [headers,{...headers,'X-Eduverse-Lesson-Write-Scope':'broad'},duplicate]){
   const f=fixture({put:()=>Response.json(receipt,{headers:wire})});
   assert.equal((await f.save()).kind,'uncertain');assert.equal(f.calls.filter(c=>c.method==='PUT').length,1);
 }
});
