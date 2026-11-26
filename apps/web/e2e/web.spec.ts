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
test('school administrator can revise or unpublish branding but cannot overwrite another editor', async ({ page, context }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  await page.getByRole('link', { name: /Summit Academy/ }).click();
  await expect(page.getByRole('link', { name: 'Branding settings' })).toHaveCount(0);
  expect((await page.goto('/workspace/18fb5383-c059-4782-b33f-052a73d8f850/branding'))?.status()).toBe(404);

  await page.goto('/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6');
  await page.getByRole('link', { name: 'Branding settings' }).click();
  await expect(page.getByRole('heading', { name: 'Branding settings' })).toBeVisible();
  await page.setViewportSize({ width: 390, height: 844 });
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(390);
  const second = await context.newPage();
  await second.goto(page.url());
  await expect(second.getByLabel('School display name')).toHaveValue('Orchard Learning School');

  await page.getByLabel('School display name').fill('Orchard Academy');
  await page.getByLabel('Brand color').fill('#384962');
  await page.getByLabel('Timezone').fill('Not/A_Timezone');
  await page.getByLabel('Language tag').fill('en-GB');
  await page.getByRole('button', { name: 'Save branding' }).click();
  await expect(page.getByRole('form', { name: 'School branding' }).getByRole('alert')).toContainText('timezone and language tag');
  await expect(page.getByLabel('School display name')).toHaveValue('Orchard Academy');
  await page.getByLabel('Timezone').fill('Europe/London');
  await page.getByRole('button', { name: 'Save branding' }).click();
  await expect(page.getByRole('status')).toHaveText('Branding settings saved.');
  const publicPage = await context.newPage();
  expect((await publicPage.goto('/schools/orchard'))?.status()).toBe(200);
  await expect(publicPage.getByRole('heading', { name: 'Orchard Academy' })).toBeVisible();
  await expect(publicPage.getByText('Europe/London')).toBeVisible();
  await expect(publicPage.getByText('en-GB')).toBeVisible();

  await second.getByLabel('School display name').fill('Stale local name');
  await second.getByRole('button', { name: 'Save branding' }).click();
  await expect(second.getByRole('form', { name: 'School branding' }).getByRole('alert')).toContainText('Your changes were not saved.');
  await expect(second.getByLabel('School display name')).toHaveValue('Stale local name');
  await expect(second.getByRole('button', { name: 'Save branding' })).toBeDisabled();
  await second.getByRole('button', { name: 'Reload latest settings' }).click();
  await expect(second.getByLabel('School display name')).toHaveValue('Orchard Academy');

  await page.getByLabel('Publish public school page').uncheck();
  await page.getByRole('button', { name: 'Save branding' }).click();
  await expect(page.getByRole('status')).toHaveText('Branding settings saved.');
  await expect(page.getByRole('link', { name: 'View public page' })).toHaveCount(0);
  expect((await publicPage.goto('/schools/orchard'))?.status()).toBe(404);
});
