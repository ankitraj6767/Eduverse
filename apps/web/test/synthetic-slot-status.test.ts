import assert from 'node:assert/strict';
import {existsSync, readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname, resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement, type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web = fileURLToPath(new URL('../', import.meta.url)), external = createRequire(import.meta.url);
const id = (n: number) => '37c941f3-cc20-4cf1-8031-' + String(n).padStart(12, '0');
const schoolId = id(1), caseId = id(2), docId = id(3), after = id(4);
const origin = 'http://127.0.0.1:8080', membership = '/api/v1/me/schools';
const root = '/api/v1/schools/' + schoolId + '/admission-cases/' + caseId;
const capability = root + '/document-content-capability';
const list = root + '/documents?limit=17&after=' + after;
const availability = root + '/documents/' + docId + '/content/availability';
const docList = '/workspace/' + schoolId + '/admissions/' + caseId + '/test-documents';
const slot = docList + '/' + docId;
const notFound = new Error('not found'), signIn = new Error('sign in');
const access = ['admissions.read', 'admissions.documents.manage'];
type State = {state: string; canUpload: boolean; canDownload: boolean};
const scanning: State = {state: 'SCANNING', canUpload: false, canDownload: false};
const clean: State = {state: 'CLEAN', canUpload: false, canDownload: true};
const pending: State = {state: 'PENDING', canUpload: true, canDownload: false};

function fixture({listCode = 200, badList = false, timedOut = false, state = scanning, availabilityCode = 200,
  gateCode = 200, permissions = access, token = 'fictional-staff', rawCursor = after, exactRow = 'visible', rowState = 'PENDING'}: {
  listCode?: number; badList?: boolean; timedOut?: boolean; state?: State; availabilityCode?: number|Error;
  gateCode?: number; permissions?: string[]; token?: string; rawCursor?: string | string[]; exactRow?: 'visible'|'missing'|'sentinel'; rowState?: string;
} = {}) {
  const calls: string[] = [];
  let exactResponse = availabilityCode;
  const localFetch: typeof fetch = async (url, options) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, origin);
    assert.equal(options?.method, 'GET');
    assert.equal(options?.cache, 'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'), 'Bearer ' + token);
    const path = url.pathname + url.search;
    calls.push(path);
    if (path === membership) return Response.json([{id: schoolId, slug: 'test-school', displayName: 'Fixture', permissions}]);
    if (path === capability) return gateCode === 200 ? Response.json({enabled: true}) : new Response(null, {status: gateCode});
    if (path === availability) {
      if(exactResponse instanceof Error)throw exactResponse;
      return exactResponse === 200 ? Response.json(state) : new Response(null, {status: exactResponse});
    }
    assert.equal(path, list);
    if (timedOut) throw new DOMException('Fixture deadline', 'TimeoutError');
    if (listCode !== 200) return new Response(null, {status: listCode});
    const exact = {id:docId,label:'Fictional test slot',state:rowState};
    const unrelated = Array.from({length:16},(_,index)=>({id:id(50+index),label:'Other fictional slot',state:'PENDING'}));
    return Response.json(badList ? [{id:'bad'}] : exactRow==='visible' ? [exact] :
      exactRow==='sentinel' ? [...unrelated,exact] : unrelated);
  };
  const cache = new Map<string, unknown>();
  function load(path: string): unknown {
    if (cache.has(path)) return cache.get(path);
    const {outputText, diagnostics} = ts.transpileModule(readFileSync(path, 'utf8'), {fileName: path, reportDiagnostics: true,
      compilerOptions: {module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, jsx: ts.JsxEmit.ReactJSX,
        esModuleInterop: true, ignoreDeprecations: '6.0'}});
    assert.deepEqual(diagnostics, []);
    const module = {exports: {}};
    const from = (specifier: string): unknown => {
      if (specifier === 'server-only') return {};
      if (specifier === 'next/navigation') return {
        notFound: () => {throw notFound;}, redirect: (url: string) => {assert.equal(url, '/workspace'); throw signIn;},
      };
      if (specifier === 'next/link') return ({children, href, prefetch}: {children: ReactNode; href: string; prefetch: boolean}) =>
        createElement('a', {href, 'data-prefetch': prefetch === false ? 'off' : 'on'}, children);
      if (!specifier.startsWith('.')) return external(specifier);
      const target = resolve(dirname(path), specifier);
      if (target === resolve(web, 'lib/auth')) return {sessionToken: async () => token};
      return load([target, target + '.ts', target + '.tsx'].find(existsSync) ?? target);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], {filename: path})(
      from, module, module.exports, localFetch, {env: {EDUVERSE_API_ORIGIN: origin}});
    cache.set(path, module.exports);
    return module.exports;
  }
  const Page = (load(resolve(web, 'app/workspace/[schoolId]/admissions/[caseId]/test-documents/[docId]/page.tsx')) as {
    default: (props: {params: Promise<{schoolId: string; caseId: string; docId: string}>;
      searchParams: Promise<{after: string | string[]}>}) => Promise<ReactNode>;
  }).default;
  return {calls, restoreAvailability:()=>{exactResponse=200;}, render: async () => renderToStaticMarkup(await Page({params: Promise.resolve({schoolId, caseId, docId}),
    searchParams: Promise.resolve({after: rawCursor})}))};
}

test('label-list outage keeps exact scan status and case/slot recovery links, without file controls', async () => {
  const f = fixture({listCode: 503});
  const html = await f.render();
  assert.ok(html.includes('<h1>Synthetic document slot</h1>'));
  assert.ok(html.includes('Awaiting scan verdict'));
  assert.ok(html.includes(docList + '?after=' + after));
  assert.ok(html.includes(slot + '?after=' + after));
  assert.ok(!html.includes('Upload to this exact slot') && !html.includes('Download exact clean test file'));
  assert.deepEqual(f.calls, [membership, capability, availability, list]);
});

test('typed label timeout does not hide exact clean-file availability; pending shows the same exact upload form', async () => {
  const cleanHtml = await fixture({timedOut: true, state: clean}).render();
  assert.ok(cleanHtml.includes('href="' + slot + '/content">Download exact clean test file'));
  assert.ok(!cleanHtml.includes('Upload to this exact slot'));
  const pendingHtml = await fixture({listCode: 502, state: pending}).render();
  assert.ok(pendingHtml.includes('Pending upload') && pendingHtml.includes('Upload to this exact slot'));
  assert.ok(!pendingHtml.includes('Download exact clean test file'));
});

test('successful matching label remains present, but label-list state never controls file actions', async () => {
  const html = await fixture({state: scanning}).render();
  assert.ok(html.includes('<h1>Fictional test slot</h1>'));
  assert.ok(html.includes('Awaiting scan verdict'));
  assert.ok(!html.includes('Upload to this exact slot'));
});

test('label-list auth denial, missing scope and malformed metadata are not swallowed', async () => {
  await assert.rejects(fixture({listCode: 401}).render(), signIn);
  for (const status of [403, 404]) await assert.rejects(fixture({listCode: status}).render(), notFound);
  await assert.rejects(fixture({badList: true}).render(), {name: 'ZodError'});
});

// The only links on uncorroborated recovery reuse the already requested case and
// slot URLs. The page does not disclose a slot, its state, or the error response.
function assertUnconfirmedRecovery(html: string) {
  assert.match(html, /<h1>Test document status unavailable<[/]h1>/);
  assert.match(html, /role="status">The requested test document could not be checked[.]/);
  assert.doesNotMatch(html, /Fictional test slot|Other fictional slot|Fixture deadline|503|Test file custody|Exact slot|<code|<form|<input|Upload and scan|Staff review|Awaiting scan verdict|Clean verdict|Pending upload|\/content"/);
  assert.deepEqual(Array.from(html.matchAll(/href="([^"]+)"/g), (match) => match[1]), [
    docList + '?after=' + after, slot + '?after=' + after,
  ]);
}

test('failed exact availability never supplies slot details, even if the label list is also unavailable', async () => {
  await assert.rejects(fixture({availabilityCode: 401, listCode: 503}).render(), signIn);
  await assert.rejects(fixture({availabilityCode: 404, listCode: 503}).render(), notFound);
  const unavailable = fixture({availabilityCode: 503, listCode: 503});
  assertUnconfirmedRecovery(await unavailable.render());
  assert.deepEqual(unavailable.calls, [membership, capability, availability, list]);
  await assert.rejects(fixture({state: {...scanning, canDownload: true}, listCode: 503}).render(), {name: 'ZodError'});
});

test('invalid cursor and anonymous, non-document staff or provider-disabled case never reach exact reads', async () => {
  for (const [f, error, calls] of [
    [fixture({rawCursor: [after, after]}), notFound, []],
    [fixture({token: ''}), signIn, []],
    [fixture({permissions: ['admissions.read']}), notFound, [membership]],
    [fixture({gateCode: 404}), notFound, [membership, capability]],
  ] as const) {
    await assert.rejects(f.render(), error);
    assert.deepEqual(f.calls, calls);
  }
});


test('a temporary exact file status outage preserves only a verified slot and its explicit same-cursor recheck',async()=>{
  for(const availabilityCode of [503,new DOMException('Private deadline','TimeoutError')]){
    const f=fixture({state:clean,availabilityCode,rowState:'CLEAN'});
    const blocked=await f.render();
    assert.match(blocked,/<h1>Fictional test slot<[/]h1>/);
    assert.match(blocked,/<dt>Upload and scan<[/]dt><dd>Could not be verified<[/]dd>/);
    assert.match(blocked,/Upload and download are unavailable until the file status can be checked/);
    assert.match(blocked,/Not recorded by this synthetic tool/);
    assert.doesNotMatch(blocked,/Clean verdict|Download exact clean test file|Upload to this exact slot|Private deadline|\/content"/);
    assert.ok(blocked.includes('href="'+docList+'?after='+after+'"'));
    assert.ok(blocked.includes('href="'+slot+'?after='+after+'">Refresh slot status'));
    assert.deepEqual(f.calls,[membership,capability,availability,list]);

    f.restoreAvailability();
    const refreshed=await f.render();
    assert.match(refreshed,/Clean verdict/);
    assert.ok(refreshed.includes('href="'+slot+'/content">Download exact clean test file'));
    assert.doesNotMatch(refreshed,/Upload and download are unavailable/);
    assert.equal(f.calls.filter(path=>path===availability).length,2);
  }
});

test('a mismatched or non-visible list slot cannot corroborate an availability outage',async()=>{
  const variants: string[] = [];
  for(const exactRow of ['missing','sentinel'] as const){
    const f=fixture({exactRow,availabilityCode:503,rowState:'CLEAN'});
    const html=await f.render();
    assertUnconfirmedRecovery(html);
    assert.deepEqual(f.calls,[membership,capability,availability,list]);
    variants.push(html);
  }
  assert.equal(variants[0], variants[1], 'the extra pagination row cannot change the response');
  await assert.rejects(fixture({availabilityCode:403,rowState:'CLEAN'}).render(),notFound);
  await assert.rejects(fixture({availabilityCode:503,badList:true}).render(),{name:'ZodError'});
});
