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

const web = fileURLToPath(new URL('../', import.meta.url));
const requireExternal = createRequire(import.meta.url);
const school = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const otherSchool = '6a4eab2a-9cf3-452f-a719-8ff70e72e4a1';
const calendarPath = '/api/v1/schools/' + school + '/my-calendar';
const noSchool = new Error('Synthetic Next not-found');
const signIn = new Error('Synthetic Next sign-in redirect');
const token = 'synthetic-member-session';
type Query = Record<string, string | string[] | undefined>;

const closure={id:'b88ac8bf-6223-4fcf-87ce-000000000001',kind:'CLOSURE',title:'Synthetic school closure',
  startsOn:'2025-09-04',endsOn:'2025-09-04',classLabel:null,section:null};
const ownPath='/api/v1/schools/'+school+'/my-student';
const closurePath=calendarPath+'/closures/'+closure.id;
const verifiedClosure={id:closure.id,scope:'SCHOOL_WIDE',startsOn:closure.startsOn,endsOn:closure.endsOn};
const ownerProof=()=>Response.json({displayName:'Synthetic private learner label'});
const calendarEvent={...closure,id:'b88ac8bf-6223-4fcf-87ce-000000000020',kind:'EVENT',title:'Synthetic calendar meeting'};
const calendarCaps='/api/v1/schools/'+school+'/calendar-event-registration/capabilities';
const ownSeatPath=calendarPath+'/events/'+calendarEvent.id+'/registration';
function fixture({
  signedIn = true, session = token, status = 200, calendar, own = () => new Response(null,{status:404}),
  exact = () => new Response(null,{status:404}), registrationRole, linkedChildren, linkedPoint,
}: {
  signedIn?:boolean; session?:string; status?:number; calendar?:()=>Response; own?:()=>Response; exact?:()=>Response;
  registrationRole?:'self'|'guardian'; linkedChildren?:(after:string|null)=>Response; linkedPoint?:(child:string)=>Response;
} = {}) {
  const requests: string[] = [];
  const modules = new Map<string, Record<string, unknown>>();
  const fetchFixture: typeof fetch = async (input, init) => {
    assert.ok(input instanceof URL);
    assert.equal(input.origin, 'http://127.0.0.1:8080');
    assert.ok(init);
    assert.equal(init.method, 'GET');
    assert.equal(init.cache, 'no-store');
    assert.equal(new Headers(init.headers).get('Authorization'), 'Bearer ' + session);
    requests.push(input.pathname + input.search);
    if (input.pathname === '/api/v1/me/schools') return Response.json([{id:school,slug:'orchard',displayName:'Synthetic school',permissions:[]}]);
    if (input.pathname === ownPath) {
      assert.equal(input.search,'');
      return own();
    }
    if (input.pathname === closurePath) {
      assert.equal(input.search,'');
      return exact();
    }
    if (linkedChildren && input.pathname === '/api/v1/schools/' + school + '/my-children')
      return linkedChildren(input.searchParams.get('after'));
    const linked = /^\/children\/([0-9a-f-]+)\/closures\/([0-9a-f-]+)$/.exec(input.pathname.slice(calendarPath.length));
    if (linked && linkedPoint) { assert.equal(input.search, ''); return linkedPoint(linked[1]); }
    if (input.pathname === calendarCaps && registrationRole) {
      return Response.json({canReadCapacity:false,canManageCapacity:false,canRegisterSelf:registrationRole==='self',
        canReadLinkedChildren:registrationRole==='guardian',schoolToday:'2025-09-04'});
    }
    if (input.pathname === ownSeatPath && registrationRole==='self') {
      // The authorized native exact seat GET is a private no-store response.
      return Response.json({enabled:true,accepting:true,seatAvailable:true,canRegister:true,canCancel:false,
        opensOn:'2025-09-01',closesOn:'2025-09-04',schoolToday:'2025-09-04',registration:null},
      {headers:{'Cache-Control':'no-store'}});
    }
    assert.equal(input.pathname, calendarPath);
    if (status !== 200) return new Response(null,{status});
    return calendar?.()??Response.json([closure]);
  };

  // Actual calendar route, frame, signedSchool membership check, API paths and
  // validators; synthetic host bindings for Next, session cookie and fetch.
  function load(file: string): Record<string, unknown> {
    const cached = modules.get(file);
    if (cached) return cached;
    const output = ts.transpileModule(readFileSync(file,'utf8'), {
      fileName:file, reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'},
    });
    assert.deepEqual(output.diagnostics,[]);
    const module = {exports:{}};
    modules.set(file,module.exports);
    const imports = (path:string): unknown => {
      if (path === 'server-only') return {};
      if (path === 'next/navigation') return {
        notFound: () => { throw noSchool; },
        redirect: (to:string) => { assert.equal(to,'/workspace'); throw signIn; },
      };
      if (path === 'next/link') return ({children, href, className}: {children?:ReactNode;href:string;className?:string}) =>
        createElement('a',{href,className},children);
      if (path === './confirmation') return {EventSeatConfirmation:()=>null};
      if (path.endsWith('.module.css')) return { panel:'panel',form:'form',results:'results',eventList:'event-list',event:'event',closure:'closure' };
      if (!path.startsWith('.')) return requireExternal(path);
      const resolved = resolve(dirname(file),path);
      if (resolved === resolve(web,'lib/auth')) return {
        sessionToken: async () => signedIn ? session : null,
        key: () => Buffer.alloc(32,47),
      };
      return load([resolved,resolved + '.ts',resolved + '.tsx'].find(existsSync) ?? resolved);
    };
    compileFunction(output.outputText,['require','module','exports','fetch','process'],{filename:file})(
      imports,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}},
    );
    return module.exports;
  }

  const route = load(resolve(web,'app/workspace/[schoolId]/my-calendar/page.tsx')) as {
    default:(props:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
  };
  return {
    requests,
    async render(query:Query, schoolId = school) {
      return renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(query)}));
    },
    async renderRegistration(query:Query) {
      const registration = load(resolve(web,'app/workspace/[schoolId]/my-calendar/registration/page.tsx')) as typeof route;
      return renderToStaticMarkup(await registration.default({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(query)}));
    },
    async renderLinkedClosure(query:Query, schoolId = school) {
      const point = load(resolve(web,'app/workspace/[schoolId]/my-calendar/linked-closure/page.tsx')) as typeof route;
      return renderToStaticMarkup(await point.default({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(query)}));
    },
    async renderClosure(query:Query, schoolId = school) {
      const point = load(resolve(web,'app/workspace/[schoolId]/my-calendar/closure/page.tsx')) as typeof route;
      return renderToStaticMarkup(await point.default({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(query)}));
    },
  };
}

function field(html: string, name: 'from' | 'to') {
  const control = html.match(new RegExp('<input\\b[^>]*\\bname="' + name + '"[^>]*>'));
  assert.ok(control,'missing ' + name + ' input');
  return control[0].match(/\bvalue="([^"]*)"/)?.[1];
}

test('reversed and overlong ranges retain both valid dates, show feedback, and make no calendar request', async () => {
  for (const [from,to] of [['2025-09-03','2025-09-02'],['2024-02-29','2025-03-02']]) {
    const {render,requests} = fixture();
    const html = await render({from,to});
    assert.match(html,/role="alert">Choose two valid dates in order/);
    assert.equal(field(html,'from'),from);
    assert.equal(field(html,'to'),to);
    assert.deepEqual(requests,['/api/v1/me/schools']);
    assert.doesNotMatch(html,/Published calendar dates/);
  }
});

test('missing, malformed, mixed, duplicate and out-of-bounds date input cannot fill a control or request data', async () => {
  for (const from of [undefined, '2025-02-29', '1899-12-31', '"<invalid>"', ['2025-09-03','2025-09-04']]) {
    const {render,requests} = fixture();
    const html = await render({from,to:'2025-09-30'});
    assert.equal(field(html,'from'),undefined);
    assert.equal(field(html,'to'),'2025-09-30');
    assert.match(html,/role="alert">Choose two valid dates/);
    assert.deepEqual(requests,['/api/v1/me/schools']);
    assert.doesNotMatch(html,/Published calendar dates|invalid&gt;/);
  }
});

test('blank navigation does not retain dates from a previous request, and invalid cursor never becomes a valid read', async () => {
  const {render,requests} = fixture();
  const badCursor = await render({from:'2025-09-03',to:'2025-09-30',after:'invalid-cursor'});
  assert.equal(field(badCursor,'from'),'2025-09-03');
  assert.equal(field(badCursor,'to'),'2025-09-30');
  assert.doesNotMatch(badCursor,/Published calendar dates|invalid-cursor/);
  const blank = await render({});
  assert.equal(field(blank,'from'),undefined);
  assert.equal(field(blank,'to'),undefined);
  assert.doesNotMatch(blank,/role="alert"|Published calendar dates/);
  assert.deepEqual(requests,['/api/v1/me/schools','/api/v1/me/schools']);
});

test('an exact chosen range makes one scoped no-store request and preserves disabled calendar handling', async () => {
  for (const status of [200,403]) {
    const {render,requests} = fixture({status});
    const html = await render({from:'2025-09-03',to:'2025-09-30'});
    assert.equal(field(html,'from'),'2025-09-03');
    assert.equal(field(html,'to'),'2025-09-30');
    if (status === 200) assert.match(html,/Synthetic school closure/);
    else assert.match(html,/role="status">The school calendar is not available/);
    assert.deepEqual(requests,['/api/v1/me/schools',calendarPath + '?from=2025-09-03&to=2025-09-30&limit=25',
      ...(status === 200 ? [ownPath] : [])]);
  }
});

test('anonymous and foreign-school requests cannot reach calendar data or the rendered form', async () => {
  const anonymous = fixture({signedIn:false});
  const dates = {from:'2025-09-03',to:'2025-09-30'};
  await assert.rejects(anonymous.render(dates),(error) => error === signIn);
  assert.deepEqual(anonymous.requests,[]);
  const foreign = fixture();
  await assert.rejects(foreign.render(dates,otherSchool),(error) => error === noSchool);
  assert.deepEqual(foreign.requests,['/api/v1/me/schools']);
});

test('an incomplete or temporary published calendar page reveals no closure or event and retries the same date/cursor',async()=>{
  const after='b88ac8bf-6223-4fcf-87ce-000000000000';
  const dates={from:'2025-09-03',to:'2025-09-30',after};
  const variants:ResponseInit[]=[{status:202},{status:206},{headers:{'Content-Range':'items 0-0/2'}},
    {headers:{'Content-Type':'text/plain'}}];
  for(const calendar of [...variants.flatMap(init=>[()=>Response.json([],init),()=>Response.json([closure],init),
    ()=>Response.json([{...closure,kind:'EVENT',title:'Synthetic event'}],init)]),
    ()=>new Response(null,{status:503}),()=>new Response(null,{status:429})]){
    const f=fixture({calendar});
    const html=await f.render(dates);
    assert.match(html,/Published calendar dates could not be verified/);
    assert.doesNotMatch(html,/Synthetic school closure|Synthetic event|No published calendar dates|View registration|Verify published closure|Next page/);
    const href=html.match(/href="([^"]+)"[^>]*>Retry this calendar page/);
    assert.ok(href);
    const retry=new URL(href[1].replaceAll('&amp;','&'),'http://127.0.0.1:8080');
    assert.equal(retry.pathname,'/workspace/'+school+'/my-calendar');
    assert.deepEqual(Object.fromEntries(retry.searchParams),dates);
    assert.deepEqual(f.requests,['/api/v1/me/schools',calendarPath+'?from='+dates.from+'&to='+dates.to+'&limit=25&after='+after]);
  }
  assert.match(await fixture().render(dates),/Synthetic school closure/);
  assert.match(await fixture({calendar:()=>Response.json([])}).render(dates),/No published calendar dates are available/);
});

test('closure selector requires explicit school-wide provenance and complete separate self proof',async()=>{
  const dates={from:'2025-09-03',to:'2025-09-30'};
  for(const row of [{...closure,classLabel:'Fixture class',section:'A'},{...closure,classLabel:undefined}]) {
    const f=fixture({own:ownerProof,calendar:()=>Response.json([row])});
    assert.doesNotMatch(await f.render(dates),/Verify published closure/);
    assert.ok(!f.requests.includes(ownPath));
  }
  for(const own of [()=>new Response(null,{status:404}),()=>Response.json({displayName:'Partial'},{status:206}),
    ()=>Response.json({displayName:'Ranged'},{headers:{'Content-Range':'items 0-0/2'}})]) {
    const f=fixture({own});
    const html=await f.render(dates);
    assert.match(html,/Synthetic school closure/);
    assert.doesNotMatch(html,/Verify published closure/);
    assert.ok(f.requests.includes(ownPath));
    assert.ok(!f.requests.includes(closurePath));
  }
});

test('exact self closure click retains scope, rejects mismatched or partial evidence, and never says the school is open',async()=>{
  const dates={from:'2025-09-03',to:'2025-09-30',after:'b88ac8bf-6223-4fcf-87ce-000000000000'};
  const parent='/api/v1/me/schools';
  const noStore={'Cache-Control':'no-store'};
  let proof=ownerProof;
  let exact=()=>Response.json(verifiedClosure,{headers:noStore});
  const f=fixture({own:()=>proof(),exact:()=>exact()});
  const list=await f.render(dates);
  const href=list.match(/href="([^"]+)">\s*Verify published closure\s*<[/]a>/)?.[1];
  assert.ok(href&&!href.includes(closure.id));
  assert.doesNotMatch(list,/Synthetic private learner label/);
  assert.deepEqual(f.requests.splice(0),[parent,calendarPath+'?from='+dates.from+'&to='+dates.to+'&limit=25&after='+dates.after,ownPath]);
  const point=new URL(href,'https://fixture.example');
  assert.equal(point.pathname,'/workspace/'+school+'/my-calendar/closure');
  assert.deepEqual([...point.searchParams.keys()],['selection']);
  const query={selection:point.searchParams.get('selection')!};

  const result=await f.renderClosure(query);
  assert.match(result,/School-wide closure verified/);
  assert.match(result,/<time dateTime="2025-09-04">2025-09-04<\/time>/i);
  assert.doesNotMatch(result,/Synthetic school closure|Synthetic private learner label|Download|Register/);
  assert.ok(!result.includes(closure.id));
  assert.deepEqual(f.requests.splice(0),[parent,ownPath,closurePath,ownPath]);
  const back=result.match(/href="([^"]+)">Back to school calendar<[/]a>/)?.[1];
  assert.ok(back);
  assert.deepEqual(Object.fromEntries(new URL(back.replaceAll('&amp;','&'),'https://fixture.example').searchParams),dates);

  for(const reply of [()=>new Response(null,{status:404}),
    ()=>Response.json(verifiedClosure,{status:206,headers:noStore}),
    ()=>Response.json(verifiedClosure,{headers:{...noStore,'Content-Range':'items 0-0/2'}}),
    ()=>Response.json({...verifiedClosure,scope:'RECORDED_CLASS'},{headers:noStore}),
    ()=>Response.json({...verifiedClosure,id:dates.after},{headers:noStore}),
    ()=>Response.json({...verifiedClosure,endsOn:'2025-09-05'},{headers:noStore}),
    ()=>Response.json(verifiedClosure)]) {
    exact=reply;
    const blocked=await f.renderClosure(query);
    assert.match(blocked,/Closure record could not be verified/);
    assert.match(blocked,/does not tell you whether the school is open/);
    assert.doesNotMatch(blocked,/<time|School-wide closure verified|Synthetic private learner label/);
    const retry=blocked.match(/href="([^"]+)">Retry this closure<[/]a>/)?.[1];
    assert.equal(retry,href);
    assert.deepEqual(f.requests.splice(0),[parent,ownPath,closurePath]);
  }

  exact=()=>Response.json(verifiedClosure,{headers:noStore});
  assert.match(await f.renderClosure(query),/School-wide closure verified/);
  assert.deepEqual(f.requests.splice(0),[parent,ownPath,closurePath,ownPath]);
  let active=0;
  proof=()=>++active===1?ownerProof():new Response(null,{status:404});
  await assert.rejects(f.renderClosure(query),noSchool);
  assert.deepEqual(f.requests.splice(0),[parent,ownPath,closurePath,ownPath]);
  proof=ownerProof;
  await assert.rejects(f.renderClosure({selection:closure.id}),noSchool);
  assert.deepEqual(f.requests.splice(0),[]);
  await assert.rejects(f.renderClosure(query,otherSchool),noSchool);
  assert.deepEqual(f.requests,[parent]);
  const other=fixture({session:'synthetic-other-learner-session',own:ownerProof});
  await assert.rejects(other.renderClosure(query),noSchool);
  assert.deepEqual(other.requests,[parent]);
});

const datedWindow={from:'2025-09-04',to:'2025-09-06',after:'b88ac8bf-6223-4fcf-87ce-000000000019'};
const scopedCalendar=calendarPath+'?from='+datedWindow.from+'&to='+datedWindow.to+'&limit=25&after='+datedWindow.after;

test('a valid published day cannot hide a row outside the inclusive school-local window',async()=>{
  const afterWindow={...calendarEvent,id:'b88ac8bf-6223-4fcf-87ce-000000000021',startsOn:'2025-09-07',endsOn:'2025-09-08'};
  const reversed={...afterWindow,startsOn:'2025-09-05',endsOn:'2025-09-04'};
  for(const invalid of [afterWindow,reversed]){
    const f=fixture({registrationRole:'self',calendar:()=>Response.json([calendarEvent,invalid])});
    const html=await f.render(datedWindow);
    assert.match(html,/Published calendar dates could not be verified/);
    assert.doesNotMatch(html,/Synthetic calendar meeting|View registration|No published calendar dates/);
    const retry=html.match(/href="([^"]+)"[^>]*>Retry this calendar page/)?.[1];assert.ok(retry);
    assert.deepEqual(Object.fromEntries(new URL(retry.replaceAll('&amp;','&'),'https://fixture.test').searchParams),datedWindow);
    assert.deepEqual(f.requests,['/api/v1/me/schools',scopedCalendar]);
  }
  const crossing={...calendarEvent,startsOn:'2025-09-02'};
  const good=fixture({registrationRole:'self',calendar:()=>Response.json([crossing])});
  assert.match(await good.render(datedWindow),/Synthetic calendar meeting/);
});

test('signed calendar continuation does not show event or seats from a nonadvancing or reordered calendar response',async()=>{
  const stale={...calendarEvent,id:datedWindow.after,title:'Synthetic stale event'};
  const later={...calendarEvent,id:'b88ac8bf-6223-4fcf-87ce-000000000021'};
  for (const registrationRole of ['self','guardian'] as const) {
    let wire:unknown[]=[calendarEvent];
    const f=fixture({registrationRole,calendar:()=>Response.json(wire)});
    const listing=await f.render(datedWindow);
    const href=listing.match(/href="([^"]+)"\s+aria-label="View registration for Synthetic calendar meeting"/)?.[1];
    assert.ok(href);
    const selection=new URL(href,'https://fixture.test').searchParams.get('selection');assert.ok(selection);
    // Reuse the stock list's sealed selection; self must use the sealed exact seat-view link.
    const options=await f.renderRegistration({selection});
    assert.match(options,/Synthetic calendar meeting/);
    const own=options.match(/href="([^"]+)"[^>]*>View my seat/)?.[1];
    const continued=registrationRole==='self'&&own?new URL(own,'https://fixture.test').searchParams.get('selection'):selection;
    assert.ok(continued);
    if(registrationRole==='self')assert.ok(own);
    for(const contaminated of [[stale,calendarEvent],[later,calendarEvent]]){
      wire=contaminated;f.requests.length=0;
      const blocked=await f.renderRegistration({selection:continued});
      assert.match(blocked,/Published calendar dates could not be verified/);
      assert.doesNotMatch(blocked,/Synthetic calendar meeting|Synthetic stale event|Choose a linked child|My seat|Review registration/);
      const retry=blocked.match(/href="([^"]+)"[^>]*>Retry this event check/)?.[1];assert.ok(retry);
      assert.equal(new URL(retry,'https://fixture.test').searchParams.get('selection'),continued);
      assert.deepEqual(f.requests,['/api/v1/me/schools',calendarCaps,scopedCalendar]);
    }
    wire=[calendarEvent];f.requests.length=0;
    const resumed=await f.renderRegistration({selection:continued});
    assert.match(resumed,/Synthetic calendar meeting/);
    if (registrationRole==='self') {
      assert.match(resumed,/Seats available now/);
      assert.match(resumed,/Review registration/);
      assert.doesNotMatch(resumed,/Choose a linked child|Confirm registration/);
    } else {
      assert.match(resumed,/Choose a linked child/);
      assert.doesNotMatch(resumed,/Seats available now|Review registration|Confirm registration/);
    }
    assert.deepEqual(f.requests,['/api/v1/me/schools',calendarCaps,scopedCalendar,...(own?[ownSeatPath]:[])]);
  }
});

test('published calendar dates distinguish verified school and class closure scope from absent audience fields',async()=>{
  const dates={from:'2025-09-03',to:'2025-09-30'};
  const parent='/api/v1/me/schools';
  const query=calendarPath+'?from='+dates.from+'&to='+dates.to+'&limit=25';
  const titles=['Synthetic school closure','Synthetic class closure','Synthetic closure with omitted audience',
    'Synthetic closure missing both audience fields'];
  const rows=[
    closure,
    {...closure,id:closure.id.slice(0,-1)+'2',title:titles[1],classLabel:'Fixture class',section:'B'},
    {...closure,id:closure.id.slice(0,-1)+'3',title:titles[2],classLabel:undefined},
    {...closure,id:closure.id.slice(0,-1)+'4',title:titles[3],classLabel:undefined,section:undefined},
  ];
  const f=fixture({own:ownerProof,calendar:()=>Response.json(rows)});
  const html=await f.render(dates);
  const cards=Object.fromEntries([...html.matchAll(/<li[^>]*>.*?<h3>([^<]+)<\/h3>(.*?)<\/li>/g)].map(([,title,content])=>[title,content]));
  assert.match(cards[titles[0]],/School-wide.*Attendance marking is closed.*Verify published closure/);
  assert.match(cards[titles[1]],/Fixture class · Section B.*Attendance marking is closed/);
  assert.doesNotMatch(cards[titles[1]],/Verify published closure/);
  for(const title of titles.slice(2)){
    assert.match(cards[title],/2025-09-04.*Audience could not be verified/);
    assert.doesNotMatch(cards[title],/School-wide|Attendance marking is closed|Verify published closure|Check closure for a linked child/);
  }
  assert.doesNotMatch(html,/Synthetic private learner label/);
  assert.deepEqual(f.requests,[parent,query,ownPath]);
  const unknown=fixture({own:ownerProof,calendar:()=>Response.json(rows.slice(2))});
  const body=await unknown.render(dates);
  assert.match(body,/Synthetic closure missing both audience fields/);
  assert.doesNotMatch(body,/Verify published closure|Attendance marking is closed/);
  assert.deepEqual(unknown.requests,[parent,query]);
});

function controlHref(html: string, text: string) {
  const match = [...html.matchAll(/<a\b[^>]*\bhref="([^"]+)"[^>]*>([^<]+)<\/a>/g)]
    .find((link) => link[2] === text);
  assert.ok(match, 'Missing the expected exact calendar action: ' + text);
  return new URL(match[1].replaceAll('&amp;', '&'), 'http://127.0.0.1:3024');
}
function choiceOf(href: URL) {
  const selection = href.searchParams.get('selection');
  assert.ok(selection);
  assert.equal(href.searchParams.size, 1);
  return { selection };
}
const linkedClosureCalendar = (cursor: string) =>
  calendarPath + '?from=2025-09-03&to=2025-09-30&limit=25&after=' + cursor;
const classClosure = {...closure, id:'b88ac8bf-6223-4fcf-87ce-000000000004',
  title:'Synthetic recorded class closure', classLabel:'Fictional 1', section:'R'};
const earlierClosure = 'b88ac8bf-6223-4fcf-87ce-000000000002';
const linkedRange = { from: '2025-09-03', to: '2025-09-30', after: earlierClosure };
const childPath = '/api/v1/schools/' + school + '/my-children';
const firstChild = 'b88ac8bf-6223-4fcf-87ce-000000000011', secondChild = 'b88ac8bf-6223-4fcf-87ce-000000000099';
const linkedPoint = (child: string) => calendarPath + '/children/' + child + '/closures/' + classClosure.id;
const linkedReceipt = (extra: Record<string,unknown> = {}, headers: HeadersInit = {'Cache-Control':'no-store'}) =>
  Response.json({id:classClosure.id, startsOn:classClosure.startsOn, endsOn:classClosure.endsOn,
    scope:'RECORDED_CLASS', ...extra}, {headers});

test('guardian can explicitly check a published class closure for exactly one current linked child', async () => {
  const f = fixture({
    calendar: () => Response.json([classClosure]),
    linkedChildren: () => Response.json([{studentId:firstChild,displayName:'Synthetic linked first child'},
      {studentId:secondChild,displayName:'Synthetic linked second child'}]),
    linkedPoint: (child) => child === secondChild ? linkedReceipt() : new Response(null,{status:404}),
  });
  const base = await f.render(linkedRange);
  const picker = controlHref(base, 'Check closure for a linked child');
  assert.equal(picker.pathname, '/workspace/'+school+'/my-calendar/linked-closure');
  assert.ok(!f.requests.some((url) => url.startsWith(childPath)));
  assert.doesNotMatch(base, /Synthetic linked (?:first|second) child|Verify published closure/);
  assert.ok(!picker.href.includes(classClosure.id));
  f.requests.length = 0;
  const list = await f.renderLinkedClosure(choiceOf(picker));
  assert.deepEqual(f.requests, ['/api/v1/me/schools', linkedClosureCalendar(earlierClosure), childPath+'?limit=25']);
  assert.doesNotMatch(list, /Synthetic recorded class closure|<time/);
  const selectedHref = controlHref(list, 'Synthetic linked second child');
  assert.ok(!selectedHref.href.includes(secondChild));
  assert.ok(!list.includes(firstChild) && !list.includes(secondChild));
  f.requests.length = 0;
  const result = await f.renderLinkedClosure(choiceOf(selectedHref));
  assert.match(result, /Closure recorded for the selected child/);
  assert.match(result, /2025-09-04/);
  assert.doesNotMatch(result, /Synthetic linked (?:first|second) child|Synthetic recorded class closure/);
  assert.deepEqual(f.requests, ['/api/v1/me/schools', linkedClosureCalendar(earlierClosure),
    childPath+'?limit=25', linkedPoint(secondChild), childPath+'?limit=25']);
  const back = controlHref(result, 'Back to this calendar page');
  assert.deepEqual(Object.fromEntries(back.searchParams), linkedRange);
  const sibling = await f.renderLinkedClosure(choiceOf(controlHref(list,'Synthetic linked first child')));
  assert.doesNotMatch(sibling, /Closure recorded|<time|Synthetic linked first child/);
  assert.match(sibling, /This does not tell you whether the school is open/);
});

test('late revocation and stale or incomplete closure/child proof never disclose dates or fall back to a sibling', async () => {
  let childReads = 0;
  let gone = false;
  let childrenMedia = 'application/json; charset=UTF-8';
  let point = () => linkedReceipt();
  const f = fixture({
    calendar: () => Response.json([gone ? {...classClosure, section:'new actual section'} : classClosure]),
    linkedChildren: () => ++childReads === 3 ? Response.json([{studentId:secondChild,displayName:'Synthetic sibling'}]) :
      Response.json([{studentId:firstChild,displayName:'Synthetic selected child'}], {headers:{'Content-Type':childrenMedia}}),
    linkedPoint: () => point(),
  });
  const base = await f.render(linkedRange);
  const list = await f.renderLinkedClosure(choiceOf(controlHref(base,'Check closure for a linked child')));
  const selected = choiceOf(controlHref(list,'Synthetic selected child'));
  const noDisclosure = (html: string) => {
    assert.match(html, /Closure could not be verified for a linked child/);
    assert.doesNotMatch(html, /Closure recorded|<time|Synthetic selected child|Synthetic sibling|Synthetic recorded class closure/);
  };
  noDisclosure(await f.renderLinkedClosure(selected));
  assert.equal(f.requests.filter((url) => url === linkedPoint(firstChild)).length, 1);
  for (const invalid of [
    () => linkedReceipt({scope:'SCHOOL_WIDE'}),
    () => linkedReceipt({}, {'Cache-Control':'public, no-store'}),
    () => linkedReceipt({}, {'Cache-Control':'no-store','Content-Type':'application/json; charset=UTF-8, text/html'}),
    () => new Response(null,{status:206}),
    () => linkedReceipt({}, {'Cache-Control':'no-store', 'Content-Range':'bytes 0-0/2'}),
  ]) {
    point = invalid;
    noDisclosure(await f.renderLinkedClosure(selected));
  }
  point = () => linkedReceipt({}, {'Cache-Control':'no-store','Content-Type':'application/json; charset=UTF-8'});
  childrenMedia = 'application/json; charset=UTF-8, text/html';
  f.requests.length = 0;
  noDisclosure(await f.renderLinkedClosure(selected));
  assert.equal(f.requests.some((url) => url === linkedPoint(firstChild)), false);
  childrenMedia = 'application/json; charset=UTF-8';
  assert.match(await f.renderLinkedClosure(selected), /Closure recorded for the selected child/);
  f.requests.length = 0;
  gone = true;
  noDisclosure(await f.renderLinkedClosure(selected));
  assert.deepEqual(f.requests, ['/api/v1/me/schools', linkedClosureCalendar(earlierClosure)]);
  const later = fixture({session:'synthetic-different-current-session'});
  await assert.rejects(later.renderLinkedClosure(selected), noSchool);
  assert.deepEqual(later.requests, ['/api/v1/me/schools']);
});

test('an explicit school-wide linked check can use the second child page but never its lookahead', async () => {
  const child = (n: number) => ({
    studentId: '613b2864-0885-45d7-b3a2-' + String(n).padStart(12, '0'),
    displayName: 'Fictional child on the list ' + n,
  });
  const [page, lookahead] = [Array.from({length:25}, (_,i) => child(i+1)), child(25)];
  const cursor = child(24).studentId;
  const f = fixture({
    calendar: () => Response.json([closure]),
    linkedChildren: (after) => Response.json(after === cursor ? [lookahead] : page),
    linkedPoint: (selected) => selected === lookahead.studentId ?
      Response.json(verifiedClosure,{headers:{'Cache-Control':'no-store'}}) : new Response(null,{status:404}),
  });
  const root = await f.render({from:'2025-09-03',to:'2025-09-30'});
  const first = await f.renderLinkedClosure(choiceOf(controlHref(root,'Check closure for a linked child')));
  assert.doesNotMatch(first, /Fictional child on the list 25/);
  const next = controlHref(first,'Next linked children');
  assert.ok(!next.href.includes(cursor));
  const second = await f.renderLinkedClosure(choiceOf(next));
  f.requests.length = 0;
  const found = await f.renderLinkedClosure(choiceOf(controlHref(second,lookahead.displayName)));
  assert.match(found,/Closure recorded for the selected child/);
  assert.doesNotMatch(found,/Fictional child on the list 25/);
  assert.deepEqual(f.requests,['/api/v1/me/schools', calendarPath+'?from=2025-09-03&to=2025-09-30&limit=25',
    childPath+'?limit=25&after='+cursor, calendarPath+'/children/'+lookahead.studentId+'/closures/'+closure.id,
    childPath+'?limit=25&after='+cursor]);
});
