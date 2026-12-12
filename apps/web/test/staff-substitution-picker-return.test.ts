import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

type Query=Record<string,string|string[]|undefined>;
const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'8e6e483a-c7fb-49e0-880a-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-school',displayName:'Synthetic school'};
const today='2026-11-28';
const selection={year:id(10),cls:id(11),term:id(12),period:id(13),date:'2026-11-30'};
const earlier={...selection,date:'2026-11-13'};
const member='/api/v1/me/schools',base='/api/v1/schools/'+school.id;
const caps=base+'/timetable-substitutions/capabilities';
const datedApi=(date:string)=>base+'/academic-years/'+selection.year+'/classes/'+selection.cls+
  '/terms/'+selection.term+'/timetable/'+selection.period+'/substitutions/'+date;
const pickPath='/workspace/'+school.id+'/staff-timetable-substitutions',exactPath=pickPath+'/occurrence';
const directory='app/workspace/[schoolId]/staff-timetable-substitutions';
const origin='http://127.0.0.1:8080',token='synthetic-scheduling-session';
const denied=new Error('Synthetic not found');
const recordId=id(66);
const privateJson={'Cache-Control':'no-store'};

function coverRecord(state:'DRAFT'|'ASSIGNED'|'CANCELLED'='DRAFT'){
  return {id:recordId,candidateId:id(67),candidateLabel:'Synthetic teacher',coverOn:selection.date,
    timezone:'Asia/Kolkata',state,revision:state==='DRAFT'?0:1};
}

function fixture({role='read',date=selection.date,replyDate=date,savedTimezone,recordReply,contextReply}:{
  role?:'read'|'draft'|'publish'|'none'|'cancel';date?:string;replyDate?:string;savedTimezone?:string;
  recordReply?:()=>Response;contextReply?:()=>Response;
}={}){
  const calls:{path:string;query:Record<string,string>}[]=[];
  const cache=new Map<string,Record<string,unknown>>();
  const day=datedApi(date);
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname;
    calls.push({path,query:Object.fromEntries(url.searchParams)});
    if(path===member)return Response.json([{...school,permissions:role==='none'?[]:role==='cancel'?
      ['timetable_substitutions.read','timetable_substitutions.draft']:['timetable_substitutions.'+role]}]);
    if(path===caps)return Response.json({canRead:role==='read'||role==='cancel',canDraft:role==='draft'||role==='cancel',canPublish:role==='publish',canCover:false,
      schoolToday:today,timezone:'Asia/Kolkata'});
    if(path===day+'/context')return contextReply?.()??Response.json({coverOn:replyDate,startsAt:'10:00',endsAt:'11:00',timezone:'Asia/Kolkata',
      classLabel:'Synthetic class',subjectLabel:'Synthetic subject',canDraftHere:role==='draft'}, {headers:privateJson});
    if(path===day+'/'+recordId && (savedTimezone||recordReply))return recordReply?.()??Response.json({...coverRecord(),
      coverOn:replyDate,timezone:savedTimezone}, {headers:privateJson});
    if((savedTimezone||recordReply)&&path===day+'/'+recordId+'/actions')return Response.json({canAssign:false,canCancel:true}, {headers:privateJson});
    if(role==='draft')assert.equal(path,day+'/candidates','Draft-only view cannot read records');
    else assert.equal(path,day,'Read-only view cannot request candidates');
    return Response.json([]);
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,
        ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    cache.set(file,module.exports);
    const from=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/headers')return {headers:()=>assert.fail('Rendering must never run a server action')};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name==='next/link')return ({children,href,className}:{children?:ReactNode;href:string;className?:string})=>
        createElement('a',{href,className},children);
      if(name.endsWith('.module.css'))return {form:'form',items:'items',item:'item'};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      if(!savedTimezone&&!recordReply&&path===resolve(web,directory,'forms'))return {ProposeTeacherCover:()=>assert.fail('No candidate records returned')};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      from,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  async function render(segment:string,query:Query){
    const page=load(resolve(web,directory,segment,'page.tsx')) as {
      default:(args:{params:Promise<{schoolId:string;substitutionId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
    };
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:school.id,substitutionId:recordId}),searchParams:Promise.resolve(query)}));
  }
  return {calls,detail:(query:Query=selection)=>render('occurrence/[substitutionId]',query),exact:(query:Query=selection)=>render('occurrence',query),picker:(query:Query={})=>render('.',query)};
}

function link(html:string,label:string){
  const href=html.match(new RegExp('<a href="([^"]+)">'+label+'</a>'))?.[1];
  assert.ok(href,label);
  return new URL(href.replaceAll('&amp;','&'),origin);
}

test('change from a dated occurrence keeps the exact school-local date in the real picker, and allows changing just the period',async()=>{
  const f=fixture({date:earlier.date}),coverAfter=id(100),candidateAfter=id(200);
  const exactHtml=await f.exact({...earlier,coverAfter,candidateAfter});
  const picker=link(exactHtml,'Change the manual period or date');
  assert.equal(picker.pathname,pickPath);
  assert.deepEqual(Object.fromEntries(picker.searchParams),earlier);
  const query=Object.fromEntries(picker.searchParams);
  const pickerHtml=await f.picker(query);
  assert.match(pickerHtml,new RegExp('<input(?=[^>]*name="date")(?=[^>]*value="'+earlier.date+'")[^>]*>'));
  assert.doesNotMatch(pickerHtml,new RegExp('<input(?=[^>]*name="date")(?=[^>]*value="'+today+'")'));
  const changed={...query,period:id(14)};
  const changedHref=link(await f.picker(changed),'Open this dated manual period');
  assert.equal(changedHref.pathname,exactPath);
  assert.deepEqual(Object.fromEntries(changedHref.searchParams),changed);
  const api=datedApi(earlier.date);
  assert.deepEqual(f.calls,[{path:member,query:{}},{path:caps,query:{}},{path:api+'/context',query:{}},
    {path:api,query:{limit:'21',after:coverAfter}},{path:member,query:{}},{path:caps,query:{}},
    {path:member,query:{}},{path:caps,query:{}}]);
});

test('new generic picker still defaults to school-today and does not invent a period link',async()=>{
  const f=fixture(),html=await f.picker();
  assert.match(html,new RegExp('<input(?=[^>]*name="date")(?=[^>]*value="'+today+'")[^>]*>'));
  assert.doesNotMatch(html,/Open this dated manual period/);
  assert.deepEqual(f.calls.map(({path})=>path),[member,caps]);
});

test('draft-only access retains a future occurrence without acquiring record-read permission',async()=>{
  const f=fixture({role:'draft'}),html=await f.exact({...selection,coverAfter:id(100),candidateAfter:id(200)});
  assert.doesNotMatch(html,/Substitutions for this occurrence/);
  const query=Object.fromEntries(link(html,'Change the manual period or date').searchParams);
  assert.deepEqual(query,selection);
  const picker=await f.picker(query);
  assert.match(picker,new RegExp('<input(?=[^>]*name="date")(?=[^>]*min="'+today+'")(?=[^>]*max="2026-12-28")'+
    '(?=[^>]*value="'+selection.date+'")[^>]*>'));
  const api=datedApi(selection.date);
  assert.deepEqual(f.calls,[{path:member,query:{}},{path:caps,query:{}},{path:api+'/context',query:{}},
    {path:api+'/candidates',query:{limit:'21',after:id(200)}},{path:member,query:{}},{path:caps,query:{}}]);
});

test('malformed date, response-date mismatch or publish-only access cannot produce a verified picker link',async()=>{
  const invalid=fixture();
  await assert.rejects(invalid.exact({...selection,date:[selection.date]}),denied);
  assert.deepEqual(invalid.calls,[]);
  const mismatched=fixture({replyDate:today});
  await assert.rejects(mismatched.exact(),/Unexpected dated substitution occurrence/);
  assert.deepEqual(mismatched.calls.map(({path})=>path),[member,caps,datedApi(selection.date)+'/context']);
  const publish=fixture({role:'publish'});
  await assert.rejects(publish.exact(),denied);
  assert.doesNotMatch(await publish.picker(selection),/Check known period and date|Open this dated manual period/);
  assert.deepEqual(publish.calls.map(({path})=>path),[member,caps,member,caps]);
});

test('current timetable hours never borrow the historical substitution timezone on details or cancellation review',async()=>{
  const f=fixture({role:'cancel',savedTimezone:'America/Los_Angeles'});
  const html=await f.detail();
  assert.doesNotMatch(html,/10:00 to 11:00 \(America\/Los_Angeles\)/);
  assert.equal(html.match(/10:00 to 11:00 \(Asia\/Kolkata\)/g)?.length,2);
  assert.match(html,/Recorded proposal timezone: America\/Los_Angeles/);
  assert.match(html,/aria-label="Cancel reviewed teacher cover"/);
  assert.doesNotMatch(html,/aria-label="Assign reviewed teacher cover"/);
  assert.match(html,/Draft · Revision 0/);
  const day=datedApi(selection.date);
  assert.deepEqual(f.calls.map(({path})=>path),[member,caps,day+'/'+recordId,day+'/context',day+'/'+recordId+'/actions']);
  assert.deepEqual(Object.fromEntries(link(html,'Back to this dated occurrence').searchParams),selection);
});

test('unchanged timezone keeps current hours and exact cancellation without an unnecessary zone warning',async()=>{
  const f=fixture({role:'cancel',savedTimezone:'Asia/Kolkata'});
  const html=await f.detail();
  assert.equal(html.match(/10:00 to 11:00 \(Asia\/Kolkata\)/g)?.length,2);
  assert.doesNotMatch(html,/Recorded proposal timezone/);
  assert.match(html,/aria-label="Cancel reviewed teacher cover"/);
});

test('an incomplete exact substitution readback shows no stale record or action and offers same dated GET',async()=>{
  const day=datedApi(selection.date), keep=id(3);
  for(const reply of [
    ()=>Response.json(coverRecord('ASSIGNED'),{status:206,headers:privateJson}),
    ()=>Response.json(coverRecord('CANCELLED'),{headers:{...privateJson,'Content-Range':'items 0-0/2'}}),
    ()=>Response.json(coverRecord('CANCELLED')),
    ()=>Response.json({...coverRecord('ASSIGNED'),id:id(71)},{headers:privateJson}),
    ()=>new Response(null,{status:503}),
  ]){
    let current=reply;
    const f=fixture({role:'cancel',recordReply:()=>current()});
    const output=await f.detail({...selection,coverAfter:keep,candidateAfter:id(4)});
    assert.match(output,/Current substitution not verified/);
    assert.doesNotMatch(output,/Synthetic teacher|Synthetic subject|Assigned · Revision|Cancelled · Revision|Cancel reviewed teacher cover|Assign reviewed teacher cover/);
    assert.deepEqual(f.calls,[{path:member,query:{}},{path:caps,query:{}},{path:day+'/'+recordId,query:{}}]);
    const retry=link(output,'Check this exact substitution again');
    assert.equal(retry.pathname,exactPath+'/'+recordId);
    assert.deepEqual(Object.fromEntries(retry.searchParams),{...selection,coverAfter:keep});
    const back=link(output,'Back to this dated occurrence');
    assert.equal(back.pathname,exactPath);
    assert.deepEqual(Object.fromEntries(back.searchParams),{...selection,coverAfter:keep});

    current=()=>Response.json(coverRecord('CANCELLED'),{headers:privateJson});
    const restored=await f.detail(Object.fromEntries(retry.searchParams));
    assert.match(restored,/Synthetic teacher/);
    assert.match(restored,/Cancelled · Revision 1/);
    assert.doesNotMatch(restored,/not verified|Cancel reviewed teacher cover|Assign reviewed teacher cover/);
    assert.deepEqual(f.calls.slice(3).map(({path})=>path),[member,caps,day+'/'+recordId,day+'/context',day+'/'+recordId+'/actions']);
    assert.ok(f.calls.every(({query})=>Object.keys(query).length===0));
  }
});

test('an exact record denial or unavailable context does not load action options',async()=>{
  const day=datedApi(selection.date);
  for(const status of [401,403,404]){
    const f=fixture({role:'cancel',recordReply:()=>new Response(null,{status})});
    await assert.rejects(f.detail(),denied);
    assert.deepEqual(f.calls.map(({path})=>path),[member,caps,day+'/'+recordId]);
  }
  const f=fixture({role:'cancel',recordReply:()=>Response.json(coverRecord(),{headers:privateJson}),
    contextReply:()=>new Response(null,{status:503})});
  const view=await f.detail({...selection,coverAfter:id(80)});
  assert.match(view,/Current substitution not verified/);
  assert.doesNotMatch(view,/Synthetic teacher|Cancel reviewed teacher cover/);
  assert.deepEqual(f.calls.map(({path})=>path),[member,caps,day+'/'+recordId,day+'/context']);
  assert.deepEqual(Object.fromEntries(link(view,'Check this exact substitution again').searchParams),selection);
});
