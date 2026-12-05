import { expect as standardExpect, test, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 120_000 });
const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const foreign = '/workspace/9fcae20e-72b9-49aa-8a9f-df6d53ff84c8';
const base = school + '/my-transport';
const child = 'f4140406-c255-4030-832e-9e09760a5dbc';
const orderedChild = (n: number) => '1a191618-8139-4874-ab3f-' + String(n).padStart(12, '0');
const trace = 'http://127.0.0.1:8024/health/member-transport';
async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

test('guardian explicitly chooses an exactly linked child through opaque pages, without raw student or stop IDs', async ({ page, context, request, browser, baseURL }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await request.post(trace, { data: { mode: 'normal', reset: true } });
  const another = await browser.newContext({ baseURL });
  try {
    await page.goto(school);
    await page.getByRole('link', { name: 'My transport stop' }).press('Enter');
    await expect(page.getByRole('heading', { name: 'My transport stop' })).toBeVisible();
    await expect(page.getByText('Synthetic Learner', { exact: true })).toHaveCount(0);
    await page.getByRole('link', { name: 'Choose a linked child' }).click();
    const list = page.getByRole('region', { name: 'Choose a linked child' });
    await expect(list.getByRole('listitem')).toHaveCount(24);
    expect(await page.content()).not.toContain(orderedChild(24));
    await page.getByRole('navigation', { name: 'Linked child pages' }).getByRole('link', { name: 'Next page' }).click();
    await expect(list.getByRole('listitem')).toHaveCount(1);
    const choose = list.getByRole('link', { name: 'View stop for Synthetic Learner' });
    const link = await choose.getAttribute('href');
    expect(link).toMatch(/view=children&selection=ey/);
    expect(link).not.toContain(child);
    expect(await page.content()).not.toContain(child);
    expect(await (await request.get(trace)).json()).toEqual([]);

    await another.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const otherSession = await another.newPage();
    await login(otherSession);
    expect((await otherSession.goto(link!))?.status()).toBe(404);
    expect((await page.goto(base + '?view=children&child=' + child))?.status()).toBe(404);
    expect((await page.goto(foreign + '/my-transport?view=self'))?.status()).toBe(404);
    expect(await (await request.get(trace)).json()).toEqual([]);

    const response = await page.goto(link!);
    expect(response?.headers()['cache-control']).toContain('no-store');
    const assignment = page.getByRole('region', { name: 'Assigned stop for Synthetic Learner' });
    await expect(assignment.getByText('Guardian fixture route')).toBeVisible();
    await expect(assignment.getByText('<b>Exact stop</b>', { exact: true })).toBeVisible();
    await expect(assignment.locator('time[datetime="06:45"]')).toHaveText('06:45');
    await expect(assignment.locator('time[datetime="14:22"]')).toHaveText('14:22');
    await expect(assignment.getByText('School local time: Asia/Kolkata.', { exact: false })).toBeVisible();
    expect(await page.content()).not.toContain('must-not-leak-fixture-route');
    expect(await page.content()).not.toContain(child);
    expect(await (await request.get(trace)).json()).toEqual([child]);
    await page.setViewportSize({ width: 320, height: 760 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
    await request.post(trace, { data: { mode: 'assignment-revoked' } });
    await page.reload();
    await expect(page.getByText('No current transport stop is available', { exact: false })).toBeVisible();
    await expect(assignment).toHaveCount(0);
    await request.post(trace, { data: { mode: 'link-revoked' } });
    expect((await page.reload())?.status()).toBe(404);
  } finally {
    await request.post(trace, { data: { mode: null } });
    await another.close();
  }
});

test('guardian returns to the same linked roster page from both transport views', async ({ page, context, request }) => {
  const tripTrace = 'http://127.0.0.1:8024/health/member-transport-trips';
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  expect((await request.post(trace, { data: { mode: 'normal', reset: true } })).ok()).toBeTruthy();
  expect((await request.post(tripTrace, { data: { mode: 'normal', reset: true } })).ok()).toBeTruthy();
  const roster = page.getByRole('region', { name: 'Choose a linked child', exact: true });
  const first = page.getByRole('navigation', { name: 'Linked child pages' }).getByRole('link', { name: 'First page' });
  const chooseAnother = page.getByRole('link', { name: 'Choose another linked child', exact: true });
  try {
    await page.goto(school);
    await page.getByRole('link', { name: 'My transport stop' }).click();
    await page.getByRole('link', { name: 'Choose a linked child' }).click();
    await expect(roster.getByRole('listitem')).toHaveCount(24);
    await page.getByRole('navigation', { name: 'Linked child pages' }).getByRole('link', { name: 'Next page' }).click();
    await expect(roster.getByRole('listitem')).toHaveCount(1);
    const choose = roster.getByRole('link', { name: 'View stop for Synthetic Learner' });
    const selected = await choose.getAttribute('href');
    expect(selected).toBeTruthy();
    await choose.click();
    await expect(page.getByRole('heading', { name: 'Assigned stop for Synthetic Learner' })).toBeVisible();
    await chooseAnother.click();
    await expect(roster).toBeVisible();
    await expect.soft(roster.getByRole('listitem'), 'current-stop return retains page 2').toHaveCount(1, { timeout: 2_000 });
    await expect.soft(roster.getByRole('link', { name: 'View stop for Synthetic Learner' })).toBeVisible({ timeout: 2_000 });
    await expect.soft(first).toBeVisible({ timeout: 2_000 });
    expect(await (await request.get(trace)).json()).toEqual([child]);

    await page.goto(selected!);
    await page.getByRole('link', { name: 'Recorded transport trips' }).click();
    const date = '2026-11-25';
    await expect(page.getByLabel('School-local service date')).toHaveValue('');
    await page.getByLabel('School-local service date').fill(date);
    await page.getByRole('button', { name: 'Show recorded trips' }).click();
    await expect(page.getByRole('heading', { name: 'Recorded trips for ' + date })).toBeVisible();
    await chooseAnother.click();
    await expect(roster).toBeVisible();
    await expect.soft(roster.getByRole('listitem'), 'trip-history return retains page 2').toHaveCount(1, { timeout: 2_000 });
    await expect.soft(roster.getByRole('link', { name: 'View trips for Synthetic Learner' })).toBeVisible({ timeout: 2_000 });
    await expect.soft(first).toBeVisible({ timeout: 2_000 });
    expect(page.url()).not.toContain(child);
    expect(page.url()).not.toContain(orderedChild(24));
    expect(new URL(page.url()).searchParams.has('day')).toBe(false);
    expect(await (await request.get(tripTrace)).json()).toEqual([{ child, day: date }]);
    if (await first.isVisible()) {
      await first.click();
      await expect(roster.getByRole('listitem')).toHaveCount(24);
    }
  } finally {
    await request.post(trace, { data: { mode: null } });
    await request.post(tripTrace, { data: { mode: null } });
  }
});

test('default-off discovery and separate student self access do not imply live tracking or an assignment', async ({ page, context, request }) => {
  await page.goto(base + '?view=self');
  await expect(page).toHaveURL(/\/workspace$/);
  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await request.post(trace, { data: { mode: 'disabled', reset: true } });
  try {
    await page.goto(school);
    await expect(page.getByRole('link', { name: 'My transport stop' })).toHaveCount(0);
    expect((await page.goto(base + '?view=self'))?.status()).toBe(404);
    await request.post(trace, { data: { mode: 'normal' } });
    await page.goto(base);
    await expect(page.getByRole('link', { name: 'Choose a linked child' })).toHaveCount(0);
    expect(await (await request.get(trace)).json()).toEqual([]);
    await page.getByRole('link', { name: 'View my stop' }).click();
    await expect(page.getByText('Own fixture stop')).toBeVisible();
    await expect(page.getByText('Not listed')).toBeVisible();
    await expect(page.getByText('This page does not show vehicle location or delays.', { exact: false })).toBeVisible();
    expect(await page.getByRole('link', { name: /map|track|itinerary/i }).count()).toBe(0);
    expect(await (await request.get(trace)).json()).toEqual([null]);
    await request.post(trace, { data: { mode: 'unassigned' } });
    await page.reload();
    await expect(page.getByText('No current transport stop is available', { exact: false })).toBeVisible();
    await expect(page.getByText('Own fixture stop')).toHaveCount(0);
  } finally { await request.post(trace, { data: { mode: null } }); }
});
