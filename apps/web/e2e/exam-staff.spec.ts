import { expect, test, type Page } from '@playwright/test';

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const termName = 'Fixture Exam Term (2025-07-01 to 2025-09-30)';
const yearId = 'dc8631a2-0982-43d0-aa14-5c945dbfb16b';
const readOnly = '/workspace/f64bf769-1e02-4b0b-80e7-d99180f7720d';
const manageOnly = '/workspace/391634b0-0598-4316-a43e-972ff3f4d12e';
const disabled = '/workspace/2cffcb83-b838-423e-8a96-be0ead77340f';
const foreign = '/workspace/18fb5383-c059-4782-b33f-052a73d8f850';
const calendar = orchard + '/exams';
const schedule = calendar + '/new?year=' + yearId;

async function signIn(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}
async function fillExam(page: Page, title: string, start: string, end: string) {
  const form = page.getByRole('form', { name: 'Schedule exam draft' });
  await expect(form.getByLabel('Term')).toBeEnabled();
  await form.getByLabel('Class').selectOption({ label: 'Grade 1 · Section A' });
  await form.getByLabel('Term').selectOption({ label: termName });
  await form.getByLabel('Subject').selectOption({ label: 'EXAM · Fixture Exam Science' });
  await form.getByLabel('Exam title').fill(title);
  await expect(form.getByLabel('Exam date')).toHaveAttribute('min', '2025-07-01');
  await form.getByLabel('Exam date').fill('2025-07-08');
  await form.getByLabel('Local start time').fill(start);
  await form.getByLabel('Local end time').fill(end);
  await form.getByLabel('Room (optional)').fill('Fixture Exam Room');
  return form;
}

test('calendar gates module and roles and does not assume academic access for exam managers', async ({ page }) => {
  await page.goto(calendar);
  await expect(page).toHaveURL(/\/workspace$/);
  await signIn(page);
  expect((await page.goto(foreign + '/exams'))?.status()).toBe(404);
  expect((await page.goto(disabled + '/exams'))?.status()).toBe(404);
  expect((await page.goto(disabled + '/exams/new'))?.status()).toBe(404);
  await page.goto(readOnly + '/exams');
  await expect(page.getByRole('heading', { name: 'School exam calendar' })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Fixture Reader Exam' })).toBeVisible();
  await expect(page.getByRole('link', { name: 'Schedule an exam' })).toHaveCount(0);
  await expect(page.getByRole('combobox')).toHaveCount(0);
  expect((await page.goto(readOnly + '/exams/new'))?.status()).toBe(404);
  await page.goto(manageOnly + '/exams');
  await expect(page.getByRole('heading', { name: 'Fixture Manager Exam' })).toBeVisible();
  await expect(page.getByText('Academic catalog access is required', { exact: false })).toBeVisible();
  await expect(page.getByRole('combobox', { name: 'Calendar action' })).toBeEnabled();
  expect((await page.goto(manageOnly + '/exams/new'))?.status()).toBe(404);
});

test('staff schedules local dates, handles clashes and stale revision, and cancels explicitly', async ({ page, context }) => {
  await signIn(page);
  await page.goto(orchard);
  await page.getByRole('link', { name: 'School exam calendar', exact: true }).click();
  await page.getByRole('link', { name: 'Schedule an exam' }).click();
  await page.getByRole('link', { name: 'Select exam year 2025–26' }).click();
  const form = await fillExam(page, 'Fixture Staff Exam', '09:00', '10:15');
  await form.getByRole('button', { name: 'Save exam draft' }).click();
  await expect(page.getByRole('status')).toHaveText('Exam draft created. It is not visible to students or families.');
  await page.getByRole('link', { name: 'Review exam drafts' }).click();
  const card = page.getByRole('listitem').filter({ has: page.getByRole('heading', { name: 'Fixture Staff Exam' }) });
  await expect(card.getByText('09:00')).toBeVisible();
  await expect(card.getByText('Draft', { exact: true })).toBeVisible();

  await page.goto(schedule);
  const overlapping = await fillExam(page, 'Fixture Conflicting Exam', '09:30', '11:00');
  await overlapping.getByRole('button', { name: 'Save exam draft' }).click();
  await expect(overlapping.getByRole('alert')).toContainText('An exam already overlaps this class or room.');
  await expect(overlapping.getByLabel('Local start time')).toHaveValue('09:30');
  await page.goto(calendar);
  const old = await context.newPage();
  await old.goto(calendar);
  const target = card.getByRole('form', { name: 'Change exam state for Fixture Staff Exam' });
  const stale = old.getByRole('form', { name: 'Change exam state for Fixture Staff Exam' });

  await target.getByLabel('Calendar action').selectOption('PUBLISHED');
  await target.getByRole('button', { name: 'Save calendar change' }).click();
  await expect(card.getByText('Draft', { exact: true })).toBeVisible();
  await target.getByRole('checkbox').check();
  await target.getByRole('button', { name: 'Save calendar change' }).click();
  await expect(card.getByText('Published', { exact: true })).toBeVisible();
  await expect(card.getByRole('status')).toContainText('No notifications were sent.');
  await stale.getByLabel('Calendar action').selectOption('CANCELLED');
  await stale.getByRole('checkbox').check();
  await stale.getByRole('button', { name: 'Save calendar change' }).click();
  await expect(old.getByRole('alert').filter({ hasText: 'This session changed or was cancelled.' })).toBeVisible();
  await old.getByRole('button', { name: 'Reload exam calendar' }).click();
  await expect(stale.getByLabel('Calendar action')).toBeEnabled();
  await stale.getByLabel('Calendar action').selectOption('CANCELLED');
  await expect(stale.getByText('I confirm permanent cancellation.', { exact: false })).toBeVisible();
  await stale.getByRole('checkbox').check();
  await stale.getByRole('button', { name: 'Save calendar change' }).click();
  await expect(old.getByText('Cancelled sessions cannot be restored.')).toBeVisible();
  await expect(old.getByRole('form', { name: 'Change exam state for Fixture Staff Exam' })).toHaveCount(0);
  await old.setViewportSize({ width: 320, height: 800 });
  expect(await old.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  await old.close();
});
