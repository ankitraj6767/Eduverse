import { expect as standardExpect, test, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 120_000 });
const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const base = school + '/my-staff-leave';
const trace = 'http://127.0.0.1:8024/health/my-staff-leave';
const firstLeave = '273ac756-11c5-4e45-b553-000000000001';
const lastCategory = '81a1db98-7a83-41d4-937f-000000000025';
async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

test('date-only leave is explicitly reviewed and observes the exact recorded operation across a school-day change', async ({ page, request }) => {
  await login(page);
  await request.post(trace, { data: { mode: 'ambiguous-request', reset: true } });
  try {
    await page.goto(school);
    const entry = page.getByRole('link', { name: 'My staff leave', exact: true });
    await entry.focus();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await entry.press('Enter');
    await expect(page.getByRole('heading', { name: 'My staff leave' })).toBeVisible();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await page.getByRole('link', { name: 'Request leave' }).click();
    await expect(page.getByRole('region', { name: 'Choose a leave category' }).getByRole('listitem')).toHaveCount(24);
    await page.getByRole('navigation', { name: 'Leave category pages' }).getByRole('link', { name: 'Next page' }).click();
    const category = page.getByRole('link', { name: 'Synthetic leave category 25' });
    expect(await category.getAttribute('href')).not.toContain(lastCategory);
    await category.click();
    const draft = page.getByRole('region', { name: 'Draft a leave request' });
    await expect(draft.getByRole('button', { name: 'Review request' })).toBeEnabled();
    const start = draft.getByLabel('Start date');
    const end = draft.getByLabel('End date');
    await expect(start).toHaveAttribute('min', '2026-12-31');
    await expect(start).toHaveValue('');
    await start.fill('2027-01-01');
    await expect(end).toHaveAttribute('max', '2027-01-30');
    await end.fill('2027-01-31');
    await draft.getByRole('button', { name: 'Review request' }).click();
    await expect(page.getByRole('region', { name: 'Review your leave request' })).toHaveCount(0);
    await end.fill('2027-01-30');
    await draft.getByRole('button', { name: 'Review request' }).click();
    const review = page.getByRole('region', { name: 'Review your leave request' });
    await expect(review.getByRole('heading')).toBeFocused();
    await expect(review.getByText('30', { exact: true })).toBeVisible();
    await expect(review.getByRole('button', { name: 'Confirm and request leave' })).toBeDisabled();
    expect((await (await request.get(trace)).json()).filter((row: { action: string }) => row.action === 'request')).toHaveLength(0);
    await review.getByRole('checkbox').check();
    await review.getByRole('button', { name: 'Confirm and request leave' }).click();
    await expect(review.getByRole('alert')).toContainText('We could not verify the result.');
    await expect(review.getByRole('button', { name: 'Retry same review' })).toHaveCount(0);
    await expect(review.getByRole('button', { name: 'Confirm and request leave' })).toHaveCount(0);
    await review.getByRole('button', { name: 'Check exact recorded request only' }).click();
    await expect(review.getByRole('status')).toContainText('An exact recorded request was observed');
    const calls = await (await request.get(trace)).json() as Array<{action:string;input:unknown}>;
    const writes = calls.filter(row=>row.action==='request');
    const observations=calls.filter(row=>row.action==='observation');
    expect(writes).toHaveLength(1);
    expect(observations).toHaveLength(1);
    expect(observations[0].input).toEqual(writes[0].input);
    expect(calls.filter(row=>row.action==='list')).toHaveLength(0);
    expect(writes[0].input).toEqual({ categoryId: lastCategory, startsOn: '2027-01-01', endsOn: '2027-01-30',
      operationId: expect.stringMatching(/^[0-9a-f-]{36}$/) });
    const detail = await review.getByRole('link', { name: 'View exact observed request' }).getAttribute('href');
    expect(detail).not.toContain(lastCategory);
    expect(detail).not.toContain('2027-01-01');
    const response = await page.goto(detail!);
    expect(response?.headers()['cache-control']).toContain('no-store');
    const exact = page.getByRole('region', { name: 'Leave request details' });
    await expect(exact.getByText('Pending review', { exact: true })).toBeVisible();
    expect(await page.content()).not.toContain('fixture-leave-private-identity');
    await page.setViewportSize({ width: 320, height: 760 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  } finally { await request.post(trace, { data: { mode: null } }); }
});

test('an ungranted member cannot open leave; only the exact own pending revision may be withdrawn', async ({ page, request, browser, baseURL }) => {
  await login(page);
  const other = await browser.newContext({ baseURL });
  try {
    await request.post(trace, { data: { mode: 'off', reset: true } });
    await page.goto(school);
    await expect(page.getByRole('link', { name: 'My staff leave', exact: true })).toHaveCount(0);
    expect((await page.goto(base))?.status()).toBe(404);
    await request.post(trace, { data: { mode: 'stale-withdraw' } });
    await page.goto(base);
    await page.getByRole('link', { name: 'View my requests' }).click();
    const first = await page.getByRole('link', { name: 'Synthetic leave category 1: 2027-02-01' }).getAttribute('href');
    expect(first).not.toContain(firstLeave);
    expect((await page.goto(base + '?leave=' + firstLeave))?.status()).toBe(404);
    await other.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const stranger = await other.newPage();
    await login(stranger);
    expect((await stranger.goto(first!))?.status()).toBe(404);
    await page.goto(first!);
    await page.getByRole('link', { name: 'Review withdrawal' }).click();
    const review = page.getByRole('region', { name: 'Review withdrawal' });
    await expect(review.getByRole('button', { name: 'Confirm withdrawal' })).toBeDisabled();
    await review.getByRole('checkbox').check();
    await review.getByRole('button', { name: 'Confirm withdrawal' }).click();
    await expect(review.getByRole('alert')).toContainText('The leave request changed before withdrawal.');
    await review.getByRole('link', { name: 'Back to current request' }).click();
    const exact = page.getByRole('region', { name: 'Leave request details' });
    await expect(exact.getByText('Approved', { exact: true })).toBeVisible();
    await expect(exact.getByRole('link', { name: 'Review withdrawal' })).toHaveCount(0);
    await page.getByRole('link', { name: 'View my requests' }).click();
    await page.getByRole('link', { name: 'Synthetic leave category 2: 2027-02-04' }).click();
    await exact.getByRole('link', { name: 'Review withdrawal' }).click();
    await review.getByRole('checkbox').check();
    await review.getByRole('button', { name: 'Confirm withdrawal' }).click();
    await expect(review.getByRole('status')).toContainText('Leave request withdrawn.');
    await review.getByRole('link', { name: 'View leave request' }).click();
    await expect(exact.getByText('Withdrawn', { exact: true })).toBeVisible();
    await expect(exact.getByRole('link', { name: 'Review withdrawal' })).toHaveCount(0);
    const writes = (await (await request.get(trace)).json()).filter((row: { action: string }) => row.action === 'withdraw');
    expect(writes).toHaveLength(2);
    expect(writes.map(({ input }: { input: unknown }) => input)).toEqual([{ expectedRevision: 0 }, { expectedRevision: 3 }]);
  } finally { await request.post(trace, { data: { mode: null } }); await other.close(); }
});

test('an unverified withdrawal can only check the same recorded leave without sending again', async ({ page, request }) => {
  await login(page);
  const control = async (mode: string | null, reset = false) => {
    expect((await request.post(trace, { data: { mode, reset } })).ok()).toBe(true);
  };
  const calls = async () => await (await request.get(trace)).json() as Array<{ action: string; input?: unknown }>;
  const assertOneWithdrawal = async () => expect((await calls()).filter(row => row.action === 'withdraw' || row.action === 'request'))
    .toEqual([{ action: 'withdraw', input: { expectedRevision: 0 } }]);
  const unavailableReads = async () => (await calls()).filter(row => row.action === 'withdrawal-detail-unavailable').length;
  await control('ambiguous-withdraw', true);
  try {
    await page.goto(base);
    await page.getByRole('link', { name: 'View my requests' }).click();
    await page.getByRole('link', { name: 'Synthetic leave category 1: 2027-02-01' }).click();
    await page.getByRole('link', { name: 'Review withdrawal' }).click();
    const review = page.getByRole('region', { name: 'Review withdrawal' });
    const originalDetail = await review.getByRole('link', { name: 'Back to current request' }).getAttribute('href');
    expect(originalDetail).not.toContain(firstLeave);
    await review.getByRole('checkbox').check();
    await review.getByRole('button', { name: 'Confirm withdrawal' }).click();
    await expect(review.getByRole('alert')).toContainText('We could not verify the withdrawal.');
    await expect(review.getByRole('button', { name: 'Retry same review' })).toHaveCount(0);
    await expect(review.getByRole('checkbox')).toHaveCount(0);
    await expect(review.getByRole('link', { name: 'View leave request' })).toHaveCount(0);
    await assertOneWithdrawal();
    expect(await unavailableReads()).toBe(1);

    const recovery = review.getByRole('link', { name: 'Check this exact request without resending' });
    await expect(recovery).toHaveAttribute('href', originalDetail!);
    await recovery.click();
    const waiting = page.getByRole('region', { name: 'Current leave status not verified' });
    await expect(waiting).toBeVisible();
    await expect(page.getByRole('region', { name: 'Leave request details' })).toHaveCount(0);
    await expect(page.getByText('Pending review', { exact: true })).toHaveCount(0);
    await expect(page.getByText('Withdrawn', { exact: true })).toHaveCount(0);
    await assertOneWithdrawal();
    // Framework data refresh can add an exact GET, but can never send another PUT.
    expect(await unavailableReads()).toBeGreaterThanOrEqual(2);

    await control('on');
    const repeat = waiting.getByRole('link', { name: 'Check this exact request again' });
    await expect(repeat).toHaveAttribute('href', originalDetail!);
    await repeat.click();
    const exact = page.getByRole('region', { name: 'Leave request details' });
    await expect(exact.getByText(firstLeave, { exact: true })).toBeVisible();
    await expect(exact.getByText('Withdrawn', { exact: true })).toBeVisible();
    await expect(exact.getByRole('link', { name: 'Review withdrawal' })).toHaveCount(0);
    await assertOneWithdrawal();
  } finally { await control(null); }
});
