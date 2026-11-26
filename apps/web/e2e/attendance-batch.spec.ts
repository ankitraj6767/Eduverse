import { expect as standardExpect, test, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 120_000 });
const orchard = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const teacher = '8554818c-eb0d-41af-8c34-e89ed704ac82';
const year = 'dc8631a2-0982-43d0-aa14-5c945dbfb16b';
const cls = '77ffbbe7-bd89-4554-802e-ea34ea4715fa';
const assignedYear = '2c4aff88-e3bb-4c7b-a0f3-6edcf7d4c73f';
const assignedWrite = 'cc7179b4-2e10-4c28-ac76-543144c29a27';
const assignedRead = 'a941b6f2-b08c-4f00-8cf7-ee0903108564';
const day = '2025-07-09';
const trace = 'http://127.0.0.1:8024/health/attendance-batch';
const args = (year: string, cls: string, date = day) => new URLSearchParams({ year, class: cls, date });
const route = (school: string, year: string, cls: string, view = 'school', date = day) =>
  '/workspace/' + school + '/attendance/batch?' + args(year, cls, date) + '&view=' + view;
const id = (n: number) => '96d5bcb8-0ed4-4140-b13d-' + String(n).padStart(12, '0');
async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}
async function confirm(page: Page, count: number) {
  await page.getByRole('checkbox', { name: new RegExp('Confirm ' + count + ' attendance change') }).check();
  await page.getByRole('button', { name: 'Save selected marks' }).click();
}
test('admin selects exact learners; rollback retains stale draft and review is required before retry', async ({ page, request }) => {
  await login(page);
  await request.post(trace, { data: { reset: true } });
  await page.goto('/workspace/' + orchard + '/attendance?' + args(year, cls));
  await page.getByRole('link', { name: 'Batch attendance' }).click();
  await expect(page.getByRole('heading', { name: 'Batch attendance' })).toBeVisible();
  const first = page.getByRole('combobox', { name: /Batch learner 01/ });
  const second = page.getByRole('combobox', { name: /Batch learner 02/ });
  await expect(first).toBeEnabled();
  await expect(first).toHaveValue('');
  await expect(page.getByRole('button', { name: 'Save selected marks' })).toBeDisabled();
  await expect(page.getByRole('combobox')).toHaveCount(50);
  await page.getByRole('link', { name: 'Next roster page' }).click();
  await expect(page.getByRole('combobox')).toHaveCount(1);
  await expect(page.getByRole('combobox', { name: /Batch learner 51/ })).toBeVisible();
  await page.getByRole('link', { name: 'First roster page' }).click();
  await first.selectOption('PRESENT');
  await second.selectOption('LATE');
  await request.post(trace, { data: { external: true } });
  await confirm(page, 2);
  await expect(page.getByRole('main').getByRole('alert')).toContainText('No changes in this batch were saved');
  await expect(first).toHaveValue('PRESENT');
  await expect(second).toHaveValue('LATE');
  await expect((await (await request.get(trace)).json()).marks).toEqual([{ studentId: id(2), status: 'EXCUSED', revision: 1 }]);
  await page.getByRole('button', { name: 'Reload current marks' }).click();
  await expect(page.getByText('Current: Excused', { exact: true })).toBeVisible();
  await expect(second).toHaveValue('LATE');
  await expect(page.getByRole('button', { name: 'Save selected marks' })).toBeDisabled();
  await confirm(page, 2);
  await expect(page.getByText('Saved 2 attendance marks.')).toBeVisible();
  const { calls, marks } = await (await request.get(trace)).json();
  expect(calls).toEqual([
    [{ studentId: id(1), status: 'PRESENT', expectedRevision: 0 }, { studentId: id(2), status: 'LATE', expectedRevision: 0 }],
    [{ studentId: id(1), status: 'PRESENT', expectedRevision: 0 }, { studentId: id(2), status: 'LATE', expectedRevision: 1 }],
  ]);
  expect(marks).toEqual([{ studentId: id(2), status: 'LATE', revision: 2 }, { studentId: id(1), status: 'PRESENT', revision: 1 }]);
  await page.setViewportSize({ width: 320, height: 760 });
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
});
test('assigned write verified, read or mismatched scope denied; closure and correction failures retain safe state', async ({ page, request }) => {
  await login(page);
  await request.post(trace, { data: { reset: true } });
  await page.goto('/workspace/' + teacher + '/my-classes?' + args(assignedYear, assignedRead));
  await expect(page.getByRole('link', { name: 'Batch attendance' })).toHaveCount(0);
  expect((await page.goto(route(teacher, assignedYear, assignedRead, 'assigned')))?.status()).toBe(404);
  expect((await page.goto(route(teacher, assignedYear, assignedWrite)))?.status()).toBe(404);
  expect((await page.goto(route(teacher, year, assignedWrite, 'assigned')))?.status()).toBe(404);
  await page.goto('/workspace/' + teacher + '/my-classes?' + args(assignedYear, assignedWrite));
  await page.getByRole('link', { name: 'Batch attendance' }).click();
  await expect(page.getByRole('combobox', { name: /Scoped Synthetic Learner/ })).toBeEnabled();
  await page.getByRole('combobox', { name: /Scoped Synthetic Learner/ }).selectOption('ABSENT');
  await confirm(page, 1);
  await expect(page.getByText('Saved 1 attendance mark.')).toBeVisible();
  await page.goto(route(orchard, year, cls));
  const first = page.getByRole('combobox', { name: /Batch learner 01/ });
  await first.selectOption('ABSENT');
  await request.post(trace, { data: { closed: true } });
  await confirm(page, 1);
  await expect(page.getByRole('main').getByRole('alert')).toContainText('Attendance marking is closed for this day');
  await page.getByRole('button', { name: 'Reload current marks' }).click();
  await expect(page.getByText('Recorded marks are shown for reference.', { exact: false })).toBeVisible();
  await expect(page.getByRole('combobox')).toHaveCount(0);

  await request.post(trace, { data: { reset: true, external: true } });
  await page.goto(route(orchard, year, cls));
  await page.getByRole('combobox', { name: /Batch learner 02/ }).selectOption('LATE');
  await request.post(trace, { data: { approval: true } });
  await confirm(page, 1);
  await expect(page.getByRole('main').getByRole('alert')).toContainText('requires an approved correction');
  await page.getByRole('button', { name: 'Reload current marks' }).click();
  await expect(page.getByText('This batch can only add new marks.', { exact: false })).toBeVisible();
  await expect(page.getByRole('combobox', { name: /Batch learner 02/ })).toHaveCount(0);
  await expect(first).toBeEnabled();
  await request.post(trace, { data: { reset: true } });
});
