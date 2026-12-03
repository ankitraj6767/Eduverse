import { expect, test, type Page } from '@playwright/test';

const invoice = '67267979-9a9d-4362-b4c1-57851f3078ad';
const draft = '547c408c-1f24-415d-8b0d-cc8ecc2f9bb8';
const admin = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6/fees/invoices/';
const read = '/workspace/9fcae20e-72b9-49aa-8a9f-df6d53ff84c8/fees/invoices/';
const recorder = '/workspace/49efa843-4d15-469f-9706-ebccc9aaf2c4/fees/invoices/';
const reverser = '/workspace/8c40a1ba-c080-4b98-956d-ab474389934c/fees/invoices/';
const noAccess = '/workspace/e404c78e-20ad-4af8-9422-6f8ecddbf0b4/fees/invoices/';
const ledger = '/recorded-payments';

async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}
async function enter(page: Page, amount: string) {
  const form = page.getByRole('form', {name: 'Record money already received'});
  await form.getByLabel('Amount received (KWD)').fill(amount);
  await form.getByLabel('Received date (school local)').fill('2026-11-26');
  await form.getByLabel('Received by').selectOption('CASH');
  return form;
}
test('issued invoice alone exposes private ledger; read, recording and reversal grants are distinct', async ({ page }) => {
  await login(page);
  await page.goto(admin + draft);
  await expect(page.getByRole('link', {name: 'Recorded payments'})).toHaveCount(0);
  expect((await page.goto(admin + draft + ledger))?.status()).toBe(404);
  expect((await page.goto(noAccess + invoice + ledger))?.status()).toBe(404);
  await page.goto(read + invoice);
  await page.getByRole('link', {name: 'Recorded payments'}).click();
  await expect(page.getByRole('heading', {name: 'Recorded fee payments'})).toBeVisible();
  await expect(page.getByRole('form', {name: 'Record money already received'})).toHaveCount(0);
  await page.goto(reverser + invoice + ledger);
  await expect(page.getByRole('form', {name: 'Record money already received'})).toHaveCount(0);
  await page.goto(recorder + invoice + ledger);
  const form = await enter(page, '0.125');
  await form.getByLabel('I confirm this money was already received').check();
  await form.getByRole('button', {name: 'Record received payment'}).click();
  await expect(form.getByRole('status')).toContainText('No money was moved');
  await expect(page.getByText('Reverse ledger entry')).toHaveCount(0);
});
test('lost create result retries same operation after reload; reversal restores exact balance without refund', async ({ page }) => {
  await login(page);
  await page.setViewportSize({width: 320, height: 790});
  await page.goto(admin + invoice + ledger);
  let form = await enter(page, '0.501');
  await form.getByRole('button', {name: 'Record received payment'}).click();
  await expect(page.getByText('No recorded receipts')).toBeVisible();
  await form.getByLabel('I confirm this money was already received').check();
  await form.getByRole('button', {name: 'Record received payment'}).click();
  await expect(form.getByRole('alert')).toContainText('could not be confirmed');
  await page.getByRole('link', {name: 'Refresh ledger'}).click();
  await expect(form.getByText('An attempt for this invoice is still open')).toBeVisible();
  await expect(page.getByRole('region', {name: 'Invoice balance'}).getByText('KWD 0.733')).toBeVisible();
  form = await enter(page, '0.501');
  await form.getByLabel('I confirm this money was already received').check();
  await form.getByRole('button', {name: 'Record received payment'}).click();
  await expect(form.getByRole('status')).toContainText('Previously recorded');
  await expect(page.getByRole('region', {name: 'Recorded receipts'}).getByRole('listitem')).toHaveCount(1);
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  await expect(page.getByText('must-not-leak-account-value')).toHaveCount(0);
  await page.getByText('Reverse ledger entry', {exact: true}).click();
  const reverse = page.getByRole('form', {name: 'Reverse this recorded payment'});
  await reverse.getByLabel('Reason (no personal or bank details)').fill('Duplicate offline entry');
  await reverse.getByRole('button', {name: 'Confirm ledger reversal'}).click();
  await expect(page.getByRole('region', {name: 'Invoice balance'}).getByText('KWD 0.733')).toBeVisible();
  await reverse.getByLabel('I understand this reversal does not send a refund.').check();
  await reverse.getByRole('button', {name: 'Confirm ledger reversal'}).click();
  await expect(page.getByText('Reversed in the ledger. No refund sent.')).toBeVisible();
  await expect(page.getByRole('region', {name: 'Recorded receipts'}).getByRole('listitem')).toHaveCount(1);
  await expect(page.getByRole('region', {name: 'Invoice balance'}).getByText('KWD 0.000')).toBeVisible();
});

test('stale reversal checks only its receipt and the same reference cannot cross schools', async ({ page, context }) => {
  await login(page);
  const exactLedger = admin + invoice + ledger;
  await page.goto(exactLedger);
  const record = await enter(page, '0.037');
  await record.getByLabel('I confirm this money was already received').check();
  await record.getByRole('button', {name: 'Record received payment'}).click();
  const saved = record.getByRole('status');
  await expect(saved).toContainText('No money was moved');
  const receipt = (await saved.textContent())?.match(/RCPT-[0-9A-F]{32}/)?.[0] ?? '';
  expect(receipt).not.toBe('');

  const stale = await context.newPage();
  await stale.goto(exactLedger);
  async function review(tab: Page, reason: string) {
    const row = tab.getByRole('region', {name: 'Recorded receipts'})
      .getByRole('listitem').filter({has: tab.getByRole('heading', {name: receipt, exact: true})});
    await row.getByText('Reverse ledger entry', {exact: true}).click();
    const form = row.getByRole('form', {name: 'Reverse this recorded payment'});
    await form.getByLabel('Reason (no personal or bank details)').fill(reason);
    await form.getByLabel('I understand this reversal does not send a refund.').check();
    return form;
  }

  const delayed = await review(stale, 'Stale synthetic reason');
  const confirmed = await review(page, 'Confirmed synthetic reason');
  const closed = page.getByRole('region', {name: 'Recorded receipts'})
    .getByRole('listitem').filter({has: page.getByRole('heading', {name: receipt, exact: true})});
  await confirmed.getByRole('button', {name: 'Confirm ledger reversal'}).click();
  await expect(closed.getByText('Reversed in the ledger. No refund sent.', {exact: true})).toBeVisible();
  await delayed.getByRole('button', {name: 'Confirm ledger reversal'}).click();
  await expect(delayed.getByRole('alert')).toContainText('already has a different reversal');
  await expect(delayed.getByRole('button', {name: 'Confirm ledger reversal'})).toBeDisabled();

  const exact = exactLedger + '/check/' + receipt;
  const check = delayed.getByRole('link', {name: 'Check reversal status'});
  await expect(check).toHaveAttribute('href', exact);
  await check.click();
  await expect(stale).toHaveURL(exact);
  const verified = stale.getByRole('region', {name: 'Current reversal status'});
  await expect(verified.getByText(receipt, {exact: true})).toBeVisible();
  await expect(verified.getByText('Reversed in the ledger.', {exact: true})).toBeVisible();
  await expect(verified.getByText('not a confirmation of any earlier attempt', {exact: false})).toBeVisible();
  await expect(verified.getByText('Stale synthetic reason', {exact: false})).toHaveCount(0);
  await expect(stale.getByRole('form', {name: 'Reverse this recorded payment'})).toHaveCount(0);

  // An authorized school with its own issued invoice uses the same fixture
  // invoice identifier; only the receipt belongs to the original school.
  const otherLedger = read + invoice + ledger;
  expect((await stale.goto(otherLedger))?.status()).toBe(200);
  await expect(stale.getByRole('heading', {name: 'Recorded fee payments'})).toBeVisible();
  expect((await stale.goto(otherLedger + '/check/' + receipt))?.status()).toBe(404);
  await expect(stale.getByRole('region', {name: 'Current reversal status'})).toHaveCount(0);
  await expect(stale.getByText(receipt, {exact: true})).toHaveCount(0);
  await expect(stale.getByRole('link', {name: 'Check this receipt again'})).toHaveCount(0);
  await stale.close();
});
