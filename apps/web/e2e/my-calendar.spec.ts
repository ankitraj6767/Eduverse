import { expect, test, type Page } from '@playwright/test';

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const instructor = '/workspace/8554818c-eb0d-41af-8c34-e89ed704ac82';
const disabled = '/workspace/343b14d5-3481-46e7-9c0c-3b00ec53d29c';
const unknown = '/workspace/6a4eab2a-9cf3-452f-a719-8ff70e72e4a1';
const base = orchard + '/my-calendar';
const dates = '?from=2025-09-03&to=2025-09-30';
const stats = 'http://127.0.0.1:8024/health/my-calendar';

async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}
test('guardian chooses explicit inclusive dates, sees its linked class only, and pages without showing IDs', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  const count = await (await request.get(stats)).json();
  await page.goto(orchard);
  await expect(page.getByRole('link', { name: 'School calendar events' })).toHaveCount(0);
  await page.getByRole('link', { name: 'My school calendar' }).click();
  await expect(page.getByRole('heading', { name: 'My school calendar' })).toBeVisible();
  expect(await (await request.get(stats)).json()).toEqual(count);
  await page.goto(base + '?from=2025-09-03&to=2025-09-02');
  await expect(page.getByRole('alert').filter({ hasText: 'Choose two valid dates' })).toBeVisible();
  expect(await (await request.get(stats)).json()).toEqual(count);
  expect((await page.goto(instructor + '/my-calendar' + dates))?.status()).toBe(404);
  await page.goto(base);
  const form = page.getByRole('form', { name: 'Choose school calendar dates' });
  await form.getByLabel('From date').fill('2025-09-03');
  await form.getByLabel('To date').fill('2025-09-30');
  await form.getByRole('button', { name: 'Show calendar dates' }).click();
  await expect(page.getByRole('heading', { name: 'School safety day' })).toBeVisible();
  const closure = page.getByRole('listitem').filter({ has: page.getByRole('heading', { name: 'Linked class closure' }) });
  await expect(closure.getByText('Attendance closure', { exact: true })).toBeVisible();
  await expect(closure.getByText('Grade 1 · Section A')).toBeVisible();
  await expect(closure.getByText('Attendance marking is closed', { exact: false })).toBeVisible();
  await expect(closure.getByText('2025-09-02')).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Outside range' })).toHaveCount(0);
  await expect(page.getByRole('heading', { name: 'Unlinked class event' })).toHaveCount(0);
  await expect(page.getByRole('heading', { name: 'Private draft title' })).toHaveCount(0);
  await expect(page.locator('body')).not.toContainText('private-calendar-fixture@example.test');
  await expect(page.locator('body')).not.toContainText('b88ac8bf-6223-4fcf-87ce-000000000001');
  await page.getByRole('navigation', { name: 'Calendar pages' }).getByRole('link', { name: 'Next page' }).click();
  await expect(page.getByRole('heading', { name: 'School calendar row 27' })).toBeVisible();
  await expect(page.getByRole('link', { name: 'First page' })).toBeVisible();
  await page.setViewportSize({ width: 320, height: 800 });
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
});

test('assigned staff see exact class dates, while ordinary members see only school dates without a class link', async ({ page }) => {
  await page.goto(base + dates);
  await expect(page).toHaveURL(/\/workspace$/);
  await login(page);
  await page.goto(base + dates);
  await expect(page.getByRole('heading', { name: 'School safety day' })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Linked class closure' })).toHaveCount(0);
  await page.goto(instructor + '/my-calendar' + dates);
  await expect(page.getByRole('heading', { name: 'Assigned teacher event' })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Other teacher event' })).toHaveCount(0);
  await expect(page.getByRole('link', { name: 'Create a calendar draft' })).toHaveCount(0);
  await page.goto(disabled + '/my-calendar' + dates);
  await expect(page.getByRole('status').filter({ hasText: 'The school calendar is not available' })).toBeVisible();
  expect((await page.goto(unknown + '/my-calendar' + dates))?.status()).toBe(404);
});
