import { expect, test } from '@playwright/test';
import { readFile } from 'node:fs/promises';

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const child = 'f4140406-c255-4030-832e-9e09760a5dbc';
const base = orchard + '/my-report-cards';
const query = new URLSearchParams({ mode: 'children', child, report: '12f96c77-4e5e-4284-9c34-000000000001', version: '2' });
const report = base + '?' + query;
const pdf = base + '/pdf?' + query;
const toggle = 'http://127.0.0.1:8024/health/report-pdf';
const reportState = 'http://127.0.0.1:8024/health/family-reports';

async function resetReportFixture(request: import('@playwright/test').APIRequestContext) {
  expect((await request.post(toggle, { data: { mode: 'ok' } })).ok()).toBe(true);
  expect((await request.post(reportState, { data: { linked: true, advanceAfterList: false } })).ok()).toBe(true);
}

// Hooks get a separate cleanup timeout. The next test also establishes its
// own fixture state, even if a previous browser test was interrupted.
test.beforeEach(async ({ request }) => { await resetReportFixture(request); });
test.afterEach(async ({ request }) => { await resetReportFixture(request); });

async function holdExactPdf(page: import('@playwright/test').Page) {
  let release!: () => void;
  const pending = new Promise<void>(resolve => { release = resolve; });
  const exact = new URL(pdf, page.url());
  exact.searchParams.sort();
  await page.route(url => {
    const actual = new URL(url);
    actual.searchParams.sort();
    return actual.href === exact.href;
  }, async route => {
    await pending;
    await route.continue();
  }, { times: 1 });
  return release;
}

test('explicit authorized PDF download returns only a complete bounded private attachment; busy, malformed and unconfirmed results offer print', async ({ page, context, request }) => {
  await page.addInitScript(() => { window.print = () => { document.documentElement.dataset.printedReport = 'yes'; }; });
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  const before = await (await request.get(toggle)).json();
  await page.goto(report);
  const button = page.getByRole('button', { name: 'Download PDF' });
  await expect(button).toBeEnabled();
  expect(await (await request.get(toggle)).json()).toEqual(before);
  const origin = new URL(page.url()).origin;
  expect((await context.request.get(pdf, { headers: { 'Sec-Fetch-Site': 'cross-site', Origin: 'https://external.example.test' } })).status()).toBe(403);
  const wrong = await context.request.get(pdf.replace('version=2', 'version=1'), { headers: { 'Sec-Fetch-Site': 'same-origin' } });
  expect(wrong.status()).toBe(404);

  const isDownload = (item: { url(): string }) => {
    const target = new URL(item.url());
    return target.origin === origin && target.pathname === base + '/pdf' &&
      target.searchParams.get('report') === query.get('report') && target.searchParams.get('version') === '2';
  };
  const responsePromise = page.waitForResponse(isDownload);
  const downloadPromise = page.waitForEvent('download');
  await button.click();
  const response = await responsePromise;
  expect(response.status()).toBe(200);
  expect(response.headers()['cache-control']).toContain('no-store');
  expect(response.headers()['content-disposition']).toBe('attachment; filename="Eduverse-Report-Card.pdf"');
  expect(response.headers()['content-type']).toBe('application/pdf');
  const download = await downloadPromise;
  expect(download.suggestedFilename()).toBe('Eduverse-Report-Card.pdf');
  expect((await readFile(await download.path())).subarray(0, 8).toString()).toBe('%PDF-1.4');
  await expect(page.getByRole('status').filter({ hasText: 'PDF download started.' })).toBeVisible();

  for (const mode of ['busy', 'bad-magic', 'oversize', 'wrong-type', 'legacy-unmarked', 'public-cache']) {
    expect((await request.post(toggle, { data: { mode } })).ok()).toBeTruthy();
    const failed = page.waitForResponse(isDownload);
    await button.click();
    const denied = await failed;
    expect(denied.status()).toBe(503);
    expect(denied.headers()['content-type']).toMatch(/^application\/json/);
    expect(denied.headers()['content-disposition']).toBeUndefined();
    await expect(page.getByRole('alert').filter({ hasText: 'You can print the report instead.' })).toBeVisible();
    const print = page.getByRole('button', { name: 'Print report card' });
    await expect(print).toBeVisible();
    await expect(page.getByRole('article', { name: 'Released report card' })).toBeVisible();
    if (mode === 'busy') {
      await print.click();
      await expect(page.locator('html')).toHaveAttribute('data-printed-report', 'yes');
    }
    await expect(page.getByRole('status').filter({ hasText: 'PDF download started.' })).toHaveCount(0);
  }
});

test('an open guardian PDF control denies the exact download after the link is revoked', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  await page.goto(report);
  const origin = new URL(page.url()).origin;
  const button = page.getByRole('button', { name: 'Download PDF' });
  await expect(button).toBeEnabled();
  const isDownload = (item: { url(): string }) => {
    const target = new URL(item.url());
    return target.origin === origin && target.pathname === base + '/pdf' &&
      target.searchParams.get('report') === query.get('report') && target.searchParams.get('version') === '2';
  };
  // Keep the already-open control while the server revokes its exact link.
  expect((await request.post(reportState, { data: { linked: false } })).ok()).toBeTruthy();
  const pdfBaseline = await request.get(toggle);
  expect(pdfBaseline.ok()).toBe(true);
  const beforeRevokedClick = await pdfBaseline.json();
  expect(beforeRevokedClick).toEqual({ requests: expect.any(Number) });
  const pdfRequests: Array<{ pathname: string; params: Record<string, string>; method: string }> = [];
  let revokedDownloads = 0;
  page.on('download', () => { revokedDownloads++; });
  page.on('request', item => {
    const target = new URL(item.url());
    if (target.origin === origin && target.pathname.endsWith('/my-report-cards/pdf')) {
      pdfRequests.push({ pathname: target.pathname, params: Object.fromEntries(target.searchParams), method: item.method() });
    }
  });
  await expect(button).toBeEnabled();
  // Observe the actual click response in the page without a second request.
  // The app intentionally ignores the 404 body; Playwright's CDP body read stalled.
  await page.evaluate((path: string) => {
    const evidence = window as Window & { eduverseRevokedPdfBody?: unknown };
    const original = window.fetch;
    const normalized = (url: URL) => {
      url.searchParams.sort();
      return url.href;
    };
    const expected = normalized(new URL(path, window.location.origin));
    window.fetch = function (input, options) {
      const response = original.call(window, input, options);
      const inputUrl = input instanceof Request ? input.url : input;
      const method = options?.method ?? (input instanceof Request ? input.method : 'GET');
      if (method === 'GET' && normalized(new URL(inputUrl, window.location.origin)) === expected) {
        window.fetch = original;
        void response.then(value => value.clone().json()).then(
          body => { evidence.eduverseRevokedPdfBody = body; },
          () => { evidence.eduverseRevokedPdfBody = { testError: 'Unreadable denial response' }; },
        );
      }
      return response;
    };
  }, pdf);
  const allowRevokedRequest = await holdExactPdf(page);
  const removed = page.waitForResponse(isDownload);
  const back = page.getByRole('link', { name: 'Back to released reports' });
  try {
    await button.focus();
    await page.keyboard.press('Enter');
    await expect(page.getByRole('button', { name: 'Preparing PDF…' })).toBeFocused();
    await page.keyboard.press('Shift+Tab');
    await expect(back).toBeFocused();
  } finally {
    allowRevokedRequest();
  }
  const revoked = await removed;
  expect(revoked.status()).toBe(404);
  expect(revoked.headers()['cache-control']).toBe('private, no-store');
  expect(revoked.headers()['content-type']).toMatch(/^application\/json(?:;|$)/);
  expect(revoked.headers()['content-disposition']).toBeUndefined();
  await expect(page.getByRole('alert').filter({ hasText: 'That released report is no longer available.' })).toBeVisible();
  await expect(page.getByRole('article', { name: 'Released report card' })).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Print report card' })).toHaveCount(0);
  await expect(back).toBeFocused();
  await expect.poll(() => page.evaluate(() => (window as Window & { eduverseRevokedPdfBody?: unknown }).eduverseRevokedPdfBody),
    { timeout: 5000 }).toEqual({ message: 'That exact released report is no longer available.' });
  await expect(page.getByRole('status').filter({ hasText: 'PDF download started.' })).toHaveCount(0);
  const pdfReadback = await request.get(toggle);
  expect(pdfReadback.ok()).toBe(true);
  expect(await pdfReadback.json()).toEqual(beforeRevokedClick);
  expect(pdfRequests).toEqual([{ pathname: base + '/pdf', params: Object.fromEntries(query), method: 'GET' }]);
  expect(revokedDownloads).toBe(0);
});

test('an active guardian report removes HTML and print after the exact PDF request loses its session', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  await page.goto(report);
  const card = page.getByRole('article', { name: 'Released report card' });
  const print = page.getByRole('button', { name: 'Print report card' });
  const button = page.getByRole('button', { name: 'Download PDF' });
  await expect(card).toBeVisible();
  await expect(print).toBeVisible();
  await expect(button).toBeEnabled();
  const before = await (await request.get(toggle)).json();
  const sessionCookie = 'eduverse-session'; // The existing synthetic app origin is HTTP loopback.
  expect((await context.cookies()).some(cookie => cookie.name === sessionCookie)).toBe(true);
  // Expire the signed-in synthetic context without navigating or replacing the active report.
  await context.clearCookies({ name: sessionCookie });
  expect((await context.cookies()).some(cookie => cookie.name === sessionCookie)).toBe(false);
  const origin = new URL(page.url()).origin;
  const isExact = (url: string) => {
    const target = new URL(url);
    return target.origin === origin && target.pathname === base + '/pdf' &&
      target.searchParams.get('child') === child && target.searchParams.get('report') === query.get('report') &&
      target.searchParams.get('version') === '2';
  };
  const attempts: string[] = [];
  let downloads = 0;
  page.on('request', item => { if (isExact(item.url())) attempts.push(item.method()); });
  page.on('download', () => { downloads++; });
  const allowUnauthorizedRequest = await holdExactPdf(page);
  const pending = page.waitForResponse(item => isExact(item.url()));
  try {
    await button.focus();
    await page.keyboard.press('Enter');
    await expect(page.getByRole('button', { name: 'Preparing PDF…' })).toBeFocused();
    await page.keyboard.press('Tab');
    await expect(print).toBeFocused();
  } finally {
    allowUnauthorizedRequest();
  }
  const denied = await pending;
  expect(denied.status()).toBe(401);
  expect(denied.headers()['cache-control']).toBe('private, no-store');
  expect(denied.headers()['content-disposition']).toBeUndefined();
  const signInAlert = page.getByRole('alert').filter({ hasText: 'Sign in again' });
  await expect(signInAlert).toBeVisible();
  await expect(card).toHaveCount(0);
  await expect(print).toHaveCount(0);
  await expect(signInAlert).toHaveText('Sign in again to check access to this report. Check the released reports list');
  await expect(button).toHaveAttribute('aria-disabled', 'true');
  await expect(page.getByRole('status').filter({ hasText: 'PDF download started.' })).toHaveCount(0);
  const recovery = page.getByRole('link', { name: 'Check the released reports list' });
  await expect(recovery).toHaveAttribute('href', base + '?mode=children&child=' + child);
  expect(attempts).toEqual(['GET']);
  expect(downloads).toBe(0);
  expect(await (await request.get(toggle)).json()).toEqual(before);
  await expect(recovery).toBeFocused();
  await page.keyboard.press('Enter');
  await expect(page.getByRole('button', { name: 'Continue to school sign-in' })).toBeVisible();
});

test('verified student uses the own route, without becoming a guardian or disclosing private bytes to anonymous users', async ({ page, context }) => {
  expect((await context.request.get(pdf, { headers: { 'Sec-Fetch-Site': 'same-origin' } })).status()).toBe(401);
  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  const own = new URLSearchParams({ mode: 'student', report: query.get('report')!, version: '2' });
  await page.goto(base + '?' + own);
  const download = page.waitForEvent('download');
  await page.getByRole('button', { name: 'Download PDF' }).click();
  expect((await download).suggestedFilename()).toBe('Eduverse-Report-Card.pdf');
  expect((await context.request.get(pdf, { headers: { 'Sec-Fetch-Site': 'same-origin' } })).status()).toBe(404);
});

test('an open guardian PDF control cannot follow a newer release until the guardian selects it', async ({ page, context, request }) => {
  const setRelease = (advanceAfterList: boolean) => request.post(reportState, { data: { advanceAfterList } });
  const pdfUses = async () => {
    const response = await request.get(toggle);
    expect(response.ok()).toBe(true);
    return (await response.json() as { requests: number }).requests;
  };
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  const origin = new URL(page.url()).origin;
  const downloadVersions: string[] = [];
  let browserDownloads = 0;
  page.on('download', () => { browserDownloads++; });
  const isPdf = (item: { url(): string }) => {
    const target = new URL(item.url());
    return target.origin === origin && target.pathname === base + '/pdf';
  };
  page.on('request', item => {
    if (isPdf(item)) downloadVersions.push(new URL(item.url()).searchParams.get('version') ?? '');
  });
  const exactPdf = (item: { url(): string }, version: string) => {
    const params = new URL(item.url()).searchParams;
    expect(params.get('version')).toBe(version);
    expect(params.get('report')).toBe(query.get('report'));
    expect(params.get('child')).toBe(child);
  };
  const before = await pdfUses();
  const list = base + '?mode=children&child=' + child;
  const released = (version: number) => 'Open report card for Report Term 01, Fixture Progress Summary, version ' + version;
  const button = page.getByRole('button', { name: 'Download PDF' });
  const card = page.getByRole('article', { name: 'Released report card' });
  const witness = await context.newPage();
  try {
    expect((await setRelease(false)).ok()).toBe(true);
    await page.goto(report);
    await expect(card).toBeVisible();
    await expect(button).toBeEnabled();
    expect(await pdfUses()).toBe(before);
    expect(downloadVersions).toEqual([]);

    const firstResponse = page.waitForResponse(isPdf);
    const firstDownload = page.waitForEvent('download');
    await button.click();
    const first = await firstResponse;
    exactPdf(first, '2');
    expect(first.status()).toBe(200);
    expect(first.headers()['cache-control']).toContain('no-store');
    expect((await firstDownload).suggestedFilename()).toBe('Eduverse-Report-Card.pdf');
    await expect(page.getByRole('status').filter({ hasText: 'PDF download started.' })).toBeVisible();
    expect(await pdfUses()).toBe(before + 1);

    // Existing fixture returns v2 once, then advances this exact card for later reads.
    // Keep the already-open v2 card and its control in the original signed browser tab.
    expect((await setRelease(true)).ok()).toBe(true);
    await witness.goto(list);
    await expect(witness.getByRole('link', { name: released(2), exact: true })).toBeVisible();
    await expect(witness.getByRole('link', { name: released(3), exact: true })).toHaveCount(0);
    await witness.reload();
    await expect(witness.getByRole('link', { name: released(3), exact: true })).toBeVisible();
    await expect(card).toBeVisible();
    await expect(button).toBeEnabled();
    expect(await pdfUses()).toBe(before + 1);

    const staleResponse = page.waitForResponse(isPdf);
    await button.click();
    const stale = await staleResponse;
    exactPdf(stale, '2');
    expect(stale.status()).toBe(404);
    expect(stale.headers()['cache-control']).toContain('no-store');
    expect(stale.headers()['content-type']).not.toContain('application/pdf');
    expect(stale.headers()['content-disposition']).toBeUndefined();
    await expect(page.getByRole('alert').filter({ hasText: 'That released report is no longer available.' })).toBeVisible();
    await expect(card).toHaveCount(0);
    await expect(page.getByRole('button', { name: 'Print report card' })).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'Check the released reports list' })).toHaveAttribute('href', list);
    expect(new URL(page.url()).searchParams.get('version')).toBe('2');
    expect(downloadVersions).toEqual(['2', '2']);
    expect(browserDownloads).toBe(1);
    expect(await pdfUses()).toBe(before + 1);

    // Opening the saved older link also refuses the replacement until a deliberate new choice.
    await page.goto(report);
    const recovery = page.getByRole('region', { name: 'A newer report version is available', exact: true });
    await expect(recovery.getByRole('status')).toBeVisible();
    await expect(card).toHaveCount(0);
    await expect(button).toHaveCount(0);
    await recovery.getByRole('link', { name: 'Back to released reports', exact: true }).click();
    const replacement = page.getByRole('link', { name: released(3), exact: true });
    await expect(replacement).toHaveAttribute('href', report.replace('version=2', 'version=3'));
    await replacement.click();
    await expect(card).toBeVisible();
    await expect(page.getByRole('button', { name: 'Print report card' })).toBeEnabled();
    await expect(button).toBeEnabled();
    expect(await pdfUses()).toBe(before + 1);
    expect(downloadVersions).toEqual(['2', '2']);

    const replacementResponse = page.waitForResponse(isPdf);
    const replacementDownload = page.waitForEvent('download');
    await button.click();
    const current = await replacementResponse;
    exactPdf(current, '3');
    expect(current.status()).toBe(200);
    expect(current.headers()['cache-control']).toContain('no-store');
    expect((await replacementDownload).suggestedFilename()).toBe('Eduverse-Report-Card.pdf');
    expect(downloadVersions).toEqual(['2', '2', '3']);
    expect(browserDownloads).toBe(2);
    expect(await pdfUses()).toBe(before + 2);
  } finally {
    await witness.close();
    expect((await setRelease(false)).ok()).toBe(true);
  }
});
