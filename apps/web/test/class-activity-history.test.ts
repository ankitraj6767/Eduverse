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
import {recordedActivityHistory,historyWindow,historyApiPath} from '../lib/class-activity-history-contracts.ts';

const id=(n:number)=>'a1400000-0000-4000-8000-'+String(n).padStart(12,'0');
const scope={schoolId:id(1),yearId:id(2),classId:id(3)},window={from:'2001-01-02',to:'2001-01-04'};
const answer={...scope,...window,timezone:'Asia/Kolkata',days:[{day:window.from,categories:['ART','MUSIC']},{day:window.to,categories:['STORY_TIME']}]};
const path=historyApiPath(scope,window),members='/api/v1/me/schools',assignments='/api/v1/schools/'+scope.schoolId+'/my-classes';
const headers={'Cache-Control':'no-store'},token='synthetic-activity-reader',web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
type Options={grants?:string[];member?:(n:number)=>Response;classes?:()=>Response;reply?:()=>Response;current?:()=>string};
function fixture(opts:Options={},requestedWindow=window){
 const expectedPath=historyApiPath(scope,requestedWindow);
 const calls:string[]=[],modules=new Map<string,Record<string,unknown>>();let membershipCalls=0;
 const fetcher:typeof fetch=async(input,init)=>{
   assert.ok(input instanceof URL);assert.equal(input.origin,'http://127.0.0.1:8080');assert.equal(init?.method,'GET');assert.equal(init?.body,undefined);
   assert.equal(init?.cache,'no-store');assert.equal(init?.redirect,'error');assert.equal(new Headers(init?.headers).get('authorization'),'Bearer '+token);
   const p=input.pathname+input.search;calls.push(p);
   if(p===members)return opts.member?.(++membershipCalls)??Response.json([{id:scope.schoolId,slug:'synthetic-school',displayName:'Synthetic school',permissions:opts.grants??['class_activities.read']}]);
   if(p===assignments)return opts.classes?.()??Response.json([{yearId:scope.yearId,yearLabel:'Historical year',startsOn:'2001-01-01',endsOn:'2001-12-31',
     classId:scope.classId,label:'Synthetic class',section:'A',attendanceAvailable:true,canMarkAttendance:false}]);
   assert.equal(p,expectedPath);return opts.reply?.()??Response.json(answer,{headers});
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
 async function render(query:Record<string,string|string[]|undefined>=requestedWindow){
   const page=load(resolve(web,'app/workspace/[schoolId]/my-classes/activity-history/[yearId]/[classId]/page.tsx')).default as (p:{params:Promise<typeof scope>;searchParams:Promise<Record<string,string|string[]|undefined>>})=>Promise<ReactNode>;
   return renderToStaticMarkup(await page({params:Promise.resolve(scope),searchParams:Promise.resolve(query)}));
 }
 return {render,calls};
}
test('history validates closed exact group-only scope, dates and sorted known categories',()=>{
 assert.equal(historyWindow.safeParse({from:'2001-01-01',to:'2001-01-31'}).success,true);
 for(const bad of [{from:'2001-01-01',to:'2001-02-01'},{from:'1899-12-31',to:'1900-01-01'},{from:'2001-02-29',to:'2001-03-01'},{...window,studentId:id(4)}])assert.equal(historyWindow.safeParse(bad).success,false);
 assert.equal(recordedActivityHistory.safeParse(answer).success,true);
 for(const days of [[...answer.days].reverse(),[answer.days[0],answer.days[0]],[{...answer.days[0],categories:[]}],[{...answer.days[0],categories:['MUSIC','ART']}],[{...answer.days[0],categories:['ART','ART']}],[{...answer.days[0],studentId:id(4)}]])assert.equal(recordedActivityHistory.safeParse({...answer,days}).success,false);
});
test('only assigned current activity reader sees exact group history; empty days remain omitted',async()=>{
 const f=fixture(),html=await f.render();
 assert.match(html,/id="checking-current-report-access"/);assert.match(html,/Assigned class activity log<\/a>/);assert.match(html,/Recorded group activity categories/);assert.match(html,/<li>Art<\/li>/);assert.match(html,/<li>Story time<\/li>/);
 assert.doesNotMatch(html,/<time[^>]*>2001-01-03/);assert.match(html,/not individual participation, attendance, enrollment, or assessment/i);
 assert.deepEqual(f.calls,[members,assignments,path,members,assignments]);
 const none=fixture({reply:()=>Response.json({...answer,days:[]},{headers})});assert.match(await none.render(),/No group activity categories were returned/);
 const blank=fixture();assert.doesNotMatch(await blank.render({}),/<li>Art<\/li>/);assert.deepEqual(blank.calls,[members,assignments]);
 const malformed=fixture();assert.match(await malformed.render({...window,from:[window.from,window.from]}),/No history was requested/);assert.deepEqual(malformed.calls,[members,assignments]);
 for(const grants of [[],['attendance.read'],['class_activities.record'],['academics.manage']]){
  const denied=fixture({grants});await assert.rejects(()=>denied.render(),/not found/);assert.deepEqual(denied.calls,[members]);
 }
 const unassigned=fixture({classes:()=>Response.json([])});await assert.rejects(()=>unassigned.render(),/not found/);assert.deepEqual(unassigned.calls,[members,assignments]);
});
test('scope, bounded wire, module denial and late session changes never show private history',async()=>{
 for(const reply of [
   ()=>Response.json({...answer,schoolId:id(9)},{headers}),
   ()=>Response.json({...answer,timezone:'Asia/Kolkata\n'},{headers}),
   ()=>Response.json({...answer,timezone:'Mars/Phobos'},{headers}),
   ()=>Response.json({...answer,students:[]},{headers}),
   ()=>Response.json(answer),
   ()=>Response.json(answer,{status:206,headers}),
   ()=>new Response(JSON.stringify(answer).replace('"timezone":','"timezone":"Asia/Kolkata","timezone":'),{headers:{...headers,'Content-Type':'application/json'}}),
   ()=>new Response(JSON.stringify(answer),{headers:{...headers,'Content-Type':'application/json','Content-Length':'1'}}),
   ()=>new Response(JSON.stringify(answer)+' '.repeat(16*1024),{headers:{...headers,'Content-Type':'application/json'}}),
 ]){
   const f=fixture({reply});const html=await f.render();assert.doesNotMatch(html,/<li>Art<\/li>/);assert.match(html,/No activity categories are shown/);
 }
 for(const status of [403,404])await assert.rejects(()=>fixture({reply:()=>new Response(null,{status})}).render(),/not found/);
 let current=token;const swapped=fixture({current:()=>current,reply:()=>{current='other';return Response.json(answer,{headers});}});
 await assert.rejects(()=>swapped.render(),/not found/);assert.deepEqual(swapped.calls,[members,assignments,path]);
});
test('late membership or assignment revocation and duplicate authority never show history',async()=>{
 const member={id:scope.schoolId,slug:'synthetic-school',displayName:'Synthetic school',permissions:['class_activities.read']};
 const late=fixture({member:n=>Response.json(n===1?[member]:[])});await assert.rejects(()=>late.render(),/not found/);
 assert.deepEqual(late.calls,[members,assignments,path,members]);
 const group={yearId:scope.yearId,yearLabel:'Historical year',startsOn:'2001-01-01',endsOn:'2001-12-31',
   classId:scope.classId,label:'Synthetic class',section:'A',attendanceAvailable:false,canMarkAttendance:false};
 let reads=0;const revoked=fixture({classes:()=>Response.json(++reads===1?[group]:[])});
 await assert.rejects(()=>revoked.render(),/not found/);assert.deepEqual(revoked.calls,[members,assignments,path,members,assignments]);
 const dup=fixture({member:()=>Response.json([member,member])});await assert.rejects(()=>dup.render(),/not found/);assert.deepEqual(dup.calls,[members]);
 const twice=fixture({classes:()=>Response.json([group,group])});await assert.rejects(()=>twice.render(),/not found/);assert.deepEqual(twice.calls,[members,assignments]);
});

test('a malformed successful future history in a valid school zone stays hidden',async()=>{
 const future={from:'9999-01-01',to:'9999-01-02'};
 const group={yearId:scope.yearId,yearLabel:'Future year',startsOn:'9999-01-01',endsOn:'9999-12-31',classId:scope.classId,label:'Synthetic class',section:'A',attendanceAvailable:false,canMarkAttendance:false};
 const f=fixture({classes:()=>Response.json([group]),reply:()=>Response.json({...answer,...future,days:[{day:future.from,categories:['ART']}]},{headers})},future);
 const html=await f.render();assert.match(html,/No activity categories are shown/);assert.doesNotMatch(html,/<li>Art<\/li>/);assert.ok(f.calls.includes(historyApiPath(scope,future)));
});
