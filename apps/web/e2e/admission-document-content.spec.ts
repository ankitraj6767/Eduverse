import { expect, test } from '@playwright/test';

const manager = '/workspace/b5333090-d26c-486e-9da3-9bcb53df42b1/admissions/';
const reader = '/workspace/9ae40675-e6bd-4fb5-a38e-e69230ebd6c2/admissions/';
const caseId = '9ceb6851-81f8-4cf5-8cb7-68cdac854ea1';
const disabledCase = '81f931ce-003c-4bb5-9f87-315b4d732859';
const docs = manager + caseId + '/test-documents';
const cleanId = '96237f5a-792b-4d4d-84bc-905d01621061';
const quarId = 'df3fcbbb-4da8-4b05-8ec0-6b7f68dadb22';

test('synthetic admissions gates hide disabled case controls and require an exact selected slot and confirmation', async ({ page }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  await page.goto(reader + caseId);
  await expect(page.getByRole('link', { name: 'Synthetic document testing' })).toHaveCount(0);
  expect((await page.goto(reader + caseId + '/test-documents'))?.status()).toBe(404);
  await page.goto(manager + disabledCase);
  await expect(page.getByRole('link', { name: 'Synthetic document testing' })).toHaveCount(0);
  expect((await page.goto(manager + disabledCase + '/test-documents'))?.status()).toBe(404);

  await page.setViewportSize({width: 320, height: 820});
  await page.goto(manager + caseId);
  await page.getByRole('link', { name: 'Synthetic document testing' }).click();
  await expect(page.getByText('Test files only.', { exact: true })).toBeVisible();
  await page.getByLabel('Fictional slot label').fill('Sample transcript mock');
  await page.getByRole('button', { name: 'Create test slot' }).click();
  await expect(page).toHaveURL(/test-documents$/);
  await page.getByLabel('This label contains no real applicant information.').check();
  await page.getByRole('button', { name: 'Create test slot' }).click();
  await expect(page.getByRole('heading', { name: 'Sample transcript mock' })).toBeVisible();
  const slot = page.url();
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  await expect(page.getByText('must-not-be-exposed')).toHaveCount(0);

  const requests: string[] = [];
  page.on('request', (request) => { if (request.method() === 'PUT') requests.push(request.url()); });
  const input = page.getByLabel('Choose test PDF, PNG, or JPEG (up to 10 MiB)');
  const submit = page.getByRole('button', { name: 'Upload to this exact slot' });
  await expect(input).toBeEnabled();
  await input.setInputFiles({ name: 'fake.pdf', mimeType: 'application/pdf', buffer: Buffer.from('Not a PDF') });
  await submit.click();
  expect(requests).toEqual([]);
  await page.getByLabel('I checked this file.').check();
  await submit.click();
  await expect(page.getByRole('status')).toContainText('bytes do not match');
  expect(requests).toEqual([]);
  await input.setInputFiles({ name: 'fake-only.pdf', mimeType: 'application/pdf', buffer: Buffer.from('%PDF-1.4\n%%EOF\n') });
  await submit.click();
  await expect(page.getByRole('status')).toContainText('awaiting a scan verdict');
  expect(requests).toEqual([slot + '/content']);
  await page.getByRole('link', { name: 'Refresh slot status' }).click();
  await expect(page.getByRole('heading', { name: 'Awaiting scan verdict' })).toBeVisible();
  await expect(page.getByRole('link', { name: 'Download exact clean test file' })).toHaveCount(0);
  expect((await page.request.get(slot + '/content')).status()).toBe(403);
});

test('an explicit clean download replaces upstream metadata and blocked files never get a download control', async ({ page }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  await page.goto(docs + '/' + quarId);
  await expect(page.getByRole('heading', { name: 'Quarantined', exact: true })).toBeVisible();
  await expect(page.getByRole('link', { name: 'Download exact clean test file' })).toHaveCount(0);
  await page.goto(docs + '/' + cleanId);
  const url = page.url() + '/content';
  expect((await page.request.get(url)).status()).toBe(403);
  expect((await page.request.put(url, { headers: { 'Content-Type': 'application/pdf' }, data: Buffer.from('%PDF-') })).status()).toBe(403);
  const responsePromise = page.waitForResponse(url);
  const downloadPromise = page.waitForEvent('download');
  await page.getByRole('link', { name: 'Download exact clean test file' }).click();
  const [download, response] = await Promise.all([downloadPromise, responsePromise]);
  expect(download.suggestedFilename()).toBe('Eduverse-Synthetic-Admission-Document.pdf');
  expect(response.status()).toBe(200);
  expect(response.headers()['cache-control']).toContain('no-store');
  expect(response.headers()['x-content-type-options']).toBe('nosniff');
  expect(response.headers()['x-fixture-private']).toBeUndefined();
});
