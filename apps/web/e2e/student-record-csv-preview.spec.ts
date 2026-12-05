import { expect, test, type Page } from '@playwright/test';

const school = '/workspace/b14c6f25-732a-4aa0-90a1-cdf19dd047f9';
const readOnly = '/workspace/b14c6f25-732a-4aa0-90a1-cdf19dd047fa';
const nonmember = '/workspace/da2dac93-a7d3-4498-a5ed-0082d4b42eb8';
const grantControl = 'http://127.0.0.1:8024/health/student-record-sample';
const banner = 'Student CSV local preview';

async function signIn(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

async function openPreview(page: Page) {
  await page.getByText('Add student', { exact: true }).click();
  const preview = page.getByRole('region', { name: banner });
  const open = preview.getByRole('button', { name: 'Preview a student CSV' });
  await expect(open).toBeEnabled();
  await expect(preview.getByLabel('Choose student CSV')).toHaveCount(0);
  await open.click();
  return preview;
}

function csv(content: string) {
  return { name: 'fictional-source-FILE-NAME.csv', mimeType: 'text/csv', buffer: Buffer.from(content) };
}
const valid = csv('studentNumber,displayName\r\nEX-PREVIEW-123,FICTIONAL NAME HIDDEN BY PREVIEW\r\n');
const duplicate = csv('studentNumber,displayName\nEX-PREVIEW-123,Fiction One\n" EX-PREVIEW-123 ",Fiction Two');
const invalid = csv('studentNumber,displayName\n$FICTIONAL-INVALID-VALUE, ');

test('staff can explicitly check a CSV locally; no browser request, submission, filename or raw record appears', async ({ page }) => {
  test.setTimeout(120_000);
  await signIn(page);
  await page.goto(school);
  const preview = await openPreview(page);
  const chooser = preview.getByLabel('Choose student CSV');
  await expect(preview.getByText(/Nothing is uploaded, saved, added to the directory or checked/)).toBeVisible();
  expect(await chooser.evaluate((element: HTMLInputElement) => ({ inForm: !!element.form, name: element.name })))
    .toEqual({ inForm: false, name: '' });
  await expect(page.getByRole('link', { name: 'Download sample student CSV', exact: true })).toBeVisible();
  const create = page.getByRole('button', { name: 'Create student record' });
  await expect(create).toBeVisible();
  const ordinaryNumber = page.getByLabel('Student number', { exact: true });
  const ordinaryName = page.getByLabel('Display name', { exact: true });
  await ordinaryNumber.fill('UNSAVED-OTHER');
  await ordinaryName.fill('Fictional unsaved separate record');

  await page.waitForLoadState('networkidle');
  const outbound: string[] = [];
  page.on('request', request => outbound.push(request.method() + ' ' + request.url()));
  const status = preview.getByRole('status');
  await chooser.setInputFiles(valid);
  await expect(status).toHaveText('1 data row passes the local format check. No student records were created.');
  await expect(chooser).toHaveValue('');
  await expect(preview).not.toContainText(/FICTIONAL NAME HIDDEN|EX-PREVIEW-123|fictional-source-FILE-NAME/);

  await chooser.setInputFiles(duplicate);
  await expect(status).toHaveText('CSV format check did not pass. Review the issues below.');
  await expect(preview.getByRole('listitem')).toHaveText('Row 3: Repeated student number in this file (first seen on row 2).');
  await expect(preview).not.toContainText(/Fiction One|Fiction Two|EX-PREVIEW-123/);

  await chooser.setInputFiles(invalid);
  await expect(preview.getByRole('listitem')).toHaveCount(2);
  await expect(preview).not.toContainText(/FICTIONAL-INVALID-VALUE|Repeated student number/);

  await preview.getByRole('button', { name: 'Close CSV preview' }).click();
  await expect(chooser).toHaveCount(0);
  await preview.getByRole('button', { name: 'Preview a student CSV' }).click();
  await expect(status).toBeEmpty();
  await expect(ordinaryNumber).toHaveValue('UNSAVED-OTHER');
  await expect(ordinaryName).toHaveValue('Fictional unsaved separate record');

  await chooser.setInputFiles(valid);
  await expect(status).not.toBeEmpty();
  await page.getByText('Add student', { exact: true }).click();
  await expect(preview).toHaveCount(0);
  await openPreview(page);
  await expect(page.getByRole('region', { name: banner }).getByRole('status')).toBeEmpty();

  await chooser.setInputFiles(valid);
  await expect(status).not.toBeEmpty();
  await page.evaluate(() => window.dispatchEvent(new PageTransitionEvent('pageshow', { persisted: true })));
  await expect(status).toBeEmpty();
  expect(outbound).toEqual([]);
});

test('signed-out, read-only, other-school and reloaded revoked grants do not show the chooser', async ({ browser, page, request }) => {
  test.setTimeout(120_000);
  const setGrant = async (canCreate: boolean) => {
    const response = await request.post(grantControl, { data: { canCreate } });
    expect(response.status()).toBe(200);
    expect(await response.json()).toEqual({ canCreate });
  };
  await setGrant(true);
  try {
    await page.goto(school);
    await expect(page.getByRole('heading', { name: 'Sign in to Eduverse' })).toBeVisible();
    await expect(page.getByRole('region', { name: banner })).toHaveCount(0);
    await signIn(page);
    await page.goto(readOnly);
    await expect(page.getByRole('heading', { name: 'Student directory', exact: true })).toBeVisible();
    await expect(page.getByText('Add student', { exact: true })).toHaveCount(0);
    expect((await page.goto(nonmember))?.status()).toBe(404);
    await expect(page.getByRole('region', { name: banner })).toHaveCount(0);

    const noScript = await browser.newContext({ javaScriptEnabled: false, storageState: await page.context().storageState() });
    try {
      const staticPage = await noScript.newPage();
      await staticPage.goto(new URL(school, page.url()).href);
      await staticPage.getByText('Add student', { exact: true }).click();
      await expect(staticPage.getByRole('link', { name: 'Download sample student CSV', exact: true })).toBeVisible();
      await expect(staticPage.getByLabel('Choose student CSV')).toHaveCount(0);
    } finally {
      await noScript.close();
    }

    await page.goto(school);
    const preview = await openPreview(page);
    await preview.getByLabel('Choose student CSV').setInputFiles(valid);
    await expect(preview.getByRole('status')).toHaveText(/1 data row passes/);
    await setGrant(false);
    // No background request/grant change: a private page refresh rechecks existing staff access.
    await expect(preview.getByRole('status')).toHaveText(/1 data row passes/);
    await page.reload();
    await expect(page.getByText('Add student', { exact: true })).toHaveCount(0);
    await expect(page.getByRole('region', { name: banner })).toHaveCount(0);
  } finally {
    await setGrant(true);
  }
});
