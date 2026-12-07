import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { renderToStaticMarkup } from 'react-dom/server';
import type { ReactNode } from 'react';
import ts from 'typescript';
import { openMemberConference, sealMemberConference } from '../lib/member-conference-ticket.ts';

const web = fileURLToPath(new URL('../', import.meta.url)), external = createRequire(import.meta.url);
const id = (n: number) => '4585cbaa-c382-46a8-be50-' + String(n).padStart(12, '0');
const school = id(1), origin = 'http://127.0.0.1:8080', session = 'synthetic-conference-parent', key = new Uint8Array(32).fill(12);
const base = '/workspace/' + school + '/my-conferences', member = '/api/v1/me/schools', root = '/api/v1/schools/' + school;
const roster = root + '/my-children', caps = root + '/my-conferences/capabilities';
const children = Array.from({ length: 25 }, (_, i) => ({ studentId: id(i + 10), displayName: 'Fictional learner ' + (i + 1) }));
const childAfter = children[23]!.studentId, child = children[24]!.studentId;
const path = root + '/my-conferences/children/' + child;
const records = (name: string, start: number) => Array.from({ length: 25 }, (_, i) => ({
  id: id(start + i), label: name + ' ' + (i + 1), facilitatorLabel: 'Fictional teacher',
  startsAt: '2027-02-01T09:00:00Z', endsAt: '2027-02-01T09:15:00Z', timezone: 'Asia/Kolkata',
}));
const slots = records('Synthetic slot', 100), bookings = records('Synthetic booking', 200);
const slotsAfter = slots[23]!.id, ownAfter = bookings[23]!.id;
const denied = new Error('Synthetic private refusal');

function fixture() {
  const calls: string[] = [], modules = new Map<string, Record<string, unknown>>();
  let linked = true;
  type List = 'slots' | 'reservations' | 'children';
  const override: Partial<Record<List, () => Response>> = {};
  const fetchFixture: typeof fetch = async (url, options) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, origin);
    assert.equal(options?.method, 'GET');
    assert.equal(options?.cache, 'no-store');
    assert.equal(options?.body, undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'), 'Bearer ' + session);
    calls.push(url.pathname + url.search);
    if (url.pathname === member) return Response.json([{ id: school, slug: 'fictional', displayName: 'Fictional school' }]);
    if (url.pathname === caps) return Response.json({ enabled: true });
    if (url.pathname === roster)
      return override.children?.() ?? Response.json(children.filter(row => row.studentId > (url.searchParams.get('after') ?? '') && (linked || row.studentId !== child)));
    const after = url.searchParams.get('after') ?? '';
    if (url.pathname === path + '/slots') return override.slots?.() ?? Response.json(slots.filter(row => row.id > after));
    assert.equal(url.pathname, path + '/reservations');
    return override.reservations?.() ?? Response.json(bookings.filter(row => row.id > after).map(row => ({ ...row, active: true, canCancel: true })));
  };
  function load(file: string): Record<string, unknown> {
    const cached = modules.get(file);
    if (cached) return cached;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), { fileName: file, reportDiagnostics: true,
      compilerOptions: { module: ts.ModuleKind.CommonJS, jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022, ignoreDeprecations: '6.0' } });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    modules.set(file, module.exports);
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })((name: string) => {
      if (name === 'server-only' || name.endsWith('.module.css')) return {};
      if (name === 'next/navigation') return { notFound: () => { throw denied; }, redirect: () => { throw denied; } };
      if (name === 'next/link') return ({ children }: { children?: ReactNode }) => children;
      if (!name.startsWith('.')) return external(name);
      const target = resolve(dirname(file), name);
      if (target === resolve(web, 'lib/auth')) return { sessionToken: async () => session, key: () => key };
      if (file.endsWith('/my-conferences/review-form.tsx') && name === './actions')
        return { confirmMemberConference: () => assert.fail('Review or Back must not confirm a reservation') };
      return load([target, target + '.ts', target + '.tsx'].find(existsSync) ?? target);
    }, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: origin } });
    return module.exports;
  }
  const { default: Page } = load(resolve(web, 'app/workspace/[schoolId]/my-conferences/page.tsx')) as typeof import('../app/workspace/[schoolId]/my-conferences/page');
  return { calls, revoke: () => { linked = false; }, reply(kind: List, value?: () => Response) {
    if (value) override[kind] = value;
    else delete override[kind];
  },
    async render(selection?: string) {
      return renderToStaticMarkup(await Page({ params: Promise.resolve({ schoolId: school }),
        searchParams: Promise.resolve(selection ? { selection } : {}) }));
    } };
}
function links(html: string, text: string) {
  return [...html.matchAll(/<a ([^>]*)>([^<]+)<[/]a>/g)].filter(([, , label]) => label === text).map(([, attrs]) => {
    const href = attrs!.match(/href="([^"]+)"/)?.[1];
    assert.ok(href);
    const url = new URL(href.replaceAll('&amp;', '&'), origin);
    assert.equal(url.origin + url.pathname, origin + base);
    const entries = [...url.searchParams.entries()];
    assert.equal(entries.length, 1);
    assert.equal(entries[0]![0], 'selection');
    return entries[0]![1];
  });
}
test('viewing either conference review returns to both current pages for the same linked child', async () => {
  const f = fixture();
  const nextChild = links(await f.render(), 'Next page')[0];
  const selected = links(await f.render(nextChild), 'View conferences')[0];
  const nextSlot = links(await f.render(selected), 'Next page')[0];
  const nextBooking = links(await f.render(nextSlot), 'Next page')[0];
  const browse = await f.render(nextBooking);
  assert.match(browse, /Synthetic slot 25/);
  assert.match(browse, /Synthetic booking 25/);
  for (const [text, heading] of [['Review reservation', 'Review conference reservation'],
      ['Review cancellation', 'Review conference cancellation']]) {
    f.calls.length = 0;
    const detail = await f.render(links(browse, text)[0]);
    assert.match(detail, new RegExp(heading!));
    assert.deepEqual(f.calls, [member, caps, roster + '?limit=25&after=' + childAfter]);
    const [back] = links(detail, 'Back to conferences');
    assert.ok(back);
    assert.ok(![child, childAfter, slotsAfter, ownAfter].some(raw => back.includes(raw)));
    assert.deepEqual(await openMemberConference(key, back, session, school), { kind: 'child', child, childAfter, slotsAfter, ownAfter });
    f.calls.length = 0;
    const returned = await f.render(back);
    assert.match(returned, /Synthetic slot 25/);
    assert.match(returned, /Synthetic booking 25/);
    assert.doesNotMatch(returned, />Synthetic (slot|booking) 1<[/]/);
    assert.deepEqual(f.calls, [member, caps, roster + '?limit=25&after=' + childAfter,
      path + '/slots?limit=25&after=' + slotsAfter, path + '/reservations?limit=25&after=' + ownAfter]);
  }
  const detail = await f.render(links(browse, 'Review reservation')[0]);
  f.revoke();
  f.calls.length = 0;
  await assert.rejects(f.render(links(detail, 'Back to conferences')[0]), denied);
  assert.deepEqual(f.calls, [member, caps, roster + '?limit=25&after=' + childAfter]);
});

test('existing unpaged review links still return to the original canonical child view', async () => {
  const review = await sealMemberConference(key, session, school, {
    kind: 'review', child, childAfter, operation: 'book', item: slots[0]!,
  });
  const f = fixture();
  const [back] = links(await f.render(review), 'Back to conferences');
  assert.ok(back);
  assert.deepEqual(await openMemberConference(key, back, session, school), { kind: 'child', child, childAfter });
});

test('both conference pages must be complete before showing availability, reservations or actions', async () => {
  const f = fixture();
  const expected = [member, caps, roster + '?limit=25&after=' + childAfter,
    path + '/slots?limit=25&after=' + slotsAfter, path + '/reservations?limit=25&after=' + ownAfter];
  const selection = await sealMemberConference(key, session, school, { kind: 'child', child, childAfter, slotsAfter, ownAfter });
  for (const kind of ['slots', 'reservations'] as const) {
    for (const reply of [
      () => Response.json([], {status: 202}),
      () => Response.json([], {status: 206}),
      () => Response.json([], {headers: {'Content-Range': 'items 0-0/2'}}),
      () => new Response(null, {status: 503}),
      () => { throw new DOMException('Synthetic timeout', 'TimeoutError'); },
    ]) {
      f.reply(kind, reply);
      f.calls.length = 0;
      const html = await f.render(selection);
      assert.match(html, /Conference pages could not be verified/);
      assert.doesNotMatch(html, /Fictional learner|Synthetic (slot|booking)|Available times|My reservations|No (available conference times|active reservations)|Review (reservation|cancellation)|Next page/);
      assert.deepEqual(links(html, 'Check these same conference pages again'), [selection]);
      assert.deepEqual(f.calls, expected);
    }
    f.reply(kind);
  }
  f.calls.length = 0;
  const restored = await f.render(selection);
  assert.match(restored, /Synthetic slot 25/);
  assert.match(restored, /Synthetic booking 25/);
  assert.deepEqual(f.calls, expected);

  // Incomplete data from one request cannot outrank hard denial on the other.
  for (const [first, second] of [['slots', 'reservations'], ['reservations', 'slots']] as const) {
    for (const status of [401, 403, 404]) {
      f.reply(first, () => Response.json([], {status: 206}));
      f.reply(second, () => new Response(null, {status}));
      f.calls.length = 0;
      await assert.rejects(f.render(selection), denied);
      assert.deepEqual(f.calls, expected);
      f.reply(first); f.reply(second);
    }
  }
});

test('an exact active reservation requires the same complete child page after the native booking read',async()=>{
  const f=fixture();
  const nextChild=links(await f.render(),'Next page')[0];
  const selected=links(await f.render(nextChild),'View conferences')[0];
  const nextSlot=links(await f.render(selected),'Next page')[0];
  const nextBooking=links(await f.render(nextSlot),'Next page')[0];
  const status=links(await f.render(nextBooking),'Check active reservation')[0];
  const booking={...bookings[24]!,active:true,canCancel:true};
  assert.deepEqual(await openMemberConference(key,status,session,school),
    {kind:'reservation-status',child,childAfter,slotsAfter,ownAfter,booking:booking.id});
  const chooser=roster+'?limit=25&after='+childAfter;
  const exact=path+'/reservations?limit=1&after='+ownAfter;
  const pre=[member,caps,chooser], proved=[...pre,exact,chooser];

  f.reply('reservations',()=>{f.revoke();return Response.json([booking]);});
  f.calls.length=0;
  await assert.rejects(f.render(status),denied);
  assert.deepEqual(f.calls,proved);

  const current=fixture();
  let read=0;
  current.reply('children',()=>Response.json([{studentId:child,displayName:++read===1?'Earlier label':'Verified current label'}],
      {headers:{'Content-Type':'Application/JSON; Charset=UTF-8'}}));
  const active=await current.render(status);
  assert.match(active,/current active list for Verified current label/);
  assert.match(active,/Synthetic booking 25|Fictional teacher/);
  assert.doesNotMatch(active,/Earlier label|<form|Review cancellation|Confirm/);
  assert.deepEqual(current.calls.splice(0),proved);
  assert.deepEqual(links(active,'Check this reservation again'),[status]);
  assert.deepEqual(await openMemberConference(key,links(active,'Back to this child’s conferences')[0]!,session,school),
    {kind:'child',child,childAfter,slotsAfter,ownAfter});

  const noBooking=fixture();
  noBooking.reply('reservations',()=>Response.json([]));
  const absent=await noBooking.render(status);
  assert.match(absent,/is not in your current active list/);
  assert.doesNotMatch(absent,/Synthetic booking|Fictional teacher|<form/);
  assert.deepEqual(noBooking.calls.splice(0),proved);
  noBooking.reply('reservations',()=>{noBooking.reply('children',()=>new Response(null,{status:503}));return Response.json([]);});
  const uncertain=await noBooking.render(status);
  assert.match(uncertain,/reservation could not be verified/);
  assert.doesNotMatch(uncertain,/not in your current active list|Synthetic booking|Fictional teacher/);
  assert.deepEqual(links(uncertain,'Check this reservation again'),[status]);
  assert.deepEqual(noBooking.calls.splice(0),proved);
});

test('partial, wrong-media or non-advancing current child pages cannot furnish conference status',async()=>{
  const f=fixture();
  const booking={...bookings[24]!,active:true,canCancel:true};
  const status=await sealMemberConference(key,session,school,{kind:'reservation-status',child,childAfter,slotsAfter,ownAfter,booking:booking.id});
  const one=children[24]!;
  const bad=[
    ()=>Response.json([one],{status:206}),
    ()=>Response.json([one],{headers:{'Content-Range':'items 0-0/2'}}),
    ()=>Response.json([one],{headers:{'Content-Type':'text/plain'}}),
    ()=>Response.json([one,{...one,studentId:one.studentId.toUpperCase()}]),
    ()=>Response.json([one,children[23]!]),
    ()=>new Response('['+' '.repeat(32768)+']',{headers:{'Content-Type':'application/json'}}),
  ];
  const chooser=roster+'?limit=25&after='+childAfter;
  for(const reply of bad){
    f.reply('children',reply);
    const hidden=await f.render(status);
    assert.match(hidden,/reservation could not be verified/);
    assert.doesNotMatch(hidden,/Fictional learner|Synthetic booking|Fictional teacher|not in your current active list|<form/);
    assert.deepEqual(f.calls.splice(0),[member,caps,chooser]);
  }
  for(const reply of bad){
    f.reply('children',()=>Response.json([one]));
    f.reply('reservations',()=>{f.reply('children',reply);return Response.json([booking]);});
    const hidden=await f.render(status);
    assert.match(hidden,/reservation could not be verified/);
    assert.doesNotMatch(hidden,/Fictional learner|Synthetic booking|Fictional teacher|<form/);
    assert.deepEqual(f.calls.splice(0),[member,caps,chooser,path+'/reservations?limit=1&after='+ownAfter,chooser]);
    assert.deepEqual(links(hidden,'Check this reservation again'),[status]);
  }
});
