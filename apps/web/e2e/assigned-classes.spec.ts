import { expect, test } from '@playwright/test';

const schoolId = '8554818c-eb0d-41af-8c34-e89ed704ac82';
const path = '/workspace/' + schoolId + '/my-classes';
const year = '2c4aff88-e3bb-4c7b-a0f3-6edcf7d4c73f';
const writeClass = 'cc7179b4-2e10-4c28-ac76-543144c29a27';
const readClass = 'a941b6f2-b08c-4f00-8cf7-ee0903108564';
const disabledClass = '4f04eac7-5885-4e4b-a641-077e632cd7be';
const day = '2025-07-04';
const fromClass = (classId: string, date?: string, yearId = year) =>
  path + '?' + new URLSearchParams({ year: yearId, class: classId, ...(date ? { date } : {}) });

test('class-only teachers can see assigned rosters and mark only with a class grant', async ({ page, request }) => {
  await page.goto(path);
  await expect(page).toHaveURL(/\/workspace$/);
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await page.getByRole('link', { name: /Pine Teacher School/ }).click();
  await expect(page.getByRole('link', { name: 'Academic setup' })).toHaveCount(0);
  await expect(page.getByText('Directory access isn’t enabled for your account')).toBeVisible();
  await page.getByRole('link', { name: 'My classes', exact: true }).click();
  await expect(page.getByRole('heading', { name: 'My classes' })).toBeVisible();

  const apiTrace = 'http://127.0.0.1:8024/health/assigned-class-requests';
  const prior = await (await request.get(apiTrace)).json();
  expect((await page.goto(fromClass('77ffbbe7-bd89-4554-802e-ea34ea4715fa', day)))?.status()).toBe(404);
  expect((await page.goto(fromClass(writeClass, day, 'dc8631a2-0982-43d0-aa14-5c945dbfb16b')))?.status()).toBe(404);
  expect((await page.goto(fromClass(disabledClass, day)))?.status()).toBe(404);
  expect(await (await request.get(apiTrace)).json()).toEqual(prior);
  expect((await page.goto('/workspace/' + schoolId + '/academics'))?.status()).toBe(404);

  await page.goto(fromClass(readClass));
  await expect(page.getByRole('cell', { name: 'Scoped Synthetic Learner' })).toBeVisible();
  await expect(page.getByRole('link', { name: 'Scoped Synthetic Learner' })).toHaveCount(0);
  await page.getByLabel('Attendance date', { exact: true }).fill(day);
  await page.getByRole('button', { name: 'View attendance' }).click();
  await expect(page.getByText('Your class assignment lets you view attendance, but not change it.')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Save mark' })).toHaveCount(0);

  await page.goto(fromClass(writeClass, day));
  const editor = page.getByRole('form', { name: /Mark attendance for Scoped Synthetic Learner/ });
  const select = editor.getByRole('combobox');
  await expect(select).toBeEnabled();
  await select.selectOption('PRESENT');
  await editor.getByRole('button', { name: 'Save mark' }).click();
  await expect(editor.getByRole('status')).toHaveText('Attendance saved.');
  await page.reload();
  await expect(select).toHaveValue('PRESENT');
});
