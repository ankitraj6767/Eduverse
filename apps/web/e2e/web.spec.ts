import { expect, test } from '@playwright/test';

test('public school finder renders distinct branded websites and rejects missing schools', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto('/');
  await page.getByLabel('School website code').fill('orchard');
  await page.getByRole('button', { name: 'Find school' }).click();
  await expect(page.getByRole('heading', { name: 'Orchard Learning School' })).toBeVisible();
  await expect(page).toHaveTitle('Orchard Learning School · Eduverse');
  await expect(page.getByText('Asia/Kolkata')).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(390);
  await page.goto('/schools/summit');
  await expect(page.getByRole('heading', { name: 'Summit Academy' })).toBeVisible();
  await expect(page.getByText('America/New York')).toBeVisible();
  expect((await page.goto('/schools/missing'))?.status()).toBe(404);
});
test('unauthenticated private routes redirect and forged sign-in posts are rejected', async ({ page, request }) => {
  await page.goto('/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6');
  await expect(page).toHaveURL(/\/workspace$/);
  await expect(page.getByRole('heading', { name: 'Sign in to Eduverse' })).toBeVisible();
  const forged = await request.post('/auth/login', { headers: { Origin: 'https://other-school.example' }, maxRedirects: 0 });
  expect(forged.status()).toBe(403);
});
test('OIDC callback establishes an HttpOnly session and honors school permissions', async ({ page, context }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  const cookie = (await context.cookies()).find((item) => item.name === 'eduverse-session');
  expect(cookie?.httpOnly).toBe(true);
  expect(cookie?.sameSite).toBe('Lax');
  expect(cookie?.value).not.toContain('synthetic-fixture-bearer');
  await page.getByRole('link', { name: /Orchard Learning School/ }).click();
  await expect(page.getByRole('cell', { name: 'Synthetic Learner' })).toBeVisible();
  await page.getByText('Add student', { exact: true }).click();
  await page.getByLabel('Student number').fill('CASE-2');
  await page.getByLabel('Display name').fill('Second Synthetic Learner');
  await page.getByRole('button', { name: 'Create student record' }).click();
  await expect(page.getByRole('cell', { name: 'Second Synthetic Learner' })).toBeVisible();
  await page.getByRole('link', { name: 'School workspaces' }).click();
  await page.getByRole('link', { name: /Summit Academy/ }).click();
  await expect(page.getByText('Directory access isn’t enabled for your account')).toBeVisible();
  await expect(page.getByText('Add student', { exact: true })).toHaveCount(0);
  await expect(page.getByText('Synthetic Learner')).toHaveCount(0);
  await page.getByRole('button', { name: 'Sign out' }).click();
  await expect(page.getByRole('heading', { name: 'Sign in to Eduverse' })).toBeVisible();
});
