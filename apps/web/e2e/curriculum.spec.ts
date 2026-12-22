import { expect, test, type Page } from '@playwright/test';

const admin = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const teacher = '/workspace/8554818c-eb0d-41af-8c34-e89ed704ac82';
const instructorYear = '2c4aff88-e3bb-4c7b-a0f3-6edcf7d4c73f';
const unassignedClass = '77ffbbe7-bd89-4554-802e-ea34ea4715fa';

async function signIn(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

test('school administrator creates year terms, subjects and a school-local weekly period', async ({ page }) => {
  await signIn(page);
  await page.goto(admin);
  await page.getByRole('link', { name: 'Curriculum', exact: true }).click();
  await page.getByRole('link', { name: 'View curriculum for 2025–26' }).click();
  const term = page.getByRole('form', { name: 'New term' });
  await term.getByLabel('Term name').fill('Fixture Autumn Term');
  await term.getByLabel('Start date').fill('2025-09-01');
  await term.getByLabel('End date').fill('2025-08-01');
  await term.getByRole('button', { name: 'Review term' }).click();
  await expect(term.getByRole('alert')).toContainText('end cannot be before the start');
  await expect(term.getByLabel('Term name')).toHaveValue('Fixture Autumn Term');
  await term.getByLabel('End date').fill('2025-12-01');
  await term.getByRole('button', { name: 'Review term' }).click();
  await term.getByLabel('I confirm this exact record.').check();
  await term.getByRole('button', { name: 'Confirm create term' }).click();
  await expect(term.getByRole('status')).toHaveText('Academic term created.');
  const subject = page.getByRole('form', { name: 'New subject' });
  await subject.getByLabel('Subject name').fill('Fixture Maths');
  await subject.getByLabel('Subject code', { exact: true }).fill('maths_1');
  await subject.getByRole('button', { name: 'Review subject' }).click();
  await subject.getByLabel('I confirm this exact record.').check();
  await subject.getByRole('button', { name: 'Confirm create subject' }).click();
  await expect(subject.getByRole('status')).toHaveText('Subject created.');
  await expect(page.getByText('MATHS_1', { exact: true })).toBeVisible();
  await subject.getByRole('button', {name:'Add another subject'}).click();
  await subject.getByLabel('Subject name').fill('Fixture duplicate');
  await subject.getByLabel('Subject code', { exact: true }).fill('MATHS_1');
  await subject.getByRole('button', { name: 'Review subject' }).click();
  await expect(subject.getByRole('alert')).toContainText('code already exists');

  await page.goto(admin);
  await page.getByRole('link', { name: 'Timetable', exact: true }).click();
  await page.getByRole('link', { name: 'Select year 2025–26' }).click();
  await page.getByRole('link', { name: 'Select class Grade 1 section A' }).click();
  await page.getByRole('link', { name: 'View timetable for Fixture Autumn Term' }).click();
  const form = page.getByRole('form', { name: 'Schedule weekly period' });
  async function setPeriod(start: string, end: string) {
    await form.getByLabel('Subject', { exact: true }).selectOption({ label: 'MATHS_1 · Fixture Maths' });
    await form.getByLabel('Weekday').selectOption('1');
    await form.getByLabel('Start time').fill(start);
    await form.getByLabel('End time').fill(end);
    await form.getByLabel('Room (optional)').fill('Fixture Room');
    await form.getByRole('button', { name: 'Schedule period' }).click();
  }
  await setPeriod('09:00', '10:00');
  await expect(form.getByRole('status')).toHaveText('Weekly period scheduled.');
  await expect(page.getByRole('cell', { name: '09:00 to 10:00' })).toBeVisible();
  await setPeriod('09:30', '10:30');
  await expect(form.getByRole('alert')).toContainText('Timetable clash');
  await expect(form.getByLabel('Start time')).toHaveValue('09:30');
  await page.setViewportSize({ width: 320, height: 780 });
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
});

test('assigned teacher sees only exact class timetable and cannot schedule or access curriculum', async ({ page, request }) => {
  await signIn(page);
  expect((await page.goto(teacher + '/curriculum'))?.status()).toBe(404);
  const trace = 'http://127.0.0.1:8024/health/assigned-class-requests';
  const before = await (await request.get(trace)).json();
  expect((await page.goto(teacher + '/timetable?' + new URLSearchParams({ year: instructorYear, class: unassignedClass })))?.status()).toBe(404);
  expect(await (await request.get(trace)).json()).toEqual(before);
  await page.goto(teacher);
  await page.getByRole('link', { name: 'Timetable', exact: true }).click();
  await page.getByRole('link', { name: 'Select class Read Class section A' }).click();
  await page.getByRole('link', { name: 'View timetable for Assigned Term' }).click();
  await expect(page.getByRole('cell', { name: 'FIX · Fixture Teacher Subject' })).toBeVisible();
  await expect(page.getByRole('cell', { name: '11:00 to 12:00' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Schedule period' })).toHaveCount(0);
  await expect(page.getByText('Your account can view this timetable but cannot schedule periods.')).toBeVisible();
});
