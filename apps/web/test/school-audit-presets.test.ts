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
import { auditWindowSchema } from '../lib/school-audit-contracts.ts';

type Query = Record<string, string | string[] | undefined>;
const web = fileURLToPath(new URL('../', import.meta.url));
const requireExternal = createRequire(import.meta.url);
const school = {id: '96e0be19-f7e2-4bf8-bbb3-0a546a100001', slug: 'synthetic-school', displayName: 'Synthetic school'};
const page = '/workspace/' + school.id + '/audit-events';
const auditApi = '/api/v1/schools/' + school.id + '/audit-events';
const membershipsApi = '/api/v1/me/schools';
const routePath = resolve(web, 'app/workspace/[schoolId]/audit-events/page.tsx');
const notFound = new Error('Exact school unavailable'), signIn = new Error('Sign-in needed');
const fixed = '2026-11-01T06:01:00.123Z';
class RequestDate extends Date { constructor() { super(fixed); } }

type Row = {cursor:string;action:string;occurredAt:string;actorSubject?:string};
const sample = {cursor:'inert-cursor', action:'fees.plan.published', occurredAt:'2026-11-01T06:00:00Z', actorSubject:'do-not-render'};
function fixture({granted = true, signedIn = true, auditStatus = 200, data = [sample]}:{
  granted?:boolean; signedIn?:boolean; auditStatus?:number; data?:Row[];
} = {}) {
  const modules = new Map<string, Record<string, unknown>>();
  const calls: {path:string; query:Record<string,string>}[] = [];
  const links: {href:string; prefetch?:boolean}[] = [];
  const fetchFixture: typeof fetch = async (url, options) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, 'http://127.0.0.1:8080');
    assert.equal(options?.method, 'GET');
    assert.equal(options?.cache, 'no-store');
    assert.equal(options?.body, undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'), 'Bearer synthetic-only');
    calls.push({path:url.pathname, query:Object.fromEntries(url.searchParams)});
    if (url.pathname === membershipsApi)
      return Response.json([{...school, permissions:granted ? ['audit.events.read'] : []}]);
    assert.equal(url.pathname, auditApi);
    return auditStatus === 200 ? Response.json(data) : new Response(null, {status:auditStatus});
  };
  function load(file: string): Record<string, unknown> {
    const cached = modules.get(file);
    if (cached) return cached;
    const compiled = ts.transpileModule(readFileSync(file, 'utf8'), {fileName:file, reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS, jsx:ts.JsxEmit.ReactJSX, target:ts.ScriptTarget.ES2022, esModuleInterop:true, ignoreDeprecations:'6.0'}});
    assert.deepEqual(compiled.diagnostics, []);
    const module = {exports:{}};
    modules.set(file, module.exports);
    const importPath = (name: string): unknown => {
      if (name === 'server-only') return {};
      if (name === 'next/navigation') return {notFound:()=>{throw notFound;}, redirect:(where:string)=>{assert.equal(where,'/workspace'); throw signIn;}};
      if (name === 'next/link') return ({children,href,prefetch,className}:{children?:ReactNode; href:string; prefetch?:boolean; className?:string}) => {
        links.push({href,prefetch});
        return createElement('a', {href,className}, children);
      };
      if (name.endsWith('.module.css')) return {panel:'panel', form:'form', items:'items', item:'item'};
      if (!name.startsWith('.')) return requireExternal(name);
      const path = resolve(dirname(file), name);
      if (path === resolve(web, 'lib/auth')) return {sessionToken:async()=>signedIn ? 'synthetic-only' : null};
      return load([path, path+'.ts', path+'.tsx'].find(existsSync) ?? path);
    };
    compileFunction(compiled.outputText, ['require','module','exports','fetch','process','Date'], {filename:file})(
      importPath, module, module.exports, fetchFixture, {env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}}, file === routePath ? RequestDate : Date);
    return module.exports;
  }
  const route = load(routePath) as {default:(args:{params:Promise<{schoolId:string}>; searchParams:Promise<Query>})=>Promise<ReactNode>};
  return {calls, links, async render(query:Query = {}, schoolId=school.id) {
    return renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId}), searchParams:Promise.resolve(query)}));
  }};
}

function quickLinks(html: string) {
  const nav = html.match(/<nav aria-label="Quick audit time windows"[^>]*>(.*?)<\/nav>/)?.[1];
  assert.ok(nav);
  return [...nav.matchAll(/<a href="([^"]+)"[^>]*>([^<]+)<\/a>/g)].map(([, raw, label]) => {
    const url = new URL(raw.replaceAll('&amp;', '&'), 'https://fixture.example.test');
    assert.equal(url.origin, 'https://fixture.example.test');
    assert.equal(url.pathname, page);
    return {href:url.pathname + url.search, label, query:Object.fromEntries(url.searchParams)};
  });
}

test('opening the audit screen offers exact UTC quick ranges without an audit read or Link prefetch', async () => {
  const f = fixture();
  const choices = quickLinks(await f.render());
  assert.deepEqual(choices.map(({label})=>label), ['Last 24 hours','Last 7 days','Last 31 days']);
  const ends = '2026-11-01T06:01:01Z';
  assert.deepEqual(choices.map(({query})=>query), ['2026-10-31T06:01:01Z','2026-10-25T06:01:01Z','2026-10-01T06:01:01Z']
    .map((from)=>({from,to:ends})));
  assert.ok(choices.every(({query})=>auditWindowSchema.safeParse(query).success));
  assert.ok(choices.every(({href})=>f.links.some((entry)=>entry.href===href && entry.prefetch===false)));
  assert.deepEqual(f.calls, [{path:membershipsApi,query:{}}]);
});

test('following a quick range changes only the private GET window/category and starts at the first page', async () => {
  const f = fixture();
  const original = {from:'2026-10-31T11:00:00+05:30', to:'2026-11-01T12:00:00+05:30', prefix:'fees.', after:'opaque-old-page'};
  const choices = quickLinks(await f.render(original));
  assert.ok(choices.every(({query})=>query.prefix==='fees.' && !('after' in query)));
  f.calls.length = 0;
  const content = await f.render(choices[0].query);
  assert.deepEqual(f.calls, [{path:membershipsApi,query:{}}, {path:auditApi,query:{...choices[0].query,limit:'25'}}]);
  assert.match(content, /fees\.plan\.published/);
  assert.doesNotMatch(content, /do-not-render|synthetic-only|opaque-old-page/);
});

test('invalid filters do not fetch a timeline; an allowed category can be carried to a valid recovery range', async () => {
  const f = fixture();
  for (const prefix of [['fees.','calendar.'], 'private.', undefined]) {
    const html = await f.render({from:'bad-date', prefix, after:['malformed']});
    assert.match(html, /Choose a known action category/);
    assert.ok(quickLinks(html).every(({query})=>!('prefix' in query) && !('after' in query)));
  }
  const html = await f.render({from:'bad-date', prefix:'calendar.', after:['malformed']});
  assert.ok(quickLinks(html).every(({query})=>query.prefix==='calendar.' && !('after' in query)));
  assert.deepEqual(f.calls, Array.from({length:4},()=>({path:membershipsApi,query:{}})));
});

test('a quick-range URL still requires the exact current school and audit-read grant', async () => {
  const query = quickLinks(await fixture().render())[0].query;
  const ungranted = fixture({granted:false}), foreign = fixture(), anonymous = fixture({signedIn:false});
  await assert.rejects(ungranted.render(query), (error)=>error===notFound);
  await assert.rejects(foreign.render(query,'96e0be19-f7e2-4bf8-bbb3-0a546a100002'), (error)=>error===notFound);
  await assert.rejects(anonymous.render(query), (error)=>error===signIn);
  assert.deepEqual(ungranted.calls, [{path:membershipsApi,query:{}}]);
  assert.deepEqual(foreign.calls, [{path:membershipsApi,query:{}}]);
  assert.deepEqual(anonymous.calls, []);
  await assert.rejects(fixture({auditStatus:403}).render(query), (error)=>error===notFound);
});

const window = {from:'2026-11-26T00:00:00+05:30',to:'2026-11-25T19:30:00Z',prefix:'fees.'};
const event = (cursor:string,occurredAt:string,action='fees.plan.published') => ({cursor,occurredAt,action});

test('audit review never renders a shaped event outside the exact date or category, including after a cursor',async()=>{
  const valid=event('first','2026-11-25T19:00:00Z');
  const outside=[
    event('before','2026-11-25T18:29:59.999999999Z'),
    event('upper','2026-11-26T01:00:00+05:30'),
    event('past-upper','2026-11-25T19:30:00.000000001Z'),
    event('other-category','2026-11-25T19:00:00Z','other.fees.published'),
    event('similar-category','2026-11-25T19:00:00Z','feesx.plan.published'),
  ];
  const query={...window,after:'opaque-same-selection'};
  for (const item of outside) {
    const f=fixture({data:[valid,item]});
    await assert.rejects(f.render(query),/Unexpected events outside the exact audit filter/);
    assert.deepEqual(f.calls,[{path:membershipsApi,query:{}},{path:auditApi,query:{...query,limit:'25'}}]);
  }
});

test('audit window includes the exact lower instant and valid fractional time just before its exclusive limit across offsets',async()=>{
  const valid=[
    event('last-nanosecond','2026-11-26T00:59:59.999999999+05:30'),
    event('first','2026-11-25T18:30:00.000000000Z'),
  ];
  const f=fixture({data:valid});
  const html=await f.render(window);
  for (const row of valid) assert.ok(html.includes('dateTime="'+row.occurredAt+'"'));
  assert.equal(html.match(/fees\.plan\.published/g)?.length,2);
  assert.deepEqual(f.calls,[{path:membershipsApi,query:{}},{path:auditApi,query:{...window,limit:'25'}}]);

  const all=fixture({data:[...valid,event('different','2026-11-25T18:45:00Z','calendar.event.created')]});
  assert.match(await all.render({...window,prefix:''}),/calendar\.event\.created/);
  assert.deepEqual(all.calls.at(-1),{path:auditApi,query:{from:window.from,to:window.to,limit:'25'}});
});

test('valid audit lookahead preserves exact paging; an out-of-scope lookahead cannot create a misleading next page',async()=>{
  const events=Array.from({length:25},(_,i)=>event('cursor-'+i,'2026-11-25T18:45:00Z'));
  const html=await fixture({data:events}).render(window);
  assert.match(html,/after=cursor-23[^>]*>Next page/);
  assert.equal(html.match(/fees\.plan\.published/g)?.length,24);
  const invalid=fixture({data:[...events.slice(0,24),event('outside','2026-11-25T19:30:00Z')]});
  await assert.rejects(invalid.render(window),/Unexpected events outside the exact audit filter/);
  const expired=await fixture({auditStatus:400}).render({...window,after:'expired'});
  assert.match(expired,/Apply the filters again to restart at the first page/);
  assert.doesNotMatch(expired,/Recorded events/);
});

test('canonical module setting events with native underscore keys render inside the broader school category', async()=>{
  const query={...window,prefix:'school.'};
  const modules=[
    event('feature-one','2026-11-25T19:00:00Z','school.module.event_registration.enabled'),
    event('feature-two','2026-11-25T18:59:00Z','school.module.library_reservations.disabled'),
  ];
  const f=fixture({data:modules}), html=await f.render(query);
  for(const row of modules)assert.ok(html.includes(row.action));
  assert.deepEqual(f.calls,[{path:membershipsApi,query:{}},{path:auditApi,query:{...query,limit:'25'}}]);
});

test('the recorded module changes filter keeps its prefix on quick ranges and excludes other school audit actions',async()=>{
  const query={...window,prefix:'school.module.'};
  const data=[event('feature-one','2026-11-25T19:00:00Z','school.module.event_registration.enabled')];
  const f=fixture({data}), html=await f.render(query);
  assert.match(html,/<option value="school\.module\." selected="">School module setting changes<[/]option>/);
  assert.ok(quickLinks(html).every(({query})=>query.prefix==='school.module.'&&!('after' in query)));
  assert.match(html,/school\.module\.event_registration\.enabled/);
  assert.deepEqual(f.calls,[{path:membershipsApi,query:{}},{path:auditApi,query:{...query,limit:'25'}}]);

  const unrelated=fixture({data:[...data,event('unrelated','2026-11-25T18:59:00Z','school.member.created')]});
  await assert.rejects(unrelated.render(query),/Unexpected events outside the exact audit filter/);
  const expired=fixture({granted:false});
  await assert.rejects(expired.render(query),notFound);
  assert.deepEqual(expired.calls,[{path:membershipsApi,query:{}}]);
  await assert.rejects(fixture({auditStatus:403}).render(query),notFound);
});

test('the module-action exception does not accept unrelated underscores or non-toggle module outcomes',async()=>{
  for(const action of ['school.member_role.created','school.module.event_registration.edited',
    'school.module.event_registration.enabled.extra','school.module.bad/key.enabled']) {
    const f=fixture({data:[event('not-native-shape','2026-11-25T19:00:00Z',action)]});
    await assert.rejects(f.render({...window,prefix:'school.'}),{name:'ZodError'});
  }
});
