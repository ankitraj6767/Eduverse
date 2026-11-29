import { expect, test } from '@playwright/test';

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const instructor = '/workspace/8554818c-eb0d-41af-8c34-e89ed704ac82';
const year = 'dc8631a2-0982-43d0-aa14-5c945dbfb16b';
const instructorYear = '2c4aff88-e3bb-4c7b-a0f3-6edcf7d4c73f';
const term = '49a2ba43-f560-472a-a6e3-87d6c9e1cb29';
const student = 'f4140406-c255-4030-832e-9e09760a5dbc';
const instructorStudent = '26beadbb-a2fe-4ead-9f17-b5be3db238f9';
const path = orchard + '/report-cards/' + year + '/' + term + '/' + student;
const assigned = instructor + '/report-cards/' + instructorYear + '/' + term + '/' + instructorStudent;
const stats = 'http://127.0.0.1:8024/health/report-card-drafts';

test('staff save a first private draft, preserve stale remarks and reopen an immutable previous snapshot', async ({ page, context }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await page.goto(path);
  await expect(page.getByRole('heading', { name: 'No private draft yet' })).toBeVisible();
  await expect(page.getByText('Synthetic scoped learner')).toBeVisible();
  await expect(page.getByText('Do not show contact')).toHaveCount(0);
  await page.getByRole('link', { name: 'Choose Complete report template version 1' }).click();
  const first = page.getByRole('form', { name: 'Create a private draft' });
  await expect(first).toBeVisible();
  const stale = await context.newPage();
  await stale.goto(page.url());
  await first.getByLabel('Teacher remarks').fill('<em>Initial written remarks</em>');
  await first.getByLabel('Principal remarks').fill('First private principal note');
  await first.getByRole('checkbox').check();
  await first.getByRole('button', { name: 'Save private draft' }).click();
  await expect(page.getByText('Private draft saved. It has not been published.')).toBeVisible();
  await page.getByRole('link', { name: 'View saved draft version 1' }).click();
  await expect(page).toHaveURL(/\?version=1$/);
  await expect(page.getByRole('button', { name: 'Save private draft' })).toHaveCount(0);
  await expect(page.getByRole('region', { name: 'Draft version 1' }).getByText('<em>Initial written remarks</em>', { exact: true })).toBeVisible();
  await expect(page.locator('em', { hasText: 'Initial written remarks' })).toHaveCount(0);
  await expect(page.getByText('9.05 out of 10.00 · Grade: A1')).toBeVisible();
  await expect(page.getByText('4 recorded days')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Save private draft' })).toHaveCount(0);

  const old = stale.getByRole('form', { name: 'Create a private draft' });
  await old.getByLabel('Teacher remarks').fill('Stale typed remarks');
  await old.getByRole('checkbox').check();
  await old.getByRole('button', { name: 'Save private draft' }).click();
  await expect(old.getByRole('alert')).toContainText('A newer draft already exists.');
  await expect(old.getByLabel('Teacher remarks')).toHaveValue('Stale typed remarks');
  await expect(old.getByRole('button', { name: 'Save private draft' })).toBeDisabled();
  await old.getByRole('link', { name: 'Open latest draft' }).click();

  const next = stale.getByRole('form', { name: 'Save a new private draft' });
  await expect(next.getByLabel('Principal remarks')).toHaveValue('First private principal note');
  await expect(next.getByLabel('Teacher remarks')).toHaveValue('<em>Initial written remarks</em>');
  await next.getByLabel('Teacher remarks').fill('Second private remarks');
  await expect(next.getByLabel('Teacher remarks')).toHaveValue('Second private remarks');
  await next.getByRole('checkbox').check();
  await next.getByRole('button', { name: 'Save private draft' }).click();
  await stale.getByRole('link', { name: 'View saved draft version 2' }).click();
  await expect(stale.getByRole('region', { name: 'Draft version 2' }).getByText('Second private remarks', { exact: true })).toBeVisible();
  await stale.getByRole('link', { name: 'Earlier draft version' }).click();
  await expect(stale.getByText('<em>Initial written remarks</em>', { exact: true })).toBeVisible();

  await test.step('An exact historical draft never presents the newly edited learner name as saved', async () => {
    const profile = await context.newPage();
    const profilePath = orchard + '/students/' + student;
    const originalName = 'Synthetic Learner';
    const updatedName = 'Renamed Report Fixture Learner';
    const editor = profile.getByRole('form', { name: 'Edit display name' });
    const nameField = editor.getByLabel('Student display name', { exact: true });
    try {
      await profile.goto(profilePath);
      await expect(nameField).toHaveValue(originalName);
      await nameField.fill(updatedName);
      await editor.getByRole('button', { name: 'Save display name' }).click();
      await expect(editor.getByRole('status')).toHaveText('Display name saved.');
      await expect(profile.getByRole('heading', { name: updatedName, exact: true })).toBeVisible();

      // Use fresh document requests, not a client-prefetched or earlier visited snapshot.
      await stale.goto(path);
      await expect(stale.getByText(updatedName + ' · Grade 1 · Section A · Fixture report term', { exact: true })).toBeVisible();
      await expect(stale.getByText(/^Term dates:/)).toBeVisible();
      await stale.goto(path + '?version=1');
      await expect(stale.getByText('Read-only saved draft. The details below are as recorded in this version.', { exact: true })).toBeVisible();
      const saved = stale.getByRole('region', { name: 'Draft version 1', exact: true });
      await expect(saved.getByText('Synthetic scoped learner · Grade 1 · Section A', { exact: true })).toBeVisible();
      await expect(saved.getByText('<em>Initial written remarks</em>', { exact: true })).toBeVisible();
      await expect(stale.getByText(updatedName, { exact: false })).toHaveCount(0);
      await expect(stale.getByText(/^Term dates:/)).toHaveCount(0);
      await expect(stale.getByRole('button', { name: 'Save private draft' })).toHaveCount(0);
    } finally {
      try {
        await profile.goto(profilePath);
        await expect(nameField).toBeEnabled();
        if (await nameField.inputValue() === updatedName) {
          await nameField.fill(originalName);
          await editor.getByRole('button', { name: 'Save display name' }).click();
          await expect(editor.getByRole('status')).toHaveText('Display name saved.');
        }
        await expect(profile.getByRole('heading', { name: originalName, exact: true })).toBeVisible();
      } finally {
        await profile.close();
      }
    }
  });
});

test('assigned drafter is blocked outside the exact target and cannot remove existing principal remarks', async ({ page, request }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  const before = await (await request.get(stats)).json();
  expect((await page.goto(assigned.replace(instructorStudent, student)))?.status()).toBe(404);
  expect(await (await request.get(stats)).json()).toEqual(before);
  await page.goto(assigned);
  await expect(page.getByText('Protected principal note', { exact: true })).toBeVisible();
  await expect(page.getByText('This report card already contains principal remarks.')).toBeVisible();
  await expect(page.getByRole('textbox', { name: 'Principal remarks' })).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Save private draft' })).toBeDisabled();
  await expect(page.getByRole('button', { name: /Publish|Approve|Download/ })).toHaveCount(0);
});
