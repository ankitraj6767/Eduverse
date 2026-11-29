import assert from 'node:assert/strict';
import {existsSync, readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname, resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {isValidElement, type ReactElement} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import type {FormState} from '../app/workspace/[schoolId]/admissions/forms/actions.ts';
import type {ManagedForm} from '../lib/managed-admission-form-contracts.ts';

const web = fileURLToPath(new URL('../', import.meta.url)), outside = createRequire(import.meta.url);
const id = (n: number) => '37c941f3-cc20-4cf1-8031-' + String(n).padStart(12, '0');
const school = id(1), formId = id(2), token = 'synthetic-configurator';
const current: ManagedForm = {id: formId, pipelineId: id(3), formKey: 'grade-five', title: 'Grade five',
  questions: [], guidance: '', enabled: false, revision: 8};
const next: ManagedForm = {...current, enabled: true, revision: 9};
const initial: FormState = {kind: 'idle', messages: []};
const origin = 'https://eduverse.invalid', apiOrigin = 'http://127.0.0.1:8080';
const root = '/workspace/' + school + '/admissions/forms';
const apiRoot = '/api/v1/schools/' + school + '/admission-forms';
const api = apiRoot + '/' + formId + '/publication', member = '/api/v1/me/schools';
const formSource = 'app/workspace/[schoolId]/admissions/forms/';
const disabledWrite = /<button(?=[^>]*type="submit")(?=[^>]*disabled="")[^>]*>/;
type Handler = (previous: FormState, form: FormData) => Promise<FormState>;
function fields(revision = current.revision, confirm = true, wasEnabled = current.enabled) {
  const body = new FormData();
  body.set('expectedRevision', String(revision));
  body.set('expectedEnabled', String(wasEnabled));
  if (confirm) body.set('confirm', 'on');
  return body;
}
function fixture({reply = next, status = 200, browserLost = false, requestOrigin = origin, grants = ['admissions.configure']}: {
  reply?: object | Error; status?: number; browserLost?: boolean; requestOrigin?: string; grants?: string[];
} = {}) {
  const requests: {path: string; method: string; body?: string}[] = [], revalidated: string[] = [];
  let reloadCount = 0, browserCalls = 0, state = initial, handler: Handler | undefined;
  let selected: string | null | boolean = null, mirroredRecord=current, lastReceipt:ManagedForm|undefined;
  let replyNow=reply,statusNow=status;
  const pages = new Map<string, unknown>();
  const syntheticFetch: typeof fetch = async (url, spec) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, apiOrigin);
    assert.equal(spec?.cache, 'no-store');
    assert.equal(new Headers(spec?.headers).get('Authorization'), 'Bearer ' + token);
    requests.push({path: url.pathname, method: spec?.method ?? '', body: spec?.body as string | undefined});
    if (url.pathname === member) {
      assert.equal(spec?.method, 'GET');
      return Response.json([{id: school, slug: 'fictional-school', displayName: 'Fictional school', permissions: grants}]);
    }
    assert.equal(url.pathname, api);
    assert.equal(spec?.method, 'PUT');
    if (replyNow instanceof Error) throw replyNow;
    if (statusNow >= 400) return new Response('Private upstream detail', {status:statusNow});
    return statusNow === 204 ? new Response(null, {status:statusNow}) : Response.json(replyNow, {status:statusNow});
  };
  function load(path: string): unknown {
    if (pages.has(path)) return pages.get(path);
    const {outputText, diagnostics} = ts.transpileModule(readFileSync(path, 'utf8'), {
      fileName: path, reportDiagnostics: true,
      compilerOptions: {module: ts.ModuleKind.CommonJS, jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022,
        esModuleInterop: true, ignoreDeprecations: '6.0'},
    });
    assert.deepEqual(diagnostics, []);
    const module = {exports: {}};
    const from = (name: string): unknown => {
      if (name === 'server-only' || name.endsWith('.module.css')) return {};
      if (name === 'next/cache') return {revalidatePath: (path: string) => revalidated.push(path)};
      if (name === 'next/headers') return {headers: async () => new Headers({origin: requestOrigin})};
      if (name === 'react') return {
        useSyncExternalStore: () => true,
        useState: (value: ManagedForm | string | boolean | null | undefined) => value===undefined
          ? [lastReceipt,(next:ManagedForm)=>{lastReceipt=next;}]
          : value && typeof value === 'object'
            ? [mirroredRecord,(next:ManagedForm)=>{mirroredRecord=next;}]
            : [selected,(next:string|boolean|null)=>{selected=next;}],
        useActionState: (callback: Handler) => {handler = callback; return [state, () => {}, false];},
      };
      if (!name.startsWith('.')) return outside(name);
      const local = resolve(dirname(path), name);
      if (local === resolve(web, 'lib/auth')) return {appOrigin: () => origin, sessionToken: async () => token};
      if (browserLost && name === './actions') return {savePublication: async () => {
        browserCalls++;
        throw new Error('Private browser transport error');
      }};
      return load([local, local + '.ts', local + '.tsx'].find(existsSync) ?? local);
    };
    compileFunction(outputText, ['require','module','exports','fetch','process','window'], {filename: path})(
      from, module, module.exports, syntheticFetch, {env: {EDUVERSE_API_ORIGIN: apiOrigin}},
      {location: {reload: () => {reloadCount++;}}});
    pages.set(path, module.exports);
    return module.exports;
  }
  const component = load(resolve(web, formSource + 'editor.tsx')) as
    typeof import('../app/workspace/[schoolId]/admissions/forms/editor');
  return {requests,revalidated,respond(nextReply:object,status:number){replyNow=nextReply;statusNow=status;}, reloadCount: () => reloadCount, browserCalls: () => browserCalls,
    render(result: FormState = initial, fresh: ManagedForm = current) {
      state = result;
      handler = undefined;
      const tree = component.PublicationControl({schoolId: school, item: fresh});
      assert.ok(handler);
      const form = (tree.props.children as ReactElement[])[1] as ReactElement<{
        children: unknown[]; onSubmit?: (event: {preventDefault: () => void}) => void;
      }>;
      const label = form.props.children.find((child) => isValidElement(child) && child.type === 'label') as ReactElement<{children: unknown[]}>;
      const checkbox = label.props.children[0] as ReactElement<{onChange:(event:{target:{checked:boolean}})=>void}>;
      const controls = form.props.children.find((child) => isValidElement(child) && child.type === 'div') as ReactElement<{children: unknown[]}>;
      const button = controls.props.children[1];
      const reload = isValidElement(button) ? (button as ReactElement<{onClick: () => void}>).props.onClick : undefined;
      let prevented = false;
      form.props.onSubmit?.({preventDefault: () => {prevented = true;}});
      return {html: renderToStaticMarkup(tree), submit: handler as Handler, prevented, reload, confirm:()=>checkbox.props.onChange({target:{checked:true}})};
    }};
}

test('uncertain publication never claims current intake, retries, or revalidates before its explicit reload', async () => {
  for (const options of [
    {status: 503}, {status: 202}, {reply: new DOMException('Private timeout detail', 'TimeoutError')},
    {reply: {...next, revision: 8}}, {reply: {...next, id: id(10)}},
  ]) {
    const f = fixture(options);
    const before = f.render();
    assert.match(before.html, /<strong>Intake closed<[/]strong>/);
    const result = await before.submit(initial, fields());
    assert.equal(result.kind, 'unconfirmed');
    assert.equal(result.saved, undefined);
    const locked = f.render(result);
    assert.ok(locked.prevented);
    assert.match(locked.html, /Last confirmed: Intake closed/);
    assert.match(locked.html, /Reload publication state/);
    assert.match(locked.html, disabledWrite);
    assert.doesNotMatch(locked.html, /Private|Application intake opened/);
    assert.equal(await before.submit(result, fields(9)), result);
    assert.deepEqual(f.requests.map(({path}) => path), [member, api]);
    assert.deepEqual(f.revalidated, []);
    assert.equal(f.reloadCount(), 0);
    locked.reload?.();
    assert.equal(f.reloadCount(), 1);
    assert.equal(f.requests.length, 2);
  }
});

test('browser loss locks only that publication action, and a normal exact receipt changes the shown state', async () => {
  const lost = fixture({browserLost: true}), before = lost.render();
  const pending = await before.submit(initial, fields());
  assert.equal(pending.kind, 'unconfirmed');
  assert.match(lost.render(pending).html, disabledWrite);
  assert.equal(await before.submit(pending, fields()), pending);
  assert.equal(lost.browserCalls(), 1);
  assert.deepEqual(lost.requests, []);

  const f = fixture();
  const result = await f.render().submit(initial, fields());
  assert.equal(result.kind, 'success');
  assert.deepEqual(result.saved, next);
  assert.deepEqual(f.revalidated, [root]);
  const visible = f.render(result);
  assert.match(visible.html, /<strong>Intake open<[/]strong>/);
  assert.match(visible.html, /Close intake/);
  assert.doesNotMatch(visible.html, /Last confirmed:|Reload publication state/);
  assert.deepEqual(f.requests.at(-1), {path: api, method: 'PUT', body: JSON.stringify({enabled: true, expectedRevision: 8})});
});

test('a conflict still requires reload; known refusals and local invalid inputs do not gain write access', async () => {
  const conflict = fixture({status: 409}), open = conflict.render();
  const interrupted = await open.submit(initial, fields());
  assert.equal(interrupted.kind, 'conflict');
  assert.match(conflict.render(interrupted).html, /Reload publication state/);
  assert.equal(await open.submit(interrupted, fields()), interrupted);
  assert.equal(conflict.requests.length, 2);
  for (const status of [400,401,403,404]) {
    const denied = fixture({status});
    const result = await denied.render().submit(initial, fields());
    assert.equal(result.kind, 'error');
    assert.doesNotMatch(denied.render(result).html, /Reload publication state/);
    assert.deepEqual(denied.revalidated, []);
  }
  const noOrigin = fixture({requestOrigin: 'https://wrong.invalid'});
  assert.equal((await noOrigin.render().submit(initial, fields())).kind, 'error');
  assert.deepEqual(noOrigin.requests, []);
  for (const [f, input] of [[fixture({grants: []}), fields()], [fixture(), fields(8, false)]] as const) {
    assert.equal((await f.render().submit(initial, input)).kind, 'error');
    assert.ok(f.requests.every(({path}) => path === member));
  }
});

test('an exact fresh form snapshot replaces the mounted stale view and cannot reuse its opposite confirmation',async()=>{
  const f=fixture({reply:{...next,enabled:false,revision:10}});
  f.render().confirm();
  assert.match(f.render().html,/<input(?=[^>]*name="confirm")(?=[^>]*checked="")[^>]*>/);
  const fresh=f.render(initial,next);
  assert.match(fresh.html,/<strong>Intake open<[/]strong>/);
  assert.match(fresh.html,/Close intake/);
  assert.match(fresh.html,/name="expectedRevision" value="9"/);
  assert.doesNotMatch(fresh.html,/<input(?=[^>]*name="confirm")(?=[^>]*checked="")[^>]*>/);
  for(const old of [fields(8),fields(9,true,false)]){
    const stale=await fresh.submit(initial,old);
    assert.equal(stale.kind,'conflict');
    assert.match(stale.messages[0]??'',/not sent/);
    assert.deepEqual(f.requests,[]);
  }
  fresh.confirm();
  assert.match(f.render(initial,next).html,/<input(?=[^>]*name="confirm")(?=[^>]*checked="")[^>]*>/);
  const exact=await fresh.submit(initial,fields(9,true,true));
  assert.equal(exact.kind,'success');
  assert.deepEqual(f.requests.at(-1),{path:api,method:'PUT',body:JSON.stringify({enabled:false,expectedRevision:9})});
  assert.match(f.render(exact,next).html,/<strong>Intake closed<[/]strong>/);
});

test('a verified local receipt bridges lag only; a newer or contradictory same revision never shows the old success',async()=>{
  const f=fixture();
  const result=await f.render().submit(initial,fields());
  assert.equal(result.kind,'success');
  assert.match(f.render(result,current).html,/role="status">Application intake opened/);
  assert.match(f.render(result,next).html,/role="status">Application intake opened/);
  for(const fresh of [{...next,enabled:false},{...next,enabled:false,revision:10}]){
    const html=f.render(result,fresh).html;
    assert.match(html,/<strong>Intake closed<[/]strong>/);
    assert.doesNotMatch(html,/Application intake opened|Close intake/);
  }
  // A subsequent refused close must not erase the exact opened receipt
  // while the server component has not yet caught up.
  f.respond({},403);
  const refused=await f.render(result,current).submit(result,fields(9,true,true));
  assert.equal(refused.kind,'error');
  const stillOpen=f.render(refused,current).html;
  assert.match(stillOpen,/<strong>Intake open<[/]strong>/);
  assert.match(stillOpen,/name="expectedRevision" value="9"/);
  assert.doesNotMatch(stillOpen,/Application intake opened/);
});
