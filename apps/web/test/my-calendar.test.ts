import assert from 'node:assert/strict';
import test from 'node:test';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';

import { chooseCalendarRange, inCalendarRange, personalCalendarUrl, publishedCalendarEvent } from '../lib/my-calendar-contracts.ts';

const id = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
test('calendar requires explicit school-local date bounds and only canonical cursors', () => {
  assert.equal(chooseCalendarRange({}).kind, 'empty');
  for (const value of [{ from: '2024-02-29' }, { after: id }, { from: '2025-02-29', to: '2025-03-05' },
    { from: '2025-03-06', to: '2025-03-05' }, { from: '2024-02-29', to: '2025-03-02' },
    { from: ['2024-02-29', '2024-03-01'], to: '2025-03-01' }]) assert.equal(chooseCalendarRange(value).kind, 'invalid');
  const result = chooseCalendarRange({ from: '2024-02-29', to: '2025-03-01', after: id });
  assert.equal(result.kind, 'valid');
  if (result.kind === 'valid') assert.equal(new URL(personalCalendarUrl(id, result.range), 'https://example.test').searchParams.get('after'), id);
});
test('personal projection strips school, class, state and other private fields and preserves overlap boundaries', () => {
  const info = { id, title: 'Holiday', kind: 'CLOSURE', startsOn: '2026-02-04', endsOn: '2026-02-06', classLabel: 'Grade 2', section: 'B' };
  const row = publishedCalendarEvent.parse({ ...info, state: 'PUBLISHED', classId: id, yearId: id, studentName: 'Never exposed' });
  assert.deepEqual(row, info);
  assert.equal(inCalendarRange(row, { from: '2026-02-06', to: '2026-03-01' }), true);
  assert.equal(inCalendarRange(row, { from: '2026-02-07', to: '2026-03-01' }), false);
  assert.equal(publishedCalendarEvent.safeParse({ ...info, section: null }).success, false);
});

const web = fileURLToPath(new URL('../', import.meta.url)), external = createRequire(import.meta.url);
const school = '3d5ec3d0-41cf-4760-a8a3-13275a1aa5b1';
const actor = 'fictional-school-guardian-session';
const range = { from: '2026-02-04', to: '2026-02-06' };
const closure = { id, title: 'Fixture closure', kind: 'CLOSURE', startsOn: '2026-02-04', endsOn: '2026-02-05' };
const signIn = new Error('fixture sign-in'), noAccess = new Error('fixture not found');
const membership = '/api/v1/me/schools', calendar = '/api/v1/schools/' + school + '/my-calendar';
const ownStudent = '/api/v1/schools/' + school + '/my-student';

function fixture(rows: unknown[], status = 200, inSchool = true) {
  const requests: string[] = [];
  const g = new Map<string, Record<string, unknown>>();
  const fetchFixture: typeof fetch = async (url, opts) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, 'http://127.0.0.1:8080');
    assert.equal(opts?.cache, 'no-store');
    assert.equal(opts?.method, 'GET');
    assert.equal(new Headers(opts?.headers).get('Authorization'), 'Bearer ' + actor);
    requests.push(url.pathname + url.search);
    if (url.pathname === membership)
      return Response.json(inSchool ? [{ id: school, slug: 'synthetic-school', displayName: 'Synthetic school' }] : []);
    if (url.pathname === ownStudent) {
      assert.equal(url.search, '');
      return new Response(null, { status: 404, headers: { 'Cache-Control': 'no-store' } });
    }
    assert.equal(url.pathname, calendar);
    return status === 200 ? Response.json(rows) : new Response(null, { status });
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
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>actor,key:()=>Buffer.alloc(32,47)};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(compiled.outputText,['require','module','exports','fetch','process'],{filename:file})(
      importer,mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return mod.exports;
  }

  const {default: Page} = load(resolve(web, 'app/workspace/[schoolId]/my-calendar/page.tsx')) as {
    default: (props: {params: Promise<{schoolId: string}>; searchParams: Promise<Record<string, string>>}) => Promise<ReactNode>;
  };
  return { requests, render: (query: Record<string, string> = range) => Page({
    params: Promise.resolve({schoolId: school}), searchParams: Promise.resolve(query),
  }).then(renderToStaticMarkup) };
}


test('a nonadvancing calendar page cannot reissue the same Next link or certify a partial list', async () => {
  const rowId = (n: number) => '67baf420-2590-4820-bb81-' + String(n).padStart(12, '0');
  const row = (n: number) => ({ ...closure, id: rowId(n), title: 'Fixture closure ' + n, classLabel: null, section: null });
  const after = rowId(24);
  const selectedRange = { ...range, after };
  const request = calendar + '?' + new URLSearchParams({ ...range, limit: '25', after });
  const selectedUrl = personalCalendarUrl(school, selectedRange);
  const validRows = Array.from({length: 25}, (_, i) => row(i + 25));
  const looping = Array.from({length: 25}, (_, i) => row(i + 1));
  const badLookahead = [...validRows.slice(0, 24), {...row(48), id: rowId(48).toUpperCase()}];
  for (const rows of [looping, badLookahead, [row(26), row(25)]]) {
    const f = fixture(rows);
    const html = await f.render(selectedRange);
    assert.ok(!html.includes('href="' + selectedUrl.replaceAll('&', '&amp;') + '">Next page</a>'),
      'Next page must not point to the result page just read');
    assert.match(html, /Published calendar dates could not be verified/);
    assert.doesNotMatch(html, /Fixture closure|No published calendar dates|Next page/);
    const retry = html.match(/href="([^"]+)">Retry this calendar page<[/]a>/)![1].replaceAll('&amp;', '&');
    assert.equal(retry, selectedUrl);
    assert.deepEqual(f.requests, [membership, request]);

    const resumed = fixture(validRows);
    const target = new URL(retry, 'https://fixture.example.test');
    const valid = await resumed.render(Object.fromEntries(target.searchParams));
    assert.match(valid, /Fixture closure 25/);
    assert.match(valid, /School-wide/);
    assert.doesNotMatch(valid, /Fixture closure 49|Retry this calendar page|Verify published closure|\/my-calendar\/closure\?/);
    const next = valid.match(/href="([^"]+)">Next page<[/]a>/)![1].replaceAll('&amp;', '&');
    assert.equal(next, personalCalendarUrl(school, {...range, after: rowId(48)}));
    assert.deepEqual(resumed.requests, [membership, request, ownStudent]);
  }
  const denied = fixture([], 403);
  const unavailable = await denied.render(selectedRange);
  assert.match(unavailable, /The school calendar is not available/);
  assert.doesNotMatch(unavailable, /Retry this calendar page|No published calendar dates/);
  assert.deepEqual(denied.requests, [membership, request]);
  const unlinkedSchool = fixture([], 200, false);
  await assert.rejects(unlinkedSchool.render(selectedRange), noAccess);
  assert.deepEqual(unlinkedSchool.requests, [membership]);
  const empty = fixture([]);
  const emptyPage = await empty.render(selectedRange);
  assert.match(emptyPage, /No published calendar dates/);
  const back = emptyPage.match(/href="([^"]+)">First page<[/]a>/)![1].replaceAll('&amp;', '&');
  assert.equal(back, personalCalendarUrl(school, range));
  assert.doesNotMatch(emptyPage, /Retry this calendar page|Next page/);
  assert.deepEqual(empty.requests, [membership, request]);
});
