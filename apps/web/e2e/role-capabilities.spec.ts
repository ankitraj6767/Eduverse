import { expect, test } from '@playwright/test';

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6/roles';
const maple = '/workspace/343b14d5-3481-46e7-9c0c-3b00ec53d29c/roles';
const catalogControl = 'http://127.0.0.1:8024/health/role-capabilities';

test('role editor uses tenant catalog groups and never drops a grant that becomes hidden', async ({ page, request }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();

  await page.goto(maple);
  await expect(page.getByRole('group', { name: 'Students and families', exact: true })).toBeVisible();
  await expect(page.getByRole('group', { name: 'Fees', exact: true })).toHaveCount(0);

  await page.goto(orchard);
  const create = page.getByRole('form', { name: 'Create a role' });
  const fees = create.getByRole('group', { name: 'Fees', exact: true });
  await create.getByLabel('Role name').fill('Invoice Scheduler');
  await fees.getByRole('checkbox', { name: 'Prepare and issue school fee invoices' }).check();
  await expect(create.getByText('1 of 32 permissions selected')).toBeVisible();
  await create.getByRole('button', { name: 'Create role' }).click();
  await expect(create.getByRole('status')).toHaveText('Role created.');

  await page.getByRole('link', { name: 'Edit Invoice Scheduler' }).click();
  const edit = page.getByRole('form', { name: 'Role details' });
  const invoicePermission = edit.getByRole('checkbox', { name: 'Prepare and issue school fee invoices' });
  await expect(invoicePermission).toBeChecked();
  await invoicePermission.uncheck();
  await edit.getByLabel('Role name').fill('Accidental Replacement');
  const editorUrl = page.url();
  expect((await request.post(catalogControl, { data: { invoiceCapabilityVisible: false } })).ok()).toBeTruthy();
  try {
    await edit.getByRole('button', { name: 'Save role' }).click();
    await expect(edit.getByRole('alert')).toHaveText('You do not have permission to save this role.');
    expect((await page.goto(editorUrl))?.status()).toBe(404);
    await page.goto(orchard);
    await expect(page.getByText('Invoice Scheduler', { exact: true })).toBeVisible();
    await expect(page.getByText('Includes permissions not available for you to delegate')).toBeVisible();
    await expect(page.getByRole('link', { name: 'Edit Invoice Scheduler' })).toHaveCount(0);
  } finally {
    await request.post(catalogControl, { data: { invoiceCapabilityVisible: true } });
  }

  await page.goto(editorUrl);
  await expect(edit.getByLabel('Role name')).toHaveValue('Invoice Scheduler');
  await expect(invoicePermission).toBeChecked();
});
