import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { PassThrough } from 'node:stream';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToPipeableStream, renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';

const web = fileURLToPath(new URL('../', import.meta.url));
const requireExternal = createRequire(import.meta.url);
const base = '/api/v1/public/schools/';
const brand = { slug: 'orchard-school', displayName: 'Orchard School', brandColor: '#385347', timezone: 'Asia/Kolkata', locale: 'en-IN' };
const schoolPath = base + brand.slug;
const programsPath = schoolPath+'/academic-programs';
const homepageReads = [schoolPath,programsPath,schoolPath+'/admission-forms',schoolPath+'/homepage'];
const forms = [{ formKey:'first-grade', title:'Grade one application' }];
const about = { kind:'ABOUT', heading:'About Orchard', body:'A fictional local school.' };
const admissions = { kind:'ADMISSIONS', heading:'Joining Orchard', body:'Contact reception for general guidance.' };
const faq = { kind:'FAQ', heading:'Common questions', entries:[{question:'When can we visit?',answer:'Contact reception.'}] };
const notice = '<p class="note" role="status">Online applications are temporarily unavailable.</p>';
const shortcut = 'href="#school-open-applications"';
const target = 'id="school-open-applications"';
const notFound = new Error('Synthetic notFound boundary');
const catalogueRead = schoolPath + '/admission-forms?pagination=keyset';
const programsHref = '/schools/' + brand.slug + '/academic-programs';
const snapshot = {slug:brand.slug,title:'School programs',blocks:[
  {kind:'PROGRAMS',heading:'Options',items:[{title:'An exact program',summary:'School-authored summary.'}]},
]};
const publicHeaders = {headers:{'Cache-Control':'no-store'}};

function renderComplete(node:ReactNode):Promise<string> {
  return new Promise((done,reject)=>{
    const target=new PassThrough();
    target.setEncoding('utf8');
    let html='';
    target.on('data',(chunk:string)=>{html+=chunk;});
    target.on('end',()=>done(html));
    target.on('error',reject);
    const rendered=renderToPipeableStream(node,{
      onAllReady(){rendered.pipe(target);},
      onError:reject,
    });
  });
}

function fixture(options: { admission?: number | Error | Response | unknown[]; homepage?: number | unknown[]; programs?: Response | Error; origin?: string; brand?: number | object; page?: (after: string | null) => unknown } = {}) {
  const received: string[] = [];
  const modules = new Map<string, Record<string, unknown>>();
  const guardFailures:unknown[]=[];
  const fetchFixture: typeof fetch = async (input, init) => {
    try {
      assert.ok(input instanceof URL);
      received.push(input.pathname+input.search);
      assert.equal(input.origin, 'http://127.0.0.1:8080');
      assert.ok(init);
      assert.equal(init.method, 'GET');
      assert.equal(init.cache, 'no-store');
      assert.equal(init.redirect, 'error');
      assert.equal(new Headers(init.headers).has('Authorization'), false);
      assert.equal(new Headers(init.headers).has('Cookie'), false);
      assert.ok([schoolPath,programsPath,schoolPath+'/homepage',schoolPath+'/admission-forms'].includes(input.pathname),
        'Unexpected public upstream path: '+input.pathname);
      if (input.pathname !== schoolPath+'/admission-forms') assert.equal(input.search,'');
      else if (input.search) {
        assert.deepEqual([...input.searchParams.keys()],input.searchParams.has('after')?['pagination','after']:['pagination']);
        assert.equal(input.searchParams.get('pagination'),'keyset');
      }
    } catch (error) {
      guardFailures.push(error);
      throw error;
    }
    if (input.pathname === programsPath) {
      if (options.programs instanceof Error) throw options.programs;
      return options.programs ?? new Response(null,{status:404});
    }
    const value = input.pathname === schoolPath
      ? options.brand ?? brand
      : input.pathname === schoolPath + '/admission-forms'
        ? input.searchParams.get('pagination') === 'keyset' && options.page
          ? options.page(input.searchParams.get('after'))
          : options.admission ?? forms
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
      requireSource,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080',EDUVERSE_PUBLIC_WEB_ORIGIN:options.origin}},
    );
    return module.exports;
  }

  const route = load(resolve(web,'app/schools/[slug]/page.tsx')) as {
    default:(props: {params:Promise<{slug:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}) => Promise<ReactNode>;
    generateMetadata:(props: {params:Promise<{slug:string}>}) => Promise<Record<string, unknown>>;
  };
  return {
    received,
    readPrograms() {
      const api = load(resolve(web,'lib/public-academic-programs-api.ts')) as typeof import('../lib/public-academic-programs-api.ts');
      return api.publishedAcademicPrograms(brand.slug);
    },
    metadata(slug = brand.slug) { return route.generateMetadata({params:Promise.resolve({slug})}); },
    async render(slug = brand.slug, query:Record<string,string|string[]|undefined> = {}) {
      return renderToStaticMarkup(await route.default({params:Promise.resolve({slug}),searchParams:Promise.resolve(query)}));
    },
    async renderPage(query:Record<string,string|string[]> = {}) {
      const page=load(resolve(web,'app/schools/[slug]/admission-forms/page.tsx')) as {
        default:(props:{params:Promise<{slug:string}>;searchParams:Promise<typeof query>})=>Promise<ReactNode>;
      };
      try {
        return await renderComplete(await page.default({params:Promise.resolve({slug:brand.slug}),searchParams:Promise.resolve(query)}));
      } finally {
        // Optional upstream reads must not turn an assertion in the strict
        // synthetic transport into a passing "nothing available" result.
        assert.deepEqual(guardFailures,[]);
      }
    },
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
  assert.deepEqual(received,homepageReads);
});

test('optional published programs fetch is exact, unauthenticated and rejects inexact snapshots',async()=>{
  const snapshot={slug:brand.slug,title:'School programs',blocks:[
    {kind:'PROGRAMS',heading:'Options',items:[{title:'An exact program',summary:'School-authored summary.'}]},
  ]};
  const options={headers:{'Cache-Control':'no-store'}};
  const good=fixture({programs:Response.json(snapshot,options)});
  assert.deepEqual(await good.readPrograms(),{title:snapshot.title,blocks:snapshot.blocks});
  assert.deepEqual(good.received,[programsPath]);
  for (const programs of [
    Response.json({...snapshot,slug:'foreign-school'},options),
    Response.json({...snapshot,revision:4},options),
    Response.json(snapshot,{...options,status:206}),
    Response.json(snapshot),
    new Response(null,{status:503}),
  ]) {
    const refused=fixture({programs});
    assert.equal(await refused.readPrograms(),null);
    assert.deepEqual(refused.received,[programsPath]);
  }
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
  const expected=homepageReads;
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
  const expected=homepageReads;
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
    assert.deepEqual(f.received,homepageReads);
  }
  const unrelated=await fixture({admission:[offered[0],{formKey:'secondary',title:'Secondary application'}]}).render();
  assert.doesNotMatch(unrelated,/[(]form code /);
});

test('public school can browse beyond 100 forms without replaying an unverified next page',async()=>{
  const first=Array.from({length:100},(_,i)=>({formKey:'form-'+String(i+1).padStart(3,'0'),title:'Public form '+(i+1)}));
  const next={formKey:'form-101',title:'Public form 101'};
  const url='/schools/'+brand.slug+'/admission-forms';
  const f=fixture({admission:first,page:after=>after===null?{items:first,nextAfter:'form-100'}:{items:[next],nextAfter:null}});
  assert.match(await f.render(),/href="\/schools\/orchard-school\/admission-forms">Browse all published forms/);
  assert.match(await f.renderPage(),/href="\/schools\/orchard-school\/admission-forms\?after=form-100">Next page of published forms/);
  const html=await f.renderPage({after:'form-100'});
  assert.match(html,/href="\/schools\/orchard-school\/apply\/form-101">Public form 101/);
  assert.ok(!html.includes('Next page of published forms'));
  assert.ok(html.includes('href="'+url+'">First page of published forms'));
  const unavailable=fixture({page:()=>503});
  const failure=await unavailable.renderPage({after:'form-100'});
  assert.ok(failure.includes('href="'+url+'?after=form-100">Retry this page'));
  assert.doesNotMatch(failure,/Public form|No more published forms/);
  assert.deepEqual(unavailable.received,[schoolPath,schoolPath+'/admission-forms?pagination=keyset&after=form-100']);
});

test('verified catalogue adds only the exact published programs link and keeps intake navigation',async()=>{
  const page=()=>({items:forms,nextAfter:null});
  const f=fixture({page,programs:Response.json(snapshot,publicHeaders)});
  const html=await f.renderPage();
  assert.match(html,/<main id="content" tabindex="-1" class="page-shell" lang="en">/);
  assert.match(html,/<h1>Published admission forms<\/h1>/);
  assert.match(html,new RegExp('href="'+programsHref+'">Academic programs'));
  assert.match(html,/href="\/schools\/orchard-school\/apply\/first-grade"/);
  assert.doesNotMatch(html,/An exact program|School-authored summary/);
  assert.deepEqual(f.received,[schoolPath,catalogueRead,programsPath]);

  for (const [locale,language,flag] of [
    ['hi-IN','en','?language=en'], ['hi-IN',['en','en'],''], ['en-IN','en',''],
  ] as const) {
    const branded=fixture({brand:{...brand,locale},page,programs:Response.json(snapshot,publicHeaders)});
    const input=typeof language==='string'?language:[...language];
    const body=await branded.renderPage({language:input,after:'earlier-grade'});
    assert.match(body,/<main id="content" tabindex="-1" class="page-shell" lang="(?:hi|en)">/);
    assert.ok(body.includes('href="'+programsHref+flag+'"'));
    assert.deepEqual(branded.received,[schoolPath,catalogueRead+'&after=earlier-grade',programsPath]);
  }
});

test('catalogue hides withdrawn, unverified and foreign publications without changing intake',async()=>{
  for (const programs of [
    new Response(null,{status:404}),
    new Response(null,{status:503}),
    new Error('Synthetic publication transport failure'),
    Response.json({...snapshot,slug:'other-school'},publicHeaders),
    Response.json(snapshot),
    Response.json(snapshot,{...publicHeaders,status:206}),
  ]) {
    const f=fixture({page:()=>({items:forms,nextAfter:null}),programs});
    const html=await f.renderPage();
    assert.doesNotMatch(html,/academic-programs|other-school|Synthetic publication transport/);
    assert.match(html,/Grade one application/);
    assert.deepEqual(f.received,[schoolPath,catalogueRead,programsPath]);
  }
});

test('an invalid or unavailable catalogue never consults programs',async()=>{
  const invalid=fixture();
  await assert.rejects(invalid.renderPage({after:['a','b']}),(error:unknown)=>error===notFound);
  assert.deepEqual(invalid.received,[]);
  const wrong=fixture({brand:{...brand,slug:'other-school'}});
  await assert.rejects(wrong.renderPage());
  assert.deepEqual(wrong.received,[schoolPath]);
  for (const status of [404,503]) {
    const f=fixture({page:()=>status,programs:Response.json(snapshot,publicHeaders)});
    if(status===404)await assert.rejects(f.renderPage(),(error:unknown)=>error===notFound);
    else assert.doesNotMatch(await f.renderPage(),/academic-programs/);
    assert.deepEqual(f.received,[schoolPath,catalogueRead]);
  }
});

test('public metadata declares an exact canonical URL only for a configured public origin', async () => {
  const fixtureWithOrigin = fixture({origin:'https://schools.example.test/'});
  const metadata = await fixtureWithOrigin.metadata();
  assert.deepEqual(metadata.alternates, {canonical:'https://schools.example.test/schools/orchard-school'});
  assert.deepEqual(fixtureWithOrigin.received,[schoolPath]);
  for (const origin of [undefined, 'https://schools.example.test/path', 'http://schools.example.test']) {
    const metadata = await fixture({origin}).metadata();
    assert.equal(metadata.alternates, undefined);
    assert.equal(metadata.title, brand.displayName);
  }
});

test('missing or mismatched branding cannot produce public canonical metadata', async () => {
  const origin = 'https://schools.example.test';
  const invalidSlug = fixture({origin});
  await assert.rejects(invalidSlug.metadata('../private'), (error: unknown) => error === notFound);
  assert.deepEqual(invalidSlug.received, []);
  await assert.rejects(fixture({origin,brand:404}).metadata(), (error: unknown) => error === notFound);
  await assert.rejects(fixture({origin,brand:{...brand,slug:'other-school'}}).metadata(), /Brand identifier mismatch/);
});

test('the same homepage uses school locale for chrome without translating authored content', async () => {
  const hindi = fixture({brand:{...brand, locale:'hi-IN'}, origin:'https://schools.example.test'});
  const html = await hindi.render();
  assert.match(html, /class="page-shell" lang="hi"/);
  assert.match(html, /स्कूल का आधिकारिक पृष्ठ/);
  assert.match(html, /aria-label="खुले आवेदन"/);
  assert.match(html, /<span lang="">Grade one application<\/span>/);
  assert.match(html, /<h2 id="school-block-ABOUT" lang="">About Orchard<\/h2>/);
  assert.match(html, /A fictional local school/);
  assert.match(html, /href="\/schools\/orchard-school\/apply\/first-grade"/);
  const metadata = await hindi.metadata();
  assert.equal(metadata.description, 'Orchard School का सार्वजनिक स्कूल पृष्ठ');
  assert.deepEqual(metadata.alternates, {canonical:'https://schools.example.test/schools/orchard-school'});

  const fallback = await fixture({brand:{...brand, locale:'fr-FR'}}).render();
  assert.match(fallback, /class="page-shell" lang="en"/);
  assert.match(fallback, /Official school page/);
  assert.match(fallback, /aria-label="Open applications"/);
  assert.doesNotMatch(fallback, /स्कूल|खुले आवेदन/);
});

test('localized outage stays unavailable rather than advertising a form or saying none are open', async () => {
  const html = await fixture({brand:{...brand,locale:'hi-IN'},admission:503,homepage:503}).render();
  assert.match(html, /role="status">स्कूल की वेबसाइट की सामग्री अभी उपलब्ध नहीं है।/);
  assert.match(html, /role="status">ऑनलाइन आवेदन अभी उपलब्ध नहीं हैं।/);
  assert.doesNotMatch(html, /Grade one application|कोई ऑनलाइन आवेदन फ़ॉर्म खुला नहीं है/);
  assert.doesNotMatch(html, /href="#school-open-applications"/);
});

test('only Hindi-configured schools can switch via a single exact language option', async () => {
  const school = fixture({brand:{...brand,locale:'hi-IN'},origin:'https://schools.example.test'});
  const english = await school.render(brand.slug,{language:'en',preview:'private-token'});
  assert.match(english,/class="page-shell" lang="en"/);
  assert.match(english,/<nav class="workspace-tools" aria-label="Homepage language">/);
  assert.match(english,/href="\/schools\/orchard-school" lang="hi">हिन्दी<\/a>/);
  assert.match(english,/href="\/schools\/orchard-school\?language=en" lang="en" aria-current="true">English<\/a>/);
  assert.match(english,/<span lang="">Grade one application<\/span>/);
  assert.doesNotMatch(english,/private-token|स्कूल का आधिकारिक पृष्ठ/);
  const metadata = await school.metadata();
  assert.deepEqual(metadata.alternates,{canonical:'https://schools.example.test/schools/orchard-school'});
  for (const language of ['EN','hi','', ['en','en'], ['en','hi']]) {
    const html = await school.render(brand.slug,{language});
    assert.match(html,/class="page-shell" lang="hi"/);
    assert.match(html,/lang="hi" aria-current="true">हिन्दी<\/a>/);
  }
  const unsupported = await fixture({brand:{...brand,locale:'fr-FR'}}).render(brand.slug,{language:'en'});
  assert.match(unsupported,/class="page-shell" lang="en"/);
  assert.doesNotMatch(unsupported,/Homepage language|\?language=en/);
});
