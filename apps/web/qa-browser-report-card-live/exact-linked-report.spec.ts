import { expect, test, type Page } from '@playwright/test';
import { constants } from 'node:fs';
import { open, lstat } from 'node:fs/promises';
import { execFileSync } from 'node:child_process';
import { looksLikeReportPdf, REPORT_PDF_NAME } from '../lib/report-card-pdf-contracts.ts';
import { loadPrivateReceipt, type Version } from './private-receipt.ts';
import {
  assertFollowedLink, cedar, exactOwnedReport, guardianReports as base, guardianWeb as web, selectedChildLink, sibling, willow,
} from './linked-targets.ts';

const loginOrigin = 'http://localhost:8081';
const realm = '/realms/eduverse/';
const study = 'Synthetic V101 New Applicant';
const term = 'Synthetic V104 historical source term';
const assessment = 'Synthetic V104 retrospective assessment';
const subject = 'Synthetic retained-source subject';
const pdfRoute = base + '/pdf';
const remark = 'Synthetic continuation: second reviewed report';
const labels = { 1: 'Synthetic V104 captured report', 2: 'Synthetic V104 second captured report' } as const;
const maxPdf = 512 * 1024; // tighter guard for this exact small synthetic report
const noStore = (value: string | undefined | null) =>
  !!value?.toLowerCase().split(',').some((entry) => entry.trim() === 'no-store');

let receipt: Awaited<ReturnType<typeof loadPrivateReceipt>>;
test.beforeAll(async () => {
  // No receipt/token/password access during discovery. This private handoff
  // attests operator intent only; the runner must independently check audit.
  receipt = await loadPrivateReceipt(process.env.EDUVERSE_QA_GUARDIAN_REPORT_WORKSPACE ?? '',
    Math.floor(Date.now() / 1000));
});

async function check(stage: string, task: () => Promise<void>) {
  try { await task(); }
  catch { throw new Error('Signed guardian browser checkpoint failed: ' + stage); }
}

async function noPrivateReport(page: Page) {
  await expect(page.getByRole('article', { name: 'Released report card' })).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Download PDF' })).toHaveCount(0);
  await expect(page.getByText(assessment, { exact: true })).toHaveCount(0);
}

async function deniedPdf(page: Page, url: URL, status: number) {
  if (url.origin !== web) throw new Error();
  // Genuine browser-authored fetch. Tests intending to pass must not inject
  // a Sec-Fetch or Origin header. Never inspect/log a downstream error body.
  const res = await page.evaluate(async (target) => {
    const response = await fetch(target, { credentials: 'same-origin', mode: 'same-origin',
      redirect: 'error', cache: 'no-store', headers: { Accept: 'application/pdf' } });
    await response.body?.cancel();
    return { status: response.status, cache: response.headers.get('cache-control'),
      type: response.headers.get('content-type'), disposition: response.headers.get('content-disposition') };
  }, url.href);
  expect(res.status).toBe(status);
  expect(noStore(res.cache)).toBe(true);
  expect(res.type === 'application/pdf' || res.disposition !== null).toBe(false);
}

function exactContent(bytes: Buffer, version: Version) {
  if (bytes.length < 16 || bytes.length > maxPdf || !looksLikeReportPdf(bytes)) throw new Error();
  const text = execFileSync('/usr/bin/pdftotext', ['-layout', '-', '-'], {
    input: bytes, timeout: 4_000, maxBuffer: 64 * 1024, encoding: 'utf8',
    env: { NODE_ENV: 'test', PATH: '/usr/bin:/bin', LANG: 'C.UTF-8' }, stdio: ['pipe','pipe','pipe'],
  }).normalize('NFKC').replace(/\s+/gu, ' ');
  for (const value of [labels[version], 'Revision ' + version, study, term, assessment, subject, 'QA V101 Receiving Class / A']) {
    if (!text.includes(value)) throw new Error();
  }
  if (!/77\.5\s*\/\s*100/.test(text) || !/\bPresent\s+1\b/.test(text) ||
      [...text.matchAll(/\bRevision (\d+)\b/g)].map((match) => match[1]).join(',') !== String(version) ||
      text.includes(labels[version === 1 ? 2 : 1]) || text.includes(remark) !== (version === 2) ||
      /[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}|APP-[A-F0-9]{32}/i.test(text)) throw new Error();
}

test('real signed guardian opens and explicitly downloads only the current exact report', async ({ page, context, browser }) => {
  const version = receipt.version;
  let detail!: URL;
  let pdf!: URL;
  let pdfRequests = 0;
  let downloads = 0;
  page.on('request', (req) => {
    const target = new URL(req.url());
    if (/\/my-report-cards\/pdf$/.test(target.pathname)) pdfRequests++;
  });
  page.on('download', () => { downloads++; });

  await check('real local OIDC and existing membership', async () => {
    await page.goto('/workspace');
    const continueLogin = page.getByRole('button', { name: 'Continue to school sign-in' });
    await continueLogin.click();
    await page.waitForURL((url) => url.origin === loginOrigin && url.pathname.startsWith(realm));
    const user = page.locator('#username');
    const password = page.locator('#password');
    const login = page.locator('#kc-login');
    await expect(user).toBeVisible();
    const form = await login.evaluate((el) => {
      const parent = el.closest('form');
      return parent ? { action: parent.action, method: parent.method } : null;
    });
    if (form?.method !== 'post' || new URL(form.action).origin !== loginOrigin ||
        !new URL(form.action).pathname.startsWith(realm + 'login-actions/')) throw new Error();
    await user.fill('synthetic-new-member');
    await password.fill(receipt.password);
    await login.click();
    await page.waitForURL((url) => url.origin === web && url.pathname === '/workspace');
    await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
    await expect(page.getByRole('link', { name: /Cedar School/ })).toBeVisible();
    await expect(page.getByRole('link', { name: /Willow School/ })).toBeVisible();
    expect((await context.cookies(web)).filter((value) => value.name === 'eduverse-session' && value.httpOnly).length).toBe(1);
  });

  await check('select linked child and exact current release without automatic PDF fetch', async () => {
    await page.goto(base);
    await page.getByRole('link', { name: 'Choose a linked child' }).click();
    const childLink = page.getByRole('link', { name: 'View reports for ' + study, exact: true });
    const selected = selectedChildLink(await childLink.getAttribute('href'));
    await childLink.click();
    const openReport = page.getByRole('link', {
      name: 'Open report card for ' + term + ', ' + labels[version] + ', version ' + version, exact: true,
    });
    await expect(openReport).toBeVisible();
    assertFollowedLink(selected.url, page.url());
    detail = exactOwnedReport(await openReport.getAttribute('href'), version, selected.child);
    const other = version === 1 ? 2 : 1;
    await expect(page.getByRole('link', {
      name: 'Open report card for ' + term + ', ' + labels[other] + ', version ' + other, exact: true,
    })).toHaveCount(0);
    await openReport.click();
    const sheet = page.getByRole('article', { name: 'Released report card' });
    await expect(sheet.getByRole('heading', { name: labels[version], exact: true })).toBeVisible();
    assertFollowedLink(detail, page.url());
    await expect(sheet.getByText('Cedar School · Released version ' + version, { exact: true })).toBeVisible();
    await expect(sheet.getByText(study, { exact: true })).toBeVisible();
    await expect(sheet.getByText('QA V101 Receiving Class · Section A', { exact: true })).toBeVisible();
    await expect(sheet.getByText(term, { exact: true })).toBeVisible();
    const exams = sheet.getByRole('region', { name: 'Exam results', exact: true });
    const exam = exams.getByRole('listitem');
    await expect(exam).toHaveCount(1);
    await expect(exam.getByText(assessment, { exact: true })).toBeVisible();
    await expect(exam.getByText(subject + ' · Scored', { exact: true })).toBeVisible();
    await expect(exam.getByText('77.5 / 100 points', { exact: true })).toBeVisible();
    const attendance = sheet.getByRole('region', { name: 'Attendance', exact: true }).locator('dl > div');
    await expect(attendance).toHaveCount(1);
    await expect(attendance.locator('dt').and(page.getByText('Present', { exact: true }))).toBeVisible();
    await expect(attendance.locator('dd').and(page.getByText('1 recorded day', { exact: true }))).toBeVisible();
    if (version === 2) await expect(sheet.getByText(remark, { exact: true })).toBeVisible();
    else await expect(sheet.getByText(remark, { exact: true })).toHaveCount(0);
    const button = page.getByRole('button', { name: 'Download PDF' });
    await expect(button).toBeEnabled();
    await button.hover();
    expect(pdfRequests).toBe(0);
    expect(downloads).toBe(0);
    pdf = new URL(pdfRoute + detail.search, web);
  });

  await check('explicit intact private attachment and matching downloaded file', async () => {
    const button = page.getByRole('button', { name: 'Download PDF' });
    const [response, download] = await Promise.all([
      page.waitForResponse((response) => {
        const observed = new URL(response.url());
        return observed.origin === pdf.origin && observed.pathname === pdf.pathname &&
          observed.searchParams.size === pdf.searchParams.size &&
          [...pdf.searchParams].every(([key, value]) => observed.searchParams.get(key) === value);
      }, { timeout: 10_000 }),
      page.waitForEvent('download', { timeout: 10_000 }),
      button.click(),
    ]);
    try {
      const headers = response.headers();
      expect(response.status()).toBe(200);
      expect(noStore(headers['cache-control'])).toBe(true);
      expect(headers['cache-control']?.split(',').map((entry) => entry.trim()).includes('private')).toBe(true);
      expect(headers['content-type']).toBe('application/pdf');
      expect(headers['content-disposition']).toBe('attachment; filename="' + REPORT_PDF_NAME + '"');
      expect(headers['x-content-type-options']).toBe('nosniff');
      expect(headers['x-robots-tag']).toBe('noindex, nofollow');
      expect(headers['cross-origin-resource-policy']).toBe('same-origin');
      const sent = Number(headers['content-length']);
      if (!Number.isInteger(sent) || sent < 16 || sent > maxPdf) throw new Error();
      const downloadPath = await download.path();
      expect(download.suggestedFilename()).toBe(REPORT_PDF_NAME);
      const scratch = process.env.EDUVERSE_QA_GUARDIAN_REPORT_WORKSPACE!;
      if (!downloadPath.startsWith(scratch + '/guardian-browser-downloads/')) throw new Error();
      const file = await lstat(downloadPath);
      if (!file.isFile() || file.size < 16 || file.size > maxPdf) throw new Error();
      const bytes = await response.body();
      if (bytes.length > maxPdf || ((!headers['content-encoding'] || headers['content-encoding'] === 'identity') &&
          bytes.length !== sent)) throw new Error();
      const handle = await open(downloadPath, constants.O_RDONLY | constants.O_NOFOLLOW);
      try {
        const copy = Buffer.alloc(file.size + 1);
        const read = await handle.read(copy, 0, copy.length, 0);
        expect(read.bytesRead === file.size && copy.subarray(0, read.bytesRead).equals(bytes)).toBe(true);
      } finally { await handle.close(); }
      exactContent(bytes, version);
      await expect(page.getByRole('status').filter({ hasText: 'PDF download started.' })).toBeVisible();
      expect(pdfRequests).toBe(1);
      expect(downloads).toBe(1);
    } finally { await download.delete(); }
  });

  await check('non-current revision, wrong child, wrong tenant and anonymous are not PDF downloads', async () => {
    const old = new URL(detail);
    old.searchParams.set('version', version === 2 ? '1' : '2');
    await page.goto(old.href);
    await noPrivateReport(page);
    if (version === 2)
      await expect(page.getByRole('heading', { name: 'A newer report version is available' })).toBeVisible();
    const alternatePdf = new URL(pdf);
    alternatePdf.searchParams.set('version', old.searchParams.get('version')!);
    await deniedPdf(page, alternatePdf, 404);
    if (version === 2) {
      // A saved v1 link may only recover the same child's released list.
      // Returning must not silently open or download the current revision.
      const pdfRequestsBeforeList = pdfRequests;
      const back = page.getByRole('link', { name: 'Back to released reports', exact: true });
      const restored = selectedChildLink(await back.getAttribute('href'));
      if (restored.child !== detail.searchParams.get('child')) throw new Error();
      await back.click();
      await expect(page.getByRole('heading', { name: 'Released reports', exact: true })).toBeVisible();
      assertFollowedLink(restored.url, page.url());
      await noPrivateReport(page);
      const current = page.getByRole('link', {
        name: 'Open report card for ' + term + ', ' + labels[2] + ', version 2', exact: true,
      });
      await expect(current).toBeVisible();
      assertFollowedLink(detail, exactOwnedReport(await current.getAttribute('href'), 2, restored.child).href);
      expect(pdfRequests).toBe(pdfRequestsBeforeList);
      expect(downloads).toBe(1);
    }
    const wrongChild = new URL(pdf);
    wrongChild.searchParams.set('child', sibling);
    await deniedPdf(page, wrongChild, 404);
    await page.goto(wrongChild.href.replace('/pdf?', '?'));
    await noPrivateReport(page);
    const wrongTenant = new URL(pdf.href.replace(cedar, willow));
    await deniedPdf(page, wrongTenant, 404);
    await page.goto(wrongTenant.href.replace('/pdf?', '?'));
    await noPrivateReport(page);
    const anonymous = await browser.newContext({ serviceWorkers: 'block' });
    try {
      const publicPage = await anonymous.newPage();
      await publicPage.goto('/');
      await deniedPdf(publicPage, pdf, 401);
    } finally { await anonymous.close(); }
    expect(downloads).toBe(1);
  });
});
