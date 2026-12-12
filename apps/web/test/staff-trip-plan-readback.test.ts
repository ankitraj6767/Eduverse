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

type Query = Record<string, string | string[] | undefined>;
type ActionResult = Awaited<ReturnType<typeof import('../app/workspace/[schoolId]/transport-trips/actions.ts').createReviewedTrip>>;
const root = fileURLToPath(new URL('../', import.meta.url));
const requireExternal = createRequire(import.meta.url);
const id = (n: number) => '89f7c81a-36c0-4e54-81a7-' + String(n).padStart(12, '0');
const school = { id: id(23), slug: 'synthetic-school', displayName: 'Synthetic School' };
const anchor = id(30);
const route = { id: id(33), label: 'Synthetic route', code: 'BUS-NORTH', state: 'PUBLISHED' };
const scope = { school: school.id, route: route.id, routeAfter: anchor };
const origin = 'http://127.0.0.1:8080';
const planDay = '2027-03-17'; // Beyond the normal +7-day list, but inside the native 90-day planning range.
const today = '2027-01-26';
const query = { day: planDay, direction: 'DROP_OFF', routeAfter: anchor };
const trip = { id: id(555), serviceOn: planDay, direction: 'DROP_OFF', state: 'READY', revision: 0 };
const pickup = { ...trip, id: id(444), direction: 'PICKUP', state: 'CANCELLED', revision: 1 };
const list = '/api/v1/schools/' + school.id + '/transport/routes/' + route.id + '/trips';
const routeBase = '/workspace/' + school.id + '/transport-trips/' + route.id;
const denied = new Error('Synthetic scope not found');
const login = new Error('Synthetic sign-in required');
const exactHref = routeBase + '/plan-check?' + new URLSearchParams(query);
const noConfirmed = /No recorded trip was returned/;
const formRoot = 'app/workspace/[schoolId]/transport-trips';

function fixture({
  permissions = ['transport.trips.manage'], canPlan = true, hasRoute = true, signed = true,
  check = () => Response.json([pickup, trip]), create = () => new Response(null, { status: 409 }),
  requestOrigin = origin, currentActionState, windowRead, routeState = 'PUBLISHED',
}: {
  permissions?: string[]; canPlan?: boolean; hasRoute?: boolean; signed?: boolean;
  check?: () => Response; create?: () => Response; requestOrigin?: string; currentActionState?: ActionResult; windowRead?:()=>Response; routeState?:'PUBLISHED'|'ARCHIVED';
} = {}) {
  const calls: { path: string; method: string; query: Record<string, string>; body: unknown }[] = [];
  const invalidations: string[] = [];
  const modules = new Map<string, Record<string, unknown>>();
  const fetchFixture: typeof fetch = async (url, options) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, origin);
    assert.equal(options?.cache, 'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'), 'Bearer synthetic-only');
    const path = url.pathname, query = Object.fromEntries(url.searchParams);
    const method = options?.method ?? 'GET', body = options?.body ? JSON.parse(String(options.body)) : undefined;
    calls.push({ path, method, query, body });
    if (path === '/api/v1/me/schools') return Response.json([{ ...school, permissions }]);
    if (path.endsWith('/transport/trip-capabilities')) return Response.json({ canRead: true, canPlan, schoolToday: today, timezone: 'Asia/Kolkata' });
    if (path.endsWith('/transport/trip-routes')) return Response.json(hasRoute ? [{...route,state:routeState}] : []);
    assert.equal(path, list);
    if (method === 'POST') {
      assert.deepEqual(body, { serviceOn: planDay, direction: 'DROP_OFF' });
      assert.deepEqual(query, {});
      return create();
    }
    assert.equal(method, 'GET');
    if(query.limit==='21'){
      assert.ok(windowRead);
      assert.equal(body,undefined);
      return windowRead();
    }
    assert.deepEqual(query, { from: planDay, to: planDay, limit: '3' });
    assert.equal(body, undefined);
    return check();
  };
  function load(file: string): Record<string, unknown> {
    const cached = modules.get(file);
    if (cached) return cached;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true, compilerOptions: {
        module: ts.ModuleKind.CommonJS, jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022,
        esModuleInterop: true, ignoreDeprecations: '6.0',
      },
    });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    modules.set(file, module.exports);
    const importPath = (name: string): unknown => {
      if (name === 'server-only') return {};
      if (name === 'next/headers') return { headers: async () => new Headers({ origin: requestOrigin }) };
      if (name === 'next/cache') return { revalidatePath: (path: string) => invalidations.push(path) };
      if (name === 'next/navigation') return { notFound: () => { throw denied; }, redirect: () => { throw login; } };
      if (name === 'next/link') return ({ children, href }: { children?: ReactNode; href: string }) => createElement('a', { href }, children);
      if (name.endsWith('.module.css')) return { form: 'form' };
      if (name === 'react' && file.endsWith('/forms.tsx') && currentActionState) {
        const choices = [planDay, 'DROP_OFF', true];
        return {
          useState: () => [choices.shift(), () => {}],
          useSyncExternalStore: () => true,
          useActionState: () => [currentActionState, () => {}, false],
        };
      }
      if (!name.startsWith('.')) return requireExternal(name);
      const path = resolve(dirname(file), name);
      if (path === resolve(root, 'lib/auth')) return { sessionToken: async () => signed ? 'synthetic-only' : null, appOrigin: () => origin };
      return load([path, path + '.ts', path + '.tsx'].find(existsSync) ?? path);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      importPath, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: origin } },
    );
    return module.exports;
  }
  const submit = async (confirmed = 'yes') => {
    const action = load(resolve(root, formRoot, 'actions.ts')) as typeof import('../app/workspace/[schoolId]/transport-trips/actions.ts');
    const form = new FormData();
    form.set('serviceOn', planDay);
    form.set('direction', 'DROP_OFF');
    form.set('confirmed', confirmed);
    return action.createReviewedTrip(scope, form);
  };
  const render = async (selection: Query = query, ids = { schoolId: school.id, routeId: route.id }) => {
    const page = load(resolve(root, formRoot, '[routeId]/plan-check/page.tsx')) as typeof import('../app/workspace/[schoolId]/transport-trips/[routeId]/plan-check/page.tsx');
    return renderToStaticMarkup(await page.default({ params: Promise.resolve(ids), searchParams: Promise.resolve(selection) }));
  };
  const form = () => {
    const forms = load(resolve(root, formRoot, 'forms.tsx')) as typeof import('../app/workspace/[schoolId]/transport-trips/forms.tsx');
    return renderToStaticMarkup(createElement(forms.PlanTripForm, { scope, route: { ...route, state: 'PUBLISHED' }, today, url: routeBase }));
  };
  const renderWindow=async(selection:Query)=>{
    const page=load(resolve(root,formRoot,'[routeId]/page.tsx')) as typeof import('../app/workspace/[schoolId]/transport-trips/[routeId]/page.tsx');
    return renderToStaticMarkup(await page.default({
      params:Promise.resolve({schoolId:school.id,routeId:route.id}),searchParams:Promise.resolve(selection),
    }));
  };
  return { calls, invalidations, submit, render, renderWindow, form, writes: () => calls.filter(row => row.method !== 'GET'),
    exactReads: () => calls.filter(row => row.path === list && row.method === 'GET') };
}

test('a conflict, timeout or mismatched success response provides the exact manual check without a read or resend', async () => {
  for (const create of [
    () => new Response(null, { status: 409 }),
    () => { throw new DOMException('Synthetic write timeout', 'TimeoutError'); },
    () => Response.json({ ...trip, direction: 'PICKUP' }, { status: 201 }),
  ]) {
    const f = fixture({ create });
    const result = await f.submit();
    assert.equal(result.kind, 'stale');
    assert.equal(result.checkPlanHref, exactHref);
    assert.equal(result.tripId, undefined);
    assert.equal(f.writes().length, 1);
    assert.deepEqual(f.exactReads(), []);
    assert.deepEqual(f.invalidations, []);
  }
});

test('success and authorization failures preserve the ordinary submit path and never advertise a fallback for denial', async () => {
  const ok = fixture({ create: () => Response.json(trip, { status: 201 }) });
  const saved = await ok.submit();
  assert.equal(saved.kind, 'success');
  assert.equal(saved.tripId, trip.id);
  assert.equal(saved.checkPlanHref, undefined);
  assert.equal(ok.writes().length, 1);
  assert.deepEqual(ok.exactReads(), []);
  assert.deepEqual(ok.invalidations, [routeBase]);
  for (const failure of [400, 401, 403, 404]) {
    const f = fixture({ create: () => new Response(null, { status: failure }) });
    const result = await f.submit();
    assert.equal(result.kind, 'error');
    assert.equal(result.checkPlanHref, undefined);
    assert.equal(f.writes().length, 1);
  }
  for (const [requestOrigin, confirmation] of [[origin, 'no'], ['https://untrusted.example', 'yes']]) {
    const f = fixture({ requestOrigin });
    assert.equal((await f.submit(confirmation)).kind, 'error');
    assert.deepEqual(f.calls, []);
  }
});

test('the form offers a deliberate current selection check and an exact actionable link after uncertainty', () => {
  const ready = fixture({ currentActionState: { kind: 'idle' } }).form();
  assert.match(ready, /Check existing trip for this date and direction/);
  assert.ok(ready.includes(exactHref.replaceAll('&', '&amp;')));
  const blocked = fixture({ currentActionState: {
    kind: 'stale', message: 'The request was not confirmed', checkPlanHref: exactHref,
  } }).form();
  assert.match(blocked, /Check the exact trip plan/);
  assert.ok(blocked.includes(exactHref.replaceAll('&', '&amp;')));
  assert.match(blocked, /<fieldset[^>]* disabled/);
  assert.doesNotMatch(blocked, /Reload exact trip information|Check existing trip for this date and direction/);
});

test('readback independently checks the same authenticated published-route scope and opens the existing exact trip', async () => {
  const f = fixture();
  const html = await f.render();
  assert.match(html, /Synthetic route: Drop-off/);
  assert.match(html, /A drop-off trip is recorded: <strong>Ready/);
  assert.match(html, /does not establish who created a trip or whether an earlier planning request succeeded/);
  assert.match(html, /No request was resent/);
  assert.doesNotMatch(html, /Cancelled|frozen riders/i);
  const detail = routeBase + '/' + trip.id + '?' + new URLSearchParams({ routeAfter: anchor, from: planDay, to: planDay });
  assert.ok(html.includes(detail.replaceAll('&', '&amp;')));
  assert.deepEqual(f.calls.map(({ path }) => path), ['/api/v1/me/schools', list.replace('/routes/' + route.id + '/trips', '/trip-capabilities'),
    list.replace('/routes/' + route.id + '/trips', '/trip-routes'), list]);
  assert.deepEqual(f.calls[2].query, { limit: '21', after: anchor });
  assert.equal(f.exactReads().length, 1);
  assert.deepEqual(f.writes(), []);
});

test('no exact-direction row differs from a failed or ambiguous check, never an earlier write verdict', async () => {
  const none = fixture({ check: () => Response.json([pickup]) });
  assert.match(await none.render(), noConfirmed);
  for (const check of [
    () => new Response(null, { status: 503 }),
    () => new Response(null, { status: 429 }),
    () => Response.json([], { status: 206 }),
    () => Response.json([], { headers: { 'Content-Range': 'items 0-0/2' } }),
    () => new Response('not valid response', { status: 200 }),
    () => Response.json([{ ...trip, serviceOn: today }]),
    () => Response.json([trip, { ...trip, id: id(599) }]),
    () => Response.json([trip, { ...pickup, id: trip.id }]),
    () => Response.json([trip, pickup, trip]),
  ]) {
    const f = fixture({ check });
    const html = await f.render();
    assert.match(html, /Its status is unknown/);
    assert.match(html, /Check this plan again/);
    assert.doesNotMatch(html, noConfirmed);
    assert.doesNotMatch(html, /Open this recorded trip/);
    assert.deepEqual(f.writes(), []);
  }
});

test('a foreign school or route, expired planning grant, denied native scope or invalid query discloses no trip', async () => {
  for (const limits of [{ permissions: ['transport.trips.assigned'] }, { canPlan: false }, { hasRoute: false }]) {
    const f = fixture(limits);
    await assert.rejects(f.render(), denied);
    assert.deepEqual(f.exactReads(), []);
  }
  const f = fixture();
  await assert.rejects(f.render(query, { schoolId: id(900), routeId: route.id }), denied);
  await assert.rejects(f.render(query, { schoolId: school.id, routeId: id(940) }), denied);
  await assert.rejects(f.render({ ...query, direction: ['PICKUP', 'DROP_OFF'] }), denied);
  await assert.rejects(f.render({ ...query, day: '2027-02-29' }), denied);
  await assert.rejects(f.render({ ...query, after: id(900) }), denied);
  assert.deepEqual(f.exactReads(), []);
  const unsigned = fixture({ signed: false });
  await assert.rejects(unsigned.render(), login);
  assert.deepEqual(unsigned.calls, []);
  for (const status of [403, 404]) {
    const nativeDenied = fixture({ check: () => new Response(null, { status }) });
    await assert.rejects(nativeDenied.render(), denied);
    assert.equal(nativeDenied.exactReads().length, 1);
    assert.deepEqual(nativeDenied.writes(), []);
  }
});

const ordinaryTripWindow = { routeAfter: anchor, from:'2027-03-01',to:'2027-03-31',after:id(300) };
const usualTripQuery = {limit:'21',from:ordinaryTripWindow.from,to:ordinaryTripWindow.to,after:ordinaryTripWindow.after};
const tripListRead = {path:list,method:'GET',query:usualTripQuery,body:undefined};
const windowHref = routeBase+'?'+new URLSearchParams(ordinaryTripWindow);
function retryWindow(html:string) {
  const href=html.match(/<a [^>]*href="([^"]+)">Check this exact trip page again<\/a>/)?.[1];
  assert.ok(href);
  assert.equal(href.replaceAll('&amp;','&'),windowHref);
}
test('an exact staff route window cannot show contradictory records for the one date and direction', async()=>{
  const first={...trip,direction:'PICKUP',id:id(401)}, second={...first,id:id(402),state:'ENDED',revision:2};
  let current=()=>Response.json([first,second],{headers:{'Cache-Control':'no-store'}});
  const f=fixture({windowRead:()=>current()});
  const html=await f.renderWindow(ordinaryTripWindow);
  assert.equal((html.match(/2027-03-17 · Pickup/g)??[]).length,0,'A route cannot show two records for its same service date and direction');
  assert.match(html,/Trip records for this page could not be verified/);
  assert.match(html,/Synthetic route|BUS-NORTH/);
  assert.doesNotMatch(html,/Plan a route trip|Next page|No trips in this window|>Ready<|>Ended</);
  retryWindow(html);
  assert.deepEqual(f.exactReads(),[tripListRead]);
  assert.deepEqual(f.writes(),[]);
  current=()=>Response.json([first,trip,{...first,id:id(777),serviceOn:'2027-03-18'}],{headers:{'Cache-Control':'no-store'}});
  f.calls.length=0;
  const recovered=await f.renderWindow(ordinaryTripWindow);
  assert.match(recovered,/2027-03-17 · Pickup/);
  assert.match(recovered,/2027-03-17 · Drop-off/);
  assert.match(recovered,/2027-03-18 · Pickup/);
  assert.match(recovered,/Plan a route trip/);
  assert.doesNotMatch(recovered,/Trip records for this page could not be verified/);
  assert.deepEqual(f.exactReads(),[tripListRead]);
  assert.deepEqual(f.writes(),[]);
});

test('duplicate on the lookahead hides contradictory trip window without rendering or requesting another page', async()=>{
  const visible=Array.from({length:20},(_,i)=>({...trip,id:id(400+i),serviceOn:'2027-03-'+String(i+1).padStart(2,'0')}));
  const lookahead={...visible[0],id:id(900),state:'CANCELLED',revision:3};
  const f=fixture({windowRead:()=>Response.json([...visible,lookahead],{headers:{'Cache-Control':'no-store'}})});
  const html=await f.renderWindow(ordinaryTripWindow);
  assert.match(html,/Trip records for this page could not be verified/);
  assert.doesNotMatch(html,/Drop-off|Next page|Plan a route trip/);
  retryWindow(html);
  assert.deepEqual(f.exactReads(),[tripListRead]);
  assert.deepEqual(f.writes(),[]);
});

test('canonical empty, archived and assigned windows still show their truthful scoped read, while hard denial remains hard', async()=>{
  const empty=fixture({windowRead:()=>Response.json([],{headers:{'Cache-Control':'no-store'}})});
  assert.match(await empty.renderWindow(ordinaryTripWindow),/No trips in this window/);
  const archived=fixture({routeState:'ARCHIVED',windowRead:()=>Response.json([pickup],{headers:{'Cache-Control':'no-store'}})});
  const history=await archived.renderWindow(ordinaryTripWindow);
  assert.match(history,/Archived route history/);
  assert.match(history,/Pickup/);
  assert.doesNotMatch(history,/Plan a route trip/);
  const assigned=fixture({permissions:['transport.trips.assigned'],canPlan:false,
    windowRead:()=>Response.json([trip],{headers:{'Cache-Control':'no-store'}})});
  const delegated=await assigned.renderWindow(ordinaryTripWindow);
  assert.match(delegated,/2027-03-17 · Drop-off/);
  assert.doesNotMatch(delegated,/Plan a route trip/);
  for (const [status,error] of [[401,login],[403,denied],[404,denied]] as const) {
    const forbidden=fixture({windowRead:()=>new Response(null,{status})});
    await assert.rejects(forbidden.renderWindow(ordinaryTripWindow),error);
    assert.deepEqual(forbidden.exactReads(),[tripListRead]);
    assert.deepEqual(forbidden.writes(),[]);
  }
});
