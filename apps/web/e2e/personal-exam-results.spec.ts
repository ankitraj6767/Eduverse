import { expect, test } from '@playwright/test';

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const calendar = orchard + '/my-exams';
const exam = '6f49088d-c520-451a-a889-000000000001';
const child = 'f4140406-c255-4030-832e-9e09760a5dbc';
const other = '79e0852f-f4c1-433f-a222-8bf7426be438';
const stats = 'http://127.0.0.1:8024/health/personal-exam-results';
const ownPath = calendar + '/' + exam + '/result?view=self';
const familyPath = calendar + '/' + exam + '/result?view=family';

test('student requests a released result explicitly and sees exact points or neutral unavailable states', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  const prior = await (await request.get(stats)).json();
  await page.goto(calendar);
  await expect(page.getByRole('heading', { name: 'Exam calendar' })).toBeVisible();
  await expect(page.getByText('8.10 out of 10.00')).toHaveCount(0);
  await expect(page.getByText('Synthetic Learner')).toHaveCount(0);
  await expect(page.getByRole('link', { name: 'Choose a child’s result for Linked science exam' })).toHaveCount(0);
  expect(await (await request.get(stats)).json()).toEqual(prior);

  await page.getByRole('link', { name: 'View my result for Linked science exam' }).click();
  await expect(page.getByRole('heading', { name: 'Released exam result' })).toBeVisible();
  await expect(page.getByText('8.10 out of 10.00')).toBeVisible();
  await expect(page.getByText('Fixture Student', { exact: true })).toBeVisible();
  await expect(page.getByText('Hidden draft mark')).toHaveCount(0);
  expect((await page.goto(ownPath))?.headers()['cache-control']).toContain('no-store');
  expect((await request.post(stats, { data: { released: false } })).ok()).toBeTruthy();
  try {
    await page.getByRole('link', { name: 'Back to exam calendar' }).click();
    await page.getByRole('link', { name: 'View my result for Linked science exam' }).click();
    await expect(page.getByText('No released result is available for this exam.')).toBeVisible();
    await expect(page.getByText('8.10 out of 10.00')).toHaveCount(0);
  } finally {
    await request.post(stats, { data: { released: true } });
  }
  await page.getByRole('link', { name: 'Back to exam calendar' }).click();
  await page.getByRole('link', { name: 'View my result for Linked exam 1', exact: true }).click();
  await expect(page.getByText('Absent', { exact: true })).toBeVisible();
  await expect(page.getByText('0.00 out of 10.00')).toHaveCount(0);
  await page.getByRole('link', { name: 'Back to exam calendar' }).click();
  await page.getByRole('link', { name: 'Next page' }).click();
  await page.getByRole('link', { name: 'View my result for Last listed exam' }).click();
  await expect(page.getByRole('heading', { name: 'Last listed exam' })).toBeVisible();
  await expect(page.getByText('No released result is available for this exam.')).toBeVisible();
});

test('guardian chooses an exact linked child; altered scopes never query any released mark', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  const before = await (await request.get(stats)).json();
  expect((await page.goto(ownPath))?.status()).toBe(404);
  expect((await page.goto(familyPath + '&child=' + other))?.status()).toBe(404);
  expect((await page.goto(calendar + '/' + other + '/result?view=family&child=' + child))?.status()).toBe(404);
  expect(await (await request.get(stats)).json()).toEqual(before);

  await page.goto(calendar);
  await expect(page.getByRole('link', { name: 'View my result for Linked science exam' })).toHaveCount(0);
  await expect(page.getByText('Synthetic Learner')).toHaveCount(0);
  await page.getByRole('link', { name: 'Choose a child’s result for Linked science exam' }).click();
  await expect(page.getByText('Choose a linked child to view their released result.')).toBeVisible();
  expect(await (await request.get(stats)).json()).toEqual(before);
  await page.getByRole('link', { name: 'View result for Synthetic Learner' }).click();
  await expect(page.getByText('9.05 out of 10.00')).toBeVisible();
  await expect(page.getByText('A1', { exact: true })).toBeVisible();
  expect(await (await request.get(stats)).json()).toEqual([...before, { exam, child }]);
});
