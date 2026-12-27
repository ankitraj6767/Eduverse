import { expect as standardExpect, test, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 120_000 });
const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const invalidSchool = '/workspace/9fcae20e-72b9-49aa-8a9f-df6d53ff84c8';
const loans = school + '/my-library/loans';
const child = 'f4140406-c255-4030-832e-9e09760a5dbc';
const unlinked = '2ba72bdc-f2dc-4756-9d57-0c5853f7e849';
const trace = 'http://127.0.0.1:8024/health/member-library-loans';
const catalogMode = 'http://127.0.0.1:8024/health/member-library';
const familyLinks = 'http://127.0.0.1:8024/health/family-reports';
const childPage = (id: string) => loans + '?view=children&child=' + id;
const ownLoan = loans + '/78f319f7-0dc6-4608-adab-090000000001';
async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

test('one linked child must be explicitly chosen before private loan pages, and revoked access hides history', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  try {
    await request.post(familyLinks, { data: { linked: true } });
    await request.post(catalogMode, { data: { enabled: true } });
    await request.post(trace, { data: { reset: true, mode: 'normal' } });
    await page.goto(school + '/my-library');
    const entry = page.getByRole('link', { name: 'Library loan history' });
    await expect(entry).toBeVisible();
    await entry.focus();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await entry.press('Enter');
    await expect(page.getByRole('heading', { name: 'Library loan history' })).toBeVisible();
    await expect(page.getByText('Synthetic Learner', { exact: true })).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'View my loans' })).toHaveCount(0);
    await page.getByRole('link', { name: 'Choose a linked child' }).click();
    await expect(page.getByRole('heading', { name: 'Choose a linked child' })).toBeVisible();
    expect(await (await request.get(trace)).json()).toEqual([]);
    expect((await page.goto(childPage(unlinked)))?.status()).toBe(404);
    expect((await page.goto(loans + '?view=self'))?.status()).toBe(404);
    expect((await page.goto(ownLoan))?.status()).toBe(404);
    expect((await page.goto(invalidSchool + '/my-library/loans?view=children&child=' + child))?.status()).toBe(404);
    expect(await (await request.get(trace)).json()).toEqual([]);
    await page.goto(loans + '?view=children');
    await page.getByRole('link', { name: 'View loans for Synthetic Learner' }).click();
    const history = page.getByRole('region', { name: 'Loans for Synthetic Learner' });
    await expect(history.getByRole('listitem')).toHaveCount(24);
    await expect(history.getByRole('heading', { name: 'Guardian loan volume 01' })).toBeVisible();
    await expect(history.getByText('<em>Displayed literally</em>', { exact: true })).toBeVisible();
    await expect(history.locator('time[datetime="2026-11-01"]')).toHaveCount(1);
    await expect(history.getByText('No return recorded', { exact: true })).toHaveCount(23);
    await expect(history.getByRole('link', { name: /check due and return status/i })).toHaveCount(24);
    expect(await page.content()).not.toContain('fixture-staff-loan-sensitive');
    expect(await page.getByRole('button', { name: /return|renew|reserve/i }).count()).toBe(0);
    await page.setViewportSize({ width: 320, height: 760 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
    await page.getByRole('navigation', { name: 'Library loan pages' }).getByRole('link', { name: 'Next page' }).click();
    await expect(history.getByRole('listitem')).toHaveCount(1);
    await expect(history.getByRole('heading', { name: 'Guardian loan volume 25' })).toBeVisible();
    expect(await (await request.get(trace)).json()).toEqual([
      { child, after: '', limit: 25 }, { child, after: '78f319f7-0dc6-4608-adab-090000000024', limit: 25 },
    ]);
    const pointId = '78f319f7-0dc6-4608-adab-090000000025';
    const cursor = '78f319f7-0dc6-4608-adab-090000000024';
    const point = loans + '/' + pointId + '?child=' + child + '&after=' + cursor;
    const check = history.getByRole('link', { name: 'Check due and return status for Guardian loan volume 25' });
    await expect(check).toHaveAttribute('href', point);
    await request.post(trace, { data: { mode: 'backend-revoked' } });
    expect((await page.goto(point))?.status()).toBe(404);
    await expect(page.getByText('No return recorded', { exact: true })).toHaveCount(0);
    expect((await (await request.get(trace)).json()).at(-1)).toEqual({ child, point: pointId });
    await request.post(trace, { data: { mode: 'normal' } });
    const exact = await page.goto(point);
    expect(exact?.status()).toBe(200);
    expect(exact?.headers()['cache-control']).toContain('no-store');
    const selectedLoan = page.getByRole('region', { name: 'Guardian loan volume 25' });
    await expect(selectedLoan.getByText('No return recorded', { exact: true })).toBeVisible();
    await expect(page.getByRole('link', { name: 'Back to this child’s loans' })).toHaveAttribute('href', childPage(child) + '&after=' + cursor);
    expect(await page.content()).not.toContain('fixture-staff-loan-sensitive');
    expect((await (await request.get(trace)).json()).at(-1)).toEqual({ child, point: pointId });
    const response = await page.goto(childPage(child));
    expect(response?.headers()['cache-control']).toContain('no-store');
    await request.post(trace, { data: { mode: 'backend-revoked' } });
    expect((await page.reload())?.status()).toBe(404);
    await expect(history).toHaveCount(0);
    await request.post(trace, { data: { mode: 'normal' } });
    await request.post(familyLinks, { data: { linked: false } });
    expect((await page.reload())?.status()).toBe(404);
  } finally {
    await request.post(familyLinks, { data: { linked: true } });
    await request.post(catalogMode, { data: { enabled: null } });
    await request.post(trace, { data: { mode: null } });
  }
});

test('only a verified student sees their own loans, not a child’s or ordinary staff’s history', async ({ page, browser, baseURL, request }) => {
  await page.goto(loans + '?view=self');
  await expect(page).toHaveURL(/\/workspace$/);
  await login(page);
  const student = await browser.newContext({ baseURL });
  try {
    await request.post(catalogMode, { data: { enabled: true } });
    await request.post(trace, { data: { reset: true, mode: 'normal' } });
    await page.goto(school + '/my-library');
    await expect(page.getByRole('link', { name: 'Library loan history' })).toHaveCount(0);
    expect((await page.goto(loans))?.status()).toBe(404);
    expect((await page.goto(loans + '?view=self'))?.status()).toBe(404);
    expect((await page.goto(ownLoan))?.status()).toBe(404);
    await student.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const view = await student.newPage();
    await login(view);
    await view.goto(loans);
    await expect(view.getByRole('link', { name: 'Choose a linked child' })).toHaveCount(0);
    expect(await (await request.get(trace)).json()).toEqual([]);
    await view.getByRole('link', { name: 'View my loans' }).click();
    await expect(view.getByRole('heading', { name: 'Own synthetic loan' })).toBeVisible();
    await expect(view.getByText('Guardian loan volume', { exact: false })).toHaveCount(0);
    expect((await view.goto(childPage(child)))?.status()).toBe(404);
    await request.post(catalogMode, { data: { enabled: false } });
    expect((await view.goto(loans + '?view=self'))?.status()).toBe(404);
  } finally {
    await request.post(catalogMode, { data: { enabled: null } });
    await request.post(trace, { data: { mode: null } });
    await student.close();
  }
});

test('learner opens exactly one own loan for a fresh due and return check, not a matching nearby row', async ({ page, context, request }) => {
  const id = '78f319f7-0dc6-4608-adab-090000000001';
  const unknown = '78f319f7-0dc6-4608-adab-090000000000';
  const ownStatus = loans + '/' + id;
  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  try {
    await request.post(catalogMode, { data: { enabled: true } });
    await request.post(trace, { data: { reset: true, mode: 'point-open' } });
    await page.goto(loans + '?view=self');
    const check = page.getByRole('link', { name: 'Check due and return status for Own synthetic loan' });
    await expect(check).toBeVisible();
    await check.focus();
    expect(await (await request.get(trace)).json()).toEqual([{ child: null, after: '', limit: 25 }]);
    await check.press('Enter');
    await expect(page).toHaveURL(ownStatus);
    const details = page.getByRole('region', { name: 'Own synthetic loan' });
    await expect(details.locator('time[datetime="2026-11-06"]')).toBeVisible();
    await expect(details.getByText('No return recorded', { exact: true })).toBeVisible();
    expect(await page.content()).not.toContain('fixture-staff-loan-sensitive');
    await expect(page.getByRole('button', { name: /return|renew|reserve/i })).toHaveCount(0);
    expect(await (await request.get(trace)).json()).toEqual([
      { child: null, after: '', limit: 25 }, { point: id },
    ]);
    await request.post(trace, { data: { mode: 'point-partial' } });
    await page.getByRole('link', { name: 'Check current status again' }).click();
    await expect(page.getByRole('alert')).toContainText('The current due or return status could not be verified.');
    await expect(details).toHaveCount(0);
    expect((await (await request.get(trace)).json()).slice(-1)).toEqual([{ point: id }]);
    await request.post(trace, { data: { mode: 'normal' } });
    await page.getByRole('link', { name: 'Check again', exact: true }).click();
    await expect(details.locator('time[datetime="2026-11-01"]')).toBeVisible();
    expect((await (await request.get(trace)).json()).slice(-2)).toEqual([{ point: id }, { point: id }]);
    const current = await page.goto(ownStatus);
    expect(current?.headers()['cache-control']).toContain('no-store');

    expect((await page.goto(loans + '/' + unknown))?.status()).toBe(404);
    await expect(details).toHaveCount(0);
    expect((await (await request.get(trace)).json()).slice(-1)).toEqual([{ point: unknown }]);

    await request.post(trace, { data: { reset: true, mode: 'backend-revoked' } });
    expect((await page.goto(ownStatus))?.status()).toBe(404);
    await expect(details).toHaveCount(0);
    expect(await (await request.get(trace)).json()).toEqual([{ point: id }]);
  } finally {
    await request.post(catalogMode, { data: { enabled: null } });
    await request.post(trace, { data: { mode: null } });
  }
});
