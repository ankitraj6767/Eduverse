import { expect, test, type Page } from '@playwright/test';

const admin = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const readOnly = '/workspace/9fcae20e-72b9-49aa-8a9f-df6d53ff84c8';
const denied = '/workspace/18fb5383-c059-4782-b33f-052a73d8f850';
async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

test('fee-only readers see tenant-scoped schedules without academic lookups or write controls', async ({ page }) => {
  await page.goto(readOnly + '/fees');
  await expect(page).toHaveURL(/\/workspace$/);
  await login(page);
  expect((await page.goto(denied + '/fees'))?.status()).toBe(404);
  await page.goto(readOnly + '/fees');
  await expect(page.getByRole('link', { name: 'New fee plan' })).toHaveCount(0);
  expect((await page.goto(readOnly + '/fees/new'))?.status()).toBe(404);
  expect((await page.goto(admin + '/fees/6e2a470a-47d3-4dad-b966-459203471db7'))?.status()).toBe(404);
  await page.goto(readOnly + '/fees');
  await page.getByRole('link', { name: 'View Fixture Reader Plan' }).click();
  await expect(page.getByRole('cell', { name: 'JPY 150' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Publish fee plan' })).toHaveCount(0);
});

test('manager saves exact currency-minor amounts in an unpublished plan and handles stale publication', async ({ page, context }) => {
  await login(page);
  await page.goto(admin);
  await page.getByRole('link', { name: 'Fee plans' }).click();
  await page.getByRole('link', { name: 'New fee plan' }).click();
  await page.getByRole('link', { name: 'Select 2025–26' }).click();
  const form = page.getByRole('form', { name: 'Create fee plan' });
  await form.getByLabel('Fee plan name').fill('Fixture Quarterly Fees');
  await form.getByLabel('Class (optional)').selectOption({label: 'Grade 1 · A'});
  await form.getByLabel('Currency', { exact: true }).selectOption('KWD');
  const first = form.getByRole('group', { name: 'Installment 1', exact: true });
  await first.getByLabel('Installment name').fill('First term');
  await first.getByLabel('Amount', { exact: true }).fill('1.2344');
  await first.getByLabel('Due date').fill('2025-09-01');
  await form.getByLabel('I confirm this fee schedule is ready to create as an unpublished draft.').check();
  await form.getByRole('button', { name: 'Create fee plan draft' }).click();
  await expect(form.getByRole('alert')).toContainText('no more than 3 decimal places');
  await first.getByLabel('Amount', { exact: true }).fill('1.234');
  await form.getByRole('button', { name: 'Add installment' }).click();
  const second = form.getByRole('group', { name: 'Installment 2', exact: true });
  await expect(second.getByLabel('Installment name')).toBeFocused();
  await second.getByLabel('Installment name').fill('Second term');
  await second.getByLabel('Amount', { exact: true }).fill('0.100');
  await second.getByLabel('Due date').fill('2025-11-01');
  await expect(form.getByText('KWD 1.334', { exact: false })).toBeVisible();
  await form.getByRole('button', { name: 'Create fee plan draft' }).click();
  await expect(page.getByRole('heading', { name: 'Fixture Quarterly Fees' })).toBeVisible();
  await expect(page.getByRole('cell', { name: 'KWD 1.234' })).toBeVisible();
  await expect(page.getByRole('cell', { name: 'KWD 0.100' })).toBeVisible();
  await page.setViewportSize({width: 320, height: 780});
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);

  const other = await context.newPage();
  await other.goto(page.url());
  const publish = page.getByRole('form', { name: 'Fee plan publication' });
  const stale = other.getByRole('form', { name: 'Fee plan publication' });
  await publish.getByRole('button', { name: 'Publish fee plan' }).click();
  await expect(publish.getByText('Unpublished draft')).toBeVisible();
  await publish.getByLabel('I confirm this plan should be published for staff use.').check();
  await publish.getByRole('button', { name: 'Publish fee plan' }).click();
  await expect(publish.getByRole('status')).toContainText('No charges were issued');
  await stale.getByLabel('I confirm this plan should be published for staff use.').check();
  await stale.getByRole('button', { name: 'Publish fee plan' }).click();
  await expect(stale.getByRole('alert')).toContainText('Your change was not saved');
  await stale.getByRole('button', { name: 'Reload fee plan' }).click();
  await stale.getByLabel('I confirm this plan should be closed for staff use.').check();
  await stale.getByRole('button', { name: 'Close publication' }).click();
  await expect(stale.getByRole('status')).toContainText('No payments or charges were changed');
});
