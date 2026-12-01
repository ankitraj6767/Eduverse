import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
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
const base = '/api/v1/public/schools/';
const brand = { slug: 'orchard-school', displayName: 'Orchard School', brandColor: '#385347', timezone: 'Asia/Kolkata', locale: 'en-IN' };
const schoolPath = base + brand.slug;
const forms = [{ formKey:'first-grade', title:'Grade one application' }];
const about = { kind:'ABOUT', heading:'About Orchard', body:'A fictional local school.' };
const admissions = { kind:'ADMISSIONS', heading:'Joining Orchard', body:'Contact reception for general guidance.' };
const faq = { kind:'FAQ', heading:'Common questions', entries:[{question:'When can we visit?',answer:'Contact reception.'}] };
const notice = '<p class="note" role="status">Online applications are temporarily unavailable.</p>';
const shortcut = 'href="#school-open-applications"';
const target = 'id="school-open-applications"';
const notFound = new Error('Synthetic notFound boundary');

function fixture(options: { admission?: number | Error | Response | unknown[]; homepage?: number | unknown[]; brand?: number | object } = {}) {
  const received: string[] = [];
  const modules = new Map<string, Record<string, unknown>>();
  const fetchFixture: typeof fetch = async (input, init) => {
    assert.ok(input instanceof URL);
    assert.equal(input.origin, 'http://127.0.0.1:8080');
    assert.ok(init);
    assert.equal(init.method, 'GET');
    assert.equal(init.cache, 'no-store');
    assert.equal(init.redirect, 'error');
    assert.equal(new Headers(init.headers).has('Authorization'), false);
    received.push(input.pathname);
    const value = input.pathname === schoolPath
      ? options.brand ?? brand
      : input.pathname === schoolPath + '/admission-forms'
        ? options.admission ?? forms
        : input.pathname === schoolPath + '/homepage'
          ? options.homepage ?? [about, admissions, faq]
          : 404;
    if (value instanceof Error) throw value;
    if (value instanceof Response) return value;
    if (typeof value === 'number') return new Response('Upstream response text must not appear', { status:value });
    return Response.json(input.pathname.endsWith('/homepage') ? { slug:brand.slug, blocks:value } : value);
  };

  // Evaluate the actual checked-in route and all of its local API/schema/renderer
  // modules. Only Next host bindings, CSS and outbound fetch are stood in here.
  function load(file: string): Record<string, unknown> {
    const cached = modules.get(file);
    if (cached) return cached;
    const output = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName:file, reportDiagnostics:true,
      compilerOptions:{ module:ts.ModuleKind.CommonJS, jsx:ts.JsxEmit.ReactJSX, target:ts.ScriptTarget.ES2022, esModuleInterop:true, ignoreDeprecations:'6.0' },
    });
    assert.deepEqual(output.diagnostics, []);
    const module = { exports:{} };
    modules.set(file,module.exports);
    const requireSource = (path: string): unknown => {
      if (path === 'server-only') return {};
      if (path === 'next/navigation') return { notFound:() => { throw notFound; } };
      if (path === 'next/link') return ({children, ...attributes}: {children?:ReactNode;href:string}) => createElement('a',attributes,children);
      if (path.endsWith('.module.css')) return new Proxy({}, {get:(_target, property) => property === '__esModule' ? false : property});
      if (!path.startsWith('.')) return requireExternal(path);
      const local = resolve(dirname(file),path);
      try { return load(local.endsWith('.ts') ? local : local + '.ts'); }
      catch (error) {
        if (!local.endsWith('.ts') && (error as NodeJS.ErrnoException).code === 'ENOENT' && (error as NodeJS.ErrnoException).path === local + '.ts') return load(local + '.tsx');
        throw error;
      }
    };
    compileFunction(output.outputText,['require','module','exports','fetch','process'],{filename:file})(
      requireSource,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}},
    );
    return module.exports;
  }

  const route = load(resolve(web,'app/schools/[slug]/page.tsx')) as {default:(props: {params:Promise<{slug:string}>}) => Promise<ReactNode>};
  return {
    received,
    async render(slug = brand.slug) { return renderToStaticMarkup(await route.default({params:Promise.resolve({slug})})); },
  };
}

test('public route links to the exact school’s open forms once', async () => {
  const { render, received } = fixture();
  const html = await render();
  assert.equal(html.split('href="/schools/orchard-school/apply/first-grade"').length - 1,1);
  assert.match(html,/Grade one application/);
  assert.equal(html.split(shortcut).length - 1,1);
  assert.equal(html.split(target).length - 1,1);
  assert.match(html,/<ul id="school-open-applications" class="applications" aria-label="Open applications" role="list" tabindex="-1">/);
  assert.ok(html.indexOf(shortcut)<html.indexOf(target));
  assert.ok(html.indexOf(shortcut)<html.indexOf('Open school workspace'));
  assert.ok(!html.includes(notice));
  assert.deepEqual(received,[schoolPath,schoolPath + '/admission-forms',schoolPath + '/homepage']);
});

test('successful empty list and its established 404 handling remain known empty', async () => {
  for (const admission of [[],404] as const) {
    const { render } = fixture({admission:typeof admission === 'number' ? admission : [...admission]});
    const html = await render();
    assert.match(html,/No online application forms are currently open/);
    assert.doesNotMatch(html,/\/apply\/|temporarily unavailable/);
    assert.ok(!html.includes(shortcut) && !html.includes(target));
  }
  const html = await fixture({admission:[],homepage:[about]}).render();
  assert.doesNotMatch(html,/Open applications|Online applications|temporarily unavailable/);
  assert.ok(!html.includes(shortcut) && !html.includes(target));
});

test('a 5xx forms outage shows one accessible status alongside published guidance', async () => {
  const { render, received } = fixture({admission:503});
  const html = await render();
  assert.match(html,/<h1 id="school-title">Orchard School<\/h1>/);
  assert.match(html,/Open school workspace/);
  assert.match(html,/About Orchard/);
  assert.match(html,/Common questions/);
  assert.match(html,/Asia\/Kolkata/);
  assert.match(html,/Contact reception for general guidance\./);
  assert.equal(html.split(notice).length - 1,1);
  assert.ok(!html.includes(shortcut) && !html.includes(target));
  assert.doesNotMatch(html,/\/apply\/|No online application forms|Upstream response text/);
  assert.equal(received.filter(path => path.endsWith('/admission-forms')).length,1);
});

test('without a published admissions block, 5xx uses the accessible fallback section once', async () => {
  const html = await fixture({admission:500,homepage:[about,faq]}).render();
  assert.match(html,/<section class="school-information" aria-labelledby="school-admissions">/);
  assert.match(html,/<h2 id="school-admissions">Online applications<\/h2>/);
  assert.equal(html.split(notice).length - 1,1);
  assert.ok(!html.includes(shortcut) && !html.includes(target));
  assert.doesNotMatch(html,/\/apply\/|No online application forms/);
});

test('the independent CMS outage fallback keeps valid forms and handles a double outage', async () => {
  const valid = await fixture({homepage:503}).render();
  assert.match(valid,/School website content is temporarily unavailable/);
  assert.match(valid,/href="\/schools\/orchard-school\/apply\/first-grade"/);
  assert.equal(valid.split(shortcut).length - 1,1);
  assert.equal(valid.split(target).length - 1,1);
  const both = await fixture({homepage:503,admission:502}).render();
  assert.match(both,/School website content is temporarily unavailable/);
  assert.equal(both.split(notice).length - 1,1);
  assert.doesNotMatch(both,/\/apply\/|No online application forms/);
  assert.ok(!both.includes(shortcut) && !both.includes(target));
});

test('non-5xx upstream errors and unexpected exceptions do not masquerade as degraded results', async () => {
  for (const status of [403,429]) {
    await assert.rejects(fixture({admission:status}).render(),{status});
  }
  const unexpected = Object.assign(new Error('Synthetic transport exception'),{status:503});
  await assert.rejects(fixture({admission:unexpected}).render(),(error) => error === unexpected);
  await assert.rejects(fixture({admission:[{formKey:'bad/path',title:'Unexpected schema'}]}).render(),{name:'ZodError'});
});

test('a forms 5xx does not widen school visibility or hide a homepage visibility rejection', async () => {
  const unknown = fixture({brand:404,admission:503});
  await assert.rejects(unknown.render(),(error) => error === notFound);
  assert.deepEqual(unknown.received,[schoolPath]);
  const mismatch = fixture({brand:{...brand,slug:'other-school'},admission:503});
  await assert.rejects(mismatch.render(),/Brand identifier mismatch/);
  assert.deepEqual(mismatch.received,[schoolPath]);
  await assert.rejects(fixture({homepage:404,admission:503}).render(),(error) => error === notFound);
});

test('the same jump target exists once when the school relies on the default section', async () => {
  const html = await fixture({homepage:[about,faq]}).render();
  assert.equal(html.split(shortcut).length - 1,1);
  assert.equal(html.split(target).length - 1,1);
  assert.match(html,/<h2 id="school-admissions">Open applications<\/h2>/);
  assert.match(html,/href="\/schools\/orchard-school\/apply\/first-grade"/);
});

test('a native form-list timeout preserves verified school information without advertising an unverified application',async()=>{
  const expected=[schoolPath,schoolPath+'/admission-forms',schoolPath+'/homepage'];
  for(const homepage of [[about,admissions,faq],[about,faq]]){
    const timeout=new DOMException('Synthetic fetch deadline','TimeoutError');
    const f=fixture({homepage,admission:timeout});
    const html=await f.render();
    assert.match(html,/<h1 id="school-title">Orchard School<\/h1>/);
    assert.match(html,/About Orchard/);
    assert.match(html,/Common questions/);
    assert.match(html,/Open school workspace/);
    assert.equal(html.split(notice).length-1,1);
    assert.ok(!html.includes(shortcut)&&!html.includes(target));
    assert.doesNotMatch(html,/\/apply\/|No online application forms|Synthetic fetch deadline/);
    assert.deepEqual(f.received,expected);
  }
  const hidden=fixture({admission:new DOMException('Synthetic fetch deadline','TimeoutError'),homepage:404});
  await assert.rejects(hidden.render(),error=>error===notFound);
  assert.deepEqual(hidden.received,expected);
  for(const error of [new DOMException('Synthetic abort','AbortError'),Object.assign(new Error('Synthetic named error'),{name:'TimeoutError'})]){
    await assert.rejects(fixture({admission:error}).render(),failure=>failure===error);
  }
});


test('only a complete synchronous public forms list can show links or assert no open forms',async()=>{
  const expected=[schoolPath,schoolPath+'/admission-forms',schoolPath+'/homepage'];
  for(const homepage of [[about,admissions,faq],[about,faq]]){
    for(const admission of [
      Response.json(forms,{status:202}),
      Response.json(forms,{status:206}),
      Response.json(forms,{headers:{'Content-Range':'items 0-0/10'}}),
      Response.json([],{status:202}),
      new Response(null,{status:204}),
    ]){
      const f=fixture({homepage,admission});
      const html=await f.render();
      assert.match(html,/<h1 id="school-title">Orchard School<[/]h1>/);
      assert.match(html,/About Orchard|Open school workspace/);
      assert.equal(html.split(notice).length-1,1);
      assert.doesNotMatch(html,/\/apply\/|Grade one application|No online application forms/);
      assert.ok(!html.includes(shortcut)&&!html.includes(target));
      assert.deepEqual(f.received,expected);
    }
  }
  const hidden=fixture({admission:Response.json(forms,{status:206}),homepage:404});
  await assert.rejects(hidden.render(),error=>error===notFound);
  assert.deepEqual(hidden.received,expected);
});

test('separately configured published forms with equivalent titles can be distinguished before opening either one',async()=>{
  const offered=[
    {formKey:'autumn-grade-one',title:'Grade One Application'},
    {formKey:'spring-grade-one',title:'grade   one application'},
    {formKey:'secondary',title:'Grade One Application (form code autumn-grade-one)'},
  ];
  for(const homepage of [[about,admissions,faq],[about,faq]]){
    const f=fixture({admission:offered,homepage});
    const html=await f.render();
    const appLinks=[...html.matchAll(/<a href="(\/schools\/orchard-school\/apply\/[^"]+)">([^<]+)<[/]a>/g)];
    assert.equal(appLinks.length,offered.length);
    for(const [index,form] of offered.entries()){
      const match=appLinks[index]!;
      assert.equal(match[1],'/schools/orchard-school/apply/'+form.formKey);
      assert.match(match[2]!,new RegExp('[(]form code '+form.formKey+'[)]$'));
      assert.ok(match[2]!.startsWith(form.title));
    }
    const folded=appLinks.map((match)=>match[2]!.normalize('NFC').replace(/\s+/gu,' ').toLowerCase());
    assert.equal(new Set(folded).size,folded.length);
    assert.equal(html.split(shortcut).length-1,1);
    assert.equal(html.split(target).length-1,1);
    assert.deepEqual(f.received,[schoolPath,schoolPath+'/admission-forms',schoolPath+'/homepage']);
  }
  const unrelated=await fixture({admission:[offered[0],{formKey:'secondary',title:'Secondary application'}]}).render();
  assert.doesNotMatch(unrelated,/[(]form code /);
});
