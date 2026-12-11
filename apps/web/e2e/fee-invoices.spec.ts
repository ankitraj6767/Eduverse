import { expect, test, type Page } from '@playwright/test';

const admin = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const readOnly = '/workspace/9fcae20e-72b9-49aa-8a9f-df6d53ff84c8';
const invoiceId = '35f545da-a4d1-4238-89e9-52d772b95ec2';
const unknownInvoiceId = 'ad130fac-c153-4ed5-ac53-014a724de2e3';
const planId = 'bb837545-7105-4d4b-a545-68c045886174';
const learners = 'CASE-1 · Synthetic Learner';

async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

test('fee readers cannot generate drafts and unprivileged users cannot browse staff invoices', async ({ page }) => {
  await page.goto(admin + '/fees/invoices');
  await expect(page).toHaveURL(/\/workspace$/);
  await login(page);
  const unprivileged = '/workspace/e404c78e-20ad-4af8-9422-6f8ecddbf0b4';
  expect((await page.goto(unprivileged + '/fees/invoices'))?.status()).toBe(404);
  await page.goto(readOnly + '/fees/invoices');
  await expect(page.getByRole('heading', { name: 'School invoices' })).toBeVisible();
  await expect(page.getByRole('link', { name: 'Generate invoice draft' })).toHaveCount(0);
  expect((await page.goto(readOnly + '/fees/invoices/new'))?.status()).toBe(404);
});

test('staff generates once and issues separately; family sees only the issued linked invoice', async ({ page, context, browser }) => {
  await login(page);
  const familyContext = await browser.newContext({ baseURL: new URL(page.url()).origin });
  await familyContext.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  const family = await familyContext.newPage();
  await login(family);
  await family.goto(admin);
  await expect(family.getByRole('link', { name: 'Fee plans' })).toHaveCount(0);
  await family.getByRole('link', { name: 'My invoices' }).click();
  await expect(family.getByText('No issued invoices are available', { exact: false })).toBeVisible();
  expect((await family.goto(admin + '/my-invoices/' + invoiceId))?.status()).toBe(404);
  expect((await family.goto(admin + '/fees/invoices'))?.status()).toBe(404);

  await page.goto(admin + '/fees');
  await page.getByRole('link', { name: 'School invoices' }).click();
  await page.getByRole('link', { name: 'Generate invoice draft' }).click();
  await page.getByRole('link', { name: 'Select plan Fixture Published Invoice Plan' }).click();
  const gen = page.getByRole('form', { name: 'Generate invoice draft' });
  await gen.getByLabel('Student', { exact: true }).selectOption({ label: learners });
  await gen.getByLabel('I confirm the selected student and fee plan.').check();
  await gen.getByRole('button', { name: 'Generate draft' }).click();
  await expect(page.getByRole('heading', { name: 'FEE-FIXTURE-01' })).toBeVisible();
  await expect(page.getByRole('cell', { name: 'KWD 1.234' })).toBeVisible();
  await expect(page.getByRole('region', { name: 'Invoice summary' }).getByText('Synthetic Learner · CASE-1')).toBeVisible();
  expect((await family.goto(admin + '/my-invoices/' + invoiceId))?.status()).toBe(404);

  const created = page.url();
  await page.goto(admin + '/fees/invoices/new?' + new URLSearchParams({ plan: planId }));
  await gen.getByLabel('Student', { exact: true }).selectOption({ label: learners });
  await gen.getByLabel('I confirm the selected student and fee plan.').check();
  await gen.getByRole('button', { name: 'Generate draft' }).click();
  await expect(page).toHaveURL(created);

  const stale = await context.newPage();
  await stale.goto(created);
  const issue = page.getByRole('form', { name: 'Issue invoice' });
  const delayed = stale.getByRole('form', { name: 'Issue invoice' });
  await issue.getByRole('button', { name: 'Issue to family portal' }).click();
  await expect(page.getByText('Staff draft', { exact: false })).toBeVisible();
  await issue.getByLabel('I confirm this invoice can be shown in the linked family portal.').check();
  await issue.getByRole('button', { name: 'Issue to family portal' }).click();
  await expect(page.getByRole('region', { name: 'Family portal visibility' }).getByRole('status')).toContainText('No notices were sent and no payment was charged');
  await delayed.getByLabel('I confirm this invoice can be shown in the linked family portal.').check();
  await delayed.getByRole('button', { name: 'Issue to family portal' }).click();
  await expect(stale.getByRole('region', { name: 'Family portal visibility' }).getByRole('alert')).toContainText('already issued or changed');
  await stale.getByRole('button', { name: 'Reload invoice' }).click();
  await expect(stale.getByText('This invoice has already been issued to the family portal.')).toBeVisible();

  await family.goto(admin + '/my-invoices');
  await family.getByRole('link', { name: 'View invoice FEE-FIXTURE-01' }).click();
  await expect(family.getByText('Synthetic Learner', { exact: false })).toBeVisible();
  await expect(family.getByRole('cell', { name: 'KWD 1.234' })).toBeVisible();
  expect(await family.content()).not.toContain('do-not-expose');
  await family.setViewportSize({ width: 320, height: 780 });
  expect(await family.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  expect((await family.goto(admin + '/my-invoices/' + unknownInvoiceId))?.status()).toBe(404);
  expect((await family.goto(readOnly + '/my-invoices/' + invoiceId))?.status()).toBe(404);
  await familyContext.close();
});


test('a staff fee reader keeps the exact unpaid issued invoice continuation through a partial read', async ({ page, request }) => {
  const list = readOnly + '/fees/invoices';
  const id = '67267979-9a9d-4362-b4c1-57851f3078ad';
  const control = 'http://127.0.0.1:8024/health/staff-invoice-continuation';
  const mode = (value: string) => request.post(control, { data: { mode: value } });
  expect((await mode('start')).ok()).toBeTruthy();
  try {
    await login(page);
    await page.goto(list);
    await expect(page.getByRole('heading', { name: 'School invoices' })).toBeVisible();
    await expect(page.getByRole('link', { name: 'Generate invoice draft' })).toHaveCount(0);
    const exact = page.getByRole('link', { name: 'View invoice OFFLINE-FIXTURE-01' });
    await expect(exact).toHaveCount(0);
    await page.getByRole('navigation', { name: 'Invoice pages' }).getByRole('link', { name: 'Next page' }).click();
    await expect(exact).toBeVisible();
    const continuation = new URL(page.url());
    const cursor = '10000000-0000-4000-a111-000000000024';
    expect(continuation.searchParams.get('after')).toBe(cursor);
    await exact.click();
    await expect(page.getByRole('heading', { name: 'OFFLINE-FIXTURE-01' })).toBeVisible();
    const summary = page.getByRole('region', { name: 'Invoice summary' });
    await expect(summary).toContainText('Issued to linked families');
    await expect(summary).toContainText('KWD 1.234');
    await expect(page.getByRole('form', { name: 'Issue invoice' })).toHaveCount(0);
    const back = page.getByRole('link', { name: 'Back to invoices' });
    expect(new URL((await back.getAttribute('href'))!, continuation).href).toBe(continuation.href);
    const selected = new URL(page.url());
    expect(selected.pathname).toBe(list + '/' + id);
    expect(selected.searchParams.get('after')).toBe(cursor);
    await back.click();
    await expect(page).toHaveURL(continuation.href);
    await expect(exact).toBeVisible();

    expect((await mode('partial')).ok()).toBeTruthy();
    await exact.click();
    await expect(page.getByRole('heading', { name: 'Invoice could not be verified' })).toBeVisible();
    await expect(page.getByText('KWD 1.234')).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'View source fee plan' })).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'Recorded payments' })).toHaveCount(0);
    await expect(page.getByRole('form', { name: 'Issue invoice' })).toHaveCount(0);
    const reload = page.getByRole('link', { name: 'Reload this invoice' });
    expect(new URL((await back.getAttribute('href'))!, continuation).href).toBe(continuation.href);
    expect(new URL((await reload.getAttribute('href'))!, selected).href).toBe(selected.href);
    expect((await mode('restore')).ok()).toBeTruthy();
    await reload.click();
    await expect(page.getByRole('heading', { name: 'OFFLINE-FIXTURE-01' })).toBeVisible();
    await expect(page).toHaveURL(selected.href);
    await back.click();
    await expect(page).toHaveURL(continuation.href);
    await expect(exact).toBeVisible();
    const evidence = await (await request.get(control)).json();
    expect(evidence.listCursors).toContain(cursor);
    expect(evidence.details).toBeGreaterThanOrEqual(3);
    expect(evidence.ledgerProbes).toBe(0);
    expect(evidence.writes).toBe(0);
  } finally {
    await mode('off');
  }
});
