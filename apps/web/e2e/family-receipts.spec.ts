import { expect as standardExpect, test, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 120_000 });
const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const foreignSchool = '/workspace/9fcae20e-72b9-49aa-8a9f-df6d53ff84c8';
const invoiceId = '0e719ba0-bfbd-404c-983c-3849bb98b18c';
const invoice = school + '/my-invoices/' + invoiceId;
const path = invoice + '/receipts';
const trace = 'http://127.0.0.1:8024/health/family-receipts';

async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}
test('linked family explicitly opens receipts, sees exact minor units, local dates, reversals and bounded pagination', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  expect((await request.post(trace, { data: { scenario: 'receipts' } })).ok()).toBeTruthy();
  try {
    await page.goto(invoice);
    const open = page.getByRole('link', { name: 'View recorded fee receipts' });
    await expect(open).toBeVisible();
    await open.focus();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await open.press('Enter');
    await expect(page.getByRole('heading', { name: 'Recorded fee receipts' })).toBeVisible();
    const balance = page.getByRole('region', { name: 'Invoice balance' });
    await expect(balance.getByText('KWD 1.234', { exact: true })).toBeVisible();
    await expect(balance.getByText('KWD 0.480', { exact: true })).toBeVisible();
    await expect(balance.getByText('KWD 0.754', { exact: true })).toBeVisible();
    const history = page.getByRole('region', { name: 'Receipt history' });
    await expect(history.getByRole('listitem')).toHaveCount(24);
    await expect(history.getByText('Reversed', { exact: true })).toBeVisible();
    await expect(history.locator('time').first()).toHaveAttribute('datetime', '2026-11-26');
    await expect(history.getByText('Bank transfer', { exact: true }).first()).toBeVisible();
    expect(await page.content()).not.toContain('do-not-display-receipt-fixture');
    expect(await page.getByRole('button', { name: /pay|refund|reverse/i }).count()).toBe(0);
    await page.setViewportSize({ width: 320, height: 780 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
    await page.getByRole('link', { name: 'Next receipt page' }).click();
    await expect(history.getByRole('listitem')).toHaveCount(1);
    await expect(history.getByRole('link', { name: 'Next receipt page' })).toHaveCount(0);
    const final = await (await request.get(trace)).json();
    expect(final).toEqual([{ invoiceId, after: '', limit: 25 }, { invoiceId, after: '93be99a5-2978-4c3a-9d5a-000000000024', limit: 25 }]);
    expect((await page.goto(path))?.headers()['cache-control']).toContain('no-store');
    expect((await request.post(trace, { data: { scenario: 'revoked' } })).ok()).toBeTruthy();
    expect((await page.reload())?.status()).toBe(404);
    await expect(history).toHaveCount(0);
  } finally { await request.post(trace, { data: { scenario: 'inactive' } }); }
});

test('an unlinked, foreign, unissued or anonymous invoice cannot open stored receipts', async ({ page, context, browser, baseURL, request }) => {
  await page.goto(path);
  await expect(page).toHaveURL(/\/workspace$/);
  await login(page);
  expect((await request.post(trace, { data: { scenario: 'receipts' } })).ok()).toBeTruthy();
  const guardian = await browser.newContext({ baseURL });
  try {
    expect((await page.goto(path))?.status()).toBe(404);
    await guardian.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const view = await guardian.newPage();
    await login(view);
    expect((await view.goto(path + '?after=malformed'))?.status()).toBe(404);
    expect((await view.goto(path.replace(invoiceId, '11e719ba-bfbd-404c-983c-3849bb98b18c')))?.status()).toBe(404);
    expect((await view.goto(path.replace(school, foreignSchool)))?.status()).toBe(404);
    expect((await request.post(trace, { data: { scenario: 'unissued' } })).ok()).toBeTruthy();
    expect((await view.goto(path))?.status()).toBe(404);
    expect(await (await request.get(trace)).json()).toEqual([]);
    expect((await request.post(trace, { data: { scenario: 'empty' } })).ok()).toBeTruthy();
    await view.goto(path);
    await expect(view.getByText('No receipts have been recorded for this invoice.')).toBeVisible();
  } finally {
    await request.post(trace, { data: { scenario: 'inactive' } });
    await guardian.close();
  }
});

test('guardian retries the exact unavailable invoice details without losing invoice list position', async ({ page, context, request }) => {
  const control = 'http://127.0.0.1:8024/health/family-invoice-detail-recovery';
  const cursor = '1e55254a-d379-4297-8c57-85ff992588ac';
  const cursorQuery = '?' + new URLSearchParams({ invoiceAfter: cursor });
  const target = invoice + cursorQuery;
  const directory = school + '/my-invoices?' + new URLSearchParams({ after: cursor });
  const readTrace = async () => {
    const response = await request.get(control);
    expect(response.ok()).toBeTruthy();
    return response.json();
  };
  const exact = (status: number) => ({ invoiceId, status, query: {} });

  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  expect((await request.put(control)).ok()).toBeTruthy();
  try {
    expect((await request.post(trace, { data: { scenario: 'unissued' } })).ok()).toBeTruthy();
    expect((await page.goto(target))?.status()).toBe(404);
    await expect(page.getByRole('link', { name: 'Retry this invoice', exact: true })).toHaveCount(0);
    expect(await readTrace()).toEqual({ unavailable: true, details: [exact(404)], lists: 0, receipts: 0, writes: 0 });

    expect((await request.post(trace, { data: { scenario: 'receipts' } })).ok()).toBeTruthy();
    const outage = await page.goto(target);
    expect(outage?.headers()['cache-control']).toContain('no-store');
    const neutral = page.getByRole('region', { name: 'Invoice details are temporarily unavailable', exact: true });
    await expect(neutral.getByRole('alert')).toHaveText('The invoice details could not be checked. Try again or return to My invoices.');
    const retry = neutral.getByRole('link', { name: 'Retry this invoice', exact: true });
    await expect(retry).toHaveAttribute('href', target);
    await expect(page.getByRole('navigation', { name: 'Breadcrumb', exact: true })
      .getByRole('link', { name: 'My invoices', exact: true })).toHaveAttribute('href', directory);
    await expect(page.getByRole('region', { name: /Issued invoice|Installments|Invoice balance|Receipt history/ })).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'View recorded fee receipts', exact: true })).toHaveCount(0);
    const body = await outage?.text();
    for (const canary of ['Synthetic Receipt Learner', 'FEE-RECEIPTS-01', 'KWD 1.234', 'Fixture term fee', 'Private invoice fixture availability reason'])
      expect(body).not.toContain(canary);
    expect(await readTrace()).toEqual({ unavailable: true, details: [exact(404), exact(503)], lists: 0, receipts: 0, writes: 0 });

    expect((await request.patch(control)).ok()).toBeTruthy();
    await retry.click();
    await expect(page).toHaveURL((url) => url.pathname + url.search === target);
    await expect(page.getByRole('heading', { level: 1, name: 'FEE-RECEIPTS-01', exact: true })).toBeVisible();
    const issued = page.getByRole('region', { name: 'Issued invoice', exact: true });
    await expect(issued.getByText('Synthetic Receipt Learner', { exact: false })).toBeVisible();
    await expect(issued.getByText('KWD 1.234', { exact: false })).toBeVisible();
    await expect(issued.getByRole('link', { name: 'View recorded fee receipts', exact: true })).toHaveAttribute('href', path + cursorQuery);
    await expect(retry).toHaveCount(0);
    expect(await readTrace()).toEqual({ unavailable: false, details: [exact(404), exact(503), exact(200)], lists: 0, receipts: 0, writes: 0 });
  } finally {
    expect((await request.delete(control)).ok()).toBeTruthy();
    expect((await request.post(trace, { data: { scenario: 'inactive' } })).ok()).toBeTruthy();
  }
});

test('guardian enters a full reference and checks one bank-independent recorded receipt without paging the ledger', async ({ page, context, request }) => {
  const last = 'RCPT-93BE99A529784C3A9D5A000000000025';
  const reversed = 'RCPT-93BE99A529784C3A9D5A000000000002';
  const missing = 'RCPT-93BE99A529784C3A9D5A000000000000';
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  expect((await request.post(trace, { data: { scenario: 'receipts' } })).ok()).toBeTruthy();
  const select = (reference: string) => path + '/check?' + new URLSearchParams({ reference });
  try {
    await page.goto(path);
    await page.getByText('Find a receipt on this invoice by reference', { exact: true }).click();
    const form = page.getByRole('form', { name: 'Find recorded receipt by reference' });
    await form.getByLabel('Receipt reference').fill(last);
    expect(await (await request.get(trace)).json()).toEqual([{ invoiceId, after: '', limit: 25 }]);
    await form.getByRole('button', { name: 'Check recorded receipt status', exact: true }).click();
    await expect(page).toHaveURL(select(last));
    const result = page.getByRole('region', { name: 'Current receipt status' });
    await expect(result.getByText(last, { exact: true })).toBeVisible();
    await expect(result.getByText('Recorded', { exact: true })).toBeVisible();
    await expect(result.getByText('KWD 0.020', { exact: true })).toBeVisible();
    await expect(page.getByRole('region', { name: 'Invoice balance' })).toHaveCount(0);
    expect(await (await request.get(trace)).json()).toEqual([
      { invoiceId, after: '', limit: 25 }, { invoiceId, after: '93be99a5-2978-4c3a-9d5a-000000000024', limit: 1 },
    ]);
    await page.setViewportSize({ width: 320, height: 760 });
    const viewport = await page.evaluate(() => {
      const root = document.documentElement;
      const width = root.scrollWidth;
      if (width === 320) return { width };

      // Only fixed categories and numeric geometry. Never capture receipt content or URLs.
      const selectors = {
        masthead: '.page-shell > .masthead',
        main: 'main.workspace-main',
        breadcrumb: 'main > .breadcrumb',
        receipt: 'main > section[aria-labelledby="exact-receipt-status"]',
        receiptFields: 'section[aria-labelledby="exact-receipt-status"] dl > div',
        receiptActions: 'section[aria-labelledby="exact-receipt-status"] > a.button',
        devChrome: 'nextjs-portal',
      };
      const categories = Object.fromEntries(Object.entries(selectors).map(([category, selector]) => {
        const elements = Array.from(document.querySelectorAll(selector));
        const bounds = elements.map((element) => element.getBoundingClientRect());
        return [category, {
          count: elements.length,
          leftOverhangPx: Math.ceil(Math.max(0, ...bounds.map(({ left }) => -left))),
          rightOverhangPx: Math.ceil(Math.max(0, ...bounds.map(({ right }) => right - root.clientWidth))),
          internalOverflowPx: Math.max(0, ...elements.map((element) => element.scrollWidth - element.clientWidth)),
        }];
      }));
      return { width, geometry: { viewportPx: window.innerWidth, clientPx: root.clientWidth, scrollLeftPx: root.scrollLeft, categories } };
    });
    expect(viewport.width, viewport.geometry ? 'Receipt viewport geometry: ' + JSON.stringify(viewport.geometry) : undefined).toBe(320);

    const reply = await page.goto(select(reversed));
    expect(reply?.headers()['cache-control']).toContain('no-store');
    await expect(result.getByText('Reversed', { exact: true })).toBeVisible();
    await expect(result.getByText(/does not show whether a refund was issued/)).toBeVisible();
    expect(await page.content()).not.toContain('do-not-display-receipt-fixture');
    expect((await (await request.get(trace)).json()).at(-1)).toEqual({
      invoiceId, after: '93be99a5-2978-4c3a-9d5a-000000000001', limit: 1,
    });
    expect((await page.goto(select(missing)))?.status()).toBe(404);
    await expect(result).toHaveCount(0);
    expect((await request.post(trace, { data: { scenario: 'revoked' } })).ok()).toBeTruthy();
    expect((await page.goto(select(last)))?.status()).toBe(404);
    expect(await (await request.get(trace)).json()).toEqual([]);
    await expect(result).toHaveCount(0);
  } finally { await request.post(trace, { data: { scenario: 'inactive' } }); }
});

for (const failure of ['invoice', 'ledger'] as const) {
  test(`guardian receipt history rejects incomplete ${failure} until explicit same-page retry`, async ({ page, context, request }) => {
    const control = 'http://127.0.0.1:8024/health/family-invoice-detail-recovery';
    const invoiceAfter = '1e55254a-d379-4297-8c57-85ff992588ac';
    const after = '93be99a5-2978-4c3a-9d5a-000000000024';
    const selected = path + '?' + new URLSearchParams({ invoiceAfter, after });
    const exactPage = { invoiceId, after, limit: 25 };
    const exactInvoice = (status: number) => ({ invoiceId, query: {}, status });
    const first = failure === 'invoice' ? { ...exactInvoice(206), variant: 'partial' } : exactInvoice(200);
    const ledgersBeforeRetry = failure === 'invoice' ? 0 : 1;
    await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    await login(page);
    try {
      expect((await request.post(trace, { data: { scenario: 'receipts' } })).ok()).toBeTruthy();
      expect((await request.put(control, { data: { target: failure, variant: 'partial' } })).ok()).toBeTruthy();
      const reply = await page.goto(selected);
      expect(reply?.headers()['cache-control']).toContain('no-store');
      const retry = page.getByRole('link', { name: failure === 'invoice' ? 'Retry this receipt page' : 'Retry receipt page', exact: true });
      await expect(retry).toHaveAttribute('href', selected);
      await expect(page.getByRole('link', { name: 'My invoices', exact: true }))
        .toHaveAttribute('href', school + '/my-invoices?after=' + invoiceAfter);
      await expect(page.getByRole('region', { name: /Invoice balance|Receipt history/ })).toHaveCount(0);
      await expect(page.getByRole('link', { name: 'Next receipt page', exact: true })).toHaveCount(0);
      for (const value of ['FEE-RECEIPTS-01', 'KWD 0.754', 'RCPT-93BE99A529784C3A9D5A000000000025'])
        expect(await reply?.text()).not.toContain(value);
      expect(await (await request.get(trace)).json()).toEqual(failure === 'invoice' ? [] : [exactPage]);
      expect(await (await request.get(control)).json()).toEqual({
        unavailable: true, details: [first], lists: 0, receipts: ledgersBeforeRetry, writes: 0,
      });

      expect((await request.patch(control)).ok()).toBeTruthy();
      await expect(retry).toBeVisible();
      expect(await (await request.get(control)).json()).toEqual({
        unavailable: false, details: [first], lists: 0, receipts: ledgersBeforeRetry, writes: 0,
      });
      await retry.click();
      await expect(page).toHaveURL((url) => url.pathname + url.search === selected);
      const balance = page.getByRole('region', { name: 'Invoice balance' });
      await expect(balance.getByText('KWD 0.754', { exact: true })).toBeVisible();
      const history = page.getByRole('region', { name: 'Receipt history' });
      await expect(history.getByText('RCPT-93BE99A529784C3A9D5A000000000025', { exact: true })).toBeVisible();
      await expect(history.getByRole('listitem')).toHaveCount(1);
      await expect(history.getByRole('link', { name: 'Next receipt page', exact: true })).toHaveCount(0);
      await expect(retry).toHaveCount(0);
      expect(await (await request.get(trace)).json()).toEqual(failure === 'invoice' ? [exactPage] : [exactPage, exactPage]);
      expect(await (await request.get(control)).json()).toEqual({
        unavailable: false, details: [first, exactInvoice(200)], lists: 0, receipts: ledgersBeforeRetry + 1, writes: 0,
      });
    } finally {
      expect((await request.delete(control)).ok()).toBeTruthy();
      expect((await request.post(trace, { data: { scenario: 'inactive' } })).ok()).toBeTruthy();
    }
  });
}
