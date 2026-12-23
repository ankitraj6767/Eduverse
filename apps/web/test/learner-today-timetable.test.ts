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


const id=(n:number)=>'a1400000-0000-4000-8000-'+String(n).padStart(12,'0');
const schoolId=id(1),on='2027-01-04',period={id:id(5),subjectCode:'MATH',subjectLabel:'Synthetic mathematics',startsAt:'09:00',endsAt:'09:45'};
const answer={schoolId,on,yearId:id(2),classId:id(3),termId:id(4),regularPeriods:[period]};
const path='/api/v1/schools/'+schoolId+'/my-timetable/day/today',members='/api/v1/me/schools',own='/api/v1/schools/'+schoolId+'/my-student';
const headers={'Cache-Control':'no-store'},token='synthetic-own-learner',web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const member={id:schoolId,slug:'synthetic-school',displayName:'Synthetic school',permissions:[]};
type Options={member?:(n:number)=>Response;own?:(n:number)=>Response;reply?:()=>Response;current?:()=>string};
function fixture(opts:Options={}){
 const calls:string[]=[],modules=new Map<string,Record<string,unknown>>();let membershipCalls=0,ownCalls=0;
 const fetcher:typeof fetch=async(input,init)=>{
   assert.ok(input instanceof URL);assert.equal(input.origin,'http://127.0.0.1:8080');assert.equal(init?.method,'GET');assert.equal(init?.body,undefined);
   assert.equal(init?.cache,'no-store');assert.equal(init?.redirect,'error');assert.equal(new Headers(init?.headers).get('authorization'),'Bearer '+token);
   const p=input.pathname+input.search;calls.push(p);assert.equal(input.search,'');
   if(p===members)return opts.member?.(++membershipCalls)??Response.json([member]);
   if(p===own)return opts.own?.(++ownCalls)??Response.json({displayName:'Synthetic learner'},{headers});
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
 async function render(query:Record<string,string|string[]|undefined>={}){
   const page=load(resolve(web,'app/workspace/[schoolId]/student/timetable/today/page.tsx')).default as (p:{params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>})=>Promise<ReactNode>;
   return renderToStaticMarkup(await page({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(query)}));
 }
 return {render,calls};
}
test('deliberate server Today uses no query or device date and shows returned date only after current own proof',async()=>{
 const f=fixture(),html=await f.render();assert.match(html,/Synthetic mathematics/);assert.match(html,/Server-selected school-local date: <time[^>]*>2027-01-04/);
 assert.match(html,/not publication, a complete daily schedule/);assert.match(html,/id="checking-current-report-access"/);
 assert.deepEqual(f.calls,[members,own,path,members,own]);
 const empty=fixture({reply:()=>Response.json({...answer,regularPeriods:[]},{headers})});assert.match(await empty.render(),/does not establish a complete timetable or absence/);
 const invalid=fixture();await assert.rejects(()=>invalid.render({on}),/not found/);assert.deepEqual(invalid.calls,[]);
 const old=fixture({reply:()=>new Response(null,{status:404})});assert.match(await old.render(),/No periods are shown/);
 assert.deepEqual(old.calls,[members,own,path,members,own]);
});
test('guardian/staff grants without an active own learner cannot fetch Today',async()=>{
 const denied=fixture({member:()=>Response.json([{...member,permissions:['students.read','academics.read']}]),own:()=>new Response(null,{status:404})});
 await assert.rejects(()=>denied.render(),/not found/);assert.deepEqual(denied.calls,[members,own]);
 const duplicate=fixture({member:()=>Response.json([member,member])});await assert.rejects(()=>duplicate.render(),/not found/);assert.deepEqual(duplicate.calls,[members]);
 const privateProof=fixture({own:()=>Response.json({displayName:'Synthetic learner',studentId:id(9)},{headers})});
 await assert.rejects(()=>privateProof.render(),/not found/);assert.deepEqual(privateProof.calls,[members,own]);
});
test('malformed, private-extra, wrong scope or false date response never displays periods or guessed date',async()=>{
 for(const reply of [
  ()=>Response.json({...answer,schoolId:id(9)},{headers}),
  ()=>Response.json({...answer,on:'2027-02-29'},{headers}),
  ()=>Response.json({...answer,regularPeriods:[{...period,room:'private'}]},{headers}),
  ()=>Response.json({...answer,regularPeriods:[period,period]},{headers}),
  ()=>Response.json(answer),
  ()=>Response.json(answer,{status:206,headers}),
  ()=>new Response(JSON.stringify(answer).replace('"on":','"on":"2027-01-02","on":'),{headers:{...headers,'Content-Type':'application/json'}}),
  ()=>new Response(JSON.stringify(answer),{headers:{...headers,'Content-Type':'application/json','Content-Length':'1'}}),
 ]){
   const f=fixture({reply});const html=await f.render();assert.doesNotMatch(html,/Synthetic mathematics|Server-selected school-local date:/);assert.match(html,/No periods are shown/);
 }
});
test('late own link or membership loss, changed display proof and bearer rotation withhold Today',async()=>{
 const lost=fixture({own:n=>n===1?Response.json({displayName:'Synthetic learner'},{headers}):new Response(null,{status:404})});
 await assert.rejects(()=>lost.render(),/not found/);assert.deepEqual(lost.calls,[members,own,path,members,own]);
 const removed=fixture({member:n=>Response.json(n===1?[member]:[])});await assert.rejects(()=>removed.render(),/not found/);
 assert.deepEqual(removed.calls,[members,own,path,members]);
 const changed=fixture({own:n=>Response.json({displayName:n===1?'Synthetic learner':'Different current profile'},{headers})});
 assert.doesNotMatch(await changed.render(),/Synthetic mathematics/);
 let current=token;const swap=fixture({current:()=>current,reply:()=>{current='other';return Response.json(answer,{headers});}});
 await assert.rejects(()=>swap.render(),/not found/);assert.deepEqual(swap.calls,[members,own,path]);
});
