import { expect as standardExpect, test, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 120_000 });
const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const foreign = '/workspace/9fcae20e-72b9-49aa-8a9f-df6d53ff84c8';
const base = school + '/my-transport/trips';
const trace = 'http://127.0.0.1:8024/health/member-transport-trips';
const child = 'f4140406-c255-4030-832e-9e09760a5dbc';
const date = '2026-11-25';
async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

test('student explicitly chooses an authoritative school-local date, with historical, empty and unavailable states distinct', async ({ page, context, request }) => {
  // Only fixture milestones and elapsed monotonic time; never print requests or context.
  const startedAt = performance.now();
  type Stage = 'begin' | 'anonymous-redirect' | 'signed-in' | 'fixture-reset' | 'stop-visible'
    | 'date-picker-ready' | 'outside-window-rejected' | 'historical-result' | 'narrow-layout' | 'empty-result'
    | 'unavailable-mode' | 'wrong-day-mode' | 'window-unavailable' | 'cleanup-enter' | 'cleanup-complete';
  const milestone = (stage: Stage) => console.log('[member-transport/student] ' + stage + ' elapsedMs=' + Math.round(performance.now() - startedAt));
  milestone('begin');
  await page.goto(base + '?view=self');
  await expect(page).toHaveURL(/\/workspace$/);
  milestone('anonymous-redirect');
  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  milestone('signed-in');
  await request.post(trace, { data: { mode: 'normal', reset: true } });
  milestone('fixture-reset');
  try {
    await page.goto(school + '/my-transport');
    await page.getByRole('link', { name: 'View my stop' }).click();
    await expect(page.getByText('Current fixture stop')).toBeVisible();
    milestone('stop-visible');
    // The already selected student remains in self scope when opening trip history.
    const history = page.getByRole('link', { name: 'Recorded transport trips' });
    await expect(history).toHaveAttribute('href', base + '?view=self');
    await history.click();
    await expect(page.getByRole('heading', { name: 'My recorded trips' })).toBeVisible();
    await expect(page.getByRole('link', { name: 'View my trips' })).toHaveCount(0);
    const picker = page.getByLabel('School-local service date');
    await expect(picker).toHaveValue('');
    await expect(picker).toHaveAttribute('min', '2026-10-27');
    await expect(picker).toHaveAttribute('max', '2026-11-27');
    await expect(page.getByText('Available dates: 2026-10-27 through 2026-11-27 (Asia/Kolkata).')).toBeVisible();
    milestone('date-picker-ready');
    expect(await (await request.get(trace)).json()).toEqual([]);
    await page.goto(base + '?view=self&day=2026-10-26');
    await expect(page.getByRole('main').getByRole('alert')).toContainText('previous 31 days');
    milestone('outside-window-rejected');
    expect(await (await request.get(trace)).json()).toEqual([]);
    await picker.fill(date);
    await page.getByRole('button', { name: 'Show recorded trips' }).click();
    await expect(page.getByRole('heading', { name: 'Recorded trips for ' + date })).toBeVisible();
    await expect(page.getByText('<b>Old recorded stop</b>', { exact: true })).toBeVisible();
    await expect(page.getByText('Current fixture stop')).toHaveCount(0);
    await expect(page.locator('time[datetime="07:25"]')).toHaveText('07:25');
    await expect(page.getByText('Recorded as ended')).toBeVisible();
    await expect(page.getByText('Boarded', { exact: true })).toBeVisible();
    expect(await page.content()).not.toContain('fixture-private-trip-opaque');
    expect(await page.getByRole('link', { name: /track|map/i }).count()).toBe(0);
    expect(await (await request.get(trace)).json()).toEqual([{ child: null, day: date }]);
    milestone('historical-result');
    await page.setViewportSize({ width: 320, height: 760 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
    milestone('narrow-layout');

    const neighbors = page.getByRole('navigation', { name: 'Adjacent recorded trip dates' });
    await expect(neighbors.getByRole('link', { name: 'Previous school date: 2026-11-24' }))
      .toHaveAttribute('href', base + '?view=self&day=2026-11-24');
    await neighbors.getByRole('link', { name: 'Next school date: 2026-11-26' }).click();
    await expect(page.getByText('No recorded trips were found for this date.')).toBeVisible();
    expect(await (await request.get(trace)).json()).toEqual([{ child: null, day: date }, { child: null, day: '2026-11-26' }]);
    milestone('empty-result');
    for (const mode of ['unavailable', 'wrong-day']) {
      await request.post(trace, { data: { mode } });
      await page.goto(base + '?view=self&day=' + date);
      await expect(page.getByText('Trip history is unavailable right now.', { exact: false })).toBeVisible();
      await expect(page.getByText('No recorded trips were found for this date.')).toHaveCount(0);
      milestone(mode === 'unavailable' ? 'unavailable-mode' : 'wrong-day-mode');
    }
    await request.post(trace, { data: { mode: 'window-unavailable', reset: true } });
    await page.goto(base + '?view=self&day=' + date);
    await expect(page.getByText('The school’s date window is unavailable right now.', { exact: false })).toBeVisible();
    await expect(picker).toBeDisabled();
    milestone('window-unavailable');
    expect(await (await request.get(trace)).json()).toEqual([]);
  } finally {
    milestone('cleanup-enter');
    await request.post(trace, { data: { mode: null } });
    milestone('cleanup-complete');
  }
});

test('an unverifiable final own-trip scope hides rows until one explicit retry of the same school-local date', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  expect((await request.post(trace, { data: { mode: 'own-proof-unavailable-once', reset: true } })).ok()).toBeTruthy();
  try {
    // Request the already selected school-local day, not a browser-derived date.
    const exact = base + '?view=self&day=' + date;
    await page.goto(exact);
    await expect(page.getByRole('status')).toContainText('Trip history is unavailable right now.');
    await expect(page.getByText('<b>Old recorded stop</b>', { exact: true })).toHaveCount(0);
    await expect(page.getByText('No recorded trips were found for this date.')).toHaveCount(0);
    const picker = page.getByLabel('School-local service date');
    await expect(picker).toHaveValue(date);
    expect(await (await request.get(trace)).json()).toEqual([{ child: null, day: date }]);

    // Submit the unchanged choice once; no automatic request, alternate school or child.
    await page.getByRole('button', { name: 'Show recorded trips', exact: true }).click();
    await expect(page).toHaveURL(exact);
    await expect(page.getByText('<b>Old recorded stop</b>', { exact: true })).toBeVisible();
    await expect(page.getByRole('status').filter({ hasText: 'Trip history is unavailable right now.' })).toHaveCount(0);
    expect(await (await request.get(trace)).json()).toEqual([{ child: null, day: date }, { child: null, day: date }]);
  } finally {
    await request.post(trace, { data: { mode: null } });
  }
});

test('guardian must explicitly choose an exactly linked child and a date; replay and revocation fail closed', async ({ page, context, request, browser, baseURL }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await request.post(trace, { data: { mode: 'normal', reset: true } });
  const siblingSession = await browser.newContext({ baseURL });
  try {
    await page.goto(base);
    await expect(page.getByText('Synthetic Learner', { exact: true })).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'View my trips' })).toHaveCount(0);
    await page.getByRole('link', { name: 'Choose a linked child' }).click();
    const choose = page.getByRole('link', { name: 'View trips for Synthetic Learner' });
    const href = await choose.getAttribute('href');
    expect(href).not.toContain(child);
    expect(await page.content()).not.toContain(child);
    await choose.click();
    await expect(page.getByLabel('School-local service date')).toHaveValue('');
    expect(await (await request.get(trace)).json()).toEqual([]);
    expect((await page.goto(base + '?view=children&child=' + child + '&day=' + date))?.status()).toBe(404);
    expect((await page.goto(base + '?view=children&day=' + date))?.status()).toBe(404);
    expect((await page.goto(foreign + '/my-transport/trips?view=self&day=' + date))?.status()).toBe(404);
    await siblingSession.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const other = await siblingSession.newPage();
    await login(other);
    expect((await other.goto(href! + '&day=' + date))?.status()).toBe(404);
    expect(await (await request.get(trace)).json()).toEqual([]);

    const result = await page.goto(href! + '&day=' + date);
    expect(result?.headers()['cache-control']).toContain('no-store');
    await expect(page.getByRole('heading', { name: 'Trips for Synthetic Learner' })).toBeVisible();
    await expect(page.getByText('Child recorded stop')).toBeVisible();
    await expect(page.getByText('No mark recorded')).toBeVisible();
    expect(await page.content()).not.toContain(child);
    expect(await (await request.get(trace)).json()).toEqual([{ child, day: date }]);
    const adjacent = page.getByRole('link', { name: 'Next school date: 2026-11-26' });
    await expect(adjacent).toHaveAttribute('href', href! + '&day=2026-11-26');
    const adjacentHref = await adjacent.getAttribute('href');
    expect(adjacentHref).not.toContain(child);
    await request.post(trace, { data: { mode: 'revoked' } });
    expect((await page.reload({ waitUntil: 'domcontentloaded' }))?.status()).toBe(404);
    await expect(page.getByText('Child recorded stop')).toHaveCount(0);
    expect((await page.goto(adjacentHref!))?.status()).toBe(404);
    expect(await (await request.get(trace)).json()).toEqual([{ child, day: date }]);
    await request.post(trace, { data: { mode: 'off' } });
    expect((await page.goto(base))?.status()).toBe(404);
  } finally {
    await request.post(trace, { data: { mode: null } });
    await siblingSession.close();
  }
});
