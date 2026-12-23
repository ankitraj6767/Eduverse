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
import {recordedSummary,summaryWindow,summaryTotals,summaryApiPath} from '../lib/recorded-attendance-summary-contracts.ts';

const id=(n:number)=>'a1400000-0000-4000-8000-'+String(n).padStart(12,'0');
const scope={schoolId:id(1),yearId:id(2),classId:id(3)},window={from:'2001-01-02',to:'2001-01-04'};
const answer={...scope,...window,days:[{day:window.from,recordedCount:4,presentCount:1,absentCount:1,lateCount:1,excusedCount:1},
 {day:window.to,recordedCount:1,presentCount:0,absentCount:1,lateCount:0,excusedCount:0}]};
const path=summaryApiPath(scope,window),members='/api/v1/me/schools',assignments='/api/v1/schools/'+scope.schoolId+'/my-classes';
const headers={'Cache-Control':'no-store'},token='synthetic-attendance-reader',web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
type Options={grants?:string[];member?:(n:number)=>Response;classes?:()=>Response;reply?:()=>Response;current?:()=>string};
function fixture(opts:Options={}){
 const calls:string[]=[],modules=new Map<string,Record<string,unknown>>();let membershipCalls=0;
 const fetcher:typeof fetch=async(input,init)=>{
   assert.ok(input instanceof URL);assert.equal(input.origin,'http://127.0.0.1:8080');assert.equal(init?.method,'GET');assert.equal(init?.body,undefined);
   assert.equal(init?.cache,'no-store');assert.equal(init?.redirect,'error');assert.equal(new Headers(init?.headers).get('authorization'),'Bearer '+token);
   const p=input.pathname+input.search;calls.push(p);
   if(p===members)return opts.member?.(++membershipCalls)??Response.json([{id:scope.schoolId,slug:'synthetic-school',displayName:'Synthetic school',permissions:opts.grants??['attendance.read']}]);
   if(p===assignments)return opts.classes?.()??Response.json([{yearId:scope.yearId,yearLabel:'Historical year',startsOn:'2001-01-01',endsOn:'2001-12-31',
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
   const page=load(resolve(web,'app/workspace/[schoolId]/attendance-summary/[yearId]/[classId]/page.tsx')).default as (p:{params:Promise<typeof scope>;searchParams:Promise<Record<string,string|string[]|undefined>>})=>Promise<ReactNode>;
   return renderToStaticMarkup(await page({params:Promise.resolve(scope),searchParams:Promise.resolve(query)}));
 }
 return {render,calls};
}
test('recorded counts validate exact ordered dates, bounded ranges and safe arithmetic without denominator',()=>{
 assert.equal(summaryWindow.safeParse({from:'2001-01-01',to:'2001-01-31'}).success,true);
 for(const bad of [{from:'2001-01-01',to:'2001-02-01'},{from:'2001-01-01',to:'2000-12-31'},{from:'2001-02-29',to:'2001-03-01'},{...window,studentId:id(4)}])assert.equal(summaryWindow.safeParse(bad).success,false);
 const huge=Number.MAX_SAFE_INTEGER,r=recordedSummary.parse({...answer,days:answer.days.map(d=>({...d,recordedCount:huge,presentCount:huge,absentCount:0,lateCount:0,excusedCount:0}))});
 assert.equal(summaryTotals(r).recordedCount,BigInt(huge)*2n);
 for(const days of [[...answer.days].reverse(),[answer.days[0],answer.days[0]],[{...answer.days[0],recordedCount:5}],[{...answer.days[0],studentId:id(4)}]])assert.equal(recordedSummary.safeParse({...answer,days}).success,false);
});
test('existing attendance.read alone or assigned attendance access shows counts, no roster or inferred empty date',async()=>{
 const f=fixture(),html=await f.render();assert.match(html,/Total recorded marks/);assert.match(html,/<td>5<\/td>/);assert.doesNotMatch(html,/<time[^>]*>2001-01-03/);assert.match(html,/no missing mark, absence, eligibility or enrollment count is inferred/i);assert.deepEqual(f.calls,[members,path,members]);
 const assigned=fixture({grants:[]});assert.match(await assigned.render(),/Synthetic class/);assert.deepEqual(assigned.calls,[members,assignments,path,members,assignments]);
 const none=fixture({reply:()=>Response.json({...answer,days:[]},{headers})});assert.match(await none.render(),/No recorded marks were returned/);
 const blank=fixture();assert.doesNotMatch(await blank.render({}),/Total recorded marks/);assert.deepEqual(blank.calls,[members]);
 const malformed=fixture();assert.match(await malformed.render({...window,from:[window.from,window.from]}),/No summary was requested/);assert.deepEqual(malformed.calls,[members]);
});
test('denied, partial, private extra fields, numeric aliases, and stale session yield no counts',async()=>{
 const unassigned=fixture({grants:['attendance.manage'],classes:()=>Response.json([])});await assert.rejects(()=>unassigned.render(),/not found/);assert.ok(!unassigned.calls.includes(path));
 for(const reply of [
   ()=>Response.json({...answer,schoolId:id(9)},{headers}),
   ()=>Response.json({...answer,roster:[]},{headers}),
   ()=>Response.json(answer),
   ()=>Response.json(answer,{status:206,headers}),
   ()=>new Response(JSON.stringify(answer).replace('"recordedCount":4','"recordedCount":4.0'),{headers:{...headers,'Content-Type':'application/json'}}),
   ()=>new Response(JSON.stringify(answer).replace('"recordedCount":4','"recordedCount":4,"recordedCount":5'),{headers:{...headers,'Content-Type':'application/json'}}),
   ()=>new Response(JSON.stringify(answer),{headers:{...headers,'Content-Type':'application/json','Content-Length':'1'}}),
 ]){
   const f=fixture({reply});const html=await f.render();assert.doesNotMatch(html,/Total recorded marks/);assert.match(html,/No counts are shown/);
 }
 for(const status of [403,404])await assert.rejects(()=>fixture({reply:()=>new Response(null,{status})}).render(),/not found/);
 let current=token;const swapped=fixture({current:()=>current,reply:()=>{current='other';return Response.json(answer,{headers});}});
 await assert.rejects(()=>swapped.render(),/not found/);assert.deepEqual(swapped.calls,[members,path]);
});

test('valid stored summary is withheld after late membership or exact assignment loss',async()=>{
 const member={id:scope.schoolId,slug:'synthetic-school',displayName:'Synthetic school',permissions:['attendance.read']};
 const late=fixture({member:n=>Response.json(n===1?[member]:[])});
 await assert.rejects(()=>late.render(),/not found/);assert.deepEqual(late.calls,[members,path,members]);
 let reads=0;
 const group={yearId:scope.yearId,yearLabel:'Historical year',startsOn:'2001-01-01',endsOn:'2001-12-31',
   classId:scope.classId,label:'Synthetic class',section:'A',attendanceAvailable:true,canMarkAttendance:false};
 for(const later of [[],[{...group,attendanceAvailable:false}],[{...group,classId:id(99)}]]){
   reads=0;
   const f=fixture({grants:[],classes:()=>Response.json(++reads===1?[group]:later)});
   await assert.rejects(()=>f.render(),/not found/);assert.deepEqual(f.calls,[members,assignments,path,members,assignments]);
 }
});
test('duplicate complete memberships or duplicate exact assignment rows cannot authorize a summary',async()=>{
 const member={id:scope.schoolId,slug:'synthetic-school',displayName:'Synthetic school',permissions:['attendance.read']};
 const dup=fixture({member:()=>Response.json([member,member])});await assert.rejects(()=>dup.render(),/not found/);assert.deepEqual(dup.calls,[members]);
 const group={yearId:scope.yearId,yearLabel:'Historical year',startsOn:'2001-01-01',endsOn:'2001-12-31',
   classId:scope.classId,label:'Synthetic class',section:'A',attendanceAvailable:true,canMarkAttendance:false};
 const twice=fixture({grants:[],classes:()=>Response.json([group,group])});await assert.rejects(()=>twice.render(),/not found/);assert.deepEqual(twice.calls,[members,assignments]);
});
