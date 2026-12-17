import { readFile } from 'node:fs/promises';
import { expect, test } from '@playwright/test';

const cedar = 'ab100000-0000-4000-8000-000000000001';
const willow = 'ab100000-0000-4000-8000-000000000002';
const cedarStudent = 'ab410000-0000-4000-8000-000000000001';
const willowStudent = 'ab410000-0000-4000-8000-000000000002';
const trustedApi = 'http://127.0.0.1:8080';
const defects = ['wrongSignature', 'wrongIssuer', 'wrongAudience', 'expired'] as const;

function record(school: string, student: string) {
  return `/api/v1/schools/${school}/students/${student}`;
}

async function request(path: string, token?: string, write = false) {
  const headers = new Headers();
  if (token) headers.set('Authorization', 'Bearer ' + token);
  if (write) headers.set('Content-Type', 'application/json');
  // Node fetch keeps the synthetic bearer out of Playwright's API traces.
  return fetch(trustedApi + path, {
    headers,
    redirect: 'error',
    signal: AbortSignal.timeout(4_000),
    method: write ? 'PUT' : 'GET',
    body: write ? JSON.stringify({displayName: 'Unexpected mutation', expectedRevision: 0}) : undefined,
  });
}

test('real JWT validation and tenant resource checks reject unauthenticated and mis-scoped writes', async () => {
  const fixture = process.env.EDUVERSE_SMOKE_JWT_FIXTURE;
  test.skip(!fixture, 'The disposable live runner did not provision the JWT matrix');
  if (!fixture) return;
  test.setTimeout(75_000);
  const tokens = JSON.parse(await readFile(fixture, 'ascii')) as Record<string, unknown>;
  function token(name: string): string {
    const value = tokens[name];
    if (typeof value !== 'string' || !/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(value)) {
      throw new Error('Missing or invalid synthetic JWT variant: ' + name);
    }
    return value;
  }

  const cedarPath = record(cedar, cedarStudent);
  const willowPath = record(willow, willowStudent);
  const cedarToken = token('cedar');
  const willowToken = token('willow');
  // Same-key positive controls prove that the 401s aren't just an unavailable verifier.
  expect((await request(cedarPath, cedarToken)).status).toBe(200);
  expect((await request(willowPath, willowToken)).status).toBe(200);
  await test.step('authenticated native child roster is complete private no-store JSON', async () => {
    // This existing Cedar test principal has no child links. Exercise the
    // same native envelope with no guardian fixture grants or data changes.
    const roster = await request(`/api/v1/schools/${cedar}/my-children?limit=50`, cedarToken);
    expect(roster.status).toBe(200);
    expect(roster.headers.has('content-range')).toBe(false);
    const media = roster.headers.get('content-type')?.trim() ?? '';
    expect(/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(media)).toBe(true);
    const directives = (roster.headers.get('cache-control') ?? '').split(',')
      .map(value => value.trim().toLowerCase());
    const allowed = new Set(['no-store', 'private', 'no-cache', 'max-age=0', 'must-revalidate']);
    expect(directives.includes('no-store') && directives.every(value => allowed.has(value))).toBe(true);
    const rows: unknown = await roster.json();
    expect(Array.isArray(rows) && rows.length === 0).toBe(true);
  });
  expect((await request(cedarPath, undefined, true)).status, 'no bearer').toBe(401);
  for (const defect of defects) {
    expect((await request(cedarPath, token(defect), true)).status, defect).toBe(401);
  }

  expect((await request(willowPath, cedarToken)).status, 'Cedar lacks Willow membership').toBe(403);
  expect((await request(willowPath, cedarToken, true)).status).toBe(403);
  const swapped = record(cedar, willowStudent);
  expect((await request(swapped, cedarToken)).status, 'a Willow student must not resolve beneath Cedar').toBe(404);
  expect((await request(swapped, cedarToken, true)).status).toBe(404);
  expect((await request(cedarPath, willowToken)).status, 'Willow lacks Cedar membership').toBe(403);

  for (const [path, ownToken, name] of [
    [cedarPath, cedarToken, 'Synthetic JWT Cedar'],
    [willowPath, willowToken, 'Synthetic JWT Willow'],
  ]) {
    const own = await request(path, ownToken);
    expect(own.status).toBe(200);
    expect(await own.json()).toMatchObject({displayName: name, revision: 0});
  }
});
