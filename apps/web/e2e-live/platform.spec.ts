import { expect, test } from '@playwright/test';
import { sessionKey, sessionSchema, unseal } from '../lib/session-crypto';

const base = 'http://localhost:3000';
const api = 'http://localhost:8080';

test('synthetic platform operator provisions a private tenant and its verified owner claims access', async ({ browser, request }) => {
  const operatorPassword = process.env.EDUVERSE_SMOKE_OPERATOR_PASSWORD;
  const ownerPassword = process.env.EDUVERSE_SMOKE_OWNER_PASSWORD;
  test.skip(!operatorPassword || !ownerPassword, 'Optional synthetic platform fixture not enabled');
  test.setTimeout(70_000);
  // Only these fixed stage titles are eligible for the safe hosted summary.
  await test.step('diag:body-entered', async () => {});
  const { admin, owner } = await test.step('diag:context-ready', async () => {
    const admin = await browser.newContext({baseURL: base});
    const owner = await browser.newContext({baseURL: base});
    return { admin, owner };
  });
  try {
    const operator = await admin.newPage();
    await test.step('diag:initial-navigation', async () => {
      await operator.goto('/workspace');
    });
    await test.step('diag:auth-control', async () => {
      await operator.getByRole('button', {name: 'Continue to school sign-in'}).click();
    });
    await test.step('diag:identity-form', async () => {
      await operator.locator('#username').fill('synthetic-platform-operator');
      await operator.locator('#password').fill(operatorPassword!);
    });
    await test.step('diag:keycloak-submit', async () => {
      await operator.locator('#kc-login').click();
    });
    await test.step('diag:signed-view', async () => {
      await expect(operator.getByRole('heading', {name: 'No schools are linked yet'})).toBeVisible();
    });
    const headers = await test.step('diag:operator-access', async () => {
      const wrapped = (await admin.cookies()).find((item) => item.name === 'eduverse-session');
      const session = await unseal(wrapped?.value, 'session', sessionKey(process.env.EDUVERSE_SESSION_KEY), sessionSchema);
      if (!session) throw new Error('Synthetic platform session missing');
      const headers = {Authorization: 'Bearer ' + session.accessToken};
      const access = await request.get(api + '/api/v1/platform/access', {headers});
      expect(access.status()).toBe(200);
      return headers;
    });

    const slug = 'qa-school-' + crypto.randomUUID().slice(0, 8);
    const name = 'Synthetic New School ' + slug.slice(-8);
    const created = await test.step('diag:provision-private-tenant', async () => {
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
      const hiddenAppearance = await request.get(api + '/api/v1/schools/' + created.id + '/workspace-appearance', {headers});
      expect(hiddenAppearance.status()).toBe(404);
      expect(hiddenAppearance.headers()['cache-control']?.split(',').map(value => value.trim())).toEqual(
        expect.arrayContaining(['private', 'no-store']),
      );
      expect((await hiddenAppearance.body()).length).toBe(0);
      return created;
    });
    const replacement = await test.step('diag:rotate-owner-invitation', async () => {
      const rotated = await request.post(api + '/api/v1/platform/schools/' + created.id + '/owner-invites/rotate',
        {headers, data: {email: 'school-owner@example.test'}});
      expect(rotated.status()).toBe(201);
      return await rotated.json() as {token: string};
    });

    const member = await owner.newPage();
    await test.step('diag:owner-sign-in', async () => {
      await member.goto('/join-school');
      await member.getByRole('button', {name: 'Sign in to use an invitation'}).click();
      await member.locator('#username').fill('synthetic-school-owner');
      await member.locator('#password').fill(ownerPassword!);
      await member.locator('#kc-login').click();
      await expect(member.getByRole('heading', {name: 'Join a school'})).toBeVisible();
    });
    await test.step('diag:owner-invitation-rejection', async () => {
      await member.getByLabel('School ID').fill(created.id);
      await member.getByLabel('Invitation code').fill(created.ownerInvitation.token);
      await member.getByRole('button', {name: 'Join school'}).click();
      await expect(member.getByRole('alert').filter({hasText: 'invitation can’t be used'})).toBeVisible();
    });
    await test.step('diag:owner-invitation-claim', async () => {
      await member.getByLabel('School ID').fill(created.id);
      await member.getByLabel('Invitation code').fill(replacement.token);
      await member.getByRole('button', {name: 'Join school'}).click();
      await member.getByRole('link', {name: new RegExp(name)}).click();
    });
    await test.step('diag:owner-workspace', async () => {
      await expect(member.getByRole('link', {name: 'School roles'})).toBeVisible();
      await expect(member.locator('main#content [data-workspace-accent] circle')).toHaveAttribute('fill', '#0A224F');
      expect((await request.post(api + '/api/v1/platform/schools/' + created.id + '/owner-invites/rotate',
        {headers, data: {email: 'school-owner@example.test'}})).status()).toBe(409);

      // Claiming the school gives its owner private configuration access, not public visibility.
      const setupPath = '/workspace/' + created.id + '/setup-review';
      const ownerSetup = await member.goto(setupPath);
      expect(ownerSetup?.status()).toBe(200);
      expect(ownerSetup?.headers()['cache-control']).toContain('no-store');
      await expect(member.getByRole('heading', {name: 'Review school setup', exact: true})).toBeVisible();
      const ownerBrand = member.getByRole('region', {name: 'Website and branding', exact: true});
      await expect(ownerBrand).toContainText('Public school page setting: Disabled.');
      await expect(ownerBrand).toContainText('Saved brand colour: #0A224F.');

      const portalPath = '/schools/' + slug;
      const ownerPortal = await member.goto(portalPath);
      expect(ownerPortal?.status()).toBe(404);
      expect(await ownerPortal!.text()).not.toContain(name);

      const anonymous = await browser.newContext({baseURL: base});
      try {
        const visitor = await anonymous.newPage();
        const portal = await visitor.goto(portalPath);
        expect(portal?.status()).toBe(404);
        const publicBody = await portal!.text();
        expect(publicBody).not.toContain(name);
        expect(publicBody).not.toContain('#0A224F');
        expect((await request.get(api + '/api/v1/public/schools/' + slug)).status()).toBe(404);

        await visitor.goto(setupPath);
        await expect(visitor).toHaveURL(base + '/workspace');
        await expect(visitor.getByRole('heading', {name: 'Sign in to Eduverse', exact: true})).toBeVisible();
        await expect(visitor.getByRole('heading', {name: 'Review school setup', exact: true})).toHaveCount(0);
        await expect(visitor.getByRole('main')).not.toContainText(name);
        await expect(visitor.getByRole('main')).not.toContainText('Saved brand colour: #0A224F.');
      } finally {
        await anonymous.close();
      }
    });
  } finally {
    await owner.close();
    await admin.close();
  }
});
