import { readFile, stat } from 'node:fs/promises';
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
  try {
    expect(download.suggestedFilename()).toBe('Eduverse-Synthetic-Admission-Document.pdf');
    expect(response.status()).toBe(200);
    expect(response.headers()['cache-control']).toContain('no-store');
    expect(response.headers()['x-content-type-options']).toBe('nosniff');
    expect(response.headers()['x-fixture-private']).toBeUndefined();

    // A download event starts before the browser has saved the full synthetic attachment.
    const expected = Buffer.from('%PDF-1.4\nSynthetic test bytes, not a real document.\n%%EOF\n');
    expect(await download.failure()).toBeNull();
    const saved = await download.path();
    expect((await stat(saved)).size).toBe(expected.length);
    expect(await readFile(saved)).toEqual(expected);
  } finally {
    await download.delete();
  }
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

test('staff retries exact unavailable test document status without losing either cursor', async ({ page, request }) => {
  const control = 'http://127.0.0.1:8024/health/admission-document-slot-status-recovery';
  const suffix = '?' + new URLSearchParams({ after: cleanId, caseListAfter: disabledCase });
  const slot = docs + '/' + quarId + suffix;
  const breadcrumb = docs + suffix;
  const readTrace = async () => {
    const response = await request.get(control);
    expect(response.ok()).toBeTruthy();
    return response.json();
  };
  const availability = (status: number) => ({ docId: quarId, status });
  const list = (status: number) => ({ query: { after: cleanId, limit: '17' }, status });
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();

  expect((await request.put(control)).ok()).toBeTruthy();
  try {
    const denied = await page.goto(reader + caseId + '/test-documents/' + quarId + suffix);
    expect(denied?.status()).toBe(404);
    await expect(page.getByRole('link', { name: 'Try checking the document again', exact: true })).toHaveCount(0);
    expect(await readTrace()).toEqual({ unavailable: true, availability: [], lists: [], contentReads: 0, writes: 0 });

    const outage = await page.goto(slot);
    expect(outage?.headers()['cache-control']).toContain('no-store');
    await expect(page.getByRole('heading', { level: 1, name: 'Test document status unavailable', exact: true })).toBeVisible();
    const neutral = page.getByRole('region', { name: 'Check the requested document again', exact: true });
    await expect(neutral.getByRole('status')).toHaveText('The requested test document could not be checked. No document details or file actions are shown.');
    const retry = neutral.getByRole('link', { name: 'Try checking the document again', exact: true });
    await expect(retry).toHaveAttribute('href', slot);
    await expect(retry).toHaveAccessibleDescription(/The requested test document could not be checked/);
    await expect(page.getByRole('navigation', { name: 'Breadcrumb', exact: true })
      .getByRole('link', { name: 'Synthetic admission documents', exact: true })).toHaveAttribute('href', breadcrumb);
    await expect(page.getByRole('main')).not.toContainText(/Quarantined|Exact slot|Upload and scan|Staff review/);
    await expect(page.getByRole('main').locator('code')).toHaveCount(0);
    await expect(page.getByRole('button', { name: 'Upload to this exact slot', exact: true })).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'Download exact clean test file', exact: true })).toHaveCount(0);
    expect(await outage?.text()).not.toContain('Private synthetic slot');
    expect(await readTrace()).toEqual({
      unavailable: true, availability: [availability(503)], lists: [list(503)], contentReads: 0, writes: 0,
    });

    expect((await request.patch(control)).ok()).toBeTruthy();
    await retry.click();
    await expect(page).toHaveURL((url) => url.pathname + url.search === slot);
    await expect(page.getByRole('heading', { level: 1, name: 'Quarantined fixture', exact: true })).toBeVisible();
    const custody = page.getByRole('region', { name: 'Test file custody', exact: true });
    await expect(custody.getByText('Quarantined', { exact: true })).toBeVisible();
    await expect(custody.locator('code')).toHaveText(quarId);
    await expect(custody.getByRole('link', { name: 'Refresh slot status', exact: true })).toHaveAttribute('href', slot);
    await expect(custody.getByRole('link', { name: 'Download exact clean test file', exact: true })).toHaveCount(0);
    await expect(retry).toHaveCount(0);
    expect(await readTrace()).toEqual({
      unavailable: false, availability: [availability(503), availability(200)], lists: [list(503), list(200)],
      contentReads: 0, writes: 0,
    });
  } finally {
    expect((await request.delete(control)).ok()).toBeTruthy();
  }
});

test('staff manually rechecks an unconfirmed synthetic slot on the same case without repeating the write', async ({ page, request }) => {
  const control = 'http://127.0.0.1:8024/health/admission-document-slot-recovery';
  const label = 'Synthetic unconfirmed slot recovery';
  const slotId = 'f13702d5-c4a3-46f6-9748-0aceb4646b60';
  const context = '?' + new URLSearchParams({ caseListAfter: disabledCase });
  const paged = docs + '?' + new URLSearchParams({ after: cleanId, caseListAfter: disabledCase });
  const first = docs + context;
  const readTrace = async () => {
    const response = await request.get(control);
    expect(response.ok()).toBeTruthy();
    return response.json();
  };
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  expect((await request.put(control)).ok()).toBeTruthy();
  try {
    expect((await page.goto(reader + caseId + '/test-documents' + context))?.status()).toBe(404);
    expect(await readTrace()).toEqual({ writes: 0, lists: [], contentRequests: 0 });

    await page.goto(paged);
    const slots = page.getByRole('region', { name: 'Document slots', exact: true });
    await expect(slots.getByRole('link', { name: 'Quarantined fixture', exact: true }))
      .toHaveAttribute('href', docs + '/' + quarId + '?' + new URLSearchParams({ after: cleanId, caseListAfter: disabledCase }));
    const form = page.getByRole('form', { name: 'Create a test slot', exact: true });
    const input = form.getByLabel('Fictional slot label', { exact: true });
    await expect(input).toBeEnabled();
    await input.fill(label);
    await form.getByRole('checkbox', { name: 'This label contains no real applicant information.', exact: true }).check();
    const create = form.getByRole('button', { name: 'Create test slot', exact: true });
    await create.click();

    await expect(form.getByRole('alert')).toHaveText('The test slot could not be confirmed. Check this case’s slots before creating another.');
    await expect(page).toHaveURL((url) => url.pathname + url.search === paged);
    await expect(create).toBeDisabled();
    await expect(input).toBeDisabled();
    await expect(slots.getByRole('link', { name: label, exact: true })).toHaveCount(0);
    await expect(page.getByRole('button', { name: /Upload to this exact slot/ })).toHaveCount(0);
    await expect(page.getByRole('link', { name: /Download exact clean test file/ })).toHaveCount(0);
    await expect(page.locator('body')).not.toContainText('private-unconfirmed-slot-object-key');
    const recheck = form.getByRole('link', { name: 'Check this case’s slots', exact: true });
    await expect(recheck).toHaveAttribute('href', first);
    await expect(recheck).toHaveAccessibleDescription(/The test slot could not be confirmed/);
    expect(await readTrace()).toEqual({ writes: 1, lists: [{ after: cleanId, limit: '17' }], contentRequests: 0 });

    // Newly created slots may fall before the previous document cursor. The manual
    // recheck intentionally selects page one and keeps the separate case-queue cursor.
    await recheck.click();
    await expect(page).toHaveURL((url) => url.pathname + url.search === first);
    await expect(slots.getByRole('link', { name: label, exact: true }))
      .toHaveAttribute('href', docs + '/' + slotId + context);
    await expect(page.getByRole('link', { name: 'Admission case', exact: true }))
      .toHaveAttribute('href', manager + caseId + context);
    await expect(recheck).toHaveCount(0);
    await expect(page.getByRole('button', { name: /Upload to this exact slot/ })).toHaveCount(0);
    await expect(page.getByRole('link', { name: /Download exact clean test file/ })).toHaveCount(0);
    expect(await readTrace()).toEqual({
      writes: 1, lists: [{ after: cleanId, limit: '17' }, { limit: '17' }], contentRequests: 0,
    });
  } finally {
    expect((await request.delete(control)).ok()).toBeTruthy();
  }
});
