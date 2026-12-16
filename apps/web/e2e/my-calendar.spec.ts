import { expect, test, type APIRequestContext, type Page } from '@playwright/test';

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

test('linked guardian shifts dates without reusing the old calendar page cursor', async ({ page, context }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await page.goto(base + dates);
  await page.getByRole('navigation', { name: 'Calendar pages', exact: true }).getByRole('link', { name: 'Next page', exact: true }).click();
  await expect(page).toHaveURL(/[?&]after=/);
  const siblingWindows = page.getByRole('navigation', { name: 'Adjacent calendar date ranges', exact: true });
  const next = siblingWindows.getByRole('link', { name: 'Next date range', exact: true });
  const adjacent = base + '?from=2025-10-01&to=2025-10-28';
  await expect(next).toHaveAttribute('href', adjacent);

  const response = page.waitForResponse(reply => reply.request().isNavigationRequest() && new URL(reply.url()).pathname + new URL(reply.url()).search === adjacent);
  await next.click();
  const result = await response;
  expect(result.status()).toBe(200);
  expect(result.headers()['cache-control']).toContain('no-store');
  await expect(page).toHaveURL(adjacent);
  await expect(page.getByRole('heading', { name: 'School safety day', exact: true })).toHaveCount(0);
  await expect(page.getByRole('heading', { name: 'Unlinked class event', exact: true })).toHaveCount(0);
  await expect(page.getByRole('heading', { name: 'Private draft title', exact: true })).toHaveCount(0);
  await expect(siblingWindows.getByRole('link', { name: 'Previous date range', exact: true })).toHaveAttribute('href', base + dates);
  await siblingWindows.getByRole('link', { name: 'Previous date range', exact: true }).click();
  await expect(page).toHaveURL(base + dates);
  await expect(page.getByRole('heading', { name: 'School safety day', exact: true })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Linked class closure', exact: true })).toBeVisible();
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

const closureStats = 'http://127.0.0.1:8024/health/my-calendar-closure';
type ClosureFixtureMode = 'on' | 'list-partial' | 'point-partial' | 'audience-missing' | null;
const ownClosureTitle = 'Recorded school-wide closure';
const ownClosureId = '23abc421-2590-4820-bb81-000000000001';

test.describe('exact own school-wide closure', () => {
  async function setMode(request: APIRequestContext, mode: ClosureFixtureMode) {
    const result = await request.post(closureStats, { data: { mode } });
    expect(result.ok()).toBe(true);
    expect((await result.json()).mode).toBe(mode);
  }

  test.afterEach(async ({ request }) => {
    await setMode(request, null);
  });

  test('a learner verifies only the exact school-wide closure and refuses partial or cross-scope proof', async ({ page, context, browser, request }) => {
    const trace = async () => {
      const result = await request.get(closureStats);
      expect(result.ok()).toBe(true);
      return await result.json() as { mode: ClosureFixtureMode; pointReads: number };
    };
    await setMode(request, 'on');
    await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    await login(page);
    await page.goto(orchard);
    await page.getByRole('link', { name: 'My school calendar' }).click();
    const datesForm = page.getByRole('form', { name: 'Choose school calendar dates' });
    await datesForm.getByLabel('From date').fill('2025-09-03');
    await datesForm.getByLabel('To date').fill('2025-09-30');
    await datesForm.getByRole('button', { name: 'Show calendar dates' }).click();

    const verify = page.getByRole('link', { name: 'Verify published closure', exact: true });
    const ownRow = page.getByRole('listitem').filter({ has: page.getByRole('heading', { name: ownClosureTitle, exact: true }) });
    const classRow = page.getByRole('listitem').filter({ has: page.getByRole('heading', { name: 'Linked class closure', exact: true }) });
    await expect(ownRow.getByRole('link', { name: 'Verify published closure', exact: true })).toBeVisible();
    await expect(classRow).toBeVisible();
    await expect(classRow.getByRole('link', { name: 'Verify published closure' })).toHaveCount(0);
    await expect(verify).toHaveCount(1);
    expect((await trace()).pointReads).toBe(0);
    const href = await verify.getAttribute('href');
    if (!href) throw new Error('Expected a private closure selection.');
    const selected = new URL(href, page.url());
    expect(selected.origin === new URL(page.url()).origin && selected.pathname === base + '/closure' &&
      selected.searchParams.size === 1 && !!selected.searchParams.get('selection') && !href.includes(ownClosureId)).toBe(true);

    await verify.click();
    const result = page.getByRole('region', { name: 'School-wide closure verified', exact: true });
    await expect(result.locator('time')).toHaveText(['2025-09-06', '2025-09-07']);
    await expect(result).toContainText('This check does not verify campus opening or anyone’s attendance.');
    await expect(result).not.toContainText(ownClosureTitle);
    await expect(result).not.toContainText('Fixture Student');
    await expect(result).not.toContainText(ownClosureId);
    await expect(page.getByText(/^School is open[.!]?$/i)).toHaveCount(0);
    expect((await trace()).pointReads).toBe(1);
    await page.getByRole('link', { name: 'Back to school calendar', exact: true }).click();
    await expect(ownRow).toBeVisible();
    expect(new URL(page.url()).pathname === base && new URL(page.url()).search === dates).toBe(true);
    expect((await trace()).pointReads).toBe(1);

    const guardian = await browser.newContext({ baseURL: new URL(page.url()).origin });
    try {
      await guardian.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
      const family = await guardian.newPage();
      await login(family);
      await family.goto(base + dates);
      await expect(family.getByRole('heading', { name: ownClosureTitle, exact: true })).toBeVisible();
      await expect(family.getByRole('link', { name: 'Verify published closure', exact: true })).toHaveCount(0);
      expect((await family.goto(selected.href))?.status()).toBe(404);
      await expect(family.getByRole('heading', { name: 'School-wide closure verified', exact: true })).toHaveCount(0);
    } finally { await guardian.close(); }
    const wrongSchool = new URL(selected);
    wrongSchool.pathname = instructor + '/my-calendar/closure';
    expect((await page.goto(wrongSchool.href))?.status()).toBe(404);
    expect((await trace()).pointReads).toBe(1);

    await setMode(request, 'point-partial');
    await page.goto(selected.href);
    const unverified = page.getByRole('region', { name: 'Closure record could not be verified', exact: true });
    await expect(unverified).toContainText('An unavailable record does not tell you whether the school is open.');
    await expect(unverified.locator('time')).toHaveCount(0);
    await expect(page.getByRole('heading', { name: 'School-wide closure verified', exact: true })).toHaveCount(0);
    const retry = await unverified.getByRole('link', { name: 'Retry this closure', exact: true }).getAttribute('href');
    expect(!!retry && new URL(retry, selected).href === selected.href).toBe(true);
    expect((await trace()).pointReads).toBe(2);

    await setMode(request, 'list-partial');
    await page.goto(base + dates);
    await expect(page.getByRole('status').filter({ hasText: 'could not be verified' })).toBeVisible();
    await expect(page.getByRole('heading', { name: ownClosureTitle, exact: true })).toHaveCount(0);
    await expect(verify).toHaveCount(0);
    expect((await trace()).pointReads).toBe(2);
  });

  test('an ordinary learner sees definite class and school closure effects but not an unverified audience claim', async ({ page, context, request }) => {
    await setMode(request, 'audience-missing');
    await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    await login(page);
    expect((await page.goto(base + dates))?.headers()['cache-control']).toContain('no-store');
    const card = (name: string) => page.getByRole('listitem').filter({ has: page.getByRole('heading', { name, exact: true }) });
    const unknown = card('Recorded closure with missing audience');
    await expect(unknown.getByText('Audience could not be verified', { exact: true })).toBeVisible();
    await expect(unknown.locator('time')).toHaveText(['2025-09-06', '2025-09-07']);
    await expect(unknown.getByText(/School-wide|Attendance marking is closed/)).toHaveCount(0);
    await expect(unknown.getByRole('link', { name: 'Verify published closure' })).toHaveCount(0);

    const school = card(ownClosureTitle);
    await expect(school.getByText('School-wide', { exact: true })).toBeVisible();
    await expect(school.getByText(/Attendance marking is closed/)).toBeVisible();
    await expect(school.getByRole('link', { name: 'Verify published closure' })).toBeVisible();
    const classCard = card('Linked class closure');
    await expect(classCard.getByText('Grade 1 · Section A')).toBeVisible();
    await expect(classCard.getByText(/Attendance marking is closed/)).toBeVisible();
    await expect(classCard.getByRole('link', { name: 'Verify published closure' })).toHaveCount(0);
    expect((await (await request.get(closureStats)).json()).pointReads).toBe(0);
  });
});

test('a guardian verifies a recorded closure for one explicitly chosen linked child', async ({ context, page, request }) => {
  const control = 'http://127.0.0.1:8024/health/my-calendar-linked-closure';
  const trace = async () => await (await request.get(control)).json();
  expect((await request.post(control, { data: { enabled: true } })).ok()).toBe(true);
  try {
    await context.route('**/*', (route) => {
      const url = new URL(route.request().url());
      return url.hostname === '127.0.0.1' && ['3024', '8024'].includes(url.port) ? route.continue() : route.abort();
    });
    await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    await login(page);
    await page.goto(base + dates);
    const row = page.getByRole('listitem').filter({ has: page.getByRole('heading', { name: 'Linked class closure', exact: true }) });
    await expect(row).toBeVisible();
    expect(await trace()).toEqual({ childReads: 0, pointReads: 0 });
    const action = row.getByRole('link', { name: 'Check closure for a linked child', exact: true });
    await expect(action).toBeVisible();
    await action.click();
    const picker = page.getByRole('region', { name: 'Choose a linked child' });
    await expect(picker).toBeVisible();
    await expect(picker.locator('time')).toHaveCount(0);
    expect(await trace()).toEqual({ childReads: 1, pointReads: 0 });
    await picker.getByRole('link', { name: /Synthetic calendar child A/ }).click();
    const confirmed = page.getByRole('region', { name: 'Closure recorded for the selected child' });
    await expect(confirmed.locator('time')).toHaveText(['2025-09-02', '2025-09-03']);
    await expect(confirmed).not.toContainText(/Synthetic calendar child|Linked class closure/);
    expect(await trace()).toEqual({ childReads: 3, pointReads: 1 });
    await confirmed.getByRole('link', { name: 'Choose a linked child again' }).click();
    await picker.getByRole('link', { name: /Synthetic calendar child B/ }).click();
    const unavailable = page.getByRole('region', { name: 'Closure could not be verified for a linked child' });
    await expect(unavailable).toBeVisible();
    await expect(unavailable.locator('time')).toHaveCount(0);
    await expect(unavailable).not.toContainText(/Synthetic calendar child|Linked class closure/);
    expect(await trace()).toEqual({ childReads: 5, pointReads: 2 });
    await unavailable.getByRole('link', { name: 'Back to this calendar page' }).click();
    await expect(row).toBeVisible();
    expect(new URL(page.url()).search).toBe(dates);
    expect(await trace()).toEqual({ childReads: 5, pointReads: 2 });
  } finally {
    expect((await request.post(control, { data: { enabled: false } })).ok()).toBe(true);
  }
});
