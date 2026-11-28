import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import { CALENDAR_MANAGE, CALENDAR_READ, type CalendarEvent } from '../lib/calendar-event-contracts.ts';

type Query = Record<string, string | string[] | undefined>;
const web = fileURLToPath(new URL('../', import.meta.url)), requireExternal = createRequire(import.meta.url);
const id = (n:number)=>'96e0be19-f7e2-4bf8-bbb3-'+String(n).padStart(12,'0');
const school = {id:id(100), slug:'synthetic-school', displayName:'Synthetic school'};
const membershipsApi = '/api/v1/me/schools';
const calendarApi = '/api/v1/schools/'+school.id+'/calendar-events';
const range={from:'2027-01-01',to:'2027-01-31'};
const unavailable = new Error('Exact school unavailable'), signIn = new Error('Synthetic session required');
const common={yearId:id(50),yearLabel:'Synthetic academic year',startsOn:'2027-01-05',endsOn:'2027-01-07',revision:3};
const rows:CalendarEvent[]=[
  {...common,id:id(21),title:'Published class closure',classId:id(51),classLabel:'Synthetic class',section:'A',kind:'CLOSURE',state:'PUBLISHED'},
  {...common,id:id(22),title:'Published school closure',endsOn:common.startsOn,classId:null,kind:'CLOSURE',state:'PUBLISHED'},
  {...common,id:id(23),title:'Draft school closure',classId:null,kind:'CLOSURE',state:'DRAFT'},
  {...common,id:id(24),title:'Cancelled school closure',classId:null,kind:'CLOSURE',state:'CANCELLED'},
  {...common,id:id(25),title:'Ordinary event',classId:null,kind:'EVENT',state:'PUBLISHED'},
];

function fixture({permissions=[CALENDAR_READ],signedIn=true,calendarStatus=200}:{
  permissions?:string[]; signedIn?:boolean; calendarStatus?:number;
}={}){
  const modules = new Map<string, Record<string, unknown>>();
  const calls: {path:string; query:Record<string,string>}[] = [];
  const fetchFixture:typeof fetch = async (url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,'http://127.0.0.1:8080');
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer synthetic-only');
    calls.push({path:url.pathname,query:Object.fromEntries(url.searchParams)});
    if(url.pathname===membershipsApi) return Response.json([{...school,permissions}]);
    assert.equal(url.pathname,calendarApi);
    return calendarStatus===200 ? Response.json(rows) : new Response(null,{status:calendarStatus});
  };
  function load(file:string):Record<string, unknown> {
    const cached=modules.get(file);
    if(cached) return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only') return {};
      if(name==='next/navigation') return {notFound:()=>{throw unavailable;},redirect:(where:string)=>{assert.equal(where,'/workspace'); throw signIn;}};
      if(name==='next/link') return ({children,href,className}:{children?:ReactNode;href:string;className?:string})=>createElement('a',{href,className},children);
      if(name.endsWith('.module.css')) return {panel:'panel',list:'records',item:'record',form:'form',filters:'filters'};
      if(!name.startsWith('.')) return requireExternal(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth')) return {sessionToken:async()=>signedIn?'synthetic-only':null};
      if(path===resolve(web,'app/workspace/[schoolId]/calendar-events/state-form'))
        return {CalendarStateForm:({event}:{event:CalendarEvent})=>createElement('span',{'data-change-control':event.id})};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return module.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/calendar-events/page.tsx')) as {
    default:(args:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
  };
  return {calls,async render(query:Query=range,schoolId=school.id){
    return renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(query)}));
  }};
}

test('calendar entry presents only closure-specific effects within the visible exact list',async()=>{
  const f=fixture();
  const html=await f.render();
  const cards=Object.fromEntries([...html.matchAll(/<li[^>]*><h3>([^<]+)<\/h3>(.*?)<\/li>/g)].map(([,title,body])=>[title,body]));
  for(const title of ['Published class closure','Published school closure']) {
    const card=cards[title];
    assert.match(card,/Academic year: Synthetic academic year/);
    assert.match(card,/Closure impact:.*can block direct attendance marking, exam creation, and exam publication/);
    assert.match(card,/for its academic year and the audience above/);
  }
  assert.match(cards['Published class closure'],/Class-specific: Synthetic class · Section A/);
  assert.match(cards['Published school closure'],/School-wide/);
  assert.match(cards['Published class closure'],/<time dateTime="2027-01-05">2027-01-05<\/time> to <time dateTime="2027-01-07">2027-01-07<\/time>/i);
  assert.match(cards['Published class closure'],/Both listed dates are included/);
  assert.match(cards['Published school closure'],/<time dateTime="2027-01-05">2027-01-05<\/time>/i);
  assert.match(cards['Published school closure'],/The listed date is included/);
  assert.doesNotMatch(cards['Published school closure'],/2027-01-07|Both listed dates/);
  assert.match(cards['Draft school closure'],/This draft does not block work unless published\. Other closures may still apply/);
  assert.match(cards['Cancelled school closure'],/This cancelled closure does not block work\. Other closures may still apply/);
  for(const title of ['Draft school closure','Cancelled school closure'])
    assert.doesNotMatch(cards[title],/can block direct attendance/);
  assert.doesNotMatch(cards['Ordinary event'],/Closure impact|block work/);
  assert.match(html,/Existing records stay unchanged/);
  assert.doesNotMatch(html,/data-change-control|Schedule an exam|Bearer synthetic/);
  assert.deepEqual(f.calls,[{path:membershipsApi,query:{}},{path:calendarApi,query:{...range,limit:'25'}}]);
});

test('existing manager controls and keyset date scope remain unchanged; no extra reads or actions',async()=>{
  const f=fixture({permissions:[CALENDAR_MANAGE]});
  const after=id(20);
  const html=await f.render({...range,after});
  for(const row of rows) assert.ok(html.includes('data-change-control="'+row.id+'"'));
  assert.match(html,/Create a calendar draft/);
  assert.match(html,/First page/);
  assert.deepEqual(f.calls,[{path:membershipsApi,query:{}},{path:calendarApi,query:{...range,limit:'25',after}}]);
});

test('unauthorized, unrelated, unready and invalid-schedule entry paths never display closure impacts',async()=>{
  const noGrant=fixture({permissions:['academics.read']}), foreign=fixture(), anonymous=fixture({signedIn:false});
  await assert.rejects(noGrant.render(),error=>error===unavailable);
  await assert.rejects(foreign.render(range,id(200)),error=>error===unavailable);
  await assert.rejects(anonymous.render(),error=>error===signIn);
  await assert.rejects(fixture({calendarStatus:403}).render(),error=>error===unavailable);
  assert.deepEqual(noGrant.calls,[{path:membershipsApi,query:{}}]);
  assert.deepEqual(foreign.calls,[{path:membershipsApi,query:{}}]);
  assert.deepEqual(anonymous.calls,[]);
  const malformed=fixture();
  const html=await malformed.render({from:'bad',to:'2027-01-31'});
  assert.match(html,/Enter a valid start and end date/);
  assert.doesNotMatch(html,/Closure impact|Published class closure/);
  assert.deepEqual(malformed.calls,[{path:membershipsApi,query:{}}]);
});
