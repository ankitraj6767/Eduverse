import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { test } from 'node:test';
import { compileFunction } from 'node:vm';
import ts from 'typescript';
import * as policy from '../lib/transport-service-day-policy.ts';
import * as transport from '../lib/transport-staff-contracts.ts';
import * as trips from '../lib/transport-trip-contracts.ts';
import type { StaffRiderObservation } from '../lib/transport-rider-readback.ts';

const id = (n: number) => '8f089165-0de7-4e76-a499-' + String(n).padStart(12, '0');
const scope = { school: id(1), route: id(2), trip: id(3) };
const expected: StaffRiderObservation = {
  ...scope, day: '2026-11-29', direction: 'PICKUP', tripRevision: 1,
  rider: id(100), revision: 0, mark: 'UNMARKED',
  context: { routeAfter: id(1), from: '2026-11-28', to: '2026-11-29', riderAfter: id(96) },
};
const row = {studentId: expected.rider, studentName: 'Synthetic selected rider', stopLabel: 'Synthetic stop', mark: 'BOARDED', revision: 1};
const external = createRequire(import.meta.url);
const file = new URL('../lib/transport-rider-readback.ts', import.meta.url);
const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
  fileName: file.pathname, reportDiagnostics: true,
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, esModuleInterop: true },
});

function fixture(reply: () => Response) {
  const reads: Array<[string, string]> = [];
  const imports: Record<string, unknown> = {
    'server-only': {}, 'next/headers': {}, './auth': {}, './session-crypto': {},
    './transport-service-day-policy': policy,
    './transport-staff-contracts': transport, './transport-trip-contracts': trips,
    './api': { response: async (path: string, token: string) => {
      reads.push([path, token]);
      return reply();
    } },
  };
  assert.deepEqual(diagnostics, []);
  const actual = {} as typeof import('../lib/transport-rider-readback.ts');
  compileFunction(outputText, ['require', 'exports'])(
    (name: string) => Object.hasOwn(imports, name) ? imports[name] : external(name),
    actual,
  );
  return { ...actual, reads };
}

test('the selected rider and both navigation cursors stay private and the observation is bound to its browser and exact trip', async () => {
  const app = fixture(() => assert.fail('opening the local ticket must not read a roster'));
  const secret = randomBytes(32);
  const binding = 'a'.repeat(64);
  const href = await app.staffRiderObservationHref(secret, binding, expected);
  assert.ok(href);
  assert.ok(!href.includes(expected.rider) && !href.includes(expected.context.riderAfter!));
  const url = new URL(href, 'https://synthetic.test');
  assert.deepEqual([...url.searchParams.keys()], ['selection']);
  const sealed = url.searchParams.get('selection')!;
  assert.deepEqual(await app.openStaffRiderObservation(secret, binding, sealed, scope), expected);
  assert.equal(await app.openStaffRiderObservation(secret, 'b'.repeat(64), sealed, scope), null);
  for (const field of ['school', 'route', 'trip'] as const) {
    assert.equal(await app.openStaffRiderObservation(secret, binding, sealed, { ...scope, [field]: id(5) }), null);
  }
  assert.equal(await app.openStaffRiderObservation(secret, binding, sealed + 'garbage', scope), null);
  assert.deepEqual(app.reads, []);
});

test('readback uses only one exact bounded row, not a roster or an implied result for an absent selected row', async () => {
  let reply = () => Response.json([row]);
  const app = fixture(() => reply());
  const native = '/api/v1/schools/' + scope.school + '/transport/routes/' + scope.route + '/trips/' + scope.trip +
    '/riders?' + new URLSearchParams({limit: '1', after: '8f089165-0de7-4e76-a499-0000000000ff'});
  assert.deepEqual(await app.currentStaffRiderObservation('signed', expected), row);
  for (const other of [[], [{...row,studentId:id(101)}]]) {
    reply = () => Response.json(other);
    assert.equal(await app.currentStaffRiderObservation('signed', expected), null);
  }
  for (const make of [
    () => Response.json([row], {status:206}),
    () => Response.json([row], {headers:{'Content-Range':'items 0-0/2'}}),
    () => Response.json([row, {...row,studentId:id(101)}]),
    () => Response.json([{...row, revision:0}]),
    () => Response.json([{...row, mark:'DROPPED_OFF'}]),
  ]) {
    reply = make;
    await assert.rejects(app.currentStaffRiderObservation('signed', expected), policy.UnverifiedServiceDay);
  }
  assert.deepEqual(app.reads, Array.from({length:8}, () => [native,'signed']));
});
