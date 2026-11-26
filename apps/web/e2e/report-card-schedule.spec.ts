import { expect, test } from '@playwright/test';

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const approver = '/workspace/83f862d2-5911-448f-8d11-c2d0f3cbaf83';
const year = 'dc8631a2-0982-43d0-aa14-5c945dbfb16b';
const term = '49a2ba43-f560-472a-a6e3-87d6c9e1cb29';
const student = '1deba9b5-0382-4d04-afbb-49377920e00f';
const review = orchard + '/report-cards/' + year + '/' + term + '/' + student + '/review';
const schedule = review + '/schedule';
const health = 'http://127.0.0.1:8024/health/report-card-schedules';

test('disabled scheduling offers no entry or detail, and approvers alone never check it', async ({ page, request }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await page.goto(review);
  await expect(page.getByRole('heading', { name: 'Review report card' })).toBeVisible();
  await expect(page.getByRole('link', { name: 'Manage release schedule' })).toHaveCount(0);
  const baseline = await (await request.get(health)).json();
  expect((await page.goto(schedule))?.status()).toBe(404);
  expect((await (await request.get(health)).json()).detailCalls).toEqual(baseline.detailCalls);
  const beforeApprover = await (await request.get(health)).json();
  expect((await page.goto(schedule.replace(orchard, approver)))?.status()).toBe(404);
  expect(await (await request.get(health)).json()).toEqual(beforeApprover);
});

test('publisher confirms offset-aware exact schedule, rejects a concurrent stale save and can cancel', async ({ page, context, request }) => {
  expect((await request.post(health, { data: { enabled: true } })).ok()).toBeTruthy();
  try {
    await page.goto('/workspace');
    await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
    await page.goto(review);
    await page.getByRole('link', { name: 'Manage release schedule' }).click();
    await expect(page.getByText('There is no release schedule for this report card.')).toBeVisible();
    const stale = await context.newPage();
    await stale.goto(schedule);

    const date = new Date(Date.now() + 48 * 60 * 60 * 1000).toISOString().slice(0, 10);
    const exact = date + 'T09:00+05:30';
    const form = page.getByRole('form', { name: 'Schedule release' });
    await form.getByLabel('Release time with UTC offset').fill(date + 'T09:00');
    await expect(form.getByRole('button', { name: 'Schedule release' })).toBeDisabled();
    await form.getByLabel('Release time with UTC offset').fill(exact);
    await expect(form.getByText(date + 'T03:30:00.000Z')).toBeVisible();
    await expect(form.getByRole('button', { name: 'Schedule release' })).toBeDisabled();
    await form.getByRole('checkbox').check();
    await form.getByRole('button', { name: 'Schedule release' }).click();
    await expect(page.getByRole('status')).toContainText('Release scheduled for the exact approved version.');
    await expect(page.getByRole('region', { name: 'Schedule status' }).getByText('Pending', { exact: true })).toBeVisible();
    const first = (await (await request.get(health)).json()).writeCalls;
    expect(first.at(-1)).toEqual({ intent: 'save', publishAt: exact, version: 2, expectedReviewRevision: 1, expectedScheduleRevision: 0 });

    const old = stale.getByRole('form', { name: 'Schedule release' });
    await old.getByLabel('Release time with UTC offset').fill(exact);
    await old.getByRole('checkbox').check();
    await old.getByRole('button', { name: 'Schedule release' }).click();
    await expect(stale.getByText('The draft, review, or schedule changed.', { exact: false })).toBeVisible();
    await expect(stale.getByRole('link', { name: 'Reload schedule' })).toBeVisible();
    expect((await (await request.get(health)).json()).writeCalls).toEqual(first);

    const cancel = page.getByRole('form', { name: 'Cancel pending release' });
    await expect(cancel.getByRole('button', { name: 'Cancel pending release' })).toBeDisabled();
    await cancel.getByRole('checkbox').check();
    await cancel.getByRole('button', { name: 'Cancel pending release' }).click();
    await expect(page.getByRole('status')).toContainText('Pending release cancelled.');
    await expect(page.getByRole('region', { name: 'Schedule status' }).getByText('Cancelled', { exact: true })).toBeVisible();
    expect((await (await request.get(health)).json()).writeCalls.at(-1)).toEqual({ intent: 'cancel', expectedScheduleRevision: 1 });

    await form.getByLabel('Release time with UTC offset').fill(exact);
    await form.getByRole('checkbox').check();
    await form.getByRole('button', { name: 'Schedule release' }).click();
    await expect(page.getByRole('region', { name: 'Schedule status' }).getByText('Pending', { exact: true })).toBeVisible();
    expect((await request.post(health, { data: { block: true } })).ok()).toBeTruthy();
    await page.reload();
    await expect(page.getByRole('region', { name: 'Schedule status' }).getByText('Blocked', { exact: true })).toBeVisible();
    await expect(page.getByText('The worker did not release this version.', { exact: false })).toBeVisible();
    await expect(page.getByRole('form', { name: 'Cancel pending release' })).toHaveCount(0);
  } finally {
    await request.post(health, { data: { enabled: false } });
  }
});
