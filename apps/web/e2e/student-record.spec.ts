import { expect, test } from '@playwright/test';

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const maple = '/workspace/343b14d5-3481-46e7-9c0c-3b00ec53d29c';
const summit = '/workspace/18fb5383-c059-4782-b33f-052a73d8f850';
const orchardLearner = '2549d821-b379-45b5-8185-b5037e7d7b74';
const mapleLearner = 'f3b262be-254c-47b0-a8a1-955d63ad944c';

test('student profiles protect tenant records and preserve stale name edits', async ({ page, context, browser }) => {
  await page.goto(orchard + '/students/' + orchardLearner);
  await expect(page).toHaveURL(/\/workspace$/);
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  expect((await page.goto(summit + '/students/' + orchardLearner))?.status()).toBe(404);
  expect((await page.goto(maple + '/students/' + orchardLearner))?.status()).toBe(404);

  await page.goto(maple + '/students/' + mapleLearner);
  await expect(page.getByRole('heading', { name: 'Maple Learner' })).toBeVisible();
  await expect(page.getByText('Your account can view this record but cannot edit it.')).toBeVisible();
  await expect(page.getByRole('form', { name: 'Edit display name' })).toHaveCount(0);

  await page.goto(orchard);
  await page.getByRole('link', { name: 'Next page' }).click();
  await page.getByRole('link', { name: 'Synthetic Profile Learner' }).click();
  await expect(page).toHaveURL(/\/students\//);
  await expect(page).toHaveTitle('Student record · Eduverse');
  await expect(page.getByText('PROFILE-1', { exact: true })).toBeVisible();
  await page.setViewportSize({ width: 390, height: 844 });
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(390);
  const editor = page.getByRole('form', { name: 'Edit display name' });
  await expect(editor.getByLabel('Student display name', { exact: true })).toBeEnabled();
  const withoutHydration = await browser.newContext({ javaScriptEnabled: false, storageState: await context.storageState() });
  const unhydratedProfile = await withoutHydration.newPage();
  await unhydratedProfile.goto(page.url());
  await expect(unhydratedProfile.getByLabel('Student display name', { exact: true })).toBeDisabled();
  await expect(unhydratedProfile.getByRole('button', { name: 'Save display name' })).toBeDisabled();
  await withoutHydration.close();
  const other = await context.newPage();
  await other.goto(page.url());
  const stale = other.getByRole('form', { name: 'Edit display name' });

  await editor.getByLabel('Student display name', { exact: true }).fill('  ');
  await editor.getByRole('button', { name: 'Save display name' }).click();
  await expect(editor.getByRole('alert')).toContainText('valid display name');
  await editor.getByLabel('Student display name', { exact: true }).fill('Updated Profile Learner');
  await editor.getByRole('button', { name: 'Save display name' }).click();
  await expect(editor.getByRole('status')).toHaveText('Display name saved.');
  await expect(page.getByRole('heading', { name: 'Updated Profile Learner' })).toBeVisible();

  await stale.getByLabel('Student display name', { exact: true }).fill('My unsaved draft');
  await stale.getByRole('button', { name: 'Save display name' }).click();
  await expect(stale.getByRole('alert')).toContainText('Your draft was not saved.');
  await expect(stale.getByLabel('Student display name', { exact: true })).toHaveValue('My unsaved draft');
  await expect(stale.getByRole('button', { name: 'Save display name' })).toBeDisabled();
  await stale.getByRole('button', { name: 'Reload student record' }).click();
  await expect(stale.getByLabel('Student display name', { exact: true })).toHaveValue('Updated Profile Learner');
  await expect(other.getByText('PROFILE-1', { exact: true })).toBeVisible();
  await other.getByRole('link', { name: 'Student directory' }).click();
  await expect(other).toHaveURL(/after=PAGE-/);
  await expect(other.getByRole('link', { name: 'Updated Profile Learner' })).toBeVisible();
});
