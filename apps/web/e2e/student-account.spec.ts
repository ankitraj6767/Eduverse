import { expect, test } from '@playwright/test';

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const maple = '/workspace/343b14d5-3481-46e7-9c0c-3b00ec53d29c';
const record = orchard + '/students/2549d821-b379-45b5-8185-b5037e7d7b74';
const mapleRecord = maple + '/students/f3b262be-254c-47b0-a8a1-955d63ad944c';

test('authorized staff issue and revoke a private code and remove student access with confirmation', async ({ page }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  await page.goto(mapleRecord);
  await expect(page.getByRole('link', { name: 'Student account access' })).toHaveCount(0);
  expect((await page.goto(mapleRecord + '/account'))?.status()).toBe(404);

  await page.goto(record);
  await page.getByRole('link', { name: 'Student account access' }).click();
  await expect(page.getByText('A verified student account is linked.')).toBeVisible();
  await expect(page.getByText('Hidden staff-only contact')).toHaveCount(0);
  const invite = page.getByRole('form', { name: 'Create student account invitation' });
  await invite.getByLabel('Student’s verified sign-in email').fill('student.fixture@example.test');
  await invite.getByRole('button', { name: 'Create invitation' }).click();
  await expect(page.getByRole('button', { name: 'Reveal private code' })).toHaveCount(0);
  await invite.getByRole('checkbox').check();
  await invite.getByRole('button', { name: 'Create invitation' }).click();
  await expect(invite.getByRole('status')).toHaveText('Invitation created. No email was sent.');
  const code = page.getByLabel('Private student invitation code');
  await expect(code).toHaveCount(0);
  await page.getByRole('button', { name: 'Reveal private code' }).click();
  await expect(code).toHaveValue('S'.repeat(43));
  await expect(code).toBeFocused();
  await page.getByRole('button', { name: 'Hide code permanently' }).click();
  await expect(code).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Reveal private code' })).toHaveCount(0);
  const pending = page.getByRole('form', { name: 'Revoke pending student invitation' });
  await pending.getByRole('checkbox').check();
  await pending.getByRole('button', { name: 'Cancel pending invitation' }).click();
  await expect(page.getByText('Pending invitation revoked.')).toBeVisible();

  const active = page.getByRole('form', { name: 'Remove linked student account' });
  await active.getByRole('checkbox').check();
  await active.getByRole('button', { name: 'Remove student account access' }).click();
  await expect(page.getByText('Student workspace access was removed.')).toBeVisible();
  await page.reload();
  await expect(page.getByText('Student workspace access was removed.')).toBeVisible();
});
