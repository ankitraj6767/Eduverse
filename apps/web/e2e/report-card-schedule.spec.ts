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

test('publish-only staff keep the exact paged roster through schedule Back and the version-bound manual review', async ({ page, request }) => {
  const publisher = '/workspace/f275342e-e3ad-4d50-b0f1-ddde456f0471';
  const rosterFixture = 'http://127.0.0.1:8024/health/report-card-publisher-roster';
  const reviewWrites = 'http://127.0.0.1:8024/health/report-card-review';
  const expectedReview = publisher + '/report-cards/' + year + '/' + term + '/daf6859c-c5c8-4414-a29f-30c1fce67bd7/review';
  expect((await request.post(rosterFixture, { data: { enabled: true } })).ok()).toBeTruthy();
  try {
    const beforeReview = (await (await request.get(reviewWrites)).json()).putCalls;
    const beforeSchedule = (await (await request.get(health)).json()).writeCalls;
    await page.goto('/workspace');
    await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
    await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
    await page.goto(publisher);
    await page.getByRole('link', { name: 'Report card review' }).click();
    await page.getByRole('navigation', { name: 'Report-card class and term pages' }).getByRole('link', { name: 'Next page' }).click();
    await page.getByRole('link', { name: 'View class roster: Grade 1, Section A, Fixture report term, Fixture report year', exact: true }).click();
    const learner = page.getByRole('link', { name: 'Review report card for Synthetic review learner' });
    await expect(learner).toHaveCount(0);
    await page.getByRole('navigation', { name: 'Report-card roster pages' }).getByRole('link', { name: 'Next page' }).click();
    await expect(learner).toBeVisible();
    const exactRoster = new URL(page.url());
    for (const key of ['cohort', 'cohortAfter', 'after']) expect(exactRoster.searchParams.has(key)).toBe(true);

    await learner.click();
    await expect(page.getByRole('heading', { name: 'Review report card' })).toBeVisible();
    const openedReview = new URL(page.url());
    expect(openedReview.pathname).toBe(expectedReview);
    expect(openedReview.searchParams.has('reviewRoster')).toBe(true);
    const manage = page.getByRole('link', { name: 'Manage release schedule' });
    await manage.click();
    await expect(page.getByRole('heading', { name: 'Report release schedule' })).toBeVisible();
    await expect(page.getByRole('region', { name: 'Schedule status' }).getByText('Pending', { exact: true })).toBeVisible();
    await page.getByRole('link', { name: 'Back to report card review' }).click();
    await expect(page).toHaveURL(openedReview.href);
    await page.getByRole('link', { name: 'Back to class report roster' }).click();
    await expect(page).toHaveURL(exactRoster.href);
    await expect(learner).toBeVisible();

    await learner.click();
    await expect(page.getByRole('heading', { name: 'Review report card' })).toBeVisible();
    const secondOpenedReview = new URL(page.url());
    await manage.click();
    await page.getByRole('link', { name: 'Open manual release review for version 2' }).click();
    await expect(page.getByRole('heading', { name: 'Review report card' })).toBeVisible();
    const manual = new URL(page.url());
    expect(manual.pathname).toBe(expectedReview);
    expect(manual.searchParams.get('scheduleVersion')).toBe('2');
    expect(manual.searchParams.get('scheduleReviewRevision')).toBe('0');
    expect(manual.searchParams.get('reviewRoster') === secondOpenedReview.searchParams.get('reviewRoster')).toBe(true);
    expect(manual.hash).toBe('#report-review-action-title');
    await expect(page.getByRole('radio', { name: 'Release version 2' })).toBeVisible();
    await expect(page.getByRole('radio', { name: /Approve/ })).toHaveCount(0);
    await page.getByRole('link', { name: 'Back to class report roster' }).click();
    await expect(page).toHaveURL(exactRoster.href);
    await expect(learner).toBeVisible();
    await expect(page.getByRole('link', { name: 'Review report card for Synthetic roster only learner 1', exact: true })).toHaveCount(0);
    expect((await (await request.get(reviewWrites)).json()).putCalls).toEqual(beforeReview);
    expect((await (await request.get(health)).json()).writeCalls).toEqual(beforeSchedule);
  } finally {
    expect((await request.post(rosterFixture, { data: { enabled: false } })).ok()).toBeTruthy();
  }
});


test('dual-role staff retain exact roster cursors through schedule outage and manual review', async ({ page, request }) => {
  const control = 'http://127.0.0.1:8024/health/report-card-dual-role-roster';
  const mode = (value: string) => request.post(control, { data: { mode: value } });
  expect((await mode('temporary')).ok()).toBeTruthy();
  try {
    await page.goto('/workspace');
    await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
    await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
    await page.goto(orchard);
    await page.getByRole('link', { name: 'Report card drafts' }).click();
    await page.getByRole('navigation', { name: 'Report-card class and term pages' }).getByRole('link', { name: 'Next page' }).click();
    await page.getByRole('link', { name: 'View class roster: Grade 1, Section A, Fixture report term, Fixture report year', exact: true }).click();
    const learner = page.getByRole('link', { name: 'Open report draft for Synthetic scheduled roster learner' });
    await expect(learner).toHaveCount(0);
    await page.getByRole('navigation', { name: 'Report-card roster pages' }).getByRole('link', { name: 'Next page' }).click();
    await expect(learner).toBeVisible();
    const exactRoster = new URL(page.url());
    for (const key of ['cohort','cohortAfter','after']) expect(exactRoster.searchParams.has(key)).toBe(true);

    await learner.click();
    await expect(page.getByRole('heading', { name: 'Report card draft', exact: true })).toBeVisible();
    const openedDraft = new URL(page.url());
    await page.getByRole('link', { name: 'Review saved report card' }).click();
    await expect(page.getByRole('heading', { name: 'Review report card' })).toBeVisible();
    const openedReview = new URL(page.url());
    expect(openedReview.pathname).toBe(review);
    const keys = ['roster', 'rosterCohortAfter', 'rosterAfter'];
    for (const key of keys) expect(openedReview.searchParams.has(key)).toBe(true);

    await page.getByRole('link', { name: 'Manage release schedule' }).click();
    await expect(page.getByRole('heading', { name: 'Could not check the release schedule' })).toBeVisible();
    const openedSchedule = new URL(page.url());
    expect(openedSchedule.pathname).toBe(schedule);
    for (const key of keys) expect(openedSchedule.searchParams.get(key)).toBe(openedReview.searchParams.get(key));
    await expect(page.getByRole('heading', { name: 'Schedule status' })).toHaveCount(0);
    await expect(page.getByRole('form')).toHaveCount(0);
    await page.getByRole('link', { name: 'Back to report card review' }).click();
    await expect(page).toHaveURL(openedReview.href);

    await page.getByRole('link', { name: 'Manage release schedule' }).click();
    await expect(page.getByRole('heading', { name: 'Could not check the release schedule' })).toBeVisible();
    const reload = page.getByRole('link', { name: 'Reload schedule' });
    expect(new URL((await reload.getAttribute('href'))!, openedSchedule).href).toBe(openedSchedule.href);
    expect((await mode('ready')).ok()).toBeTruthy();
    await reload.click();
    await expect(page.getByRole('region', { name: 'Schedule status' }).getByText('Pending', { exact: true })).toBeVisible();

    await page.getByRole('link', { name: 'Open manual release review for version 2' }).click();
    await expect(page.getByRole('radio', { name: 'Release version 2' })).toBeVisible();
    const manual = new URL(page.url());
    expect(manual.pathname).toBe(review);
    expect(manual.hash).toBe('#report-review-action-title');
    expect(manual.searchParams.get('scheduleVersion')).toBe('2');
    expect(manual.searchParams.get('scheduleReviewRevision')).toBe('1');
    for (const key of keys) expect(manual.searchParams.get(key)).toBe(openedReview.searchParams.get(key));
    await page.getByRole('link', { name: 'Back to report card draft' }).click();
    await expect(page).toHaveURL(openedDraft.href);
    await page.getByRole('link', { name: 'Back to class report roster' }).click();
    await expect(page).toHaveURL(exactRoster.href);
    await expect(learner).toBeVisible();
    expect(await (await request.get(control)).json()).toEqual({ unavailable: false, writes: 0 });
  } finally {
    await mode('off');
  }
});
