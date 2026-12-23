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
const schoolYear={ id:id(50), label:'Synthetic academic year', startsOn:'2027-01-01', endsOn:'2027-12-31' };
const draftDisplay={title:'Synthetic closure for a queued save',kind:'CLOSURE',audience:'school',startsOn:'2027-03-10',endsOn:'2027-03-12'};
const draftRequest={title:draftDisplay.title,kind:draftDisplay.kind,yearId:schoolYear.id,classId:null,startsOn:draftDisplay.startsOn,endsOn:draftDisplay.endsOn};
const persistedDraft:CalendarEvent={...draftRequest,kind:'CLOSURE',id:id(90), revision:0, state:'DRAFT'};
const yearPath='/api/v1/schools/'+school.id+'/academic-years';
const unavailable = new Error('Exact school unavailable'), signIn = new Error('Synthetic session required');
const common={yearId:id(50),yearLabel:'Synthetic academic year',startsOn:'2027-01-05',endsOn:'2027-01-07',revision:3};
const rows:CalendarEvent[]=[
  {...common,id:id(21),title:'Published class closure',classId:id(51),classLabel:'Synthetic class',section:'A',kind:'CLOSURE',state:'PUBLISHED'},
  {...common,id:id(22),title:'Published school closure',endsOn:common.startsOn,classId:null,kind:'CLOSURE',state:'PUBLISHED'},
  {...common,id:id(23),title:'Draft school closure',classId:null,kind:'CLOSURE',state:'DRAFT'},
  {...common,id:id(24),title:'Cancelled school closure',classId:null,kind:'CLOSURE',state:'CANCELLED'},
  {...common,id:id(25),title:'Ordinary event',classId:null,kind:'EVENT',state:'PUBLISHED'},
];

type State=import('../app/workspace/[schoolId]/calendar-events/actions.ts').CalendarSaveState;
type Submit=(previous:State,form:FormData)=>Promise<State>;
const origin='https://eduverse.example';
function fixture({permissions=[CALENDAR_READ],signedIn=true,calendarStatus=200,updateResponse,calendarResponse,createResponse,sourceRows=rows,loseClientResponse=false,loseStateClientResponse=false,failRevalidation=false}:{
  permissions?:string[]; signedIn?:boolean; calendarStatus?:number;
  updateResponse?:(event:CalendarEvent)=>Response;
  calendarResponse?:()=>Response; sourceRows?:CalendarEvent[];
  createResponse?:(attempt:number)=>Response; loseClientResponse?:boolean; loseStateClientResponse?:boolean; failRevalidation?:boolean;
}={}){
  const modules = new Map<string, Record<string, unknown>>();
  const calls: {path:string; query:Record<string,string>}[] = [];
  const writes:string[]=[],invalidations:string[]=[];
  const createCalls:unknown[]=[];
  let chosen:CalendarEvent['state']='PUBLISHED', saved:State={kind:'idle'}, submit:Submit|undefined, hook=0;
  const fetchFixture:typeof fetch = async (url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,'http://127.0.0.1:8080');
    if(options?.method==='POST'){
      assert.ok(createResponse);
      assert.equal(url.pathname,calendarApi);
      assert.equal(url.search,'');
      assert.equal(options.cache,'no-store');
      assert.equal(new Headers(options.headers).get('Authorization'),'Bearer synthetic-only');
      const body:unknown=JSON.parse(String(options.body));
      assert.deepEqual(body,draftRequest);
      createCalls.push(body);
      return createResponse(createCalls.length);
    }
    if(options?.method==='PUT'){
      assert.ok(updateResponse);
      assert.equal(url.search,'');
      assert.equal(options.cache,'no-store');
      assert.equal(new Headers(options.headers).get('Authorization'),'Bearer synthetic-only');
      const row=sourceRows.find(event=>url.pathname===calendarApi+'/'+event.id+'/state');
      assert.ok(row);
      assert.deepEqual(JSON.parse(String(options.body)),{expectedRevision:row.revision,state:chosen});
      writes.push(url.pathname);
      return updateResponse({...row,state:chosen,revision:row.revision+1});
    }
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer synthetic-only');
    calls.push({path:url.pathname,query:Object.fromEntries(url.searchParams)});
    if(url.pathname===membershipsApi) return Response.json([{...school,permissions}]);
    if(createResponse&&url.pathname===yearPath) return Response.json([schoolYear]);
    if(createResponse&&url.pathname===yearPath+'/'+schoolYear.id+'/classes') return Response.json([]);
    assert.equal(url.pathname,calendarApi);
    return calendarResponse?.() ?? (calendarStatus===200 ? Response.json(sourceRows) : new Response(null,{status:calendarStatus}));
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
      if(name==='next/cache')return {revalidatePath:(path:string)=>{invalidations.push(path);if(failRevalidation)throw Error('Fixture lost cache refresh');}};
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(name==='react'&&(updateResponse||createResponse))return {
        useId:()=>':fixture:',
        useSyncExternalStore:()=>{hook=0;return true;},
        useState:()=>[createResponse?Object.values(draftDisplay)[hook++]:++hook===1?chosen:true,()=>{}],
        useActionState:(callback:Submit)=>{submit=callback;return [saved,()=>{},false];},
      };
      if(name==='next/link') return ({children,href,className}:{children?:ReactNode;href:string;className?:string})=>createElement('a',{href,className},children);
      if(name==='./actions'&&loseStateClientResponse){
        const server=load(resolve(dirname(file),name+'.ts'));
        return {...server,changeEvent:async(...args:Parameters<typeof import('../app/workspace/[schoolId]/calendar-events/actions.ts').changeEvent>)=>{
          await (server.changeEvent as typeof import('../app/workspace/[schoolId]/calendar-events/actions.ts').changeEvent)(...args);
          throw new TypeError('Fixture lost the Next state action response');
        }};
      }
      if(name==='../actions'&&loseClientResponse){
        const server=load(resolve(dirname(file),name+'.ts'));
        return {...server,createEvent:async(...args:Parameters<typeof import('../app/workspace/[schoolId]/calendar-events/actions.ts').createEvent>)=>{
          await (server.createEvent as typeof import('../app/workspace/[schoolId]/calendar-events/actions.ts').createEvent)(...args);
          throw new TypeError('Fixture lost the Next action response');
        }};
      }
      if(name.endsWith('.module.css')) return {panel:'panel',list:'records',item:'record',form:'form',filters:'filters'};
      if(!name.startsWith('.')) return requireExternal(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth')) return {sessionToken:async()=>signedIn?'synthetic-only':null,appOrigin:()=>origin};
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
  const form=(event:CalendarEvent,query:typeof range&{after?:string})=>{
    const {CalendarStateForm}=load(resolve(web,'app/workspace/[schoolId]/calendar-events/state-form.tsx')) as typeof import('../app/workspace/[schoolId]/calendar-events/state-form.tsx');
    return renderToStaticMarkup(CalendarStateForm({schoolId:school.id,event,view:query}));
  };
  const draftForm=()=>{
    const {CalendarDraftForm}=load(resolve(web,'app/workspace/[schoolId]/calendar-events/new/form.tsx')) as typeof import('../app/workspace/[schoolId]/calendar-events/new/form.tsx');
    return renderToStaticMarkup(CalendarDraftForm({schoolId:school.id,year:schoolYear,classes:[],schoolWide:true}));
  };
  return {calls,writes,invalidations,form,draftForm,createCalls,async submitDraft(){
    assert.ok(submit);
    const body=new FormData();
    for(const [key,value] of Object.entries(draftDisplay))body.set(key,value);
    saved=await submit(saved,body);
    return saved;
  },async submit(target:CalendarEvent['state'],revision:number){
    assert.ok(submit);
    chosen=target;
    const body=new FormData();
    body.set('state',target);body.set('expectedRevision',String(revision));body.set('confirm','on');
    saved=await submit(saved,body);
    return saved;
  },async render(query:Query=range,schoolId=school.id){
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


const workspace='/workspace/'+school.id+'/calendar-events';
const draft=rows[2], published=rows[0], ordinary=rows[4];
for(const [name,updateResponse] of [
  ['queued 202', (receipt:CalendarEvent)=>Response.json(receipt,{status:202})],
  ['partial 206', (receipt:CalendarEvent)=>Response.json(receipt,{status:206})],
  ['ranged 200', (receipt:CalendarEvent)=>Response.json(receipt,{headers:{'Content-Range':'bytes 0-42/300'}})],
] as const) {
  test('an apparent '+name+' cannot confirm live closure publication',async()=>{
    const f=fixture({permissions:[CALENDAR_MANAGE],updateResponse});
    const view={...range,after:id(20)};
    assert.match(f.form(draft,view),/confirm publishing this closure/);
    const result=await f.submit('PUBLISHED',draft.revision);
    assert.equal(result.kind,'uncertain');
    const html=f.form(draft,view);
    assert.doesNotMatch(html,/Event published\./);
    assert.match(html,/Could not confirm the closure state/);
    assert.match(html,/<fieldset[^>]+disabled=""/);
    assert.ok(html.includes('href="'+workspace+'?from='+range.from+'&amp;to='+range.to+'&amp;after='+view.after+'">Reload calendar'));
    assert.equal(await f.submit('PUBLISHED',draft.revision),result);
    assert.deepEqual(f.calls,[{path:membershipsApi,query:{}},{path:calendarApi,query:{...view,limit:'25'}}]);
    assert.deepEqual(f.writes,[calendarApi+'/'+draft.id+'/state']);
    assert.deepEqual(f.invalidations,[]);
  });
}

test('successful exact closure 200 and hard denial retain current transition semantics',async()=>{
  for(const [event,action,message] of [
    [draft,'PUBLISHED','Event published.'],
    [published,'DRAFT','Publication withdrawn. The event is now a draft.'],
    [draft,'CANCELLED','Event cancelled permanently.'],
  ] as const) {
    const f=fixture({permissions:[CALENDAR_MANAGE],updateResponse:(r)=>Response.json(r)});
    f.form(event,range);
    assert.deepEqual(await f.submit(action,event.revision),{kind:'success',message});
    assert.deepEqual(f.writes,[calendarApi+'/'+event.id+'/state']);
    assert.deepEqual(f.invalidations,[workspace]);
  }
  for(const [status,kind] of [[403,'error'],[404,'error'],[409,'conflict']] as const){
    const f=fixture({permissions:[CALENDAR_MANAGE],updateResponse:()=>new Response(null,{status})});
    f.form(draft,range);
    assert.equal((await f.submit('PUBLISHED',draft.revision)).kind,kind);
    assert.deepEqual(f.invalidations,[]);
  }
  const denied=fixture({permissions:[CALENDAR_READ],updateResponse:()=>{throw Error('unexpected update');}});
  denied.form(draft,range);
  assert.equal((await denied.submit('PUBLISHED',draft.revision)).kind,'error');
  assert.deepEqual(denied.calls,[{path:membershipsApi,query:{}}]);
  assert.deepEqual(denied.writes,[]);
});

test('ordinary calendar withdrawal retains the canonical native confirmation',async()=>{
  const f=fixture({permissions:[CALENDAR_MANAGE],updateResponse:(r)=>Response.json(r,{headers:{'Cache-Control':'no-store'}})});
  f.form(ordinary,range);
  assert.equal((await f.submit('DRAFT',ordinary.revision)).kind,'success');
  assert.deepEqual(f.writes,[calendarApi+'/'+ordinary.id+'/state']);
});

test('a partial calendar page displays neither closure information nor an empty schedule; exact manual reload recovers', async () => {
  const after=id(20);
  let responseNumber=0;
  const f=fixture({permissions:[CALENDAR_MANAGE],calendarResponse:()=>{
    responseNumber++;
    return responseNumber===1 ? Response.json([rows[0], rows[4]],{status:206}) : Response.json(rows);
  }});
  const html=await f.render({...range,after});
  assert.match(html,/Calendar page not verified/);
  assert.match(html,/This does not mean there are no events or closures/);
  assert.doesNotMatch(html,/Closure impact|Published class closure|data-change-control|Seat capacity for|Check publication for|No calendar records overlap|First page|Next page/);
  const href='/workspace/'+school.id+'/calendar-events?from='+range.from+'&amp;to='+range.to+'&amp;after='+after;
  assert.ok(html.includes('href="'+href+'"'));
  assert.equal(responseNumber,1);
  const recovered=await f.render({...range,after});
  assert.match(recovered,/Published class closure/);
  assert.match(recovered,/data-change-control/);
  const exactPublication='/workspace/'+school.id+'/calendar-events/'+rows[4].id+'/publication?on='+rows[4].startsOn+'&amp;revision='+rows[4].revision+
    '&amp;calendarFrom='+range.from+'&amp;calendarTo='+range.to+'&amp;calendarAfter='+after;
  assert.ok(recovered.includes('href="'+exactPublication+'">Check publication for Ordinary event'));
  assert.doesNotMatch(recovered,/Check publication for Published class closure|Calendar page not verified/);
  assert.equal(responseNumber,2);
  assert.deepEqual(f.calls.filter(({path})=>path===calendarApi).map(({query})=>query),[
    {...range,limit:'25',after},{...range,limit:'25',after},
  ]);
  assert.deepEqual(f.writes,[]);
  assert.deepEqual(f.invalidations,[]);
});

test('calendar page requires one complete, ordered and bounded native date window', async () => {
  const after=id(20);
  for(const reply of [
    ()=>Response.json([],{headers:{'Content-Range':'items 0-0/1'}}),
    ()=>new Response('['),
    ()=>Response.json([rows[1],rows[0]]),
    ()=>Response.json([rows[0],rows[0]]),
    ()=>Response.json([{...rows[0],id:after}]),
    ()=>Response.json([{...rows[0],startsOn:'2027-02-01',endsOn:'2027-02-02'}]),
    ()=>Response.json([{...rows[0],revision:null}]),
    ()=>new Response(null,{status:503}),
  ]){
    const f=fixture({calendarResponse:reply});
    const html=await f.render({...range,after});
    assert.match(html,/Calendar page not verified/);
    assert.doesNotMatch(html,/No calendar records overlap|Closure impact|Next page|data-change-control/);
    assert.deepEqual(f.calls,[{path:membershipsApi,query:{}},{path:calendarApi,query:{...range,limit:'25',after}}]);
  }
  const healthy=fixture({calendarResponse:()=>Response.json([])});
  assert.match(await healthy.render({...range,after}),/No calendar records overlap these dates/);
  const denied=fixture({calendarStatus:401}), missing=fixture({calendarStatus:404});
  await assert.rejects(denied.render({...range,after}),error=>error===signIn);
  await assert.rejects(missing.render({...range,after}),error=>error===unavailable);
});

test('an incomplete calendar page cannot support a change to an already opened event', async () => {
  let responseNumber=0;
  const f=fixture({permissions:[CALENDAR_MANAGE],
    updateResponse:()=>{throw new Error('Must not send a PUT');},
    calendarResponse:()=>++responseNumber===1?Response.json(rows):Response.json(rows,{status:206}),
  });
  const rangePage={...range,after:id(20)};
  assert.match(await f.render(rangePage),/Published class closure/);
  f.form(rows[0],rangePage);
  const result=await f.submit('DRAFT',rows[0].revision);
  assert.notEqual(result.kind,'success');
  assert.deepEqual(f.writes,[]);
  assert.deepEqual(f.invalidations,[]);
  assert.equal(responseNumber,2);
});


const draftAuditReads=[membershipsApi,yearPath,yearPath+'/'+schoolYear.id+'/classes'];

test('calendar draft ignores an already queued POST after a confirmed private create',async()=>{
  const f=fixture({permissions:[CALENDAR_MANAGE,'academics.read'],createResponse:()=>Response.json(persistedDraft,{status:201})});
  assert.doesNotMatch(f.draftForm(),/<fieldset[^>]*disabled/);
  const first=await f.submitDraft();
  assert.equal(first.kind,'success');
  assert.deepEqual((await f.submitDraft()),first);
  assert.deepEqual(f.createCalls,[draftRequest]);
  assert.deepEqual(f.calls.map(({path})=>path),draftAuditReads);
  assert.deepEqual(f.invalidations,['/workspace/'+school.id+'/calendar-events']);
});

test('unknown post or lost action response keeps one unsent retry and preserves a precise read-only calendar check',async()=>{
  for(const sample of [
    {createResponse:()=>new Response(null,{status:503})},
    {createResponse:()=>{throw new TypeError('Fixture ambiguous native transport');}},
    {createResponse:()=>Response.json(persistedDraft,{status:201}),loseClientResponse:true},
  ]){
    const f=fixture({permissions:[CALENDAR_MANAGE,'academics.read'],...sample});
    f.draftForm();
    const first=await f.submitDraft();
    assert.deepEqual(await f.submitDraft(),first);
    assert.deepEqual(f.createCalls,[draftRequest]);
    assert.deepEqual(f.calls.map(({path})=>path),draftAuditReads);
    assert.equal(first.kind,'uncertain');
    assert.ok(first.message?.includes('Could not confirm whether the private calendar draft was saved'));
    const html=f.draftForm();
    assert.match(html,/<fieldset[^>]*disabled/);
    assert.match(html,/<button[^>]*disabled[^>]*>Save private draft/);
    assert.match(html,/Synthetic closure for a queued save/);
    assert.ok(html.includes('href="/workspace/'+school.id+'/calendar-events?from=2027-03-10&amp;to=2027-03-12"'));
    assert.match(html,/Check calendar for these dates/);
    assert.doesNotMatch(html,/Private calendar draft saved/);
  }
});

test('definitive validation or permission refusal does not become a possible duplicate write',async()=>{
  const editable=fixture({permissions:[CALENDAR_MANAGE,'academics.read'],createResponse:()=>new Response(null,{status:400})});
  editable.draftForm();
  const result=await editable.submitDraft();
  assert.equal(result.kind,'error');
  assert.match(String(result.message),/Check the dates/);
  assert.doesNotMatch(editable.draftForm(),/<fieldset[^>]*disabled|Check calendar for these dates/);
  assert.deepEqual(editable.createCalls,[draftRequest]);
  assert.deepEqual(editable.invalidations,[]);
  const denied=fixture({permissions:[CALENDAR_READ,'academics.read'],createResponse:()=>{throw new Error('Unexpected POST');}});
  denied.draftForm();
  assert.equal((await denied.submitDraft()).kind,'error');
  assert.deepEqual(denied.createCalls,[]);
  assert.deepEqual(denied.calls.map(({path})=>path),[membershipsApi]);
});

test('a shape-valid partial reply cannot confirm ordinary event publication or repeat its queued change', async () => {
  const event:CalendarEvent={...ordinary,state:'DRAFT'};
  const view={...range,after:id(20)};
  for (const updateResponse of [
    (receipt:CalendarEvent)=>Response.json(receipt,{status:206,headers:{'Cache-Control':'no-store'}}),
    (receipt:CalendarEvent)=>Response.json(receipt,{status:202,headers:{'Cache-Control':'no-store'}}),
    (receipt:CalendarEvent)=>Response.json(receipt,{headers:{'Cache-Control':'no-store','Content-Range':'bytes 0-10/200'}}),
    (receipt:CalendarEvent)=>Response.json(receipt,{headers:{'Cache-Control':'no-store','Content-Type':'text/plain'}}),
    (receipt:CalendarEvent)=>Response.json(receipt,{headers:{'Cache-Control':'no-store','Content-Type':'application/json; charset=UTF-8, text/html'}}),
    (receipt:CalendarEvent)=>Response.json(receipt,{headers:{'Cache-Control':'public, no-store'}}),
    (receipt:CalendarEvent)=>Response.json(receipt),
  ]) {
    const f=fixture({permissions:[CALENDAR_MANAGE],sourceRows:[event],updateResponse});
    f.form(event,view);
    const result=await f.submit('PUBLISHED',event.revision);
    assert.equal(result.kind,'uncertain','Only a confirmed exact native response may announce event publication');
    assert.deepEqual(await f.submit('PUBLISHED',event.revision),result);
    const html=f.form(event,view);
    assert.doesNotMatch(html,/Event published\./);
    assert.match(html,/<fieldset[^>]+disabled=""/);
    assert.match(html,/Could not confirm the calendar event state/);
    assert.ok(html.includes('href="'+workspace+'?from='+range.from+'&amp;to='+range.to+'&amp;after='+view.after+'">Reload calendar'));
    assert.deepEqual(f.calls,[{path:membershipsApi,query:{}},{path:calendarApi,query:{...view,limit:'25'}}]);
    assert.deepEqual(f.writes,[calendarApi+'/'+event.id+'/state']);
    assert.deepEqual(f.invalidations,[]);
  }
});

test('canonical ordinary event publication keeps the exact revision and definitive denial is not uncertainty', async()=>{
  const event:CalendarEvent={...ordinary,state:'DRAFT'};
  const good=fixture({permissions:[CALENDAR_MANAGE],sourceRows:[event],
    updateResponse:(receipt)=>Response.json(receipt,{headers:{'Cache-Control':'no-store','Content-Type':'application/json; charset=UTF-8'}})});
  good.form(event,range);
  assert.deepEqual(await good.submit('PUBLISHED',event.revision),{kind:'success',message:'Event published.'});
  assert.deepEqual(good.writes,[calendarApi+'/'+event.id+'/state']);
  assert.deepEqual(good.invalidations,[workspace]);
  for(const [status,kind] of [[401,'error'],[403,'error'],[404,'error'],[409,'conflict']] as const) {
    const denied=fixture({permissions:[CALENDAR_MANAGE],sourceRows:[event],updateResponse:()=>new Response(null,{status})});
    denied.form(event,range);
    assert.equal((await denied.submit('PUBLISHED',event.revision)).kind,kind);
    assert.deepEqual(denied.writes,[calendarApi+'/'+event.id+'/state']);
    assert.deepEqual(denied.invalidations,[]);
  }
});

test('ordinary and closure state acknowledgement loss or malformed body stays locked after exactly one PUT',async()=>{
 for(const event of [draft,{...ordinary,state:'DRAFT'} as CalendarEvent]){
  const privateHeaders={'Cache-Control':'no-store','Content-Type':'application/json'};
  for(const sample of [
   {updateResponse:()=>{throw new TypeError('Fixture lost native response');}},
   {updateResponse:()=>new Response(null,{status:503})},
   {updateResponse:()=>new Response('{',{headers:privateHeaders})},
   {updateResponse:(receipt:CalendarEvent)=>Response.json({...receipt,revision:receipt.revision+1},{headers:privateHeaders})},
   {updateResponse:(receipt:CalendarEvent)=>Response.json(receipt,{headers:privateHeaders}),loseStateClientResponse:true},
   {updateResponse:(receipt:CalendarEvent)=>Response.json(receipt,{headers:privateHeaders}),failRevalidation:true},
  ]){
   const f=fixture({permissions:[CALENDAR_MANAGE],sourceRows:[event],...sample});
   f.form(event,range);
   const first=await f.submit('PUBLISHED',event.revision);
   assert.equal(first.kind,'uncertain');
   assert.match(first.message??'',/Could not confirm the calendar event state/);
   assert.deepEqual(await f.submit('PUBLISHED',event.revision),first);
   const html=f.form(event,range);
   assert.match(html,/<fieldset[^>]+disabled=""/);
   assert.match(html,/Reload calendar/);
   assert.doesNotMatch(html,/Event published\./);
   assert.deepEqual(f.writes,[calendarApi+'/'+event.id+'/state']);
   assert.deepEqual(f.calls,[{path:membershipsApi,query:{}},{path:calendarApi,query:{...range,limit:'25'}}]);
  }
 }
});
test('queued duplicate after exact stale native refusal remains locked and does not dispatch again',async()=>{
 const f=fixture({permissions:[CALENDAR_MANAGE],updateResponse:()=>new Response(null,{status:409})});
 f.form(draft,range);
 const first=await f.submit('PUBLISHED',draft.revision);
 assert.equal(first.kind,'conflict');
 assert.deepEqual(await f.submit('PUBLISHED',draft.revision),first);
 assert.deepEqual(f.writes,[calendarApi+'/'+draft.id+'/state']);
 assert.deepEqual(f.calls,[{path:membershipsApi,query:{}},{path:calendarApi,query:{...range,limit:'25'}}]);
 assert.match(f.form(draft,range),/<fieldset[^>]+disabled=""/);
});
