import { expect, test } from '@playwright/test';

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const instructor = '/workspace/8554818c-eb0d-41af-8c34-e89ed704ac82';
const publisher = '/workspace/f275342e-e3ad-4d50-b0f1-ddde456f0471';
const approver = '/workspace/83f862d2-5911-448f-8d11-c2d0f3cbaf83';
const year = 'dc8631a2-0982-43d0-aa14-5c945dbfb16b';
const instructorYear = '2c4aff88-e3bb-4c7b-a0f3-6edcf7d4c73f';
const term = '49a2ba43-f560-472a-a6e3-87d6c9e1cb29';
const student = 'daf6859c-c5c8-4414-a29f-30c1fce67bd7';
const path = (school: string, scopedYear = year) => school + '/report-cards/' + scopedYear + '/' + term + '/' + student + '/review';
const health = 'http://127.0.0.1:8024/health/report-card-review';

test('staff explicitly approve and release exact versions, and can withdraw despite stale sources', async ({ page, context, request }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await page.goto(path(orchard));
  await expect(page.getByRole('heading', { name: 'Review report card' })).toBeVisible();
  await expect(page.getByText('Version 1 remains released.', { exact: false })).toBeVisible();
  const stale = await context.newPage();
  await stale.goto(page.url());
  const form = page.getByRole('form', { name: 'Review actions' });
  await expect(form.getByRole('radio', { name: 'Release version 2' })).toHaveCount(0);
  await form.getByRole('radio', { name: 'Approve version 2' }).check();
  await expect(form.getByRole('button', { name: 'Approve version 2' })).toBeDisabled();
  await form.getByRole('checkbox').check();
  await form.getByRole('button', { name: 'Approve version 2' }).click();
  await expect(form.getByRole('status')).toContainText('Version 2 approved. It has not been released');
  await expect(page.getByText('Version 1 remains released.', { exact: false })).toBeVisible();

  const staleForm = stale.getByRole('form', { name: 'Review actions' });
  await staleForm.getByRole('radio', { name: 'Approve version 2' }).check();
  await staleForm.getByRole('checkbox').check();
  await staleForm.getByRole('button', { name: 'Approve version 2' }).click();
  await expect(staleForm.getByRole('alert')).toContainText('review status changed');
  await expect(staleForm.getByRole('link', { name: 'Reload review status' })).toBeVisible();

  expect((await request.post(health, { data: { currentSources: false } })).ok()).toBeTruthy();
  try {
    await form.getByRole('radio', { name: 'Release version 2' }).check();
    await form.getByRole('checkbox').check();
    await form.getByRole('button', { name: 'Release version 2' }).click();
    await expect(form.getByRole('alert')).toContainText('School records used by this draft changed');
    await expect(form.getByRole('radio', { name: 'Release version 2' })).toHaveCount(0);
    await form.getByRole('radio', { name: 'Withdraw version 1' }).check();
    await expect(form.getByRole('button', { name: 'Withdraw version 1' })).toBeDisabled();
    await form.getByRole('checkbox').check();
    await form.getByRole('button', { name: 'Withdraw version 1' }).click();
    await expect(form.getByRole('status')).toContainText('Version 1 withdrawn');
    await expect(form.getByRole('radio', { name: 'Release version 2' })).toHaveCount(0);
  } finally {
    await request.post(health, { data: { currentSources: true } });
  }

  await page.reload();
  await form.getByRole('radio', { name: 'Release version 2' }).check();
  await expect(form.getByRole('button', { name: 'Release version 2' })).toBeDisabled();
  await form.getByRole('checkbox').check();
  await form.getByRole('button', { name: 'Release version 2' }).click();
  await expect(form.getByRole('status')).toHaveText('Version 2 released for verified students and linked guardians. No notifications were sent.');
  await expect(page.getByRole('region', { name: 'Review status' }).getByText('Version 2', { exact: true })).toHaveCount(3);
});

test('write controls follow separate capabilities and unauthorized scopes never start review', async ({ page, request }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();

  await page.goto(publisher);
  await page.getByRole('link', { name: 'Report card review' }).click();
  await page.getByRole('link', { name: 'View class roster: Grade 1, Section A, Fixture report term, Fixture report year', exact: true }).click();
  await expect(page.getByText('Synthetic scoped learner')).toHaveCount(0);
  await expect(page.getByText('Hidden student contact')).toHaveCount(0);
  await expect(page.getByRole('link', { name: /Open report draft/ })).toHaveCount(0);
  await page.getByRole('link', { name: 'Review report card for Synthetic review learner' }).click();
  await expect(page.getByRole('radio', { name: 'Release version 2' })).toBeVisible();
  await expect(page.getByRole('radio', { name: /Approve/ })).toHaveCount(0);
  await expect(page.getByRole('link', { name: 'Back to report card draft' })).toHaveCount(0);

  await page.goto(path(approver));
  await expect(page.getByRole('radio', { name: 'Approve version 2' })).toBeVisible();
  await expect(page.getByRole('radio', { name: /Release|Withdraw/ })).toHaveCount(0);

  await page.goto(path(instructor, instructorYear));
  await expect(page.getByText('You can view the status but cannot approve, release or withdraw this report card.')).toBeVisible();
  await expect(page.getByRole('radio')).toHaveCount(0);
  const before = await (await request.get(health)).json();
  const unauthorized = path('/workspace/aedaaa5e-cb2c-47e0-9c6c-c343b3f74d79').replace(student, '8ecb1bda-5023-4be2-bda3-58e00fa72621');
  expect((await page.goto(unauthorized))?.status()).toBe(404);
  expect((await (await request.get(health)).json()).putCalls).toEqual(before.putCalls);
});

test('approve-only staff return to the exact cohort and roster pages after reviewing one learner', async ({ page, request }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  await page.goto(approver);
  await page.getByRole('link', { name: 'Report card review' }).click();

  const grade = page.getByRole('link', { name: 'View class roster: Grade 1, Section A, Fixture report term, Fixture report year', exact: true });
  await expect(grade).toHaveCount(0);
  const classPages = page.getByRole('navigation', { name: 'Report-card class and term pages' });
  await classPages.getByRole('link', { name: 'Next page' }).click();
  await grade.click();
  const learner = page.getByRole('link', { name: 'Review report card for Synthetic review learner' });
  await expect(learner).toHaveCount(0);
  const rosterPages = page.getByRole('navigation', { name: 'Report-card roster pages' });
  await rosterPages.getByRole('link', { name: 'Next page' }).click();
  await expect(learner).toBeVisible();
  const exactRosterUrl = new URL(page.url());
  for (const cursor of ['cohortAfter', 'cohort', 'after']) expect(exactRosterUrl.searchParams.get(cursor)).toBeTruthy();

  const before = await (await request.get(health)).json();
  await learner.click();
  await expect(page.getByRole('heading', { name: 'Review report card' })).toBeVisible();
  expect(new URL(page.url()).pathname).toBe(path(approver));
  await expect(page.getByRole('radio', { name: 'Approve version 2' })).toBeVisible();
  await expect(page.getByRole('radio', { name: /Release|Withdraw/ })).toHaveCount(0);

  await page.getByRole('link', { name: 'Back to class report roster' }).click();
  await expect(page.getByRole('heading', { name: 'Grade 1 · Section A' })).toBeVisible();
  await expect(learner).toBeVisible();
  await expect(page).toHaveURL(exactRosterUrl.href);
  await expect(page.getByRole('link', { name: 'Review report card for Synthetic roster only learner 1', exact: true })).toHaveCount(0);

  await page.getByRole('link', { name: 'Back to class and term choices' }).click();
  await expect(grade).toBeVisible();
  await expect(classPages.getByRole('link', { name: 'First page' })).toBeVisible();

  await page.goto(path(approver));
  await expect(page.getByRole('link', { name: 'Back to class report roster' })).toHaveCount(0);
  await page.getByRole('link', { name: 'Back to report card review list' }).click();
  await expect(page).toHaveURL(new URL(approver + '/report-cards', exactRosterUrl).href);
  await expect(grade).toHaveCount(0);
  expect((await (await request.get(health)).json()).putCalls).toEqual(before.putCalls);
});
