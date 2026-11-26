import { expect, test, type Page } from '@playwright/test';

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const manager = '/workspace/391634b0-0598-4316-a43e-972ff3f4d12e';
const marker = '/workspace/8554818c-eb0d-41af-8c34-e89ed704ac82';
const bindable = 'bd44d3e0-b06f-4170-a685-149414b3fbbf';
const managerExam = 'dc8757d4-ccb5-4ea4-ac8e-1772cf3141a1';
const markerExam = '41ed0bf3-6956-405d-be79-138c5986262d';
const marks = orchard + '/exam-marks?exam=' + bindable;
const catalog = orchard + '/grading-scales';
async function createScale(page: Page) {
  await page.goto(catalog + '/new');
  await page.getByLabel('Scale key').fill('bind-proof');
  await page.getByLabel('Scale name').fill('Binding Proof Scale');
  await page.getByLabel('Grade label').fill('Version One Baseline');
  await page.getByRole('button', { name: 'Review exact bands' }).click();
  const form = page.getByRole('form', { name: 'Save immutable grading scale' });
  await form.getByRole('checkbox').check();
  await form.getByRole('button', { name: 'Save immutable version' }).click();
  await expect(page.getByRole('heading', { name: 'Exact bands for version 1' })).toBeVisible();
  return new URL(page.url()).pathname.split('/').at(-1);
}
test('policy binds the exact previewed immutable scale even if another version became latest', async ({ page, context }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  const id = await createScale(page);
  expect((await page.goto(manager + '/exam-marks?exam=' + managerExam + '&scale=' + id))?.status()).toBe(404);
  expect((await page.goto(marker + '/exam-marks?exam=' + markerExam + '&scale=' + id))?.status()).toBe(404);
  await page.goto(marks);
  await page.getByRole('link', { name: 'Choose a grading scale', exact: true }).click();
  await page.getByRole('link', { name: 'Preview Binding Proof Scale version 1' }).click();
  await expect(page.getByRole('heading', { name: 'Selected scale: Binding Proof Scale · Version 1' })).toBeVisible();
  await expect(page.getByRole('cell', { name: 'Version One Baseline' })).toBeVisible();

  const newer = await context.newPage();
  await newer.goto(catalog + '/new?base=' + id);
  await newer.getByLabel('Grade label').fill('Version Two Baseline');
  await newer.getByRole('button', { name: 'Review exact bands' }).click();
  const draft = newer.getByRole('form', { name: 'Save immutable grading scale' });
  await draft.getByRole('checkbox').check();
  await draft.getByRole('button', { name: 'Save immutable version' }).click();
  await expect(newer.getByRole('heading', { name: 'Exact bands for version 2' })).toBeVisible();
  const second = new URL(newer.url()).pathname.split('/').at(-1);
  await newer.close();

  const form = page.getByRole('form', { name: 'Set permanent mark maximum' });
  await expect(form.getByRole('checkbox')).toHaveAccessibleName(/Binding Proof Scale Version 1/);
  await form.getByLabel('Maximum points').fill('55.50');
  await form.getByRole('button', { name: 'Set permanent maximum' }).click();
  await expect(form).toBeVisible();
  await form.getByRole('checkbox').check();
  await form.getByRole('button', { name: 'Set permanent maximum' }).click();
  await expect(page.getByRole('status').filter({ hasText: 'was set with Binding Proof Scale · Version 1.' })).toBeVisible();
  await expect(page.getByText('Permanent maximum: 55.5 points.')).toBeVisible();
  await expect(form).toHaveCount(0);

  await page.goto(marks + '&scale=' + second);
  await expect(page.getByText('Permanent maximum: 55.5 points.')).toBeVisible();
  await expect(page.getByRole('heading', { name: /Selected scale/ })).toHaveCount(0);
  await expect(form).toHaveCount(0);
});
