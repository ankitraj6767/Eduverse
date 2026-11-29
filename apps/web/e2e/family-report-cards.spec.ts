import { expect, test, type Page } from '@playwright/test';

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const foreign = '/workspace/18fb5383-c059-4782-b33f-052a73d8f850';
const base = orchard + '/my-report-cards';
const trace = 'http://127.0.0.1:8024/health/family-reports';
const child = 'f4140406-c255-4030-832e-9e09760a5dbc';
const otherChild = '636ab583-65cb-4dd6-82fa-afc117433481';
const reportId = '12f96c77-4e5e-4284-9c34-000000000001';
const mark = '8.25 / 10 points · Grade A';
const own = base + '?mode=student';
const family = base + '?mode=children&child=' + child;
const report = (root: string, version = 2) => root + '&report=' + reportId + '&version=' + version;
async function signIn(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

test('guardian deliberately chooses child and release, with ordered text, print layout and no eager data', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await signIn(page);
  const before = await (await request.get(trace)).json();
  await page.goto(orchard);
  await page.getByRole('link', { name: 'My report cards', exact: true }).click();
  await expect(page.getByRole('heading', { name: 'My report cards' })).toBeVisible();
  await expect(page.getByText('Synthetic Learner', { exact: true })).toHaveCount(0);
  await expect(page.getByText(mark, { exact: true })).toHaveCount(0);
  expect(await (await request.get(trace)).json()).toEqual(before);
  await page.getByRole('link', { name: 'Choose a linked child' }).click();
  await expect(page.getByText('Synthetic Learner', { exact: true })).toBeVisible();
  expect(await (await request.get(trace)).json()).toEqual(before);
  await page.getByRole('link', { name: 'View reports for Synthetic Learner' }).click();
  const reports = page.getByRole('region', { name: 'Released reports Linked child: Synthetic Learner', exact: true });
  await expect(reports.getByRole('heading', { name: 'Released reports', exact: true })).toBeVisible();
  await expect(reports.getByText('Synthetic Learner', { exact: true })).toBeVisible();
  await expect(page.getByText(mark)).toHaveCount(0);
  const lastPage = page.getByRole('navigation', { name: 'Report card pages' });
  await lastPage.getByRole('link', { name: 'Next page' }).click();
  await expect(page.getByRole('link', { name: 'Open report card for Report Term 21, Fixture Progress Summary, version 2' })).toBeVisible();
  await lastPage.getByRole('link', { name: 'First page' }).click();
  const selected = page.getByRole('link', { name: 'Open report card for Report Term 01, Fixture Progress Summary, version 2' });
  await expect(selected).toHaveAttribute('href', report(family));
  const raw = await page.goto(report(family));
  expect(raw?.headers()['cache-control']).toContain('no-store');
  const card = page.getByRole('article', { name: 'Released report card' });
  await expect(card.getByText(mark)).toBeVisible();
  await expect(card.getByText('<strong>Literal comment</strong>', { exact: false })).toBeVisible();
  await expect(card.locator('strong').filter({ hasText: 'Literal comment' })).toHaveCount(0);
  await expect(card.getByRole('heading', { level: 3 })).toHaveText(['Teacher note', 'Released examination results', 'Attendance tally']);
  await expect(page.locator('body')).not.toContainText('private-fixture-report@example.test');
  await page.setViewportSize({ width: 320, height: 780 });
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  await page.emulateMedia({ media: 'print' });
  await expect(page.getByRole('button', { name: 'Print report card' })).toBeHidden();
  await expect(card.getByText(mark)).toBeVisible();
  await page.emulateMedia({ media: 'screen' });
  expect((await page.goto(report(family, 1)))?.status()).toBe(404);
  expect((await page.goto(report(base + '?mode=children&child=' + otherChild)))?.status()).toBe(404);
  expect((await page.goto(own))?.status()).toBe(404);
  expect((await page.goto(foreign + '/my-report-cards'))?.status()).toBe(404);

  try {
    expect((await request.post(trace, { data: { mismatch: true } })).ok()).toBeTruthy();
    expect((await page.goto(report(family)))?.status()).toBe(404);
    await expect(page.getByText(mark)).toHaveCount(0);
    expect((await request.post(trace, { data: { mismatch: false, linked: false } })).ok()).toBeTruthy();
    expect((await page.goto(report(family)))?.status()).toBe(404);
  } finally {
    await request.post(trace, { data: { mismatch: false, linked: true, released: true } });
  }
});

test('verified student can see own release, while an unlinked staff account cannot browse reports', async ({ page, browser, baseURL, request }) => {
  await signIn(page);
  expect((await page.goto(base))?.status()).toBe(404);
  const student = await browser.newContext({ baseURL });
  try {
    await student.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const ownPage = await student.newPage();
    await signIn(ownPage);
    await ownPage.goto(base);
    await expect(ownPage.getByRole('link', { name: 'Choose a linked child' })).toHaveCount(0);
    await expect(ownPage.getByText('Fixture Student', { exact: true })).toHaveCount(0);
    await ownPage.getByRole('link', { name: 'View my report cards' }).click();
    await ownPage.getByRole('link', { name: 'Open report card for Report Term 01, Fixture Progress Summary, version 2' }).click();
    await expect(ownPage.getByRole('article').getByText('Fixture Student', { exact: true })).toBeVisible();
    expect((await ownPage.goto(report(family)))?.status()).toBe(404);
    expect((await request.post(trace, { data: { released: false } })).ok()).toBeTruthy();
    expect((await ownPage.goto(report(own)))?.status()).toBe(404);
    await expect(ownPage.getByRole('article')).toHaveCount(0);
  } finally {
    await request.post(trace, { data: { mismatch: false, linked: true, released: true } });
    await student.close();
  }
});
