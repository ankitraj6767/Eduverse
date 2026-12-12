import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import { gradeForExample } from '../lib/grading-scale-example.ts';
import { scaleDetailSchema } from '../lib/grading-scale-contracts.ts';

const web = fileURLToPath(new URL('../', import.meta.url));
const external = createRequire(import.meta.url);
const id = (n: number) => '6df86578-1765-4d01-89fd-' + String(n).padStart(12, '0');
const school = id(1), examId = id(2), selected = id(3), token = 'synthetic-staff';
const selectedPath = '/api/v1/schools/' + school + '/exam-grading-scales/' + selected;
const picker = resolve(web, 'app/workspace/[schoolId]/exam-marks/scale-picker.tsx');
const exam = { id: examId, maximumPoints: null, title: 'Synthetic exam' };
const record = {
  id: selected, key: 'sample-v', label: 'Exact synthetic scale', version: 3,
  bands: [
    { minimumPercent: 100, gradeLabel: 'Perfect' },
    { minimumPercent: 66.67, gradeLabel: 'Upper' },
    { minimumPercent: 50.01, gradeLabel: 'Middle' },
    { minimumPercent: 0, gradeLabel: 'Base' },
  ],
};

function fixture(fetchResponse: () => Response = () => Response.json(record)) {
  const calls: string[] = [];
  const sources = new Map<string, Record<string, unknown>>();
  const fetchFixture: typeof fetch = async (input, opts) => {
    assert.ok(input instanceof URL);
    assert.equal(input.origin, 'http://127.0.0.1:8080');
    assert.equal(input.pathname, selectedPath);
    assert.equal(opts?.method, 'GET');
    assert.equal(opts?.cache, 'no-store');
    assert.equal(opts?.body, undefined);
    assert.equal(new Headers(opts?.headers).get('Authorization'), 'Bearer ' + token);
    calls.push(input.pathname);
    return fetchResponse();
  };
  function load(file: string): Record<string, unknown> {
    const previous = sources.get(file);
    if (previous) return previous;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true, compilerOptions: {
        module: ts.ModuleKind.CommonJS, jsx: ts.JsxEmit.ReactJSX,
        target: ts.ScriptTarget.ES2022, esModuleInterop: true, ignoreDeprecations: '6.0',
      },
    });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    sources.set(file, module.exports);
    const fixtureRequire = (name: string): unknown => {
      if (name === 'server-only') return {};
      if (name === 'next/link') return ({ children, href }: { children?: ReactNode; href: string }) =>
        createElement('a', { href }, children);
      if (name === 'next/navigation') return {
        notFound: () => { throw Error('Synthetic not found'); },
        redirect: () => { throw Error('Synthetic redirect'); },
      };
      if (name.endsWith('.module.css')) return {};
      if (!name.startsWith('.')) return external(name);
      const path = resolve(dirname(file), name);
      if (path === resolve(web, 'lib/auth')) return { sessionToken: async () => token };
      if (path === resolve(web, 'app/workspace/[schoolId]/exam-marks/forms')) return {
        PermanentMarkPolicy: ({ scale }: { scale: typeof record | null }) =>
          createElement('form', { 'aria-label': 'Existing permanent policy form', 'data-version': scale?.version ?? 'unset' }),
      };
      return load([path, path + '.ts', path + '.tsx'].find(existsSync) ?? path);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      fixtureRequire, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: 'http://127.0.0.1:8080' } },
    );
    return module.exports;
  }
  const { MarkPolicySetup } = load(picker) as {
    MarkPolicySetup: (props: { token: string; schoolId: string; exam: { id: string; title: string; maximumPoints: number | null };
      query: { scale?: string } }) => Promise<ReactNode>;
  };
  return { calls, async render(maximumPoints: number | null = null, scale?: string) {
    return renderToStaticMarkup(await MarkPolicySetup({ token, schoolId: school, exam: { ...exam, maximumPoints }, query: { scale } }));
  } };
}

test('selected exact policy preview offers an independent local example without a form or extra read', async () => {
  const f = fixture(), html = await f.render(null, selected);
  assert.match(html, /Selected scale: Exact synthetic scale · Version 3/);
  assert.match(html, /Check example grade/);
  assert.match(html, /not an official result or a student record/);
  const sample = html.match(/<details>.*?<\/details>/)?.[0];
  assert.ok(sample);
  assert.match(sample, /type="button"/);
  assert.doesNotMatch(sample, /<form| name=|type="submit"|action=/);
  assert.ok(html.indexOf('</details>') < html.indexOf('<form'));
  assert.match(html, /aria-label="Existing permanent policy form" data-version="3"/);
  assert.deepEqual(f.calls, [selectedPath]);
});

test('policy example is absent on incomplete media, no selection or existing policy', async () => {
  for (const reply of [
    () => Response.json(record, { status: 206 }),
    () => Response.json(record, { headers: { 'Content-Range': 'items 0-0/3' } }),
    () => new Response(JSON.stringify(record), { headers: { 'Content-Type': 'text/plain' } }),
    () => new Response(JSON.stringify(record), { headers: { 'Content-Type': 'application/json; charset="utf-8' } }),
  ]) {
    const f = fixture(reply);
    assert.doesNotMatch(await f.render(null, selected), /Check example grade/);
    assert.deepEqual(f.calls, [selectedPath]);
  }
  const nativeWithCharset = fixture(() => new Response(JSON.stringify(record), {
    headers: { 'Content-Type': 'Application/JSON; Charset="UTF-8"' },
  }));
  assert.match(await nativeWithCharset.render(null, selected), /Check example grade/);
  for (const denied of [401, 403, 404]) {
    const refused = fixture(() => new Response(null, { status: denied }));
    await assert.rejects(refused.render(null, selected));
    assert.deepEqual(refused.calls, [selectedPath]);
  }
  const f = fixture();
  assert.doesNotMatch(await f.render(), /Check example grade/);
  assert.doesNotMatch(await f.render(10, selected), /Check example grade/);
  assert.deepEqual(f.calls, []);
  await assert.rejects(fixture(() => Response.json({ ...record, id: id(4) })).render(null, selected));
});

test('example comparison matches native SQL precisely with no rounded threshold upgrades', () => {
  const { bands } = scaleDetailSchema.parse(record);
  for (const [points, maximum, label] of [
    ['0', '1', 'Base'], ['2', '3', 'Middle'], ['66.67', '100', 'Upper'],
    ['50', '100', 'Base'], ['50.01', '100', 'Middle'],
    ['999999.99', '999999.99', 'Perfect'], ['999999.98', '999999.99', 'Upper'],
  ]) assert.equal(gradeForExample(bands, points, maximum), label);
  for (const [points, maximum] of [
    ['0', '0'], ['0.02', '0.01'], ['-1', '100'], ['00', '100'], ['7e0', '100'],
    ['0.001', '100'], ['1000000', '1000000'], ['1', '100.001'], ['', '100'], ['1', ''],
  ]) assert.equal(gradeForExample(bands, points, maximum), null);
});
