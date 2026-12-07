import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import ts from 'typescript';

const web = fileURLToPath(new URL('../', import.meta.url));
const external = createRequire(import.meta.url);
const id = (n: number) => '5e54becf-e159-4f0b-8bf5-' + String(n).padStart(12, '0');
const scope = { schoolId: id(1), yearId: id(2), termId: id(3), classId: id(4), subjectId: id(5) };
const school = '/api/v1/schools/' + scope.schoolId;
const root = school + '/academic-years/' + scope.yearId + '/terms/' + scope.termId + '/classes/' + scope.classId +
  '/subjects/' + scope.subjectId + '/curriculum-objectives';
const appOrigin = 'https://fixture.example.test';
const upstream = 'https://fixture-api.example.test';
const token = 'fictional-objective-publisher';
const context = { academicYearLabel: 'Fictional year', termLabel: 'Term A', classLabel: 'Class A',
  section: 'A', subjectCode: 'MATH', subjectLabel: 'Mathematics' };
const draft = { snapshotId: id(6), objectives: ['Compare two fictional patterns.'], revision: 7,
  publishedId: id(7), canPublish: true, canWithdraw: true };
const publication = { snapshotId: id(7), objectives: ['Compare three fictional patterns.'] };
const actionFile = 'app/workspace/[schoolId]/curriculum-objectives/actions.ts';
const authorReads = ['/api/v1/me/schools', school + '/curriculum-objectives/capabilities', root + '/context', root + '/draft']
  .map(path => 'GET ' + path);
type Lane = 'publish' | 'withdraw' | 'metadata-withdraw';
type Receipt = { snapshotId: string; revision: number };

function fixture(lane: Lane, reply: (receipt: Receipt) => Response, currentRevision = draft.revision) {
  const cache = new Map<string, Record<string, unknown>>();
  const calls: string[] = [];
  const canRead = lane !== 'metadata-withdraw';
  const operation = lane === 'publish' ? 'publish' : 'withdraw';
  const selection = lane === 'publish' ? draft.snapshotId : publication.snapshotId;
  const fresh = { ...draft, revision: currentRevision };
  const expectedReceipt = { snapshotId: selection, revision: draft.revision + 1 };
  const fetchFixture: typeof fetch = async (url, opts) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, upstream);
    assert.equal(opts?.cache, 'no-store');
    assert.equal(new Headers(opts?.headers).get('authorization'), 'Bearer ' + token);
    const path = url.pathname + url.search;
    calls.push(opts?.method + ' ' + path);
    if (opts?.method === 'POST') {
      assert.equal(path, root + '/' + operation);
      assert.deepEqual(JSON.parse(String(opts.body)), { expectedRevision: draft.revision, snapshotId: selection });
      return reply(expectedReceipt);
    }
    assert.equal(opts?.method, 'GET');
    if (path === '/api/v1/me/schools') return Response.json([{
      id: scope.schoolId, name: 'Fictional school', displayName: 'Fictional school', slug: 'fictional-school',
      permissions: ['academics.read', 'curriculum_objectives.publish', ...(canRead ? ['curriculum_objectives.read'] : [])],
    }]);
    if (path === school + '/curriculum-objectives/capabilities') {
      return Response.json({ canRead, canDraft: false, canPublish: true });
    }
    if (path === root + '/context') return Response.json(context);
    if (path === root + '/draft') return Response.json(fresh);
    if (path === root + '/published' && lane === 'withdraw') return Response.json(publication);
    return assert.fail('Unexpected objective request: ' + path);
  };

  function load(file: string): Record<string, unknown> {
    const previous = cache.get(file);
    if (previous) return previous;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true, compilerOptions: {
        module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, esModuleInterop: true, ignoreDeprecations: '6.0',
      },
    });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    cache.set(file, module.exports);
    const from = (name: string): unknown => {
      if (name === 'server-only') return {};
      if (name === 'next/navigation') return { notFound: () => { throw new Error('fixture-not-found'); } };
      if (name === 'next/headers') return { headers: async () => new Headers({ origin: appOrigin }) };
      if (!name.startsWith('.')) return external(name);
      const path = resolve(dirname(file), name);
      if (path === resolve(web, 'lib/auth')) return { sessionToken: async () => token, appOrigin: () => appOrigin };
      return load([path, path + '.ts', path + '.tsx'].find(existsSync) ?? path);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      from, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: upstream } });
    return module.exports;
  }

  return { calls, expectedReceipt, expectedCalls: [...authorReads,
    ...(lane === 'withdraw' ? ['GET ' + root + '/published'] : []), 'POST ' + root + '/' + operation],
    act() {
      const { moveReviewedObjectives, withdrawReviewedObjectivePointer } = load(resolve(web, actionFile)) as
        typeof import('../app/workspace/[schoolId]/curriculum-objectives/actions');
      const form = new FormData();
      form.set('confirmed', 'yes');
      if (lane === 'metadata-withdraw') return withdrawReviewedObjectivePointer(scope, context, {
        expectedRevision: draft.revision, snapshotId: selection,
      }, form);
      return moveReviewedObjectives(scope, context, operation, draft, lane === 'publish' ? draft : publication, form);
    },
  };
}

for (const lane of ['publish', 'withdraw', 'metadata-withdraw'] as const) {
  for (const [label, reply] of [
    ['ranged 200', receipt => Response.json(receipt, { headers: { 'Content-Range': 'bytes 0-40/140' } })],
    ['non-JSON 200', receipt => new Response(JSON.stringify(receipt), { headers: { 'Content-Type': 'text/plain' } })],
    ['200 without Content-Type', receipt => new Response(new TextEncoder().encode(JSON.stringify(receipt)))],
  ] as const satisfies ReadonlyArray<readonly [string, (receipt: Receipt) => Response]>) {
    test(lane + ' does not confirm an exact-shaped ' + label + ' receipt', async () => {
      const h = fixture(lane, reply);
      const result = await h.act();
      assert.equal(result.kind, 'uncertain');
      assert.equal(result.receipt, undefined);
      assert.match(result.message ?? '', /Verify this exact workspace.*No automatic retry/);
      assert.deepEqual(h.calls, h.expectedCalls);
    });
  }

  test(lane + ' confirms only the exact next revision and snapshot from a complete JSON 200', async () => {
    const h = fixture(lane, receipt => Response.json(receipt, { headers: { 'Content-Type': 'Application/JSON; charset=utf-8' } }));
    const result = await h.act();
    assert.equal(result.kind, 'saved');
    assert.deepEqual(result.receipt, h.expectedReceipt);
    assert.deepEqual(h.calls, h.expectedCalls);

    for (const reply of [
      (receipt: Receipt) => Response.json(receipt, { status: 202 }),
      (receipt: Receipt) => Response.json(receipt, { status: 206 }),
      (receipt: Receipt) => Response.json({ ...receipt, revision: receipt.revision + 1 }),
      (receipt: Receipt) => Response.json({ ...receipt, snapshotId: id(8) }),
    ]) {
      const uncertain = fixture(lane, reply);
      assert.equal((await uncertain.act()).kind, 'uncertain');
      assert.deepEqual(uncertain.calls, uncertain.expectedCalls);
    }
  });

  test(lane + ' never submits when the reviewed objective revision is stale', async () => {
    const h = fixture(lane, () => assert.fail('stale review cannot submit'), draft.revision + 1);
    assert.equal((await h.act()).kind, 'stale');
    assert.deepEqual(h.calls, authorReads);
  });
}
