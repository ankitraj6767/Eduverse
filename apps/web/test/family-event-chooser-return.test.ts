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
import { openMemberEvent, sealMemberEvent } from '../lib/member-event-registration-ticket.ts';

const web = fileURLToPath(new URL('../', import.meta.url));
const external = createRequire(import.meta.url);
const id = (n: number) => '86b48640-aba4-4d1b-98d9-' + String(n).padStart(12, '0');
const school = id(1), event = id(102);
const range = { from: '2028-02-28', to: '2028-03-01', after: id(101) };
const token = 'fictional-family-session', key = Buffer.alloc(32, 19);
const path = '/workspace/' + school + '/my-calendar';
const root = '/api/v1/schools/' + school;
const member='/api/v1/me/schools', caps=root+'/calendar-event-registration/capabilities';
const selfSeat=root+'/my-calendar/events/'+event+'/registration';
const picker = root + '/my-children', seats = selfSeat + '/children/';
const calendarRequest = root + '/my-calendar?' + new URLSearchParams({ from: range.from, to: range.to, limit: '25', after: range.after });
const linked = Array.from({ length: 25 }, (_, i) => ({ studentId: id(i + 10), displayName: 'Fictional child ' + (i + 1) }));
const chooserAfter = linked[23]!.studentId, child = linked[24]!;
const selectorDenied = new Error('synthetic notFound');
const registered={enabled:true,accepting:false,seatAvailable:false,canRegister:false,canCancel:false,
  opensOn:'2028-02-24',closesOn:'2028-02-28',schoolToday:'2028-02-29',
  registration:{id:id(185),state:'REGISTERED',revision:0}};

function fixture({self = false}: {self?:boolean} = {}) {
  const reads: string[] = [];
  const cache = new Map<string, Record<string, unknown>>();
  let current = token, allowed = true, eventVisible = true, calendarStatus = 200;
  let canRegisterSelf=self, exactReply:number|Error|(()=>Response)=200;
  let calendarReply:undefined|(()=>Response), chooserReply:undefined|(()=>Response);
  const fetchFixture: typeof fetch = async (url, opts) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, 'http://127.0.0.1:8080');
    assert.equal(opts?.method, 'GET');
    assert.equal(opts?.cache, 'no-store');
    assert.equal(new Headers(opts?.headers).get('authorization'), 'Bearer ' + current);
    reads.push(url.pathname + url.search);
    if (url.pathname === '/api/v1/me/schools')
      return Response.json([{ id: school, slug: 'fictional-school', displayName: 'Fictional School' }]);
    if (url.pathname === root + '/calendar-event-registration/capabilities')
      return Response.json({ canReadCapacity: false, canManageCapacity: false, canRegisterSelf, canReadLinkedChildren: true,
        schoolToday: '2028-02-29' });
    if (url.pathname === root + '/my-calendar') {
      assert.equal(url.pathname + url.search, calendarRequest);
      if (calendarStatus !== 200) return new Response(null, { status: calendarStatus });
      if(calendarReply)return calendarReply();
      return Response.json([{ id: eventVisible ? event : id(103), kind: 'EVENT',
        title: eventVisible ? 'Fictional leap-day event' : 'Fictional replacement event',
        startsOn: '2028-02-29', endsOn: '2028-02-29', classLabel: 'Class 2', section: 'A' }]);
    }
    if (url.pathname === picker) {
      assert.equal(url.searchParams.get('limit'), '25');
      if(chooserReply)return chooserReply();
      const anchor = url.searchParams.get('after');
      return Response.json((allowed ? linked : linked.slice(0, 24)).filter(({ studentId }) => !anchor || studentId > anchor));
    }
    assert.ok(url.pathname===seats+child.studentId || (self&&url.pathname===selfSeat));
    assert.equal(url.search,'');
    if(exactReply instanceof Error)throw exactReply;
    if(typeof exactReply==='function')return exactReply();
    if(exactReply!==200)return new Response('Fictional internal status failure',{status:exactReply});
    return Response.json(registered,{headers:{'Cache-Control':'no-store'}});
  };
  function load(file: string): Record<string, unknown> {
    const prior = cache.get(file);
    if (prior) return prior;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true, compilerOptions: { module: ts.ModuleKind.CommonJS,
        jsx: ts.JsxEmit.ReactJSX, esModuleInterop: true, target: ts.ScriptTarget.ES2022, ignoreDeprecations: '6.0' },
    });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    cache.set(file, module.exports);
    const from = (name: string): unknown => {
      if (name === 'server-only' || name.endsWith('.module.css')) return {};
      if (name === 'next/navigation') return { notFound: () => { throw selectorDenied; }, redirect: (to:string) => {
        assert.equal(to,'/workspace');
        throw selectorDenied;
      } };
      if (name === 'next/link') return ({ children, href }: { children?: ReactNode; href: string }) => createElement('a', { href }, children);
      if (!name.startsWith('.')) return external(name);
      const target = resolve(dirname(file), name);
      if (target === resolve(web, 'lib/auth')) return { sessionToken: async () => current, key: () => key };
      if (target.endsWith('/registration/confirmation')) return { EventSeatConfirmation: ({selection,cancel}:{selection:string;cancel:boolean}) => {
        assert.ok(self,'linked seat is read-only');
        return createElement('button',{'data-synthetic-review':selection},cancel?'Confirm cancellation':'Confirm registration');
      }};
      return load([target, target + '.ts', target + '.tsx'].find(existsSync) ?? target);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      from, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: 'http://127.0.0.1:8080' } });
    return module.exports;
  }
  const render = (route: string, query: Record<string, string>) => {
    const { default: Page } = load(resolve(web, 'app/workspace/[schoolId]/my-calendar', route)) as {
      default: (input: { params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string>> }) => Promise<ReactNode>;
    };
    return Page({ params: Promise.resolve({ schoolId: school }), searchParams: Promise.resolve(query) }).then(renderToStaticMarkup);
  };
  return { reads, calendar: () => render('page.tsx', range), registration: (url: URL) =>
    render('registration/page.tsx', Object.fromEntries(url.searchParams)),
    changeSession: () => { current = 'different-fictional-session'; }, revoke: () => { allowed = false; },
    replaceEvent: () => { eventVisible = false; }, denyCalendar: () => { calendarStatus = 403; },
    setSeatReply: (value:typeof exactReply)=>{exactReply=value;}, disableSelf: ()=>{canRegisterSelf=false;},
    setCalendarReply:(value:typeof calendarReply)=>{calendarReply=value;},
    setChooserReply:(value:typeof chooserReply)=>{chooserReply=value;} };
}

function link(html: string, label: string) {
  const found = [...html.matchAll(/<a ([^>]+)>([^<]+)<\/a>/g)].find(([, attrs, text]) =>
    text === label || attrs.includes('aria-label="' + label + '"'));
  assert.ok(found, 'missing link ' + label);
  const href = found[1]!.match(/href="([^"]+)"/)?.[1];
  assert.ok(href);
  return new URL(href.replaceAll('&amp;', '&'), 'https://fixture.example.test');
}

test('a linked child seat returns to its verified chooser page and exact school-local calendar range', async () => {
  const f = fixture();
  const entry = link(await f.calendar(), 'View registration for Fictional leap-day event');
  const chooser = link(await f.registration(entry), 'Choose a linked child');
  const originalFirst = await f.registration(chooser);
  const second = link(originalFirst, 'Next page');
  const selectedLink = link(await f.registration(second), 'View seat for ' + child.displayName);
  const selected = await f.registration(selectedLink);
  assert.match(selected, /Linked child seat/);
  assert.match(selected, /<dt>Seat status<[/]dt><dd>Registered<[/]dd>/);
  assert.doesNotMatch(selected,new RegExp(id(185)));
  assert.match(selected, /dateTime="2028-02-29">2028-02-29/);
  assert.doesNotMatch(selected, /Review registration|Review cancellation|Confirm/);
  const calendarBack = link(selected, 'Back to school calendar');
  assert.equal(calendarBack.pathname, path);
  assert.deepEqual(Object.fromEntries(calendarBack.searchParams), range);
  const back = link(selected, 'Choose another linked child');
  const returned = await openMemberEvent(key, token, school, back.searchParams.get('selection')!);
  assert.deepEqual(returned, { kind: 'children', event, range, after: chooserAfter });
  const readback = await f.registration(back);
  assert.match(readback, new RegExp(child.displayName));
  assert.doesNotMatch(readback, /Fictional child 1</);
  const first = link(readback, 'First page');
  assert.deepEqual(await openMemberEvent(key, token, school, first.searchParams.get('selection')!),
    { kind: 'children', event, range });
  assert.equal(f.reads.filter((request) => request.startsWith(seats)).length, 1);
  assert.equal(f.reads.at(-2), picker + '?limit=25&after=' + chooserAfter);
  assert.equal(f.reads.at(-1), calendarRequest);

  f.revoke();
  await assert.rejects(f.registration(selectedLink), selectorDenied);
  assert.equal(f.reads.filter((request) => request.startsWith(seats)).length, 1);
  f.changeSession();
  await assert.rejects(f.registration(back), selectorDenied);
});

test('leaving the current calendar page gives a neutral way back from a previously linked child seat', async () => {
  const f = fixture();
  const entry = link(await f.calendar(), 'View registration for Fictional leap-day event');
  const chooser = link(await f.registration(entry), 'Choose a linked child');
  const second = link(await f.registration(chooser), 'Next page');
  const selectedLink = link(await f.registration(second), 'View seat for ' + child.displayName);
  assert.match(await f.registration(selectedLink), /Linked child seat/);
  f.replaceEvent();

  const start = f.reads.length;
  const unavailable = await f.registration(selectedLink);
  assert.match(unavailable, /Event registration is no longer available from this calendar page/);
  assert.doesNotMatch(unavailable, /Fictional leap-day event|Fictional replacement event|Fictional child|Linked child seat|Seat status|Confirm|Review registration|Review cancellation/);
  const back = link(unavailable, 'Back to school calendar');
  assert.equal(back.pathname, path);
  assert.deepEqual(Object.fromEntries(back.searchParams), range);
  assert.deepEqual(f.reads.slice(start), ['/api/v1/me/schools', root + '/calendar-event-registration/capabilities',
    picker + '?limit=25&after=' + chooserAfter, calendarRequest]);
  assert.match(await f.calendar(), /Fictional replacement event/);

  f.denyCalendar();
  await assert.rejects(f.registration(selectedLink), selectorDenied);
  assert.equal(f.reads.at(-1), calendarRequest);
  f.revoke();
  await assert.rejects(f.registration(selectedLink), selectorDenied);
  assert.equal(f.reads.at(-1), picker + '?limit=25&after=' + chooserAfter);
  f.changeSession();
  await assert.rejects(f.registration(selectedLink), selectorDenied);
  assert.equal(f.reads.at(-1), root + '/calendar-event-registration/capabilities');
});

test('an authorized learner can check the exact own event seat again after temporary status loss without registering again',async()=>{
  const f=fixture({self:true});
  const entry=link(await f.calendar(),'View registration for Fictional leap-day event');
  const self=link(await f.registration(entry),'View my seat');
  // This is the exact same route and sealed selection shape the confirmed
  // register/cancel action hands back; no action is invoked by this fixture.
  assert.deepEqual(await openMemberEvent(key,token,school,self.searchParams.get('selection')!),{kind:'self',event,range});
  assert.match(await f.registration(self),/<dt>Seat status<[/]dt><dd>Registered<[/]dd>/);
  const ownReads=[member,caps,calendarRequest,selfSeat];
  for(const unavailable of [502,503,504,new DOMException('Fictional upstream timeout','TimeoutError')]){
    f.reads.length=0;
    f.setSeatReply(unavailable);
    const recovering=await f.registration(self);
    assert.match(recovering,/Your seat status is temporarily unavailable/);
    assert.doesNotMatch(recovering,/Fictional leap-day event|Registered|Cancelled|No registration recorded|Seats available|Review registration|Review cancellation|Confirm|internal status|upstream timeout/);
    assert.deepEqual(f.reads.splice(0),ownReads);
    const retry=link(recovering,'Retry my seat status');
    assert.equal(retry.href,self.href);
    assert.deepEqual(Object.fromEntries(link(recovering,'Back to school calendar').searchParams),range);
    f.setSeatReply(200);
    assert.match(await f.registration(retry),/<dt>Seat status<[/]dt><dd>Registered<[/]dd>/);
    assert.deepEqual(f.reads,ownReads);
  }

  for(const deniedStatus of [401,403,404]){
    f.setSeatReply(deniedStatus);
    await assert.rejects(f.registration(self),selectorDenied);
  }
  f.setSeatReply(503);
  f.disableSelf();
  f.reads.length=0;
  await assert.rejects(f.registration(self),selectorDenied);
  assert.deepEqual(f.reads,[member,caps]);
});

test('selected linked child can retry the exact read without disclosure or redirect to a different seat',async()=>{
  const f=fixture();
  const entry=link(await f.calendar(),'View registration for Fictional leap-day event');
  const chooser=link(await f.registration(entry),'Choose a linked child');
  const second=link(await f.registration(chooser),'Next page');
  const selected=link(await f.registration(second),'View seat for '+child.displayName);
  const exact=[member,caps,picker+'?limit=25&after='+chooserAfter,calendarRequest,seats+child.studentId];
  for(const failure of [429,502,503,504,new DOMException('Internal timeout','TimeoutError'),
    ()=>Response.json(registered,{status:202}),
    ()=>Response.json(registered,{status:206}),
    ()=>Response.json(registered,{headers:{'Content-Range':'items 0-0/2'}}),
    ()=>new Response(JSON.stringify(registered),{headers:{'Content-Type':'text/plain'}}),
    ()=>new Response('{',{headers:{'Content-Type':'application/json'}}),
    ()=>Response.json({enabled:false}),
  ]) {
    f.reads.length=0;
    f.setSeatReply(failure);
    const unavailable=await f.registration(selected);
    assert.match(unavailable,/Linked child seat status is temporarily unavailable/);
    assert.doesNotMatch(unavailable,/Fictional leap-day event|Class 2|Fictional child|Registered|Cancelled|No registration recorded|Seats available|Review registration|Review cancellation|Confirm|Internal timeout|Retry my seat status/);
    assert.deepEqual(f.reads.splice(0),exact);
    const retry=link(unavailable,'Retry linked child seat status');
    assert.equal(retry.href,selected.href);
    assert.equal(link(unavailable,'Back to school calendar').pathname,path);
    assert.deepEqual(Object.fromEntries(link(unavailable,'Back to school calendar').searchParams),range);
    assert.deepEqual(await openMemberEvent(key,token,school,link(unavailable,'Back to linked children').searchParams.get('selection')!),
      {kind:'children',event,range,after:chooserAfter});
    f.setSeatReply(200);
    assert.match(await f.registration(retry),/<dt>Seat status<[/]dt><dd>Registered<[/]dd>/);
    assert.deepEqual(f.reads,exact);
  }
  f.setSeatReply(503);
  const retry=link(await f.registration(selected),'Retry linked child seat status');
  for(const refusal of [401,403,404]) {
    f.reads.length=0;
    f.setSeatReply(refusal);
    await assert.rejects(f.registration(retry),selectorDenied);
    assert.deepEqual(f.reads,exact);
  }
  f.setSeatReply(()=>Response.json({...registered,canCancel:true}));
  await assert.rejects(f.registration(retry),/Unexpected linked event write flags/);
  f.setSeatReply(new Error('Ordinary implementation failure'));
  await assert.rejects(f.registration(retry),/Ordinary implementation failure/);
  f.revoke();
  f.reads.length=0;
  await assert.rejects(f.registration(retry),selectorDenied);
  assert.deepEqual(f.reads,exact.slice(0,3));
});

test('a partial child chooser and a non-advancing calendar cannot qualify a linked seat read',async()=>{
  const f=fixture();
  const entry=link(await f.calendar(),'View registration for Fictional leap-day event');
  const chooser=link(await f.registration(entry),'Choose a linked child');
  const second=link(await f.registration(chooser),'Next page');
  const selected=link(await f.registration(second),'View seat for '+child.displayName);
  const picked=picker+'?limit=25&after='+chooserAfter;
  f.setChooserReply(()=>Response.json([child],{status:206}));
  f.reads.length=0;
  await assert.rejects(f.registration(selected),{status:502});
  assert.deepEqual(f.reads,[member,caps,picked]);
  f.setChooserReply(()=>Response.json([child,{...child,studentId:child.studentId.toUpperCase()}]));
  f.reads.length=0;
  await assert.rejects(f.registration(selected),selectorDenied);
  assert.deepEqual(f.reads,[member,caps,picked]);
  f.setChooserReply(undefined);
  const row={id:event,kind:'EVENT',title:'Visible only on valid calendar',
    startsOn:'2028-02-29',endsOn:'2028-02-29',classLabel:'Class 2',section:'A'};
  f.setCalendarReply(()=>Response.json([row,{...row,id:range.after}]));
  f.reads.length=0;
  await assert.rejects(f.registration(selected),selectorDenied);
  assert.deepEqual(f.reads,[member,caps,picked,calendarRequest]);
});

test('neither own seat review arms confirmation from incomplete data, and its exact GET can be retried manually',async()=>{
  for(const kind of ['register','cancel'] as const){
    const f=fixture({self:true});
    const registeredNow=kind==='cancel';
    const state={...registered,accepting:true,seatAvailable:true,canRegister:!registeredNow,canCancel:registeredNow,
      registration:registeredNow?registered.registration:null};
    const privateJson={'Cache-Control':'no-store'};
    const selection=new URL(path+'/registration?'+new URLSearchParams({
      selection:await sealMemberEvent(key,token,school,{kind,event,range}),
    }),'https://fixture.example.test');
    const unavailable=[
      ()=>Response.json(state,{status:206,headers:privateJson}),
      ()=>Response.json(state,{headers:{...privateJson,'Content-Range':'bytes 0-19/120'}}),
      ()=>new Response(JSON.stringify(state),{headers:{...privateJson,'Content-Type':'text/plain'}}),
      ()=>Response.json(state),
      ()=>Response.json(state,{headers:{'Cache-Control':'public, max-age=600'}}),
      ()=>new Response('{',{headers:{...privateJson,'Content-Type':'application/json'}}),
    ];
    for(const reply of unavailable){
      f.setSeatReply(reply);
      f.reads.length=0;
      const recovering=await f.registration(selection);
      assert.match(recovering,/Your seat could not be verified for this review/);
      assert.doesNotMatch(recovering,/Fictional leap-day event|data-synthetic-review|Confirm (registration|cancellation)|<dt>Seat status/);
      assert.deepEqual(f.reads,[member,caps,calendarRequest,selfSeat]);
      const retry=link(recovering,'Check this same seat review');
      assert.equal(retry.href,selection.href);
      assert.deepEqual(Object.fromEntries(link(recovering,'Back to school calendar').searchParams),range);
      f.reads.length=0;
      f.setSeatReply(()=>Response.json(state,{headers:privateJson}));
      const ready=await f.registration(retry);
      assert.match(ready,RegExp(registeredNow?'Confirm cancellation':'Confirm registration'));
      const sealed=ready.match(/data-synthetic-review="([^"]+)"/)?.[1];
      assert.ok(sealed);
      const proved=await openMemberEvent(key,token,school,sealed);
      assert.deepEqual(proved&&{kind:proved.kind,event:proved.event,range:proved.range},{kind:'submit-'+kind,event,range});
      assert.deepEqual(f.reads,[member,caps,calendarRequest,selfSeat]);
    }
    f.setSeatReply(403);
    await assert.rejects(f.registration(selection),selectorDenied);
  }
});

test('a disputed mutation review does not get a read-only status retry',async()=>{
  const f=fixture({self:true});
  f.setSeatReply(503);
  for(const kind of ['register','cancel'] as const){
    const selection=new URL(path+'/registration?'+new URLSearchParams({
      selection:await sealMemberEvent(key,token,school,{kind,event,range}),
    }),'https://fixture.example.test');
    await assert.rejects(f.registration(selection),{status:503});
  }
});
