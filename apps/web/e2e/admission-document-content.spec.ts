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
  const attestation = page.getByLabel('I checked this file.');
  await attestation.check();
  await submit.click();
  await expect(page.getByRole('status')).toContainText('bytes do not match');
  expect(requests).toEqual([]);
  await input.setInputFiles({ name: 'fake-only.pdf', mimeType: 'application/pdf', buffer: Buffer.from('%PDF-1.4\n%%EOF\n') });
  await expect(attestation).not.toBeChecked();
  await submit.click();
  expect(requests).toEqual([]);
  await attestation.check();
  await submit.focus();
  await page.keyboard.press('Enter');
  await expect(page.getByRole('status')).toContainText('awaiting a scan verdict');
  expect(requests).toEqual([slot + '/content']);
  const custody = page.getByRole('region', { name: 'Test file custody' });
  await expect(custody.getByText('Upload and scan at last check', { exact: true })).toBeVisible();
  const refresh = custody.getByRole('link', { name: 'Refresh slot status', exact: true });
  await expect(refresh).toHaveCount(1);
  await expect(refresh).toHaveAttribute('href', new URL(slot).pathname + new URL(slot).search);
  await expect(refresh).toHaveAccessibleDescription(/Test file received.*awaiting a scan verdict/);
  await expect(refresh).toBeFocused();
  await expect(custody.getByRole('link', { name: 'Download exact clean test file' })).toHaveCount(0);
  await refresh.click();
  await expect(custody.getByText('Awaiting scan verdict', { exact: true })).toBeVisible();
  await expect(page.getByRole('link', { name: 'Download exact clean test file' })).toHaveCount(0);
  expect((await page.request.get(slot + '/content')).status()).toBe(403);
});

test('an explicit clean download replaces upstream metadata and blocked files never get a download control', async ({ page }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  await page.goto(docs + '/' + quarId);
  await expect(page.getByRole('region', { name: 'Test file custody' }).getByText('Quarantined', { exact: true })).toBeVisible();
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

test('a temporary exact case-list outage permits a fresh same-page retry without exposing stale slots or creation', async ({ page, request }) => {
  const control = 'http://127.0.0.1:8024/health/admission-document-list-recovery';
  const paged = docs + '?' + new URLSearchParams({ after: cleanId });
  const readTrace = async () => {
    const response = await request.get(control);
    expect(response.ok()).toBeTruthy();
    return await response.json() as Array<{ after: string; limit: number; status: number }>;
  };
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  expect((await request.post(control, { data: { unavailable: true, reset: true } })).ok()).toBeTruthy();
  try {
    const unavailable = await page.goto(paged);
    expect(unavailable?.headers()['cache-control']).toContain('no-store');
    const slots = page.getByRole('region', { name: 'Document slots', exact: true });
    const status = slots.getByRole('status');
    await expect(status).toContainText('This page of document slots could not be checked');
    const retry = slots.getByRole('link', { name: 'Reload this document list', exact: true });
    await expect(retry).toHaveAttribute('href', paged);
    await expect(retry).toHaveAccessibleDescription(/This page of document slots could not be checked/);
    await expect(slots.getByRole('link', { name: 'Quarantined fixture', exact: true })).toHaveCount(0);
    await expect(slots.getByText('No document slots on this page.', { exact: true })).toHaveCount(0);
    await expect(slots.getByRole('navigation', { name: 'Document pages' })).toHaveCount(0);
    await expect(page.getByRole('form', { name: 'Create a test slot', exact: true })).toHaveCount(0);
    expect(await readTrace()).toEqual([{ after: cleanId, limit: 17, status: 503 }]);

    expect((await request.post(control, { data: { unavailable: false } })).ok()).toBeTruthy();
    await retry.click();
    await expect(page).toHaveURL((url) => url.pathname + url.search === paged);
    await expect(slots.getByRole('link', { name: 'Quarantined fixture', exact: true })).toHaveAttribute('href', docs + '/' + quarId + '?after=' + cleanId);
    await expect(slots.getByRole('link', { name: 'Clean PDF fixture', exact: true })).toHaveCount(0);
    await expect(slots.getByRole('link', { name: 'First page', exact: true })).toHaveAttribute('href', docs);
    await expect(page.getByRole('form', { name: 'Create a test slot', exact: true })).toBeVisible();
    await expect(retry).toHaveCount(0);
    expect(await readTrace()).toEqual([{ after: cleanId, limit: 17, status: 503 }, { after: cleanId, limit: 17, status: 200 }]);
  } finally {
    await request.post(control, { data: { unavailable: false, reset: true } });
  }
});
