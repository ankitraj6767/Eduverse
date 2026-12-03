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

const web = fileURLToPath(new URL('../', import.meta.url)), external = createRequire(import.meta.url);
const id = (n: number) => '5e54becf-e159-4f0b-8bf5-' + String(n).padStart(12, '0');
const scope = { schoolId: id(1), yearId: id(2), termId: id(3), classId: id(4), subjectId: id(5) };
const school = '/api/v1/schools/' + scope.schoolId;
const root = school + '/academic-years/' + scope.yearId + '/terms/' + scope.termId + '/classes/' + scope.classId +
  '/subjects/' + scope.subjectId + '/curriculum-objectives';
const link = '/workspace/' + scope.schoolId + '/curriculum-objectives/' + [scope.yearId, scope.termId, scope.classId, scope.subjectId].join('/');
const token = 'fictional-curriculum-author', appOrigin = 'https://fixture.example.test';
const denied = new Error('fixture-not-found');
const context = { academicYearLabel: 'Fictional academic year', termLabel: 'Term A', classLabel: 'Class A',
  section: 'A', subjectCode: 'MATH', subjectLabel: 'Mathematics' };
const prior = { snapshotId: id(6), objectives: ['Compare two fictional patterns.'], revision: 7,
  publishedId: null, canPublish: false, canWithdraw: false };
const successor = { ...prior, snapshotId: id(7), revision: 8, objectives: ['Compare three fictional patterns.'] };
const reads = ['/api/v1/me/schools', school + '/curriculum-objectives/capabilities', root + '/context', root + '/draft'];
const base = 'app/workspace/[schoolId]/curriculum-objectives';

function fixture(reply: () => Response, readerOnly = false) {
  const cache = new Map<string, Record<string, unknown>>();
  const calls: string[] = [];
  let draft = reply;
  const fetchFixture: typeof fetch = async (url, opts) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, 'https://fixture-api.example.test');
    assert.equal(opts?.cache, 'no-store');
    assert.equal(new Headers(opts?.headers).get('authorization'), 'Bearer ' + token);
    const path = url.pathname + url.search;
    calls.push(opts?.method + ' ' + path);
    if (opts?.method === 'PUT') {
      assert.equal(path, root + '/draft');
      assert.deepEqual(JSON.parse(String(opts.body)), { expectedRevision: 7, objectives: successor.objectives });
      return Response.json({ revision: 8, snapshotId: successor.snapshotId });
    }
    assert.equal(opts?.method, 'GET');
    if (path === '/api/v1/me/schools') return Response.json([{
      id: scope.schoolId, name: 'Fictional school', displayName: 'Fictional school', slug: 'fictional-school',
      permissions: ['academics.read', readerOnly ? 'curriculum_objectives.read' : 'curriculum_objectives.draft'],
    }]);
    if (path === school + '/curriculum-objectives/capabilities') {
      return Response.json({ canRead: readerOnly, canDraft: !readerOnly, canPublish: false });
    }
    if (path === root + '/context') return Response.json(context);
    if (path === root + '/draft') return draft();
    if (path === root + '/published' && readerOnly) return Response.json({ snapshotId: prior.snapshotId, objectives: prior.objectives });
    return assert.fail('Unexpected curriculum request: ' + path);
  };
  function load(file: string): Record<string, unknown> {
    const previous = cache.get(file);
    if (previous) return previous;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true, compilerOptions: { module: ts.ModuleKind.CommonJS,
        jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022, esModuleInterop: true, ignoreDeprecations: '6.0' },
    });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    cache.set(file, module.exports);
    const from = (name: string): unknown => {
      if (name === 'server-only') return {};
      if (name === 'next/navigation') return { notFound: () => { throw denied; } };
      if (name === 'next/headers') return { headers: async () => new Headers({ origin: appOrigin }) };
      if (!name.startsWith('.')) return external(name);
      const path = resolve(dirname(file), name);
      if (path === resolve(web, 'lib/auth')) return { sessionToken: async () => token, appOrigin: () => appOrigin };
      if (path.endsWith('/homework/frame')) return {
        HomeworkFrame: ({ children }: { children?: ReactNode }) => createElement('main', {}, children),
      };
      if (path.endsWith('/curriculum-objectives/forms')) return {
        ScopeReviewText: () => 'Fictional exact scope',
        ObjectiveDraftForm: ({ prior }: { prior?: { revision: number } }) =>
          createElement('form', { 'aria-label': 'Private author editor' }, 'Editor revision ' + (prior?.revision ?? 0)),
        ObjectivePointerForm: () => assert.fail('no publication authority'),
        ObjectiveMetadataWithdrawalForm: () => assert.fail('no withdrawal authority'),
      };
      return load([path, path + '.ts', path + '.tsx'].find(existsSync) ?? path);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      from, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: 'https://fixture-api.example.test' } });
    return module.exports;
  }
  const render = () => {
    const { default: Page } = load(resolve(web, base, '[yearId]/[termId]/[classId]/[subjectId]/page.tsx')) as
      typeof import('../app/workspace/[schoolId]/curriculum-objectives/[yearId]/[termId]/[classId]/[subjectId]/page');
    return Page({ params: Promise.resolve(scope) }).then(renderToStaticMarkup);
  };
  const save = () => {
    const { saveReviewedObjectives } = load(resolve(web, base, 'actions.ts')) as
      typeof import('../app/workspace/[schoolId]/curriculum-objectives/actions');
    const form = new FormData();
    form.set('confirmed', 'yes');
    return saveReviewedObjectives(scope, context, prior, { expectedRevision: 7, objectives: successor.objectives }, form);
  };
  return { calls, render, save, setDraft: (reply: () => Response) => { draft = reply; } };
}

test('author cannot see a revision or editor until an explicit retry gets the exact complete draft', async () => {
  for (const reply of [
    () => Response.json(prior, { headers: { 'Content-Range': 'bytes 0-100/300' } }),
    () => Response.json(prior, { status: 206 }), () => Response.json(prior, { status: 202 }),
    () => Response.json({ ...prior, revision: null }), () => new Response('{', { headers: { 'Content-Type': 'application/json' } }),
    () => new Response(null, { status: 503 }),
  ]) {
    const f = fixture(reply);
    const unavailable = await f.render();
    assert.match(unavailable, /Could not verify the current private draft/);
    assert.ok(unavailable.includes('href="' + link + '">Retry these exact objectives'));
    assert.doesNotMatch(unavailable, /Compare two fictional|Workspace revision|Private author editor|No draft has been saved|<form/);
    assert.deepEqual(f.calls, reads.map(path => 'GET ' + path));
    f.setDraft(() => Response.json(successor));
    const restored = await f.render();
    assert.match(restored, /Compare three fictional patterns/);
    assert.match(restored, /Editor revision 8/);
    assert.deepEqual(f.calls, [...reads, ...reads].map(path => 'GET ' + path));
  }
});

test('missing draft, author access denial and independently authorized published read keep original semantics', async () => {
  const missing = fixture(() => new Response(null, { status: 404 }));
  assert.match(await missing.render(), /No draft has been saved.*Editor revision 0/s);
  const wrong = fixture(() => new Response(null, { status: 403 }));
  await assert.rejects(wrong.render(), denied);
  assert.deepEqual(wrong.calls, reads.map(path => 'GET ' + path));
  const reader = fixture(() => assert.fail('reader has no draft right'), true);
  const body = await reader.render();
  assert.match(body, /Published objectives.*Compare two fictional patterns/s);
  assert.doesNotMatch(body, /Private author editor|Workspace revision|Could not verify the current private draft/);
  assert.deepEqual(reader.calls, [...reads.slice(0, -1), root + '/published'].map(path => 'GET ' + path));
});

test('author save does not submit if the exact fresh draft preflight only returns a partial revision', async () => {
  const blocked = fixture(() => Response.json(prior, { headers: { 'Content-Range': 'bytes 0-100/300' } }));
  const result = await blocked.save();
  assert.equal(result.kind, 'invalid');
  assert.match(result.message ?? '', /Nothing was submitted/);
  assert.deepEqual(blocked.calls, reads.map(path => 'GET ' + path));
  const complete = fixture(() => Response.json(prior));
  assert.deepEqual((await complete.save()).receipt, { revision: 8, snapshotId: successor.snapshotId });
  assert.deepEqual(complete.calls, [...reads.map(path => 'GET ' + path), 'PUT ' + root + '/draft']);
});
