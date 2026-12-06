import { expect, test, type BrowserContext, type Page } from '@playwright/test';

const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const invoiceId = '0e719ba0-bfbd-404c-983c-3849bb98b18c';
const history = school + '/my-invoices/' + invoiceId + '/receipts';
const trace = 'http://127.0.0.1:8024/health/family-receipts';
const recovery = 'http://127.0.0.1:8024/health/family-invoice-detail-recovery';
const after = '93be99a5-2978-4c3a-9d5a-000000000024';
const invoiceAfter = '1e55254a-d379-4297-8c57-85ff992588ac';
const recorded = 'RCPT-93BE99A529784C3A9D5A000000000025';
const reversed = 'RCPT-93BE99A529784C3A9D5A000000000002';
const query = (reference: string) => '?' + new URLSearchParams({ invoiceAfter, after, reference });
const status = (reference: string) => history + '/check' + query(reference);
const copy = (reference: string) => history + '/check/print' + query(reference);
const point = { invoiceId, after, limit: 1 };
const printLabel = 'Print this receipt copy';

async function signIn(page: Page, context: BrowserContext) {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await page.addInitScript(() => {
    window.print = () => document.documentElement.setAttribute('data-receipt-copy-printed', 'yes');
  });
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

test('guardian deliberately prints a fresh privacy-minimized copy of the exact recorded or reversed receipt', async ({ page, context, request }) => {
  await signIn(page, context);
  expect((await request.post(trace, { data: { scenario: 'receipts' } })).ok()).toBe(true);
  try {
    await page.goto(status(recorded));
    const open = page.getByRole('link', { name: 'Open print view for this receipt' });
    await expect(open).toHaveAttribute('href', copy(recorded));
    await open.focus();
    expect(await (await request.get(trace)).json()).toEqual([point]);
    const navigation = page.waitForResponse((res) => res.url().endsWith(copy(recorded))
      && res.request().isNavigationRequest() && res.request().resourceType() === 'document');
    await open.press('Enter');
    const response = await navigation;
    expect(response.status()).toBe(200);
    const directives = (response.headers()['cache-control'] ?? '').split(',').map((value) => value.trim().toLowerCase());
    expect(directives).toContain('no-store');
    if (test.info().config.metadata.receiptCopyRuntime === 'next-dev') {
      // Next's dev document renderer deliberately overrides the configured header.
      expect(directives).toEqual(['no-store']);
    } else {
      expect(directives.sort()).toEqual(['no-store', 'private']);
    }
    await expect(page.locator('meta[name="referrer"]')).toHaveAttribute('content', 'no-referrer');
    const body = page.getByRole('article', { name: 'Recorded receipt copy' });
    await expect(body.getByText(recorded, { exact: true })).toBeVisible();
    await expect(body.getByText('Recorded', { exact: true })).toBeVisible();
    await expect(body.getByText('KWD 0.020', { exact: true })).toBeVisible();
    await expect(body.getByText('FEE-RECEIPTS-01', { exact: true })).toBeVisible();
    await expect(body.getByText(/not a tax receipt or bank confirmation/)).toBeVisible();
    await expect(page.getByRole('link', { name: 'Back to this receipt status' })).toHaveAttribute('href', status(recorded));
    const html = await response.text();
    for (const value of [reversed, 'KWD 0.754', 'Synthetic Receipt Learner', 'do-not-display-receipt-fixture'])
      expect(html).not.toContain(value);
    expect(await (await request.get(trace)).json()).toEqual([point, point]);
    const print = page.getByRole('button', { name: printLabel });
    await expect(print).toBeEnabled();
    await expect(page.locator('html')).not.toHaveAttribute('data-receipt-copy-printed', 'yes');
    await print.click();
    await expect(page.locator('html')).toHaveAttribute('data-receipt-copy-printed', 'yes');
    await page.emulateMedia({ media: 'print' });
    await expect(print).toBeHidden();
    await expect(body).toBeVisible();
    await page.emulateMedia({ media: 'screen' });
    expect(await (await request.get(trace)).json()).toEqual([point, point]);

    await page.goto(status(reversed));
    await open.click();
    await expect(page).toHaveURL(copy(reversed));
    await expect(body.getByText(reversed, { exact: true })).toBeVisible();
    await expect(body.getByText('Reversed', { exact: true })).toBeVisible();
    await expect(body.getByText(/does not show whether a refund was issued/)).toBeVisible();
    await expect(body.getByText(recorded, { exact: true })).toHaveCount(0);
    await expect(page.locator('html')).not.toHaveAttribute('data-receipt-copy-printed', 'yes');
    expect((await (await request.get(trace)).json()).slice(-2)).toEqual(
      Array.from({ length: 2 }, () => ({ invoiceId, after: '93be99a5-2978-4c3a-9d5a-000000000001', limit: 1 })));
  } finally {
    await request.post(trace, { data: { scenario: 'inactive' } });
  }
});

test('guardian receipt copy stays concealed on partial proof or revocation, with one explicit exact retry', async ({ page, context, request }) => {
  await signIn(page, context);
  expect((await request.post(trace, { data: { scenario: 'receipts' } })).ok()).toBe(true);
  const article = page.getByRole('article', { name: 'Recorded receipt copy' });
  const print = page.getByRole('button', { name: printLabel });
  const retry = page.getByRole('link', { name: 'Check this receipt again' });
  try {
    for (const target of ['invoice', 'point']) {
      expect((await request.put(recovery, { data: { target, variant: 'partial' } })).ok()).toBe(true);
      const response = await page.goto(copy(recorded));
      expect(response?.headers()['cache-control']).toContain('no-store');
      await expect(page.getByRole('status')).toHaveText('The receipt could not be verified. No printable details are shown.');
      await expect(article).toHaveCount(0);
      await expect(print).toHaveCount(0);
      await expect(retry).toHaveAttribute('href', copy(recorded));
      expect(await response?.text()).not.toContain('KWD 0.020');
      const blocked = await (await request.get(recovery)).json();
      expect(blocked.receipts).toBe(target === 'invoice' ? 0 : 1);
      expect(blocked.writes).toBe(0);
    }
    expect((await request.patch(recovery)).ok()).toBe(true);
    await retry.click();
    await expect(article).toContainText(recorded);
    await expect(print).toBeEnabled();
    expect((await (await request.get(recovery)).json()).receipts).toBe(2);
    expect((await (await request.get(recovery)).json()).writes).toBe(0);

    const forbidden = await context.request.get(copy(recorded) + '&child=forged');
    expect(forbidden.status()).toBe(404);
    expect((await (await request.get(recovery)).json()).receipts).toBe(2);

    expect((await request.post(trace, { data: { scenario: 'revoked' } })).ok()).toBe(true);
    const concealed = await page.evaluate(() => {
      window.dispatchEvent(new PageTransitionEvent('pagehide', { persisted: true }));
      const content = document.getElementById('content') as HTMLElement;
      return content.hidden && content.inert;
    });
    expect(concealed).toBe(true);
    await expect(article).toBeHidden();
    await expect(print).toBeHidden();
    const freshDenial = page.waitForResponse((res) => res.url().endsWith(copy(recorded)) && res.status() === 404);
    await page.evaluate(() => window.dispatchEvent(new PageTransitionEvent('pageshow', { persisted: true })));
    const denied = await freshDenial;
    await expect(article).toHaveCount(0);
    await expect(print).toHaveCount(0);
    expect(await denied.text()).not.toContain('KWD 0.020');
    expect(await (await request.get(trace)).json()).toEqual([]);
  } finally {
    await request.delete(recovery);
    await request.post(trace, { data: { scenario: 'inactive' } });
  }
});
