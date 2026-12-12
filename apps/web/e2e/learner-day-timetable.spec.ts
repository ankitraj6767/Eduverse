import { expect, test, type Page, type APIRequestContext, type BrowserContext } from '@playwright/test';

const schoolId = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const foreign = '18fb5383-c059-4782-b33f-052a73d8f850';
const workspace = '/workspace/' + schoolId;
const base = workspace + '/student';
const screen = base + '/timetable';
const date = '2028-02-29';
const empty = '2028-03-04';
const control = 'http://127.0.0.1:8024/health/learner-day-timetable';

async function signIn(page: Page, context: BrowserContext, mode: 'student' | 'family' | 'staff') {
  if (mode !== 'staff')
    await context.addCookies([{ name: 'fixture-' + mode, value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

async function mode(request: APIRequestContext, value: string | null, keepTrace = false) {
  expect((await request.post(control, { data: { mode: value, keepTrace } })).ok()).toBe(true);
}

async function trace(request: APIRequestContext) {
  const reply = await request.get(control);
  expect(reply.ok()).toBe(true);
  return await reply.json();
}

const call = (endpoint: string, on: string | null, status: number) => ({ endpoint, on, schoolId, method: 'GET', status });
const proof = (status = 200) => call('my-student', null, status);
const lookup = (on: string, status = 200) => call('my-timetable/day', on, status);
const neutral = 'Recorded regular periods could not be verified for this date. No periods are shown.';

test('ordinary learner dates stay blank until selected, then exact private periods and empty days are distinct', async ({ page, context, request }) => {
  await signIn(page, context, 'student');
  await mode(request, 'whole');
  try {
    await page.goto(base);
    await page.getByRole('link', { name: 'Check regular periods for a date' }).click();
    await expect(page.getByRole('heading', { name: 'My regular periods by date' })).toBeVisible();
    await expect(page.getByLabel('School-local date', { exact: true })).toHaveValue('');
    await expect(page.getByText('Fixture algebra', { exact: false })).toHaveCount(0);
    expect(await trace(request)).toEqual([proof(), proof()]);
    await mode(request, 'whole');
    await page.getByLabel('School-local date', { exact: true }).fill(date);
    const doc = page.waitForResponse((res) => res.url().endsWith(screen + '?on=' + date) && res.request().isNavigationRequest());
    await page.getByRole('button', { name: 'Check recorded periods' }).click();
    const headers = (await doc).headers();
    expect(headers['cache-control']).toContain('no-store');
    expect(headers['x-robots-tag']).toContain('noindex');
    await expect(page.getByText('Fixture algebra (MATH_2)', { exact: true })).toBeVisible();
    await expect(page.getByText('09:05 to 10:00', { exact: true })).toBeVisible();
    await expect(page.getByText('It does not confirm publication', { exact: false })).toBeVisible();
    expect(await trace(request)).toEqual([proof(), lookup(date), proof()]);
    await mode(request, 'whole');
    await page.getByLabel('School-local date', { exact: true }).fill(empty);
    await page.getByRole('button', { name: 'Check recorded periods' }).click();
    await expect(page.getByText('No regular periods are recorded for this date.')).toBeVisible();
    await expect(page.getByText('Fixture algebra', { exact: false })).toHaveCount(0);
    expect(await trace(request)).toEqual([proof(), lookup(empty), proof()]);
  } finally { await mode(request, null); }
});

test('learner checks the separate published calendar for the same verified date on an explicit click', async ({ page, context, request }) => {
  await signIn(page, context, 'student');
  await mode(request, 'whole');
  const calendar = workspace + '/my-calendar?from=' + date + '&to=' + date;
  const calendarCalls = async () => (await (await request.get('http://127.0.0.1:8024/health/my-calendar')).json()) as
    Array<{ tenant: string; from: string; to: string; after: string }>;
  const before = await calendarCalls();
  const link = page.getByRole('link', { name: 'Check published school calendar for this date', exact: true });
  try {
    await page.goto(screen + '?on=' + date);
    await expect(page.getByText('Fixture algebra (MATH_2)', { exact: true })).toBeVisible();
    await expect(page.getByText('It does not confirm publication', { exact: false })).toBeVisible();
    await expect(link).toHaveAttribute('href', calendar);
    expect(await calendarCalls()).toEqual(before);
    expect(await trace(request)).toEqual([proof(), lookup(date), proof()]);

    await link.click();
    await expect(page.getByRole('heading', { name: 'Published calendar dates' })).toBeVisible();
    await expect(page.getByLabel('From date')).toHaveValue(date);
    await expect(page.getByLabel('To date')).toHaveValue(date);
    await expect(page.getByText('Fixture algebra (MATH_2)', { exact: true })).toHaveCount(0);
    expect(await calendarCalls()).toEqual([...before, { tenant: schoolId, from: date, to: date, after: '' }]);
    expect(await trace(request)).toEqual([proof(), lookup(date), proof()]);

    await mode(request, 'wrong-date');
    await page.goto(screen + '?on=' + date);
    await expect(page.getByRole('status')).toHaveText(neutral);
    await expect(link).toHaveCount(0);
    expect(await calendarCalls()).toEqual([...before, { tenant: schoolId, from: date, to: date, after: '' }]);
  } finally { await mode(request, null); }
});

test('ordinary learner opens an exact timetable date even when homework is unavailable', async ({ page, context, request }) => {
  await signIn(page, context, 'student');
  try {
    await mode(request, 'homework-outage');
    await page.goto(base);
    expect(await trace(request)).toEqual([proof(), call('my-student-homework', null, 503)]);
    await expect(page.getByRole('link', { name: 'Check regular periods for a date' })).toHaveCount(0);

    await mode(request, 'homework-outage');
    await page.goto(workspace);
    const entry = page.getByRole('navigation', { name: 'Workspace tools' })
      .getByRole('link', { name: 'My regular periods by date', exact: true });
    await expect(entry).toHaveAttribute('href', screen);
    expect(await trace(request)).toEqual([proof()]);
    await entry.click();
    await expect(page.getByRole('heading', { name: 'My regular periods by date' })).toBeVisible();
    const selected = page.getByLabel('School-local date', { exact: true });
    await expect(selected).toHaveValue('');
    expect(await trace(request)).toEqual([proof(), proof()]);

    await selected.fill(date);
    const response = page.waitForResponse((reply) => reply.url().endsWith(screen + '?on=' + date)
      && reply.request().isNavigationRequest());
    await page.getByRole('button', { name: 'Check recorded periods' }).click();
    expect((await response).headers()['cache-control']).toContain('no-store');
    await expect(page.getByText('Fixture algebra (MATH_2)', { exact: true })).toBeVisible();
    expect(await trace(request)).toEqual([proof(), proof(), proof(), lookup(date), proof()]);
  } finally { await mode(request, null); }
});

test('incomplete or wrong-scope periods never render and exact retry occurs only on a click', async ({ page, context, request }) => {
  await signIn(page, context, 'student');
  try {
    for (const fault of ['partial', 'ranged', 'wrong-date', 'no-private-cache', '404']) {
      const status = fault === 'partial' ? 206 : fault === '404' ? 404 : 200;
      await mode(request, fault);
      await page.goto(screen + '?on=' + date);
      await expect(page.getByRole('status')).toHaveText(neutral);
      await expect(page.getByText('Fixture algebra', { exact: false })).toHaveCount(0);
      await expect(page.getByText('No regular periods are recorded for this date.')).toHaveCount(0);
      expect(await trace(request)).toEqual([proof(), lookup(date, status)]);
      const retry = page.getByRole('link', { name: 'Check this date again' });
      if (fault === '404') { await expect(retry).toHaveCount(0); continue; }
      await expect(retry).toHaveAttribute('href', screen + '?on=' + date);
      await mode(request, 'whole', true);
      expect(await trace(request)).toEqual([proof(), lookup(date, status)]);
      await retry.click();
      await expect(page.getByText('Fixture algebra (MATH_2)')).toBeVisible();
      expect(await trace(request)).toEqual([proof(), lookup(date, status), proof(), lookup(date), proof()]);
    }
  } finally { await mode(request, null); }
});

test('own-account revocation after the day reply prevents any period disclosure', async ({ page, context, request }) => {
  await signIn(page, context, 'student');
  await mode(request, 'revoked');
  try {
    const opened = await page.goto(screen + '?on=' + date);
    expect(opened?.status()).toBe(404);
    const html = await opened!.text();
    expect(html).not.toContain('Fixture algebra');
    await expect(page.getByText('No regular periods are recorded for this date.')).toHaveCount(0);
    expect(await trace(request)).toEqual([proof(), lookup(date), proof(404)]);
  } finally { await mode(request, null); }
});

test('invalid date, duplicate parameters, another school and staff or guardian accounts do not call the day endpoint', async ({ page, context, request, browser }) => {
  await signIn(page, context, 'student');
  await mode(request, 'whole');
  try {
    for (const query of ['?on=2027-02-29', '?on=' + date + '&on=' + date, '?on=' + date + '&child=' + schoolId]) {
      expect((await page.goto(screen + query))?.status()).toBe(404);
    }
    expect((await page.goto('/workspace/' + foreign + '/student/timetable?on=' + date))?.status()).toBe(404);
    expect(await trace(request)).toEqual([]);
    for (const role of ['family', 'staff'] as const) {
      const other = await browser.newContext({ baseURL: new URL(page.url()).origin });
      try {
        const outsider = await other.newPage();
        await signIn(outsider, other, role);
        await outsider.goto(workspace);
        await expect(outsider.getByRole('navigation', { name: 'Workspace tools' })
          .getByRole('link', { name: 'My regular periods by date', exact: true })).toHaveCount(0);
        expect((await outsider.goto(screen + '?on=' + date))?.status()).toBe(404);
        await expect(outsider.getByText('Fixture algebra', { exact: false })).toHaveCount(0);
      } finally { await other.close(); }
    }
    expect(await trace(request)).toEqual([proof(404), proof(404), proof(404), proof(404)]);
  } finally { await mode(request, null); }
});


test('a verified homework due date opens the same private recorded timetable in one click', async ({page, context, request}) => {
  await signIn(page, context, 'student');
  await mode(request, 'homework-due');
  try {
    await page.goto(base);
    const assignment = page.getByRole('listitem').filter({has: page.getByRole('heading', {
      name: 'Fixture homework due on leap day', exact: true,
    })});
    await expect(assignment.getByText(date, {exact: true})).toBeVisible();
    const link = assignment.getByRole('link', {name: 'Check regular periods on ' + date, exact: true});
    await expect(link).toHaveAttribute('href', screen + '?on=' + date);
    expect(await trace(request)).toEqual([proof(), call('my-student-homework', null, 200)]);
    const navigation = page.waitForResponse(reply => reply.request().isNavigationRequest() &&
      reply.url().endsWith(screen + '?on=' + date));
    await link.click();
    const opened = await navigation;
    expect(opened.headers()['cache-control']).toContain('no-store');
    await expect(page.getByLabel('School-local date', {exact: true})).toHaveValue(date);
    await expect(page.getByText('Fixture algebra (MATH_2)', {exact: true})).toBeVisible();
    expect(await trace(request)).toEqual([proof(), call('my-student-homework', null, 200), proof(), lookup(date), proof()]);
  } finally { await mode(request, null); }
});
