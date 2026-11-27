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

function fixture({ signedIn = true, status = 200 }: { signedIn?: boolean; status?: number } = {}) {
  const requests: string[] = [];
  const modules = new Map<string, Record<string, unknown>>();
  const fetchFixture: typeof fetch = async (input, init) => {
    assert.ok(input instanceof URL);
    assert.equal(input.origin, 'http://127.0.0.1:8080');
    assert.ok(init);
    assert.equal(init.method, 'GET');
    assert.equal(init.cache, 'no-store');
    assert.equal(new Headers(init.headers).get('Authorization'), 'Bearer ' + token);
    requests.push(input.pathname + input.search);
    if (input.pathname === '/api/v1/me/schools') return Response.json([{id:school,slug:'orchard',displayName:'Synthetic school',permissions:[]}]);
    assert.equal(input.pathname, calendarPath);
    if (status !== 200) return new Response(null,{status});
    return Response.json([{id:'b88ac8bf-6223-4fcf-87ce-000000000001',kind:'CLOSURE',title:'Synthetic school closure',
      startsOn:'2025-09-04',endsOn:'2025-09-04',classLabel:null,section:null}]);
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
      if (path.endsWith('.module.css')) return { panel:'panel',form:'form',results:'results',eventList:'event-list',event:'event',closure:'closure' };
      if (!path.startsWith('.')) return requireExternal(path);
      const resolved = resolve(dirname(file),path);
      if (resolved === resolve(web,'lib/auth')) return {
        sessionToken: async () => signedIn ? token : null,
        key: () => { throw new Error('Unexpected event registration'); },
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
    assert.deepEqual(requests,['/api/v1/me/schools',calendarPath + '?from=2025-09-03&to=2025-09-30&limit=25']);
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
