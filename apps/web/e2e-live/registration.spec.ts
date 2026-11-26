import { expect, test } from '@playwright/test';

const cedar = 'ab100000-0000-4000-8000-000000000001';
const willow = 'ab100000-0000-4000-8000-000000000002';

test('a synthetic registrar signs in through Keycloak and creates a tenant-scoped student', async ({ page, context }) => {
  test.setTimeout(60_000);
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
});
