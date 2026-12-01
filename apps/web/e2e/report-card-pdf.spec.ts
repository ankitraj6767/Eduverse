import { expect, test } from '@playwright/test';
import { readFile } from 'node:fs/promises';

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const child = 'f4140406-c255-4030-832e-9e09760a5dbc';
const base = orchard + '/my-report-cards';
const query = new URLSearchParams({ mode: 'children', child, report: '12f96c77-4e5e-4284-9c34-000000000001', version: '2' });
const report = base + '?' + query;
const pdf = base + '/pdf?' + query;
const toggle = 'http://127.0.0.1:8024/health/report-pdf';

test('explicit authorized PDF download returns only a complete bounded private attachment; busy, malformed and unconfirmed results offer print', async ({ page, context, request }) => {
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

  try {
    for (const mode of ['busy', 'bad-magic', 'oversize', 'wrong-type', 'legacy-unmarked']) {
      expect((await request.post(toggle, { data: { mode } })).ok()).toBeTruthy();
      const failed = page.waitForResponse(isDownload);
      await button.click();
      expect((await failed).status()).toBe(503);
      await expect(page.getByRole('alert').filter({ hasText: 'You can print the report instead.' })).toBeVisible();
      await expect(page.getByRole('button', { name: 'Print report card' })).toBeVisible();
      await expect(page.getByRole('status').filter({ hasText: 'PDF download started.' })).toHaveCount(0);
    }
    expect((await request.post('http://127.0.0.1:8024/health/family-reports', { data: { linked: false } })).ok()).toBeTruthy();
    const removed = page.waitForResponse(isDownload);
    await button.click();
    expect((await removed).status()).toBe(404);
    await expect(page.getByRole('alert').filter({ hasText: 'That released report is no longer available.' })).toBeVisible();
  } finally {
    await request.post(toggle, { data: { mode: 'ok' } });
    await request.post('http://127.0.0.1:8024/health/family-reports', { data: { linked: true } });
  }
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
