import { expect, test } from '@playwright/test';

const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const invoiceId = '0e719ba0-bfbd-404c-983c-3849bb98b18c';
const cursors = new URLSearchParams({ invoiceAfter: '1e55254a-d379-4297-8c57-85ff992588ac' });
const invoice = school + '/my-invoices/' + invoiceId;
const target = invoice + '?' + cursors;
const directory = school + '/my-invoices?' + new URLSearchParams({ after: cursors.get('invoiceAfter')! });
const control = 'http://127.0.0.1:8024/health/family-invoice-detail-recovery';
const receipts = 'http://127.0.0.1:8024/health/family-receipts';
const exact = (status: number) => ({ invoiceId, status, query: {} });

for (const [variant, status] of [['partial', 206], ['ranged', 200], ['wrong-media', 200]] as const) {
  test(`guardian invoice ${variant}: no record before an explicit same-invoice retry`, async ({ page, context, request }) => {
    const trace = async () => {
      const response = await request.get(control);
      expect(response.ok()).toBeTruthy();
      return response.json();
    };
    await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    await page.goto('/workspace');
    await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
    await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
    expect((await request.put(control, { data: { variant } })).ok()).toBeTruthy();
    try {
      expect((await request.post(receipts, { data: { scenario: 'receipts' } })).ok()).toBeTruthy();
      const unavailable = await page.goto(target);
      expect(unavailable?.headers()['cache-control']).toContain('no-store');
      const retry = page.getByRole('link', { name: 'Retry this invoice', exact: true });
      const notice = 'The invoice details could not be checked. Try again or return to My invoices.';
      await expect(page.getByRole('alert').and(page.getByText(notice, { exact: true }))).toHaveText(notice);
      await expect(retry).toHaveAttribute('href', target);
      await expect(page.getByRole('navigation', { name: 'Breadcrumb', exact: true })
        .getByRole('link', { name: 'My invoices', exact: true })).toHaveAttribute('href', directory);
      await expect(page.getByRole('region', { name: /Issued invoice|Installments|Invoice balance|Receipt history/ })).toHaveCount(0);
      await expect(page.getByRole('link', { name: 'View recorded fee receipts', exact: true })).toHaveCount(0);
      const body = await unavailable?.text();
      for (const text of ['FEE-RECEIPTS-01', 'Synthetic Receipt Learner', 'KWD 1.234', 'Fixture term fee'])
        expect(body).not.toContain(text);
      const first = { ...exact(status), variant };
      expect(await trace()).toEqual({ unavailable: true, details: [first], lists: 0, receipts: 0, writes: 0 });

      expect((await request.patch(control)).ok()).toBeTruthy();
      // Changing simulated upstream health cannot itself trigger another invoice read.
      await expect(retry).toBeVisible();
      expect(await trace()).toEqual({ unavailable: false, details: [first], lists: 0, receipts: 0, writes: 0 });
      await retry.click();
      await expect(page).toHaveURL((url) => url.pathname + url.search === target);
      const issued = page.getByRole('region', { name: 'Issued invoice', exact: true });
      await expect(page.getByRole('heading', { level: 1, name: 'FEE-RECEIPTS-01', exact: true })).toBeVisible();
      await expect(issued.getByText('Synthetic Receipt Learner', { exact: false })).toBeVisible();
      await expect(issued.getByText('KWD 1.234', { exact: false })).toBeVisible();
      await expect(issued.getByRole('link', { name: 'View recorded fee receipts', exact: true }))
        .toHaveAttribute('href', invoice + '/receipts?' + cursors);
      await expect(retry).toHaveCount(0);
      expect(await trace()).toEqual({ unavailable: false, details: [first, exact(200)], lists: 0, receipts: 0, writes: 0 });

      // A real denial for the same selected invoice is not made into a retry.
      expect((await request.post(receipts, { data: { scenario: 'unissued' } })).ok()).toBeTruthy();
      expect((await page.goto(target))?.status()).toBe(404);
      await expect(issued).toHaveCount(0);
      await expect(retry).toHaveCount(0);
      expect(await trace()).toEqual({ unavailable: false, details: [first, exact(200), exact(404)], lists: 0, receipts: 0, writes: 0 });
    } finally {
      expect((await request.delete(control)).ok()).toBeTruthy();
      expect((await request.post(receipts, { data: { scenario: 'inactive' } })).ok()).toBeTruthy();
    }
  });
}
