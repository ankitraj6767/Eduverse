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

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'b2e1dc71-2694-4682-ac0c-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-school',displayName:'Synthetic school'},eventId=id(2),startsOn='2026-12-15';
const event={eventId,startsOn,title:'Synthetic published event'};
const today='2026-11-28',defaultConfig={enabled:true,capacity:32,reserved:17,opensOn:'2026-12-01',
  closesOn:'2026-12-14',revision:3,schoolToday:today};
const noConfiguration={enabled:false,capacity:null,reserved:0,opensOn:null,closesOn:null,revision:0,schoolToday:today};
const origin='http://127.0.0.1:8080',token='synthetic-capacity-staff',denied=new Error('Synthetic unavailable');
const member='/api/v1/me/schools',schoolApi='/api/v1/schools/'+school.id,caps=schoolApi+'/calendar-event-registration/capabilities';
const calendar=schoolApi+'/calendar-events',exact=calendar+'/'+eventId+'/registration-capacity';
const calendarView={from:'2026-12-14',to:'2026-12-20',after:id(1)};
const calendarHref='/workspace/'+school.id+'/calendar-events';
const readRouteId='/workspace/'+school.id+'/calendar-event-capacity/'+eventId;
const regressionWarning=/Registration details could not be verified against this event date/;
const publicationHref=calendarHref+'/'+eventId+'/publication';
const published={id:eventId,title:event.title,startsOn,endsOn:startsOn,yearId:id(4),classId:null,kind:'EVENT',state:'PUBLISHED',revision:2};
const publicationQuery={on:startsOn,revision:'2'};
const capacityQuery={publicationOn:startsOn,publicationRevision:'2'};
type Capability={canReadCapacity:boolean;canManageCapacity:boolean;canRegisterSelf:boolean;canReadLinkedChildren:boolean;schoolToday:string};

function fixture({role='read',config=defaultConfig,context=event,configStatus=200,contextStatus=200,contextError,configError,calendarRead=false,
  publicationReply=()=>Response.json([published]),calendarViewForTest=calendarView,
  listReply=()=>Response.json([{...published,revision:1}]),capabilityReply=(flags:Capability)=>Response.json(flags)}:{
  role?:'read'|'manage'|'both'|'none';config?:typeof defaultConfig|typeof noConfiguration;
  context?:typeof event;configStatus?:number;contextStatus?:number;contextError?:Error;configError?:Error;calendarRead?:boolean;
  publicationReply?:()=>Response;calendarViewForTest?:typeof calendarView;listReply?:()=>Response;capabilityReply?:(flags:Capability)=>Response;
}={}){
  const calls:string[]=[];
  const cache=new Map<string,Record<string,unknown>>();
  const read=role==='read'||role==='both',manage=role==='manage'||role==='both';
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    if(url.pathname!==calendar)assert.equal(url.search,'');
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname;
    calls.push(path);
    if(path===member)return Response.json([{...school,permissions:[...(read?['event_registration.capacity.read']:[]),
      ...(manage?['event_registration.capacity.manage']:[]),...(calendarRead?['calendar.read']:[])]}]);
    if(path===calendar){
      assert.ok(calendarRead);
      if(url.searchParams.get('limit')==='1'){
        assert.deepEqual(Object.fromEntries(url.searchParams),{from:startsOn,to:startsOn,limit:'1',after:id(1)});
        return publicationReply();
      }
      assert.deepEqual(Object.fromEntries(url.searchParams),{...calendarViewForTest,limit:'25'});
      return listReply();
    }
    if(path===caps)return capabilityReply({canReadCapacity:read,canManageCapacity:manage,canRegisterSelf:false,
      canReadLinkedChildren:false,schoolToday:today});
    if(path===exact+'/context'){
      if(contextError)throw contextError;
      return contextStatus===200?Response.json(context):new Response(null,{status:contextStatus});
    }
    assert.equal(path,exact);
    assert.ok(read,'Manage-only view must not fetch private configuration');
    if(configError)throw configError;
    return configStatus!==200?new Response(null,{status:configStatus}):Response.json(config);
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    cache.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(name.endsWith('.module.css'))return {};
      if(name==='./state-form')return {CalendarStateForm:()=>assert.fail('Staff calendar reader must not write')};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      if(path===resolve(web,'app/workspace/[schoolId]/calendar-event-capacity/form')){
        return {CapacityForm:({config:current}:{config:null|{revision:number}})=>
          createElement('p',{'data-form-revision':current?.revision??'not-visible'},'Existing capacity form')};
      }
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  type Query=Record<string,string|string[]|undefined>;
  const entry=load(resolve(web,'app/workspace/[schoolId]/calendar-event-capacity/[eventId]/page.tsx')) as {
    default:(request:{params:Promise<{schoolId:string;eventId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
  };
  return {calls,async render(query:Query={}){
    return renderToStaticMarkup(await entry.default({params:Promise.resolve({schoolId:school.id,eventId}),searchParams:Promise.resolve(query)}));
  },async renderPublication(query:Query=publicationQuery){
    const receipt=load(resolve(web,'app/workspace/[schoolId]/calendar-events/[eventId]/publication/page.tsx')) as typeof import('../app/workspace/[schoolId]/calendar-events/[eventId]/publication/page.tsx');
    return renderToStaticMarkup(await receipt.default({params:Promise.resolve({schoolId:school.id,eventId}),searchParams:Promise.resolve(query)}));
  },async renderCalendar(query:Query=calendarViewForTest){
    const list=load(resolve(web,'app/workspace/[schoolId]/calendar-events/page.tsx')) as typeof import('../app/workspace/[schoolId]/calendar-events/page.tsx');
    return renderToStaticMarkup(await list.default({params:Promise.resolve({schoolId:school.id}),searchParams:Promise.resolve(query)}));
  }};
}

test('an impossible same-day or late registration closing date is not displayed or passed to existing controls',async()=>{
  for(const [closesOn,enabled,role] of [[startsOn,true,'both'],['2026-12-16',false,'read']] as const){
    const f=fixture({role,config:{...defaultConfig,closesOn,enabled}});
    const html=await f.render();
    assert.match(html,regressionWarning);
    assert.match(html,/Synthetic published event/);
    assert.doesNotMatch(html,/Occupied seats|Capacity revision|Intake setting|Existing capacity form|No seat registration settings/);
    assert.deepEqual(f.calls,[member,caps,exact+'/context',exact]);
  }
});

test('legitimate paused and elapsed windows remain readable without inventing any permission or time-based inconsistency',async()=>{
  const f=fixture({config:{...defaultConfig,enabled:false,schoolToday:'2026-12-16'}});
  const html=await f.render();
  assert.match(html,/<dt>Occupied seats<\/dt><dd>17 of 32<\/dd>/);
  assert.match(html,/<dt>Intake setting<\/dt><dd>Disabled<\/dd>/);
  assert.match(html,/2026-12-01 to 2026-12-14/);
  assert.doesNotMatch(html,regressionWarning);
  assert.doesNotMatch(html,/Existing capacity form/);
  assert.deepEqual(f.calls,[member,caps,exact+'/context',exact]);
});

test('ordinary valid, never-configured, and management-only states retain their original forms and read scopes',async()=>{
  const both=fixture({role:'both'});
  const full=await both.render();
  assert.match(full,/data-form-revision="3"/);
  assert.match(full,/Enabled during the registration window/);
  assert.doesNotMatch(full,regressionWarning);
  const empty=fixture({config:noConfiguration});
  assert.match(await empty.render(),/No seat registration settings have been created/);
  const manage=fixture({role:'manage'});
  const write=await manage.render();
  assert.match(write,/data-form-revision="not-visible"/);
  assert.doesNotMatch(write,/No seat registration settings|Occupied seats|could not be verified/);
  assert.deepEqual(manage.calls,[member,caps,exact+'/context']);
});

test('role denial, wrong exact event identity, and denied settings remain fail-closed',async()=>{
  const foreign=fixture({context:{...event,eventId:id(3)}});
  await assert.rejects(foreign.render(),/Unexpected event capacity context/);
  assert.deepEqual(foreign.calls,[member,caps,exact+'/context']);
  const forbidden=fixture({configStatus:403});
  await assert.rejects(forbidden.render(),denied);
  const noRole=fixture({role:'none'});
  await assert.rejects(noRole.render(),denied);
  assert.deepEqual(noRole.calls,[member]);
});

function hrefFor(html:string,label:string){
  const href=html.match(new RegExp('href="([^"]+)"[^>]*>'+label+'</a>'))?.[1];
  assert.ok(href,'Missing link: '+label);
  return new URL(href.replaceAll('&amp;','&'),origin);
}

test('staff can return from exact event capacity to the original date window and paginated calendar',async()=>{
  const f=fixture({calendarRead:true}),list=await f.renderCalendar();
  const link=hrefFor(list,'Seat capacity for Synthetic published event');
  assert.equal(link.pathname,readRouteId);
  const inspected=await f.render(Object.fromEntries(link.searchParams));
  assert.ok(inspected.includes('<dt>Occupied seats</dt><dd>17 of 32</dd>'));
  const back=hrefFor(inspected,'Back to school calendar');
  assert.equal(back.pathname,calendarHref);
  assert.deepEqual(Object.fromEntries(back.searchParams),calendarView);
  assert.match(inspected,/Open another known event/);
  assert.deepEqual(f.calls,[member,calendar,caps,member,caps,exact+'/context',exact]);
  const returned=await f.renderCalendar(Object.fromEntries(back.searchParams));
  assert.match(returned,/Synthetic published event/);
  assert.deepEqual(f.calls.slice(7),[member,calendar,caps]);
});

test('calendar return hints never grant calendar access or affect authoritative exact capacity',async()=>{
  const hints={calendarFrom:calendarView.from,calendarTo:calendarView.to,calendarAfter:calendarView.after};
  const capacityOnly=fixture();
  assert.doesNotMatch(await capacityOnly.render(hints),/Back to school calendar/);
  assert.deepEqual(capacityOnly.calls,[member,caps,exact+'/context',exact]);
  for(const query of [{},{...hints,calendarFrom:['2026-12-14','2026-12-15']},
    {...hints,calendarTo:'2025-01-01'},{...hints,calendarAfter:eventId}]){
    const f=fixture({calendarRead:true});
    const html=await f.render(query);
    assert.doesNotMatch(html,/Back to school calendar/);
    assert.match(html,/Occupied seats|Open another known event/);
    assert.deepEqual(f.calls,[member,caps,exact+'/context',exact]);
  }
});

function navigation(markup:string,label:string){
  const path=markup.match(new RegExp('href="([^"]+)">'+label+'<[/]a>'))?.[1];
  assert.ok(path,'Missing '+label);
  return new URL(path.replaceAll('&amp;','&'),origin);
}

test('a checked current publication can open and return from only the same authorized event capacity',async()=>{
  for(const role of ['read','manage'] as const){
    const f=fixture({role,calendarRead:true});
    const receipt=await f.renderPublication();
    const seat=navigation(receipt,'Open seat capacity for this event');
    assert.equal(seat.pathname,readRouteId);
    assert.deepEqual(Object.fromEntries(seat.searchParams),capacityQuery);
    assert.deepEqual(f.calls.splice(0),[member,calendar,caps]);
    assert.doesNotMatch(receipt,/Occupied seats|Existing capacity form/);
    const view=await f.render(Object.fromEntries(seat.searchParams));
    const back=navigation(view,'Back to event publication check');
    assert.equal(back.pathname,publicationHref);
    assert.deepEqual(Object.fromEntries(back.searchParams),publicationQuery);
    assert.equal(view.includes('Occupied seats'),role==='read');
    assert.equal(view.includes('Existing capacity form'),role==='manage');
    assert.deepEqual(f.calls.splice(0),[member,caps,calendar,exact+'/context',...(role==='read'?[exact]:[])]);
    assert.match(await f.renderPublication(Object.fromEntries(back.searchParams)),/Published at revision 2/);
  }
});

test('capacity handoff is withheld when the publication or independent capability is not verified',async()=>{
  const without=fixture({role:'none',calendarRead:true});
  assert.doesNotMatch(await without.renderPublication(),/Open seat capacity/);
  assert.deepEqual(without.calls,[member,calendar]);
  for(const reply of [
    (flags:Capability)=>Response.json({...flags,canReadCapacity:false}),
    (flags:Capability)=>Response.json({...flags,schoolToday:startsOn}),
    (flags:Capability)=>Response.json(flags,{status:206}),
    (flags:Capability)=>Response.json(flags,{headers:{'Content-Range':'items 0-0/2'}}),
    ()=>new Response(null,{status:403}),
  ]){
    const f=fixture({calendarRead:true,capabilityReply:reply});
    assert.match(await f.renderPublication(),/Published at revision 2/);
    assert.doesNotMatch(await f.renderPublication(),/Open seat capacity/);
    assert.deepEqual(f.calls,[member,calendar,caps,member,calendar,caps]);
  }
  for(const row of [{...published,state:'CANCELLED'},{...published,revision:3}]){
    const f=fixture({calendarRead:true,publicationReply:()=>Response.json([row])});
    assert.doesNotMatch(await f.renderPublication(),/Open seat capacity/);
    assert.deepEqual(f.calls,[member,calendar]);
  }
});

test('capacity handoff re-proves the observed publication and rejects replacement, partial or lost access before seat data',async()=>{
  for(const reply of [
    ()=>Response.json([{...published,revision:3}]),
    ()=>Response.json([{...published,state:'CANCELLED'}]),
    ()=>Response.json([{...published,id:id(3)}]),
    ()=>Response.json([published],{status:206}),
  ]){
    const f=fixture({calendarRead:true,publicationReply:reply});
    const view=await f.render(capacityQuery);
    assert.match(view,/No seat details are shown/);
    assert.doesNotMatch(view,/Occupied seats|Existing capacity form|Capacity revision/);
    const back=navigation(view,'Back to event publication check');
    assert.equal(back.pathname,publicationHref);
    assert.deepEqual(Object.fromEntries(back.searchParams),publicationQuery);
    assert.deepEqual(f.calls,[member,caps,calendar]);
  }
  const dateChanged=fixture({calendarRead:true,context:{...event,startsOn:'2026-12-16'}});
  assert.match(await dateChanged.render(capacityQuery),/No seat details are shown/);
  assert.deepEqual(dateChanged.calls,[member,caps,calendar,exact+'/context']);
  const elapsed=fixture({calendarRead:true,capabilityReply:flags=>Response.json({...flags,schoolToday:startsOn})});
  assert.match(await elapsed.render(capacityQuery),/No seat details are shown/);
  assert.deepEqual(elapsed.calls,[member,caps]);
  const revoked=fixture({calendarRead:true,capabilityReply:flags=>Response.json({...flags,canReadCapacity:false})});
  await assert.rejects(revoked.render(capacityQuery),error=>error===denied);
  assert.deepEqual(revoked.calls,[member,caps]);
  const calendarLost=fixture();
  await assert.rejects(calendarLost.render(capacityQuery),error=>error===denied);
  assert.deepEqual(calendarLost.calls,[member,caps]);
  const forged=fixture({calendarRead:true});
  assert.match(await forged.render({...capacityQuery,publicationRevision:'1'}),/No seat details are shown/);
  assert.deepEqual(forged.calls,[member,caps,calendar]);
  for(const query of [{...capacityQuery,publicationRevision:['2','3']},{...capacityQuery,return:'https://elsewhere.example'},
    {publicationOn:startsOn}, {...capacityQuery,publicationOn:'2026-02-30'}]){
    const f=fixture({calendarRead:true});
    await assert.rejects(f.render(query),error=>error===denied);
    assert.deepEqual(f.calls,[]);
  }
});

test('staff returns from exact publication to the original date-window page, including a spanning event',async()=>{
  const source={...calendarView,from:'2026-12-16'};
  const span={...published,endsOn:'2026-12-18'};
  const f=fixture({role:'none',calendarRead:true,calendarViewForTest:source,listReply:()=>Response.json([span]),
    publicationReply:()=>Response.json([span])});
  const list=await f.renderCalendar();
  const check=hrefFor(list,'Check publication for Synthetic published event');
  assert.equal(check.pathname,publicationHref);
  assert.deepEqual(Object.fromEntries(check.searchParams),{
    ...publicationQuery,calendarFrom:source.from,calendarTo:source.to,calendarAfter:source.after,
  });
  const receipt=await f.renderPublication(Object.fromEntries(check.searchParams));
  assert.match(receipt,/Published at revision 2/);
  const back=navigation(receipt,'Back to previous calendar view');
  assert.equal(back.pathname,calendarHref);
  assert.deepEqual(Object.fromEntries(back.searchParams),source);
  const again=navigation(receipt,'Check this event again');
  assert.equal(again.href,check.href);
  assert.match(await f.renderCalendar(Object.fromEntries(back.searchParams)),/Synthetic published event/);
  assert.deepEqual(f.calls,[member,calendar,member,calendar,member,calendar]);
});

test('exact publication retry retains authorized navigation on an outage; malformed hints cannot widen the read',async()=>{
  const source={calendarFrom:calendarView.from,calendarTo:calendarView.to,calendarAfter:calendarView.after};
  let partial=true;
  const f=fixture({role:'none',calendarRead:true,publicationReply:()=>Response.json([published],{status:partial?206:200})});
  const unknown=await f.renderPublication({...publicationQuery,...source});
  assert.doesNotMatch(unknown,/Synthetic published event|Published at revision 2/);
  assert.deepEqual(Object.fromEntries(navigation(unknown,'Back to previous calendar view').searchParams),calendarView);
  const retry=navigation(unknown,'Retry this exact event check');
  assert.equal(retry.pathname,publicationHref);
  assert.deepEqual(Object.fromEntries(retry.searchParams),{...publicationQuery,...source});
  partial=false;
  assert.match(await f.renderPublication(Object.fromEntries(retry.searchParams)),/Published at revision 2/);
  assert.deepEqual(f.calls,[member,calendar,member,calendar]);

  for(const hint of [{...source,calendarFrom:[source.calendarFrom,source.calendarFrom]},
    {...source,calendarAfter:eventId},{...source,calendarTo:'2026-12-11'},
    {...source,calendarFrom:'2026-11-01',calendarTo:'2026-11-30'},
    {...source,calendarFrom:'https://elsewhere.example/'}]){
    const exact=fixture({role:'none',calendarRead:true});
    const current=await exact.renderPublication({...publicationQuery,...hint});
    assert.match(current,/Published at revision 2/);
    assert.doesNotMatch(current,/Back to previous calendar view|elsewhere\.example/);
    assert.deepEqual(Object.fromEntries(navigation(current,'Back to calendar for this date').searchParams),{from:startsOn,to:startsOn});
    assert.deepEqual(Object.fromEntries(navigation(current,'Check this event again').searchParams),publicationQuery);
    assert.deepEqual(exact.calls,[member,calendar]);
  }
  const noCalendar=fixture({role:'none'});
  await assert.rejects(noCalendar.renderPublication({...publicationQuery,...source}),error=>error===denied);
  assert.deepEqual(noCalendar.calls,[member]);
});

test('staff can retry the same publication-bound capacity read after settings become temporarily unavailable',async()=>{
  for(const configFailure of [{configStatus:429},{configStatus:503},{configError:new DOMException('Synthetic timeout','TimeoutError')}]){
    const f=fixture({role:'both',calendarRead:true,...configFailure});
    const html=await f.render(capacityQuery);
    assert.match(html,/Seat details could not be loaded/);
    assert.doesNotMatch(html,/Synthetic published event|Occupied seats|Capacity revision|Existing capacity form|No seat registration settings have been created/);
    assert.deepEqual(f.calls,[member,caps,calendar,exact+'/context',exact]);
    const retry=hrefFor(html,'Retry this exact event');
    assert.equal(retry.pathname,readRouteId);
    assert.deepEqual(Object.fromEntries(retry.searchParams),capacityQuery);
    assert.equal(hrefFor(html,'Back to event publication check').pathname,publicationHref);
    const recovered=fixture({role:'both',calendarRead:true});
    assert.match(await recovered.render(Object.fromEntries(retry.searchParams)),/17 of 32/);
    assert.deepEqual(recovered.calls,[member,caps,calendar,exact+'/context',exact]);
  }
});

test('unavailable capacity context preserves only authorized calendar return hints and does not read settings',async()=>{
  const hint={calendarFrom:calendarView.from,calendarTo:calendarView.to,calendarAfter:calendarView.after};
  const f=fixture({contextStatus:503,calendarRead:true});
  const html=await f.render({...hint,untrusted:'discard'});
  const retry=hrefFor(html,'Retry this exact event');
  assert.equal(retry.pathname,readRouteId);
  assert.deepEqual(Object.fromEntries(retry.searchParams),hint);
  assert.deepEqual(Object.fromEntries(hrefFor(html,'Back to school calendar').searchParams),calendarView);
  assert.doesNotMatch(html,/Occupied seats|Existing capacity form/);
  assert.deepEqual(f.calls,[member,caps,exact+'/context']);
  const manage=fixture({contextStatus:503,role:'manage'});
  const manageHtml=await manage.render(hint);
  assert.equal(hrefFor(manageHtml,'Retry this exact event').href,origin+readRouteId);
  assert.doesNotMatch(manageHtml,/Back to school calendar|Existing capacity form/);
  assert.deepEqual(manage.calls,[member,caps,exact+'/context']);
});


test('only recognized transport interruption offers same-scope retry; unexpected TypeErrors propagate',async()=>{
  const hint={calendarFrom:calendarView.from,calendarTo:calendarView.to,calendarAfter:calendarView.after};
  const network=new TypeError('fetch failed',{cause:Object.assign(new Error('Synthetic socket detail'),{code:'UND_ERR_SOCKET'})});
  const aborted=new DOMException('Synthetic abort detail','AbortError');
  for(const failure of [network,aborted]){
    const context=fixture({calendarRead:true,role:'both',contextError:failure});
    const contextHtml=await context.render(hint);
    assert.match(contextHtml,/Seat details could not be loaded/);
    assert.doesNotMatch(contextHtml,/Synthetic (socket|abort) detail|Synthetic published event|Occupied seats|Existing capacity form/);
    assert.deepEqual(Object.fromEntries(hrefFor(contextHtml,'Retry this exact event').searchParams),hint);
    assert.deepEqual(Object.fromEntries(hrefFor(contextHtml,'Back to school calendar').searchParams),calendarView);
    assert.deepEqual(context.calls,[member,caps,exact+'/context']);

    const settings=fixture({calendarRead:true,role:'both',configError:failure});
    const settingsHtml=await settings.render(capacityQuery);
    const retry=hrefFor(settingsHtml,'Retry this exact event');
    assert.equal(retry.pathname,readRouteId);
    assert.deepEqual(Object.fromEntries(retry.searchParams),capacityQuery);
    assert.doesNotMatch(settingsHtml,/Synthetic published event|Occupied seats|Existing capacity form/);
    assert.deepEqual(settings.calls,[member,caps,calendar,exact+'/context',exact]);
    const ready=fixture({role:'both',calendarRead:true});
    assert.match(await ready.render(Object.fromEntries(retry.searchParams)),/17 of 32/);
    assert.deepEqual(ready.calls,settings.calls);
  }
  for(const error of [new TypeError('Synthetic implementation error'),new TypeError('fetch failed')]){
    for(const where of ['contextError','configError'] as const){
      const f=fixture({calendarRead:true,role:'both',[where]:error});
      await assert.rejects(f.render(capacityQuery),(cause:unknown)=>cause===error);
      assert.deepEqual(f.calls,[member,caps,calendar,exact+'/context',...(where==='configError'?[exact]:[])]);
    }
  }
});
