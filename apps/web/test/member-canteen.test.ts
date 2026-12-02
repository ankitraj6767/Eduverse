import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';

import { canteenBounds,canteenChoice,canteenQuery,canteenRangeAllowed,memberCanteenCaps,memberCanteenMenu,orderedCanteenPage } from '../lib/member-canteen-contracts.ts';
import { openMemberCanteen,sealMemberCanteen } from '../lib/member-canteen-ticket.ts';
const school='4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const other='18fb5383-c059-4782-b33f-052a73d8f850';
const menu='8ba7ff52-97db-49dc-abdb-000000000001';
const today='2026-11-27';
const range={from:'2026-10-28',to:today};
const disclaimer='Menu information, not allergy or dietary health guidance.';
const raw={id:menu,categoryLabel:'Lunch',servingOn:today,startsAt:'11:05',endsAt:'12:35',timezone:'Asia/Kolkata',foods:['Rice','Beans'],disclaimer};
test('member dates use the school authority: minus 30 through plus 90 and at most 31 inclusive',()=>{
  assert.deepEqual(canteenBounds(today),{min:'2026-10-28',max:'2027-02-25'});
  assert.equal(canteenRangeAllowed(range,today),true);
  assert.equal(canteenRangeAllowed({...range,to:'2026-11-28'},today),false);
  assert.equal(canteenRangeAllowed({from:'2027-02-25',to:'2027-02-26'},today),false);
  assert.equal(memberCanteenCaps.safeParse({enabled:false,schoolToday:null,disclaimer}).success,true);
  assert.equal(memberCanteenCaps.safeParse({enabled:false,schoolToday:today,disclaimer}).success,false);
  assert.equal(memberCanteenCaps.safeParse({enabled:true,schoolToday:null,disclaimer}).success,false);
});
test('published snapshots keep exact original HH:mm and timezone and strip outside fields',()=>{
  const row=memberCanteenMenu.parse({...raw,price:'hidden',author:'hidden',orderUrl:'hidden'});
  assert.deepEqual(row,raw);
  assert.equal(memberCanteenMenu.safeParse({...raw,startsAt:'25:00'}).success,false);
  assert.equal(memberCanteenMenu.safeParse({...raw,endsAt:'01:00'}).success,false);
  assert.equal(orderedCanteenPage([row],range),true);
  assert.equal(orderedCanteenPage([row],range,menu),false);
  assert.equal(orderedCanteenPage([row],{from:'2026-11-01',to:'2026-11-02'}),false);
});
test('the exact menu and serving day are bound to the same private range, tenant and session',async()=>{
  const key=new Uint8Array(32).fill(72);
  const view={kind:'detail',menu,range,servingOn:today} as const;
  const selection=await sealMemberCanteen(key,'one',school,view);
  assert.ok(!selection.includes(menu));
  assert.deepEqual(await openMemberCanteen(key,'one',school,selection),view);
  assert.equal(await openMemberCanteen(key,'two',school,selection),null);
  assert.equal(await openMemberCanteen(key,'one',other,selection),null);
  assert.equal(canteenQuery.safeParse({menu,from:today,to:today}).success,false);
  assert.equal(canteenChoice.safeParse({...view,servingOn:'2026-11-28'}).success,false);
});

const web = fileURLToPath(new URL('../', import.meta.url)), external = createRequire(import.meta.url);
const actor = 'fictional-member-session', key = Buffer.alloc(32, 52);
const previousDay = '2028-03-30', currentDay = '2028-03-31';
const oldRange = { from: '2028-02-29', to: '2028-03-10' };
const servingOn = '2028-03-02', exactRange = { from: servingOn, to: servingOn };
const after = '8ba7ff52-97db-49dc-abdb-000000000000';
const fixtureMenu = { ...raw, servingOn, foods: ['Fictional listed food'] };
const origin = 'http://127.0.0.1:8080', schoolPath = '/workspace/' + school + '/my-canteen';
const membership = '/api/v1/me/schools', base = '/api/v1/schools/' + school + '/my-canteen', exact = base + '/menus/' + menu;
const caps = base + '/capabilities', menus = base + '/menus';
const signIn = new Error('fictional sign in'), noAccess = new Error('fictional not found');

const privateReply=(body:unknown,status=200,headers?:HeadersInit)=>
  Response.json(body,{status,headers:{'Cache-Control':'no-store',...headers}});

function fixture(schoolToday: string, { enabled = true, exactStatus = 200, available = true, todayMenus = false }: {
  enabled?: boolean; exactStatus?: number; available?: boolean; todayMenus?: boolean;
} = {}) {
  const requests: string[] = [];
  const g = new Map<string, Record<string, unknown>>();
  const overrides:{detail?:()=>Response;list?:()=>Response}={};
  const fetchFixture: typeof fetch = async (url, opts) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, origin);
    assert.equal(opts?.cache, 'no-store');
    assert.equal(opts?.method, 'GET');
    assert.equal(new Headers(opts?.headers).get('Authorization'), 'Bearer ' + actor);
    requests.push(url.pathname + url.search);
    if (url.pathname === membership) return Response.json(available
      ? [{ id: school, slug: 'synthetic-school', displayName: 'Synthetic school' }] : []);
    if (url.pathname === caps) return Response.json({ enabled, schoolToday: enabled ? schoolToday : null, disclaimer });
    if (url.pathname === exact) {
      assert.equal(url.search, '');
      return overrides.detail?.() ?? (exactStatus === 200 ? privateReply(fixtureMenu) : new Response(null, { status: exactStatus }));
    }
    assert.equal(url.pathname, menus);
    const from = url.searchParams.get('from'), to = url.searchParams.get('to');
    assert.ok(from && to);
    assert.equal(url.searchParams.get('limit'), '25');
    assert.ok(canteenRangeAllowed({from,to},schoolToday));
    if (overrides.list) return overrides.list();
    if (todayMenus && from === schoolToday && to === schoolToday)
      return privateReply([{ ...fixtureMenu, servingOn: schoolToday }]);
    return privateReply(schoolToday === currentDay ? [] : [fixtureMenu]);
  };
  function load(file:string):Record<string,unknown>{
    const prior=g.get(file);if(prior)return prior;
    const compiled=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(compiled.diagnostics,[]);
    const mod={exports:{}};g.set(file,mod.exports);
    const importer=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw noAccess;},redirect:(value:string)=>{assert.equal(value,'/workspace');throw signIn;}};
      if(name==='next/link')return ({children,href,className}:{children?:ReactNode;href:string;className?:string})=>createElement('a',{href,className},children);
      if(name.endsWith('.module.css'))return {form:'form',panel:'panel',results:'results',table:'table'};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>actor,key:()=>key};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(compiled.outputText,['require','module','exports','fetch','process'],{filename:file})(
      importer,mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return mod.exports;
  }


  const {default: Page} = load(resolve(web, 'app/workspace/[schoolId]/my-canteen/page.tsx')) as {
    default: (props: {params: Promise<{schoolId: string}>; searchParams: Promise<Record<string, string | string[]>>}) => Promise<ReactNode>;
  };
  return { requests, overrides, render: (url: URL) => Page({ params: Promise.resolve({schoolId: school}),
    searchParams: Promise.resolve(Object.fromEntries([...new Set(url.searchParams.keys())].map((name) => {
      const values = url.searchParams.getAll(name);
      return [name, values.length === 1 ? values[0]! : values] as const;
    }))),
  }).then(renderToStaticMarkup) };
}

function follow(html: string, name: RegExp) {
  const found = [...html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<[/]a>/g)].find(([, , text]) => name.test(text));
  assert.ok(found, 'expected link ' + name);
  const href = new URL(found[1]!.replaceAll('&amp;', '&'), origin);
  assert.equal(href.pathname, schoolPath);
  assert.deepEqual([...href.searchParams.keys()], ['selection']);
  return href;
}

test('a valid exact menu across school midnight recovers its serving day rather than the expired list range', async () => {
  const before = fixture(previousDay);
  const original = new URL(schoolPath + '?selection=' + await sealMemberCanteen(key, actor, school,
    {kind:'list',range:oldRange,after}), origin);
  const exactLink = follow(await before.render(original), /^Lunch/);
  const sameDayView = await before.render(exactLink);
  const oldBack = follow(sameDayView, /^Back to published menus$/);
  assert.deepEqual(await openMemberCanteen(key, actor, school, oldBack.searchParams.get('selection')!),
    {kind:'list',range:oldRange,after});
  assert.deepEqual(before.requests, [
    membership,caps,menus+'?'+new URLSearchParams({...oldRange,limit:'25',after}),membership,caps,exact,
  ]);

  const afterMidnight = fixture(currentDay);
  const detail = await afterMidnight.render(exactLink);
  assert.match(detail,/Fictional listed food/);
  const back = follow(detail, /^Back to (published menus|menus for this serving date)$/);
  assert.deepEqual(await openMemberCanteen(key, actor, school, back.searchParams.get('selection')!),{kind:'list',range:exactRange});
  assert.match(detail,/Back to menus for this serving date/);
  assert.deepEqual(afterMidnight.requests,[membership,caps,exact]);
  const result = await afterMidnight.render(back);
  assert.match(result,/Published canteen menus/);
  assert.match(result,/No menus are published on this page/);
  assert.doesNotMatch(result,/Choose two in-range dates|Fictional listed food|Next page/);
  assert.deepEqual(afterMidnight.requests,[membership,caps,exact,membership,caps,menus+'?'+new URLSearchParams({...exactRange,limit:'25'})]);
});

test('an expired serving day or denied exact menu does not gain a return proof', async () => {
  const locked = new URL(schoolPath + '?selection=' + await sealMemberCanteen(key,actor,school,
    {kind:'detail',range:oldRange,menu,servingOn}),origin);
  const expired = fixture('2028-04-03');
  await assert.rejects(expired.render(locked),noAccess);
  assert.deepEqual(expired.requests,[membership,caps]);
  const disabled = fixture(currentDay,{enabled:false});
  await assert.rejects(disabled.render(locked),noAccess);
  assert.deepEqual(disabled.requests,[membership,caps]);
  const nonmember = fixture(currentDay,{available:false});
  await assert.rejects(nonmember.render(locked),noAccess);
  assert.deepEqual(nonmember.requests,[membership]);
  for(const exactStatus of [401,403,404]){
    const denied = fixture(currentDay,{exactStatus});
    await assert.rejects(denied.render(locked),exactStatus===401?signIn:noAccess);
    assert.deepEqual(denied.requests,[membership,caps,exact]);
  }
});


test('the explicit today shortcut uses the fresh school day and requests no menus before it is chosen', async () => {
  const before = fixture(previousDay, { todayMenus: true });
  const landing = await before.render(new URL(schoolPath, origin));
  assert.deepEqual(before.requests, [membership, caps]);
  assert.doesNotMatch(landing, /Published canteen menus|Fictional listed food/);
  const href = landing.match(/href="([^"]+)">Show today’s menus<[/]a>/)?.[1];
  assert.ok(href, 'the authoritative school day can be chosen without entering it twice');
  const choice = new URL(href, origin);
  assert.equal(choice.pathname, schoolPath);
  assert.deepEqual(Object.fromEntries(choice.searchParams), { today: '1' });

  for (const day of [previousDay, currentDay]) {
    const f = fixture(day, { todayMenus: true });
    const opened = await f.render(choice);
    assert.match(opened, /Published canteen menus/);
    const selected = follow(opened, /^Lunch/);
    const range = { from: day, to: day };
    assert.deepEqual(await openMemberCanteen(key, actor, school, selected.searchParams.get('selection')!),
      { kind: 'detail', range, menu, servingOn: day });
    assert.deepEqual(f.requests, [membership, caps, menus + '?' + new URLSearchParams({ ...range, limit: '25' })]);
  }
  const off = fixture(currentDay, { enabled: false });
  await assert.rejects(off.render(choice), noAccess);
  assert.deepEqual(off.requests, [membership, caps]);
  const unlinked = fixture(currentDay, { available: false });
  await assert.rejects(unlinked.render(choice), noAccess);
  assert.deepEqual(unlinked.requests, [membership]);
  for (const invalid of ['today=1&today=1', 'today=0', 'today=1&selection=old', 'today=1&from='+previousDay+'&to='+previousDay]) {
    const f = fixture(currentDay);
    await assert.rejects(f.render(new URL(schoolPath + '?' + invalid, origin)), noAccess);
    assert.deepEqual(f.requests, []);
  }
});

test('an invalid canteen date pair retains only independently valid school-bounded inputs, with no menu request', async () => {
  const f = fixture(currentDay);
  const values = (html: string, name: 'from' | 'to') => {
    const input = html.match(new RegExp('<input[^>]+name="' + name + '"[^>]*>'))?.[0];
    assert.ok(input);
    return input.match(/ value="([^"]*)"/)?.[1] ?? '';
  };
  for (const [query, from, to] of [
    ['from=2028-03-05&to=2028-03-04', '2028-03-05', '2028-03-04'],
    ['from=2028-03-01&to=2028-04-05', '2028-03-01', '2028-04-05'],
    ['from=2028-03-01', '2028-03-01', ''],
    ['from=2028-02-29&to=2028-03-04', '', '2028-03-04'],
    ['from=2028-03-05&to=2028-06-30', '2028-03-05', ''],
    ['from=2028-02-30&to=2028-06-29', '', '2028-06-29'],
    ['from=2028-03-05&from=2028-03-06&to=2028-03-06', '', '2028-03-06'],
    ['from=2028-03-05&to=%3Cbad%3E', '2028-03-05', ''],
  ]) {
    const html = await f.render(new URL(schoolPath + '?' + query, origin));
    assert.match(html, /Choose two in-range dates in order/);
    assert.doesNotMatch(html, /Published canteen menus|Fictional listed food|&lt;bad&gt;/);
    assert.equal(values(html, 'from'), from, query);
    assert.equal(values(html, 'to'), to, query);
    assert.deepEqual(f.requests.splice(0), [membership, caps]);
  }

  const corrected = { from: '2028-03-01', to: '2028-03-04' };
  const opened = await f.render(new URL(schoolPath + '?' + new URLSearchParams(corrected), origin));
  assert.match(opened, /Published canteen menus/);
  assert.doesNotMatch(opened, /Choose two in-range dates in order/);
  assert.equal(values(opened, 'from'), corrected.from);
  assert.equal(values(opened, 'to'), corrected.to);
  assert.deepEqual(f.requests, [membership, caps, menus + '?' + new URLSearchParams({ ...corrected, limit: '25' })]);
});

test('exact member lookup does not publish partial or mismatched contents, and retry remains one current signed menu', async () => {
  const selection=await sealMemberCanteen(key,actor,school,{kind:'detail',range:oldRange,menu,servingOn,listAfter:after});
  const selected=new URL(schoolPath+'?selection='+selection,origin);
  const f=fixture(currentDay);
  for(const issue of [
    ()=>privateReply(fixtureMenu,206),()=>privateReply(fixtureMenu,200,{'Content-Range':'bytes 0-7/16'}),
    ()=>privateReply({...fixtureMenu,id:after}),()=>privateReply({...fixtureMenu,servingOn:currentDay}),
    ()=>Response.json(fixtureMenu),()=>privateReply(fixtureMenu,200,{'content-type':'text/plain'}),
    ()=>privateReply({...fixtureMenu,unrelated:'z'.repeat(17_000)}),
    ()=>new Response('{',{headers:{'Cache-Control':'no-store','Content-Type':'application/json'}}),
    ()=>new Response(null,{status:503}),()=>{throw new DOMException('Synthetic timeout','TimeoutError');},
  ]){
    f.overrides.detail=issue;
    const html=await f.render(selected);
    assert.match(html,/Current published menu could not be verified/);
    assert.doesNotMatch(html,/Fictional listed food|Original serving times|No menus are published/);
    assert.equal(follow(html,/Check this exact menu again/).href,selected.href);
    const back=follow(html,/Back to menus for this serving date/);
    assert.deepEqual(await openMemberCanteen(key,actor,school,back.searchParams.get('selection')!),{kind:'list',range:exactRange});
    assert.deepEqual(f.requests.splice(0),[membership,caps,exact]);
  }
  f.overrides.detail=()=>privateReply(fixtureMenu);
  assert.match(await f.render(selected),/Fictional listed food/);
  assert.deepEqual(f.requests.splice(0),[membership,caps,exact]);
  f.overrides.detail=()=>new Response(null,{status:404});
  await assert.rejects(f.render(selected),noAccess);
  assert.deepEqual(f.requests,[membership,caps,exact]);
});

test('unverified exact date list cannot claim zero or link to an unverified menu; explicit date retry preserves scope',async()=>{
  const f=fixture(currentDay);
  const path=schoolsList(exactRange);
  const bad=[
    ()=>privateReply([],206),()=>privateReply([],200,{'Content-Range':'items 0-1/3'}),
    ()=>privateReply([fixtureMenu,fixtureMenu]),()=>privateReply([{...fixtureMenu,servingOn:currentDay}]),
    ()=>privateReply([],200,{'Cache-Control':'private'}),
    ()=>privateReply([{...fixtureMenu,extra:'z'.repeat(265_000)}]),
    ()=>new Response(null,{status:504}),
  ];
  for(const issue of bad){
    f.overrides.list=issue;
    const html=await f.render(path);
    assert.match(html,/Current published menus could not be verified/);
    assert.doesNotMatch(html,/No menus are published|Fictional listed food|Choose two in-range dates|Next page/);
    const href=html.match(/href="([^"]+)">Check these serving dates again<\/a>/)?.[1];
    assert.equal(new URL(href!.replaceAll('&amp;','&'),origin).href,path.href);
    assert.deepEqual(f.requests.splice(0),[membership,caps,menus+'?'+new URLSearchParams({...exactRange,limit:'25'})]);
  }
  f.overrides.list=()=>privateReply([]);
  assert.match(await f.render(path),/No menus are published on this page/);
  f.overrides.list=()=>new Response(null,{status:403});
  await assert.rejects(f.render(path),noAccess);
});

function schoolsList(dates:{from:string;to:string}){
  return new URL(schoolPath+'?'+new URLSearchParams(dates),origin);
}
