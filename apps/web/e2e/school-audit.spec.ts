import { expect, test } from '@playwright/test';

const allowed = '/workspace/9df62b8e-2f15-4216-b956-4b5708cb3507';
const denied = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const route = '/audit-events';
const stats = 'http://127.0.0.1:8024/health/school-audit';
const from = '2026-11-26T14:30:00+05:30';
const to = '2026-11-26T16:30:00+05:30';

test('only an exact audit grant opens the minimal no-store timeline; pagination preserves scope and filter', async ({page, request}) => {
  await page.goto(allowed + route);
  await expect(page).toHaveURL(/\/workspace$/);
  await page.getByRole('button', {name: 'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading', {name: 'Choose a school'})).toBeVisible();
  const getStats = async () => (await (await request.get(stats)).json()) as {prefix: string; after: string}[];
  const initial = await getStats();
  await page.goto(denied);
  await expect(page.getByRole('link', {name: 'School audit timeline'})).toHaveCount(0);
  expect((await page.goto(denied + route + '?' + new URLSearchParams({from, to})))?.status()).toBe(404);
  expect(await getStats()).toEqual(initial);

  await page.setViewportSize({width: 320, height: 810});
  await page.goto(allowed);
  await page.getByRole('link', {name: 'School audit timeline'}).click();
  await expect(page.getByText('Apply a time window')).toBeVisible();
  expect(await getStats()).toEqual(initial);
  await page.getByLabel('From (inclusive)').fill('2026-11-26T09:00:00');
  await page.getByLabel('To (exclusive)').fill(to);
  await page.getByRole('button', {name: 'Apply filters'}).click();
  await expect(page.getByRole('region', {name: 'Time window'}).getByRole('alert')).toContainText('explicit offsets');
  expect(await getStats()).toEqual(initial);

  await page.getByLabel('From (inclusive)').fill(from);
  await page.getByLabel('Action category').selectOption('calendar.');
  const pageLoad = page.waitForResponse((r) => r.url().includes('/audit-events?') && r.request().isNavigationRequest());
  await page.getByRole('button', {name: 'Apply filters'}).click();
  expect((await pageLoad).headers()['cache-control']).toContain('no-store');
  const region = page.getByRole('region', {name: 'Recorded events'});
  await expect(region.getByRole('listitem')).toHaveCount(24);
  await expect(region.getByText('2026-11-26 09:40:00.001 UTC')).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  expect(await page.content()).not.toMatch(/must-not-show-audit-(actor|resource|student)/);

  await page.getByRole('link', {name: 'Next page'}).click();
  await expect(region.getByRole('listitem')).toHaveCount(2);
  await expect(region.getByText('fees.payment.offline-recorded')).toHaveCount(0);
  expect((await getStats()).at(-1)).toMatchObject({from, to, prefix:'calendar.', after:'opaque_audit_23'});
  await page.getByRole('link', {name: 'First page'}).click();
  await expect(region.getByRole('listitem')).toHaveCount(24);
  await page.getByLabel('Action category').selectOption('exams.');
  await page.getByRole('button', {name: 'Apply filters'}).click();
  await expect(region.getByText('No recorded events match')).toBeVisible();
  expect((await getStats()).at(-1)).toMatchObject({from, to, prefix:'exams.', after:null});
  await page.goto(allowed + route + '?' + new URLSearchParams({from, to, after: 'expired_cursor'}));
  await expect(page.getByRole('region', {name: 'Time window'}).getByRole('alert')).toContainText('restart at the first page');
  await expect(page.getByRole('region', {name: 'Recorded events'})).toHaveCount(0);
});
