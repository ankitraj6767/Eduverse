import { expect, test } from '@playwright/test';
import { sessionKey, sessionSchema, unseal } from '../lib/session-crypto';

const base = 'http://localhost:3000';
const api = 'http://localhost:8080';

test('synthetic platform operator provisions a private tenant and its verified owner claims access', async ({ browser, request }) => {
  const operatorPassword = process.env.EDUVERSE_SMOKE_OPERATOR_PASSWORD;
  const ownerPassword = process.env.EDUVERSE_SMOKE_OWNER_PASSWORD;
  test.skip(!operatorPassword || !ownerPassword, 'Optional synthetic platform fixture not enabled');
  test.setTimeout(70_000);
  const admin = await browser.newContext({baseURL: base});
  const owner = await browser.newContext({baseURL: base});
  try {
    const operator = await admin.newPage();
    await operator.goto('/workspace');
    await operator.getByRole('button', {name: 'Continue to school sign-in'}).click();
    await operator.locator('#username').fill('synthetic-platform-operator');
    await operator.locator('#password').fill(operatorPassword!);
    await operator.locator('#kc-login').click();
    await expect(operator.getByRole('heading', {name: 'No schools are linked yet'})).toBeVisible();
    const wrapped = (await admin.cookies()).find((item) => item.name === 'eduverse-session');
    const session = await unseal(wrapped?.value, 'session', sessionKey(process.env.EDUVERSE_SESSION_KEY), sessionSchema);
    if (!session) throw new Error('Synthetic platform session missing');
    const headers = {Authorization: 'Bearer ' + session.accessToken};
    const access = await request.get(api + '/api/v1/platform/access', {headers});
    expect(access.status()).toBe(200);

    const slug = 'qa-school-' + crypto.randomUUID().slice(0, 8);
    const name = 'Synthetic New School ' + slug.slice(-8);
    const answer = await request.post(api + '/api/v1/platform/schools', {headers, data: {
      slug, displayName: name, brandColor: '#0A224F', timezone: 'Asia/Kolkata',
      locale: 'en-IN', ownerEmail: 'school-owner@example.test',
    }});
    expect(answer.status()).toBe(201);
    expect(answer.headers()['cache-control']).toBe('no-store');
    const created = await answer.json() as {id: string; publicEnabled: boolean; ownerInvitation: {token: string}};
    expect(created.publicEnabled).toBe(false);
    expect((await request.get(api + '/api/v1/public/schools/' + slug)).status()).toBe(404);
    expect((await operator.goto('/workspace/' + created.id))?.status()).toBe(404);
    const rotated = await request.post(api + '/api/v1/platform/schools/' + created.id + '/owner-invites/rotate',
      {headers, data: {email: 'school-owner@example.test'}});
    expect(rotated.status()).toBe(201);
    const replacement = await rotated.json() as {token: string};

    const member = await owner.newPage();
    await member.goto('/join-school');
    await member.getByRole('button', {name: 'Sign in to use an invitation'}).click();
    await member.locator('#username').fill('synthetic-school-owner');
    await member.locator('#password').fill(ownerPassword!);
    await member.locator('#kc-login').click();
    await expect(member.getByRole('heading', {name: 'Join a school'})).toBeVisible();
    await member.getByLabel('School ID').fill(created.id);
    await member.getByLabel('Invitation code').fill(created.ownerInvitation.token);
    await member.getByRole('button', {name: 'Join school'}).click();
    await expect(member.getByRole('alert').filter({hasText: 'invitation can’t be used'})).toBeVisible();
    await member.getByLabel('School ID').fill(created.id);
    await member.getByLabel('Invitation code').fill(replacement.token);
    await member.getByRole('button', {name: 'Join school'}).click();
    await member.getByRole('link', {name: new RegExp(name)}).click();
    await expect(member.getByRole('link', {name: 'School roles'})).toBeVisible();
    expect((await request.post(api + '/api/v1/platform/schools/' + created.id + '/owner-invites/rotate',
      {headers, data: {email: 'school-owner@example.test'}})).status()).toBe(409);
  } finally {
    await owner.close();
    await admin.close();
  }
});
