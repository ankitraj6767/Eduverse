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
import { slugSchema } from '../lib/contracts.ts';
import { SCHOOL_LOOKUP_INPUT_LIMIT, SCHOOL_LOOKUP_RECOVERY } from '../lib/public-school-finder.ts';

const web = fileURLToPath(new URL('../', import.meta.url));
const requireExternal = createRequire(import.meta.url);
const { NextRequest } = requireExternal('next/server') as typeof import('next/server');
const modules = new Map<string, Record<string, unknown>>();
function load(file: string): Record<string, unknown> {
  const cached = modules.get(file);
  if (cached) return cached;
  const output = ts.transpileModule(readFileSync(file, 'utf8'), {
    fileName:file, reportDiagnostics:true,
    compilerOptions:{ module:ts.ModuleKind.CommonJS, jsx:ts.JsxEmit.ReactJSX, target:ts.ScriptTarget.ES2022,
      esModuleInterop:true, ignoreDeprecations:'6.0' },
  });
  assert.deepEqual(output.diagnostics, []);
  const module = { exports:{} };
  modules.set(file,module.exports);
  const requireSource = (path: string): unknown => {
    if (path === 'next/link') return ({children, ...attributes}: {children?:ReactNode;href:string}) => createElement('a',attributes,children);
    if (!path.startsWith('.')) return requireExternal(path);
    const local = resolve(dirname(file),path);
    if (local.endsWith('.ts')) return load(local);
    try { return load(local + '.ts'); }
    catch (error) {
      if ((error as NodeJS.ErrnoException).code === 'ENOENT' && (error as NodeJS.ErrnoException).path === local + '.ts') return load(local + '.tsx');
      throw error;
    }
  };
  compileFunction(output.outputText,['require','module','exports'],{filename:file})(requireSource,module,module.exports);
  return module.exports;
}
const route = load(resolve(web,'app/find-school/route.ts')) as typeof import('../app/find-school/route.ts');
const landing = load(resolve(web,'app/page.tsx')) as typeof import('../app/page');
const recovery = load(resolve(web,'app/find-school/invalid-code/page.tsx')) as typeof import('../app/find-school/invalid-code/page');
function lookup(query: URLSearchParams) {
  return route.GET(new NextRequest('https://eduverse.invalid/find-school?' + query));
}
const byCode = (value: string) => lookup(new URLSearchParams({school:value}));

test('actual finder GET normalizes pasted ASCII but only redirects to canonical exact slugs', () => {
  for (const [paste, canonical] of [
    ['orchard-school','orchard-school'], [' Orchard-School ','orchard-school'],
    ['\u00a0SCHOOL-24\u00a0','school-24'], ['A'.repeat(63) + ' ','a'.repeat(63)],
  ]) {
    const answer = byCode(paste);
    assert.equal(answer.status,303);
    assert.equal(answer.headers.get('Location'),'/schools/' + canonical);
    assert.equal(answer.headers.get('Cache-Control'),'no-store');
    assert.ok(slugSchema.safeParse(canonical).success);
  }
  // Outside the human finder, neither the canonical schema nor school paths normalize.
  assert.equal(slugSchema.safeParse('ORCHARD-school').success,false);
  assert.equal(slugSchema.safeParse(' orchard-school ').success,false);
});
test('malformed, repeated, over-limit or confusable inputs never echo into a recovery destination', () => {
  const lookups = [
    lookup(new URLSearchParams()),
    lookup(new URLSearchParams('school=orchard-school&school=other-school')),
    lookup(new URLSearchParams('school=orchard-school&school=orchard-school')),
    ...['', ' ', 'school--code', 'bad/path', 'https://elsewhere.invalid', 'orchard_school',
      'Kchool', 'orchаrd-school', 'a'.repeat(64), ' '.repeat(SCHOOL_LOOKUP_INPUT_LIMIT) + 'a',
      'family@example.invalid', 'orchard-school\r\nLocation: https://example.invalid'].map(byCode),
  ];
  for(const response of lookups) {
    assert.equal(response.status,303);
    assert.equal(response.headers.get('Location'),SCHOOL_LOOKUP_RECOVERY);
    assert.equal(response.headers.get('Cache-Control'),'no-store');
  }
});
test('landing keeps its static accessible form; recovery is fixed, noindex, empty and retryable', () => {
  const homeHtml = renderToStaticMarkup(landing.default());
  const errorHtml = renderToStaticMarkup(recovery.default());
  for(const html of [homeHtml,errorHtml]) {
    assert.match(html,/<form action="\/find-school" method="get">/);
    assert.match(html,/<label for="school-slug">School website code<\/label>/);
    const input = html.match(/<input[^>]*id="school-slug"[^>]*>/)?.[0] ?? "";
    assert.match(input,/name="school"/);
    assert.match(input,/type="text"/);
    assert.match(input,/maxLength="128"/i);
    assert.doesNotMatch(input,/\s(?:pattern=|value=)|family@example\.invalid/);
  }
  assert.doesNotMatch(homeHtml,/school-code-error|aria-invalid=|role="alert"/);
  assert.match(errorHtml,/role="alert" id="school-code-error"/);
  assert.match(errorHtml,/aria-invalid="true" aria-describedby="school-code-error school-code-hint"/);
  assert.deepEqual(recovery.metadata.robots,{index:false,follow:false});
  assert.equal(recovery.dynamic,'force-static');
  assert.equal(landing.default.length,0);
  assert.equal(recovery.default.length,0);
});
