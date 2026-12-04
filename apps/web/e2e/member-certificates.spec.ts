import { readFile } from 'node:fs/promises';
import { expect as standardExpect, test, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 120_000 });
const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const base = school + '/my-certificates';
const child = 'f4140406-c255-4030-832e-9e09760a5dbc';
const rawCertificate = '5e1a54ee-304a-4129-b19e-000000000001';
const trace = 'http://127.0.0.1:8024/health/member-certificates';
async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

test('student explicitly selects a released exact certificate and gets a fixed same-origin attachment only after intent', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await request.post(trace, { data: { mode: 'on', reset: true } });
  try {
    await page.goto(school);
    const enter = page.getByRole('link', { name: 'My certificates' });
    await enter.focus();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await enter.press('Enter');
    await expect(page.getByRole('heading', { name: 'My certificates' })).toBeVisible();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await page.getByRole('link', { name: 'View my certificates' }).click();
    const list = page.getByRole('region', { name: 'Released certificates' });
    await expect(list.getByRole('listitem')).toHaveCount(24);
    expect(await page.content()).not.toContain('Own fixture learner');
    await page.getByRole('navigation', { name: 'Certificate pages' }).getByRole('link', { name: 'Next page' }).click();
    await expect(list.getByRole('listitem')).toHaveCount(1);
    await page.getByRole('navigation', { name: 'Certificate pages' }).getByRole('link', { name: 'First page' }).click();
    const exact = list.getByRole('link', { name: 'Open certificate CERT-01' });
    const href = await exact.getAttribute('href');
    expect(href).not.toContain(rawCertificate);
    const details = await page.goto(href!);
    expect(details?.headers()['cache-control']).toContain('no-store');
    const certificate = page.getByRole('region', { name: 'Bonafide certificate' });
    await expect(certificate.getByText('Own fixture learner')).toBeVisible();
    await expect(certificate.getByText('<b>Fixture school</b>', { exact: true })).toBeVisible();
    await expect(certificate.locator('b')).toHaveCount(0);
    expect(await page.content()).not.toContain('fixture-certificate-actor-private');
    expect(await page.content()).not.toContain(rawCertificate);
    const download = page.getByRole('button', { name: 'Download certificate PDF' });
    await download.focus();
    const url = new URL(page.url()); url.pathname += '/pdf';
    expect((await page.request.get(url.toString())).status()).toBe(403);
    expect((await page.request.get(url.toString(), { headers: { Origin: url.origin, Accept: 'application/pdf',
      'X-Eduverse-Certificate-Download': '1', 'Sec-Purpose': 'prefetch' } })).status()).toBe(403);
    expect((await (await request.get(trace)).json()).filter((row: { operation: string }) => row.operation === 'pdf')).toHaveLength(0);
    let downloaded = 0;
    const onDownload = () => { downloaded++; };
    page.on('download', onDownload);
    const cdp = await context.newCDPSession(page);
    try {
      // Pause only the response. Chromium sends the genuine browser intent
      // headers to the real guarded route instead of reissuing the request.
      const exactPattern = url.toString().replace(/[\\*?]/g, '\\$&');
      await cdp.send('Fetch.enable', { patterns: [{ urlPattern: exactPattern, requestStage: 'Response' }] });
      for (const status of [206, 200]) {
        const rewritten = new Promise<void>((resolve, reject) => {
          cdp.once('Fetch.requestPaused', (paused) => {
            const rewrite = async () => {
              expect(paused.request.url === url.toString()).toBe(true);
              expect(paused.request.method).toBe('GET');
              expect(paused.responseStatusCode).toBe(200);
              const headers = paused.responseHeaders ?? [];
              expect(headers.some(({ name, value }) => name.toLowerCase() === 'content-type' && value === 'application/pdf')).toBe(true);
              expect(headers.some(({ name }) => name.toLowerCase() === 'content-range')).toBe(false);
              const original = await cdp.send('Fetch.getResponseBody', { requestId: paused.requestId });
              const body = Buffer.from(original.body, original.base64Encoded ? 'base64' : 'utf8');
              expect(body.subarray(0, 5).toString()).toBe('%PDF-');
              const framing = new Set(['content-length', 'content-encoding', 'transfer-encoding']);
              await cdp.send('Fetch.fulfillRequest', {
                requestId: paused.requestId, responseCode: status, body: body.toString('base64'),
                responseHeaders: [
                  ...headers.filter(({ name }) => !framing.has(name.toLowerCase())),
                  { name: 'Content-Length', value: String(body.length) },
                  { name: 'Content-Range', value: 'bytes 0-' + (body.length - 1) + '/' + (body.length + 1) },
                ],
              });
            };
            void rewrite().then(resolve, reject);
          });
        });
        const [incomplete] = await Promise.all([
          page.waitForResponse((item) => item.url() === url.toString() && item.status() === status),
          rewritten,
          download.click(),
        ]);
        expect(incomplete.headers()['content-range']).toBeDefined();
        await expect(certificate.getByRole('alert')).toContainText('The certificate PDF is unavailable');
        await expect(download).toBeEnabled();
        expect(downloaded).toBe(0);
        await expect(certificate.getByRole('status')).not.toBeVisible();
      }
    } finally {
      try { await cdp.send('Fetch.disable'); } finally { await cdp.detach(); }
    }

    const receipt = page.waitForEvent('download');
    const response = page.waitForResponse((item) => item.url() === url.toString() && item.status() === 200);
    await download.click();
    const [file, reply] = await Promise.all([receipt, response]);
    expect(reply.headers()['content-disposition']).toBe('attachment; filename="Eduverse-Bonafide-Certificate.pdf"');
    expect(reply.headers()['cache-control']).toContain('no-store');
    expect(file.suggestedFilename()).toBe('Eduverse-Bonafide-Certificate.pdf');
    expect((await readFile(await file.path())).subarray(0, 5).toString()).toBe('%PDF-');
    await expect(certificate.getByRole('status')).toContainText('PDF download started.');
    expect(downloaded).toBe(1);
    page.off('download', onDownload);
    const pdfReads = (await (await request.get(trace)).json()).filter((row: { operation: string }) => row.operation === 'pdf');
    expect(pdfReads).toEqual(Array.from({ length: 3 }, () => ({ operation: 'pdf', child: null, certificate: rawCertificate })));
    await page.setViewportSize({ width: 320, height: 760 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
    await request.post(trace, { data: { mode: 'pdf-off' } });
    await page.reload({ waitUntil: 'domcontentloaded' });
    await expect(certificate.getByText('PDF download is unavailable for this workspace.')).toBeVisible();
    await expect(download).toHaveCount(0);
  } finally { await request.post(trace, { data: { mode: null } }); }
});

test('exact guardian scope denies raw/replayed selectors and PDFs after withdrawal or failed validation', async ({ page, context, request, browser, baseURL }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  const student = await browser.newContext({ baseURL });
  try {
    await request.post(trace, { data: { mode: 'off', reset: true } });
    await page.goto(school);
    await expect(page.getByRole('link', { name: 'My certificates' })).toHaveCount(0);
    expect((await page.goto(base))?.status()).toBe(404);
    await request.post(trace, { data: { mode: 'on' } });
    await page.goto(base);
    await page.getByRole('link', { name: 'Choose a linked child' }).click();
    await page.getByRole('link', { name: 'View certificates for Synthetic Learner' }).click();
    const detailLink = page.getByRole('link', { name: 'Open certificate CERT-01' });
    const link = await detailLink.getAttribute('href');
    expect(link).not.toContain(child);
    expect(link).not.toContain(rawCertificate);
    await page.goto(link!);
    await expect(page.getByText('Linked fixture learner')).toBeVisible();
    expect(await page.content()).not.toContain(child);
    expect((await page.goto(base + '?child=' + child + '&certificate=' + rawCertificate))?.status()).toBe(404);
    await student.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const other = await student.newPage();
    await login(other);
    expect((await other.goto(link!))?.status()).toBe(404);

    await page.goto(link!);
    const download = page.getByRole('button', { name: 'Download certificate PDF' });
    await request.post(trace, { data: { mode: 'bad-pdf' } });
    await download.click();
    await expect(page.getByRole('main').getByRole('alert')).toContainText('The certificate PDF is unavailable');
    await expect(download).toBeEnabled();
    await request.post(trace, { data: { mode: 'withdraw-during-download' } });
    await download.click();
    await expect(page.getByRole('main').getByRole('alert')).toContainText('That released certificate is no longer available');
    expect((await page.reload({ waitUntil: 'domcontentloaded' }))?.status()).toBe(404);
    const reads = await (await request.get(trace)).json();
    expect(reads.filter((row: { operation: string }) => row.operation === 'pdf')).toEqual([
      { operation: 'pdf', child, certificate: rawCertificate }, { operation: 'pdf', child, certificate: rawCertificate },
    ]);
  } finally { await request.post(trace, { data: { mode: null } }); await student.close(); }
});
