import { expect, test } from '@playwright/test';

const guardianSchool = '/workspace/e404c78e-20ad-4af8-9422-6f8ecddbf0b4';
const staffSchool = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const profile = staffSchool + '/students/2549d821-b379-45b5-8185-b5037e7d7b74';
const unauthorizedSchool = '/workspace/2c9d2b50-470c-4f90-aa3b-eec3af34f59e';

async function signIn(page: import('@playwright/test').Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

test('guardian workspace shows only linked names and denies access to school-wide records', async ({ page }) => {
  await page.goto(guardianSchool + '/my-children');
  await expect(page).toHaveURL(/\/workspace$/);
  await signIn(page);
  await page.getByRole('link', { name: /Cedar Guardian School/ }).click();
  await expect(page.getByRole('link', { name: 'Academic setup' })).toHaveCount(0);
  await expect(page.getByRole('region', { name: 'Student records table' })).toHaveCount(0);
  await page.getByRole('link', { name: 'My children' }).click();
  await expect(page.getByRole('heading', { name: 'My children' })).toBeVisible();
  await expect(page.getByText('Linked Fixture Student 24', { exact: true })).toBeVisible();
  await expect(page.getByText('Linked Fixture Student 25', { exact: true })).toHaveCount(0);
  const previousChild = 'a9c491b1-c320-46bd-940b-000000000024';
  const childId = 'a9c491b1-c320-46bd-940b-000000000025';
  await page.getByRole('link', { name: 'Next page' }).click();
  const linked = page.getByRole('region', { name: 'Linked students', exact: true });
  await expect(linked.getByRole('listitem')).toHaveCount(1);
  const child = linked.getByRole('listitem').filter({ hasText: 'Linked Fixture Student 25' });
  await expect(child.getByText('Linked Fixture Student 25', { exact: true })).toBeVisible();
  await expect(linked.getByText('Linked Fixture Student 24', { exact: true })).toHaveCount(0);
  // A name-bearing link is allowed only for the separately guarded release list,
  // not the student's private record, staff directory, or another child's page.
  await expect(page.getByRole('link', { name: /Linked Fixture Student/ })).toHaveCount(1);
  await expect(child.getByRole('link')).toHaveCount(1);
  const reports = child.getByRole('link', { name: 'View released reports for Linked Fixture Student 25', exact: true });
  await expect(reports).toHaveAttribute('href', guardianSchool + '/my-report-cards?' + new URLSearchParams({
    mode: 'children', child: childId, childAfter: previousChild,
  }));
  await expect(reports).toHaveAttribute('referrerpolicy', 'no-referrer');
  await expect(page.locator('a[href*="/students"]')).toHaveCount(0);
  await expect(page.getByText('omitted')).toHaveCount(0);
  expect((await page.goto(guardianSchool + '/students/' + childId))?.status()).toBe(404);
  expect((await page.goto(guardianSchool + '/academics'))?.status()).toBe(404);
  expect((await page.goto(unauthorizedSchool + '/my-children'))?.status()).toBe(404);
});

test('staff can issue one private guardian code and explicitly revoke access', async ({ page }) => {
  await signIn(page);
  expect((await page.goto(guardianSchool + '/students/2549d821-b379-45b5-8185-b5037e7d7b74/guardians'))?.status()).toBe(404);
  await page.goto(profile);
  await page.getByRole('link', { name: 'Guardian access' }).click();
  await expect(page.getByRole('heading', { name: 'Guardian access' })).toBeVisible();
  const issue = page.getByRole('form', { name: 'Issue guardian invitation' });
  await issue.getByLabel('Verified account email').fill('fixture.verified@example.test');
  await issue.getByRole('button', { name: 'Create invitation' }).click();
  await expect(page.getByLabel('Private invitation code')).toHaveValue('T'.repeat(43));
  expect(page.url()).not.toContain('T'.repeat(43));
  const pending = page.getByRole('form', { name: 'Revoke pending guardian invitation' });
  await pending.getByLabel('Confirm revoking this pending invitation').check();
  await pending.getByRole('button', { name: 'Revoke invitation' }).click();
  await expect(page.getByText('Pending invitation revoked.')).toBeVisible();
  await expect(page.getByLabel('Private invitation code')).toHaveCount(0);
  await page.getByText('Revoke access', { exact: true }).click();
  const revoke = page.getByRole('form', { name: 'Revoke guardian fixture-guardian-account' });
  await revoke.getByRole('button', { name: 'Confirm revoke' }).click();
  await expect(page.getByText('fixture-guardian-account', { exact: true })).toBeVisible();
  await revoke.getByLabel('Confirm removing this guardian’s access').check();
  await revoke.getByRole('button', { name: 'Confirm revoke' }).click();
  await expect(page.getByText('No active guardian accounts are listed on this page.')).toBeVisible();
});
