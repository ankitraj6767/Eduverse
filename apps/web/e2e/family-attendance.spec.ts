import { expect as standardExpect, test, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 120_000 });

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const foreign = '/workspace/18fb5383-c059-4782-b33f-052a73d8f850';
const child = 'f4140406-c255-4030-832e-9e09760a5dbc';
const wrong = '80d16c71-f694-47a2-9fb1-7fcb9ac4d399';
const base = orchard + '/my-attendance';
const linked = base + '?mode=children&child=' + child;
const dates = '&from=2025-09-01&to=2025-09-30';
const trace = 'http://127.0.0.1:8024/health/family-attendance';
const familyLinks = 'http://127.0.0.1:8024/health/family-reports';

async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}
test('guardian proves one child and opts into an exact range, with descending paired pagination and no private extras', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await page.goto(orchard);
  const before = await (await request.get(trace)).json();
  await page.getByRole('link', { name: 'My attendance', exact: true }).click();
  await expect(page.getByRole('heading', { name: 'My attendance' })).toBeVisible();
  await expect(page.getByText('Synthetic Learner', { exact: true })).toHaveCount(0);
  await page.getByRole('link', { name: 'Choose a linked child' }).click();
  await page.getByRole('link', { name: 'View attendance for Synthetic Learner' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a date range' })).toBeVisible();
  expect(await (await request.get(trace)).json()).toEqual(before);
  expect((await page.goto(base + '?mode=children&child=' + wrong + dates))?.status()).toBe(404);
  expect((await page.goto(base + '?mode=student' + dates))?.status()).toBe(404);
  expect((await page.goto(foreign + '/my-attendance?mode=children&child=' + child + dates))?.status()).toBe(404);
  await page.goto(linked + '&from=2025-09-30&to=2025-09-01');
  await expect(page.getByRole('alert').filter({ hasText: 'Choose valid dates in order' })).toBeVisible();
  expect(await (await request.get(trace)).json()).toEqual(before);
  await page.goto(linked);
  const form = page.getByRole('form', { name: 'Choose attendance dates' });
  await form.getByLabel('From date').fill('2025-09-01');
  await form.getByLabel('To date').fill('2025-09-30');
  await form.getByRole('button', { name: 'Show recorded attendance' }).click();
  const table = page.getByRole('table');
  await expect(table).toBeVisible();
  await expect(table.getByRole('row').nth(1).getByRole('rowheader')).toHaveText('2025-09-30');
  await expect(table.getByRole('cell', { name: 'Guardian tie middle' })).toBeVisible();
  await expect(table.getByRole('cell', { name: 'Guardian tie lower' })).toHaveCount(0);
  await expect(table.getByRole('rowheader', { name: '2025-09-01' })).toHaveCount(0);
  await expect(page.locator('body')).not.toContainText('Unnecessary private fixture reason');
  await expect(page.getByRole('button', { name: 'Save mark' })).toHaveCount(0);
  const next = page.getByRole('navigation', { name: 'Attendance pages' }).getByRole('link', { name: 'Next page' });
  const later = await next.getAttribute('href');
  expect(new URL(later!, page.url()).searchParams.get('after')).toMatch(/^2025-09-08~/);
  await next.click();
  await expect(table.getByRole('cell', { name: 'Guardian tie lower' })).toBeVisible();
  await expect(table.getByRole('row')).toHaveCount(2);
  const raw = await page.goto(linked + dates);
  expect(raw?.headers()['cache-control']).toContain('no-store');
  await page.setViewportSize({ width: 320, height: 780 });
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  try {
    expect((await request.post(familyLinks, { data: { linked: false } })).ok()).toBeTruthy();
    expect((await page.goto(linked + dates))?.status()).toBe(404);
    await expect(page.getByRole('table')).toHaveCount(0);
  } finally { await request.post(familyLinks, { data: { linked: true } }); }
});

test('only the verified account can open its own range; ordinary staff and disabled attendance do not expose data', async ({ page, browser, baseURL, request }) => {
  await login(page);
  expect((await page.goto(base + '?mode=student' + dates))?.status()).toBe(404);
  const student = await browser.newContext({ baseURL });
  try {
    await student.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const own = await student.newPage();
    await login(own);
    await own.goto(base);
    await expect(own.getByRole('link', { name: 'Choose a linked child' })).toHaveCount(0);
    await own.getByRole('link', { name: 'View my attendance' }).click();
    await expect(own.getByRole('heading', { name: 'Choose a date range' })).toBeVisible();
    await own.goto(base + '?mode=student' + dates);
    await expect(own.getByRole('cell', { name: 'Own student cohort' })).toBeVisible();
    await expect(own.getByRole('cell', { name: 'Guardian tie middle' })).toHaveCount(0);
    expect((await own.goto(linked + dates))?.status()).toBe(404);
    expect((await request.post(trace, { data: { enabled: false } })).ok()).toBeTruthy();
    await own.goto(base + '?mode=student' + dates);
    await expect(own.getByRole('status').filter({ hasText: 'Attendance is not available' })).toBeVisible();
    await expect(own.getByRole('table')).toHaveCount(0);
  } finally {
    await request.post(trace, { data: { enabled: true } });
    await student.close();
  }
});
