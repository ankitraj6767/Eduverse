import { expect, test } from '@playwright/test';

const school = '/workspace/7dca3aac-9850-4a0f-a905-623427775c4c/admissions';
const denied = '/workspace/9ae40675-e6bd-4fb5-a38e-e69230ebd6c2/admissions';

test('configure-only staff review and publish a validated immutable pipeline without case access', async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 780 });
  await page.goto(school + '/pipelines/new');
  await expect(page).toHaveURL(/\/workspace$/);
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  await page.goto(denied);
  await expect(page.getByRole('link', { name: 'New pipeline' })).toHaveCount(0);
  expect((await page.goto(denied + '/pipelines/new'))?.status()).toBe(404);

  await page.goto(school);
  await expect(page.getByRole('heading', { name: 'Admission cases' })).toHaveCount(0);
  expect((await page.goto(school + '/4b015a56-bceb-48ae-bdcd-536e529ee9e6'))?.status()).toBe(404);
  await page.goto(school);
  await page.getByRole('link', { name: 'New pipeline' }).click();
  await expect(page.getByRole('heading', { name: 'New admissions pipeline' })).toBeVisible();
  await page.getByLabel('Pipeline name', { exact: true }).fill('Fixture admission flow');
  const stage = (index: number) => page.getByRole('group', { name: 'Stage ' + index, exact: true });
  async function fill(index: number, name: string, key: string) {
    await stage(index).getByLabel('Stage name', { exact: true }).fill(name);
    await stage(index).getByLabel('Stage key', { exact: true }).fill(key);
  }
  await fill(1, 'Received', 'received');
  await fill(2, 'Approved', 'approved');
  await page.getByRole('button', { name: 'Add stage' }).click();
  await expect(stage(3).getByLabel('Stage name', { exact: true })).toBeFocused();
  await fill(3, 'Review', 'review');
  await page.getByRole('button', { name: 'Review pipeline' }).click();
  const validation = page.getByRole('form', { name: 'Build admission pipeline' }).getByRole('alert');
  await expect(validation).toContainText('reachable from the entry point');
  await expect(validation).toBeFocused();

  await page.getByRole('button', { name: 'Add transition' }).click();
  const second = page.getByRole('group', { name: 'Transition 2', exact: true });
  await second.getByLabel('From stage').selectOption({ label: 'Received (received)' });
  await second.getByLabel('To stage').selectOption({ label: 'Review (review)' });
  await page.getByRole('button', { name: 'Add transition' }).click();
  const third = page.getByRole('group', { name: 'Transition 3', exact: true });
  await third.getByLabel('From stage').selectOption({ label: 'Review (review)' });
  await third.getByLabel('To stage').selectOption({ label: 'Approved (approved)' });
  await stage(3).getByLabel('Stage key', { exact: true }).fill('staff-review');
  await expect(second.getByLabel('To stage')).not.toHaveValue('');
  await page.getByRole('button', { name: 'Review pipeline' }).click();
  await expect(page.getByRole('heading', { name: 'Review Fixture admission flow' })).toBeFocused();
  await expect(page.getByText('Review → Approved', { exact: true })).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  await page.getByRole('button', { name: 'Back to edit' }).click();
  await expect(page.getByLabel('Pipeline name', { exact: true })).toBeFocused();
  await expect(stage(3).getByLabel('Stage key', { exact: true })).toHaveValue('staff-review');
  await page.getByRole('button', { name: 'Review pipeline' }).click();

  await page.getByRole('button', { name: 'Publish pipeline' }).click();
  await expect(page.getByRole('heading', { name: 'Review Fixture admission flow' })).toBeVisible();
  await page.getByLabel('I understand this pipeline cannot be edited after publishing.').check();
  await page.getByRole('button', { name: 'Publish pipeline' }).click();
  await expect(page.getByRole('heading', { name: 'Fixture admission flow' })).toBeVisible();
  await expect(page.getByText('Review → Approved', { exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Publish pipeline' })).toHaveCount(0);
});
