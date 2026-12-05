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
  await expect(table.getByRole('cell', { name: 'Guardian tie middle', exact: true })).toBeVisible();
  const middle = table.getByRole('row').filter({ has: page.getByRole('cell', { name: 'Guardian tie middle', exact: true }) });
  await expect(table.getByRole('columnheader', { name: 'Mark details', exact: true })).toBeVisible();
  await expect(middle.getByRole('cell', { name: 'Guardian tie middle', exact: true })).toBeVisible();
  await expect(middle.getByRole('link', { name: /^Check recorded attendance for Synthetic Learner,/ })).toHaveCount(1);
  await expect(table.getByRole('cell', { name: 'Guardian tie lower' })).toHaveCount(0);
  await expect(table.getByRole('rowheader', { name: '2025-09-01' })).toHaveCount(0);
  await expect(page.locator('body')).not.toContainText('Unnecessary private fixture reason');
  await expect(page.getByRole('button', { name: 'Save mark' })).toHaveCount(0);
  const next = page.getByRole('navigation', { name: 'Attendance pages' }).getByRole('link', { name: 'Next page' });
  const later = await next.getAttribute('href');
  expect(new URL(later!, page.url()).searchParams.get('after')).toMatch(/^2025-09-08~/);
  await next.click();
  await expect(table.getByRole('cell', { name: 'Guardian tie lower', exact: true })).toBeVisible();
  await expect(table.getByRole('row')).toHaveCount(2);
  const reportsBefore = await (await request.get(familyLinks)).json();
  const raw = await page.goto(linked + dates);
  expect(raw?.headers()['cache-control']).toContain('no-store');
  await page.setViewportSize({ width: 320, height: 780 });
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  const reportPath = orchard + '/my-report-cards?mode=children&child=' + child;
  const reportLink = page.getByRole('link', { name: 'View released report cards for this linked child', exact: true });
  await expect(reportLink).toHaveAttribute('href', reportPath);
  await expect(reportLink).toHaveAttribute('referrerpolicy', 'no-referrer');
  await reportLink.focus();
  await reportLink.hover();
  expect(await (await request.get(familyLinks)).json()).toEqual(reportsBefore);

  const reportNavigation = page.waitForRequest((entry) => entry.isNavigationRequest() && entry.url().endsWith(reportPath));
  await reportLink.click();
  expect((await (await reportNavigation).allHeaders()).referer).toBeUndefined();
  const reports = page.getByRole('region', { name: 'Released reports Linked child: Synthetic Learner', exact: true });
  await expect(reports.getByRole('link', { name: /Open report card/ }).first()).toBeVisible();
  await expect(page.getByRole('article', { name: 'Released report card' })).toHaveCount(0);
  const reportsAfter = [...reportsBefore, { detail: false, linkedChild: child, term: null }];
  expect(await (await request.get(familyLinks)).json()).toEqual(reportsAfter);

  await page.goto(linked + dates);
  await expect(reportLink).toBeVisible();
  try {
    expect((await request.post(familyLinks, { data: { linked: false } })).ok()).toBeTruthy();
    const deniedNavigation = page.waitForResponse((entry) => entry.request().isNavigationRequest() && entry.url().endsWith(reportPath));
    await reportLink.click();
    expect((await deniedNavigation).status()).toBe(404);
    expect(await (await request.get(familyLinks)).json()).toEqual(reportsAfter);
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
    await expect(own.getByRole('cell', { name: 'Own student cohort', exact: true })).toBeVisible();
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

test('student checks one current record by exact local day and academic year, without child or neighboring reads', async ({ page, context, request, browser, baseURL }) => {
  const date = '2025-09-30';
  const year = 'a70f8897-30dd-4e73-9c61-2204345d5668';
  const nextYear = 'a70f8897-30dd-4e73-9c61-2204345d5669';
  const record = base + '/' + date + '/' + year;
  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  const before = await (await request.get(trace)).json();
  const family = await browser.newContext({ baseURL });
  try {
    await page.goto(base + '?mode=student' + dates);
    const check = page.getByRole('link', { name: 'Check recorded attendance for ' + date + ', Own student cohort' });
    await expect(check).toBeVisible();
    await check.focus();
    expect(await (await request.get(trace)).json()).toEqual([
      ...before, { from: '2025-09-01', to: '2025-09-30', after: null, scope: 'self' },
    ]);
    await check.press('Enter');
    await expect(page).toHaveURL(record);
    const current = page.getByRole('region', { name: 'Your current recorded mark' });
    await expect(current.getByText('Present', { exact: true })).toBeVisible();
    await expect(current.getByText('Own student cohort', { exact: true })).toBeVisible();
    expect((await (await request.get(trace)).json()).at(-1)).toEqual({
      from: date, to: date, after: date + '~' + nextYear, scope: 'self',
    });
    await page.getByRole('link', { name: 'Check current mark again' }).click();
    await expect(current.getByText('Present', { exact: true })).toBeVisible();
    const privatePage = await page.goto(record);
    expect(privatePage?.headers()['cache-control']).toContain('no-store');
    expect(await page.content()).not.toContain('Unnecessary private fixture reason');

    expect((await page.goto(base + '/' + date + '/' + nextYear))?.status()).toBe(404);
    await expect(current).toHaveCount(0);
    const afterMismatch = await (await request.get(trace)).json();
    expect(afterMismatch.at(-1)).toEqual({
      from: date, to: date, after: date + '~a70f8897-30dd-4e73-9c61-2204345d566a', scope: 'self',
    });

    await family.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const guardian = await family.newPage();
    await login(guardian);
    expect((await guardian.goto(record))?.status()).toBe(404);
    expect(await (await request.get(trace)).json()).toEqual(afterMismatch);

    await request.post(trace, { data: { enabled: false } });
    expect((await page.goto(record))?.status()).toBe(404);
    await expect(current).toHaveCount(0);
  } finally {
    await request.post(trace, { data: { enabled: true } });
    await family.close();
  }
});
