import { expect, test } from '@playwright/test';

const cedar = 'ab100000-0000-4000-8000-000000000001';
const willow = 'ab100000-0000-4000-8000-000000000002';

test('a synthetic registrar signs in through Keycloak and creates a tenant-scoped student', async ({ page, context, browser }) => {
  test.setTimeout(90_000);
  const password = process.env.EDUVERSE_SMOKE_PASSWORD;
  if (!password) throw new Error('Missing EDUVERSE_SMOKE_PASSWORD for the synthetic local registrar');
  await page.goto('/schools/cedar-school');
  await expect(page.getByRole('heading', { name: 'Cedar School' })).toBeVisible();
  await page.goto('/schools/willow-school');
  await expect(page.getByRole('heading', { name: 'Willow School' })).toBeVisible();
  await page.getByRole('link', { name: 'Open school workspace' }).click();
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await page.locator('#username').fill('synthetic-registrar');
  await page.locator('#password').fill(password);
  await page.locator('#kc-login').click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible({ timeout: 15_000 });
  expect((await context.cookies()).find((cookie) => cookie.name === 'eduverse-session')?.httpOnly).toBe(true);
  await expect(page.getByRole('link', { name: /Willow School/ })).toHaveCount(0);
  const denied = await page.goto('/workspace/' + willow);
  expect(denied?.status()).toBe(404);
  await page.goto('/workspace/' + cedar);
  await expect(page.getByRole('heading', { name: 'Student directory' })).toBeVisible();
  await page.getByText('Add student', { exact: true }).click();
  const number = 'SMOKE-' + crypto.randomUUID().slice(0, 8);
  await page.getByLabel('Student number').fill(number);
  await page.getByLabel('Display name').fill('Synthetic Smoke Learner');
  await page.getByRole('button', { name: 'Create student record' }).click();
  await expect(page.getByRole('status').filter({ hasText: 'Student record created' })).toBeVisible();
  await expect(page.getByRole('cell', { name: number })).toBeVisible();
  if (process.env.EDUVERSE_SMOKE_ACADEMICS === '1') {
    const year = 'Live QA ' + crypto.randomUUID().slice(0, 8);
    await page.goto('/workspace/' + cedar + '/academics');
    await page.getByLabel('Year name').fill(year);
    await page.getByLabel('Start date').fill('2025-01-01');
    await page.getByLabel('End date').fill('2025-12-31');
    await page.getByRole('button', {name: 'Create year'}).click();
    await expect(page.getByRole('status').filter({hasText: 'Academic year created'})).toBeVisible();
    await page.getByRole('link', {name: 'View classes for ' + year}).click();
    await page.getByLabel('Class name').fill('Synthetic Cohort');
    await page.getByLabel('Section', {exact: true}).fill('A');
    await page.getByRole('button', {name: 'Create class'}).click();
    await expect(page.getByRole('status').filter({hasText: 'Class created'})).toBeVisible();
    await page.getByRole('link', {name: 'View roster for Synthetic Cohort section A'}).click();
    await page.getByLabel('Student', {exact: true}).selectOption({label: number + ' · Synthetic Smoke Learner'});
    await page.getByRole('button', {name: 'Confirm placement'}).click();
    await expect(page.getByRole('status').filter({hasText: 'Student placed in this class'})).toBeVisible();
    await page.reload();
    await expect(page.getByRole('cell', {name: number})).toBeVisible();
    await page.getByRole('link', {name: 'Class attendance'}).click();
    await page.getByLabel('Attendance date', {exact: true}).fill('2025-02-12');
    await page.getByRole('button', {name: 'View attendance'}).click();
    await expect(page.getByText('Not marked', {exact: true})).toBeVisible();
    await page.getByLabel('Attendance status for Synthetic Smoke Learner (' + number + ')').selectOption('PRESENT');
    await page.getByRole('button', {name: 'Save mark'}).click();
    await expect(page.getByRole('status').filter({hasText: 'Attendance saved'})).toBeVisible();
    await page.reload();
    await expect(page.locator('.attendance-status').filter({hasText: /^Present$/})).toBeVisible();
  }
  const invitePassword = process.env.EDUVERSE_SMOKE_INVITE_PASSWORD;
  if (invitePassword) {
    const deniedInvite = await page.goto('/workspace/' + willow + '/invitations');
    expect(deniedInvite?.status()).toBe(404);
    await page.goto('/workspace/' + cedar + '/invitations');
    await page.getByLabel('Verified email address').fill('new-member@example.test');
    await page.getByRole('button', {name: 'Create invitation'}).click();
    await expect(page.getByRole('status').filter({hasText: 'Invitation created'})).toBeVisible();
    const token = await page.getByLabel('Invitation code').inputValue();
    expect(token).toMatch(/^[A-Za-z0-9_-]{43}$/);
    const inviteId = await page.getByRole('region', {name: 'Invitation details'}).getByLabel('Invitation ID', {exact: true}).inputValue();
    const memberContext = await browser.newContext({baseURL: 'http://localhost:3000'});
    try {
      const member = await memberContext.newPage();
      await member.goto('/join-school');
      await member.getByRole('button', {name: 'Sign in to use an invitation'}).click();
      await member.locator('#username').fill('synthetic-new-member');
      await member.locator('#password').fill(invitePassword);
      await member.locator('#kc-login').click();
      await expect(member.getByRole('heading', {name: 'Join a school'})).toBeVisible();
      await member.getByLabel('School ID').fill(cedar);
      await member.getByLabel('Invitation code').fill(token);
      await member.getByRole('button', {name: 'Join school'}).click();
      await expect(member.getByRole('link', {name: /Cedar School/})).toBeVisible();
      await expect(member.getByRole('link', {name: /Willow School/})).toHaveCount(0);
      expect((await member.goto('/workspace/' + cedar + '/invitations'))?.status()).toBe(404);
      await member.goto('/join-school');
      await member.getByLabel('School ID').fill(cedar);
      await member.getByLabel('Invitation code').fill(token);
      await member.getByRole('button', {name: 'Join school'}).click();
      await expect(member.getByRole('alert').filter({hasText: 'invitation can’t be used'})).toBeVisible();
    } finally {
      await memberContext.close();
    }
    await page.getByRole('form', {name: 'Revoke an invitation'}).getByLabel('Invitation ID').fill(inviteId);
    await page.getByRole('button', {name: 'Revoke invitation'}).click();
    await expect(page.getByRole('alert').filter({hasText: 'no longer pending'})).toBeVisible();
  }
});
