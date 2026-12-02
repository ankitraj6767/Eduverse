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
const school = {id:'ea1ba113-6fe3-4deb-a6aa-3bc0fd7829af',slug:'orchard-school',displayName:'Orchard School',permissions:['schools.brand.configure']};
const another = {id:'059ac0fa-22a2-4c47-841a-f1993f35aa29',slug:'other-school',displayName:'Other school',permissions:['schools.brand.configure']};
const brand = {slug:school.slug,displayName:school.displayName,brandColor:'#fffafa',timezone:'Asia/Kolkata',locale:'en-IN',brandRevision:4,publicEnabled:false};
const notFound = new Error('Synthetic notFound boundary');
const signedOut = new Error('Synthetic sign-in boundary');
function fixture(options: {signedOut?:boolean; memberships?: typeof school[]; branding?:object} = {}) {
  const received: string[] = [];
  const modules = new Map<string, Record<string, unknown>>();
  const fetchFixture: typeof fetch = async (url, init) => {
    assert.ok(url instanceof URL);
    assert.equal(init?.method, 'GET');
    assert.equal(init?.cache, 'no-store');
    received.push(url.pathname);
    if (url.pathname === '/api/v1/me/schools') return Response.json(options.memberships ?? [school]);
    if (url.pathname === '/api/v1/schools/' + school.id + '/branding') {
      assert.equal(new Headers(init?.headers).get('authorization'), 'Bearer synthetic-session');
      return Response.json(options.branding ?? brand);
    }
    throw new Error('Unexpected request ' + url.pathname);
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
      if (path === 'next/navigation') return { notFound:() => { throw notFound; }, redirect:() => { throw signedOut; } };
      if (path === 'next/headers') return {};
      if (path === 'next/cache') return {};
      if (path.endsWith('/lib/auth')) return { sessionToken:async () => options.signedOut ? undefined : 'synthetic-session' };
      if (path === 'next/link') return ({children, href, className}: {children?:ReactNode;href:string;className?:string}) => createElement('a',{href,className},children);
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

  const route = load(resolve(web,'app/workspace/[schoolId]/branding/page.tsx')) as {default:(props:{params:Promise<{schoolId:string}>})=>Promise<ReactNode>};
  return { received, async render(id = school.id) {
    return renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId:id})}));
  }};
}

test('private unpublished branding editor renders a preview without hitting or linking to the public page',async()=>{
  const {render,received}=fixture();
  const html=await render();
  assert.match(html,/Preview draft branding/);
  assert.match(html,/Private preview/);
  assert.match(html,/--brand:#385347;--school-color:#fffafa/);
  assert.match(html,/class="monogram" aria-hidden="true">OS<\/span>/);
  assert.match(html,/<dd>Asia\/Kolkata<\/dd>.*<dd>en-IN<\/dd>/);
  assert.doesNotMatch(html,/href="\/schools\//);
  assert.deepEqual(received,['/api/v1/me/schools','/api/v1/schools/'+school.id+'/branding']);
});
test('a published school can inspect the draft independently from the live public page',async()=>{
  const html=await fixture({branding:{...brand,publicEnabled:true,displayName:'Bright & Bold',brandColor:'#215099'}}).render();
  assert.match(html,/--brand:#215099;--school-color:#215099/);
  assert.match(html,/Bright &amp; Bold/);
  assert.equal(html.match(/href="\/schools\/orchard-school"/g)?.length,1);
  assert.match(html,/View public page/);
});
test('school membership and the existing grant are required before fetching private preview data',async()=>{
  for(const f of [fixture({memberships:[another]}),fixture({memberships:[{...school,permissions:[]}]} )]){
    await assert.rejects(f.render(),error=>error===notFound);
    assert.deepEqual(f.received,['/api/v1/me/schools']);
  }
  const f=fixture({signedOut:true});
  await assert.rejects(f.render(),error=>error===signedOut);
  assert.deepEqual(f.received,[]);
});
test('unexpected branding slug does not enter the requested school preview',async()=>{
  const f=fixture({branding:{...brand,slug:another.slug,displayName:another.displayName}});
  await assert.rejects(f.render(),error=>error===notFound);
});
