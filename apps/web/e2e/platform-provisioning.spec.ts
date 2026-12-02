import { expect, test } from '@playwright/test';

const route = '/platform/schools';
const ownerCode = 'Z'.repeat(43);

test('private provisioning is inaccessible to anonymous and ordinary members', async ({ page }) => {
  await page.goto(route);
  await expect(page).toHaveURL(/\/workspace$/);
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  expect((await page.goto(route))?.status()).toBe(404);
  await expect(page.getByRole('form', { name: 'Create private school' })).toHaveCount(0);
});

test('operator creates an unpublished school and reveals the owner code only once without membership', async ({ page, context }) => {
  await context.addCookies([{ name: 'fixture-operator', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await page.setViewportSize({ width: 320, height: 780 });
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByText('No schools are linked yet')).toBeVisible();
  const res = await page.goto(route);
  expect(res?.headers()['cache-control']).toContain('no-store');
  await expect(page.getByRole('heading', { name: 'Private school setup' })).toBeVisible();
  const form = page.getByRole('form', { name: 'Create private school' });
  await expect(form.getByLabel('School name')).toBeEnabled();
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  await form.getByLabel('School name').fill('Fixture Private School');
  await form.getByLabel('School code', { exact: true }).fill('in-use-fixture');
  await form.getByLabel('Time zone').fill('Asia/Kolkata');
  await form.getByLabel('Language tag').fill('en-IN');
  await form.getByLabel('Owner’s verified email').fill('owner.fixture@example.test');
  const create = form.getByRole('button', { name: 'Create private school and owner code' });
  await create.click();
  await expect(page.getByRole('heading', { name: 'Private school details' })).toBeVisible();
  await form.getByLabel('I confirm the school details and intended owner.').check();
  await create.click();
  await expect(form.getByRole('alert')).toContainText('already in use');
  await form.getByLabel('School code', { exact: true }).fill('fixture-private');
  await create.click();

  await expect(page.getByRole('heading', { name: 'Private school created' })).toBeFocused();
  await expect(page.getByText('Fixture Private School is unpublished. You have not been added to this school.')).toBeVisible();
  await expect(page.getByRole('link',{name:'Join link for this exact school'}))
    .toHaveAttribute('href','/join-school?school=56a96001-6125-4a35-9b90-103856790a37');
  const code = page.getByLabel('Private owner invitation code');
  await expect(code).toHaveCount(0);
  expect(await page.content()).not.toContain(ownerCode);
  await page.getByRole('button', { name: 'Reveal owner code once' }).click();
  await expect(code).toHaveValue(ownerCode);
  await expect(code).toBeFocused();
  expect(page.url()).not.toContain(ownerCode);
  await page.getByRole('button', { name: 'Hide code permanently' }).click();
  await expect(code).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Reveal owner code once' })).toHaveCount(0);
  await page.reload();
  await expect(code).toHaveCount(0);
  expect((await page.goto('/schools/fixture-private'))?.status()).toBe(404);
  expect((await page.goto('/workspace/56a96001-6125-4a35-9b90-103856790a37'))?.status()).toBe(404);
});
