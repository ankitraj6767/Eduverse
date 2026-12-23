import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync,existsSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {teacherDayResult,teacherDayQuery,teacherDayApiPath} from '../lib/own-teacher-day-contracts.ts';

const id=(n:number)=>'a1400000-0000-4000-8000-'+String(n).padStart(12,'0');
const scope={schoolId:id(1),yearId:id(2),classId:id(3),termId:id(4)},window={on:'2027-01-04'};
const period={id:id(5),subjectCode:'MATH',subjectLabel:'Synthetic mathematics',weekday:1,startsAt:'09:00',endsAt:'09:45'};
const answer={...scope,...window,termStartsOn:'2027-01-01',termEndsOn:'2027-06-30',regularPeriods:[period]};
const path=teacherDayApiPath(scope,window.on),members='/api/v1/me/schools',assignments='/api/v1/schools/'+scope.schoolId+'/my-classes';
const headers={'Cache-Control':'no-store'},token='synthetic-assigned-teacher',web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
type Options={grants?:string[];member?:(n:number)=>Response;classes?:()=>Response;reply?:()=>Response;current?:()=>string};
function fixture(opts:Options={}){
 const calls:string[]=[],modules=new Map<string,Record<string,unknown>>();let membershipCalls=0;
 const fetcher:typeof fetch=async(input,init)=>{
   assert.ok(input instanceof URL);assert.equal(input.origin,'http://127.0.0.1:8080');assert.equal(init?.method,'GET');assert.equal(init?.body,undefined);
   assert.equal(init?.cache,'no-store');assert.equal(init?.redirect,'error');assert.equal(new Headers(init?.headers).get('authorization'),'Bearer '+token);
   const p=input.pathname+input.search;calls.push(p);
   if(p===members)return opts.member?.(++membershipCalls)??Response.json([{id:scope.schoolId,slug:'synthetic-school',displayName:'Synthetic school',permissions:opts.grants??[]}]);
   if(p===assignments)return opts.classes?.()??Response.json([{yearId:scope.yearId,yearLabel:'Historical year',startsOn:'2027-01-01',endsOn:'2027-12-31',
     classId:scope.classId,label:'Synthetic class',section:'A',attendanceAvailable:true,canMarkAttendance:false}]);
   assert.equal(p,path);return opts.reply?.()??Response.json(answer,{headers});
 };
 function load(file:string):Record<string,unknown>{
   if(file.endsWith('/lib/auth.ts'))return {sessionToken:async()=>opts.current?.()??token};
   const cached=modules.get(file);if(cached)return cached;
   const out=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,compilerOptions:{module:ts.ModuleKind.CommonJS,
     jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
   assert.deepEqual(out.diagnostics,[]);const mod={exports:{}};modules.set(file,mod.exports);
   compileFunction(out.outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
     if(name==='server-only')return {};
     if(name==='next/navigation')return {notFound:()=>{throw Error('not found');},redirect:()=>{throw Error('redirect');}};
     if(name==='next/link')return ({children,...attrs}:{children?:ReactNode;href:string})=>createElement('a',attrs,children);
     if(!name.startsWith('.'))return external(name);
     const local=resolve(dirname(file),name);
     for(const p of [local,local+'.ts',local+'.tsx'])if(existsSync(p)&&(p.endsWith('.ts')||p.endsWith('.tsx')))return load(p);
     throw Error('Unexpected dependency '+name);
   },mod,mod.exports,fetcher,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
   return mod.exports;
 }
 async function render(query:Record<string,string|string[]|undefined>=window){
   const page=load(resolve(web,'app/workspace/[schoolId]/my-regular-timetable/day/[yearId]/[classId]/[termId]/page.tsx')).default as (p:{params:Promise<typeof scope>;searchParams:Promise<Record<string,string|string[]|undefined>>})=>Promise<ReactNode>;
   return renderToStaticMarkup(await page({params:Promise.resolve(scope),searchParams:Promise.resolve(query)}));
 }
 return {render,calls};
}
test('exact teacher date result validates real dates, weekday, order, scoped term and closed fields',()=>{
 assert.equal(teacherDayQuery.safeParse(window).success,true);
 for(const bad of [{on:'2027-02-29'},{on:'1899-12-31'},{...window,teacherId:id(8)},{on:[window.on,window.on]}])assert.equal(teacherDayQuery.safeParse(bad).success,false);
 assert.equal(teacherDayResult.safeParse(answer).success,true);
 for(const bad of [{...answer,regularPeriods:[{...period,weekday:2}]},{...answer,regularPeriods:[{...period,room:'private'}]},
   {...answer,regularPeriods:[period,period]},{...answer,regularPeriods:[{...period,endsAt:'08:00'}]},
   {...answer,regularPeriods:[{...period,id:'00000000-0000-0000-0000-000000000000'}]},
   {...answer,regularPeriods:[{...period,startsAt:'10:00',endsAt:'11:00'},period]},
   {...answer,termStartsOn:'2027-01-05'}])assert.equal(teacherDayResult.safeParse(bad).success,false);
});
test('same current assigned teacher sees only selected date and base pattern, no completeness claim',async()=>{
 const f=fixture(),html=await f.render();assert.match(html,/Synthetic mathematics/);assert.match(html,/id="checking-current-report-access"/);
 assert.match(html,/not a complete school-wide schedule/);assert.deepEqual(f.calls,[members,assignments,path,members,assignments]);
 const empty=fixture({reply:()=>Response.json({...answer,regularPeriods:[]},{headers})});
 assert.match(await empty.render(),/does not establish that you have no other scheduled duties/);
 const none=fixture();assert.doesNotMatch(await none.render({}),/Synthetic mathematics/);assert.deepEqual(none.calls,[members,assignments]);
 const invalid=fixture();assert.match(await invalid.render({on:[window.on,window.on]}),/No timetable was requested/);assert.deepEqual(invalid.calls,[members,assignments]);
 const denied=fixture({grants:['academics.manage','academics.read'],classes:()=>Response.json([])});
 await assert.rejects(()=>denied.render(),/not found/);assert.deepEqual(denied.calls,[members,assignments]);
});
test('wrong scope, term/date, malformed private wire or session change withhold all periods',async()=>{
 for(const reply of [
   ()=>Response.json({...answer,schoolId:id(9)},{headers}),
   ()=>Response.json({...answer,termId:id(9)},{headers}),
   ()=>Response.json({...answer,on:'2027-01-11'},{headers}),
   ()=>Response.json({...answer,termEndsOn:'2028-01-01'},{headers}),
   ()=>Response.json({...answer,teacherSubject:'private'},{headers}),
   ()=>Response.json(answer),
   ()=>Response.json(answer,{status:206,headers}),
   ()=>new Response(JSON.stringify(answer).replace('"weekday":1','"weekday":1.0'),{headers:{...headers,'Content-Type':'application/json'}}),
   ()=>new Response(JSON.stringify(answer).replace('"weekday":1','"weekday":2,"weekday":1'),{headers:{...headers,'Content-Type':'application/json'}}),
   ()=>new Response(JSON.stringify(answer),{headers:{...headers,'Content-Type':'application/json','Content-Length':'1'}}),
 ]){
   const f=fixture({reply});const html=await f.render();assert.doesNotMatch(html,/Synthetic mathematics/);assert.match(html,/No periods are shown/);
 }
 for(const status of [403,404])await assert.rejects(()=>fixture({reply:()=>new Response(null,{status})}).render(),/not found/);
 let current=token;const swapped=fixture({current:()=>current,reply:()=>{current='other';return Response.json(answer,{headers});}});
 await assert.rejects(()=>swapped.render(),/not found/);assert.deepEqual(swapped.calls,[members,assignments,path]);
});
test('late membership/assignment loss and duplicate authority withhold current response',async()=>{
 const member={id:scope.schoolId,slug:'synthetic-school',displayName:'Synthetic school',permissions:[]};
 const late=fixture({member:n=>Response.json(n===1?[member]:[])});await assert.rejects(()=>late.render(),/not found/);assert.deepEqual(late.calls,[members,assignments,path,members]);
 const group={yearId:scope.yearId,yearLabel:'Historical year',startsOn:'2027-01-01',endsOn:'2027-12-31',
 classId:scope.classId,label:'Synthetic class',section:'A',attendanceAvailable:false,canMarkAttendance:false};
 let reads=0;const revoked=fixture({classes:()=>Response.json(++reads===1?[group]:[])});
 await assert.rejects(()=>revoked.render(),/not found/);assert.deepEqual(revoked.calls,[members,assignments,path,members,assignments]);
 const dup=fixture({member:()=>Response.json([member,member])});await assert.rejects(()=>dup.render(),/not found/);assert.deepEqual(dup.calls,[members]);
 const twice=fixture({classes:()=>Response.json([group,group])});await assert.rejects(()=>twice.render(),/not found/);assert.deepEqual(twice.calls,[members,assignments]);
});
