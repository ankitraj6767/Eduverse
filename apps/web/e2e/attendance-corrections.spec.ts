import { expect as standardExpect, test, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 120_000 });

const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const year = 'dc8631a2-0982-43d0-aa14-5c945dbfb16b';
const group = '77ffbbe7-bd89-4554-802e-ea34ea4715fa';
const date = '2025-07-10';
const studentId = 'f4140406-c255-4030-832e-9e09760a5dbc';
const query = new URLSearchParams({ year, class: group, date });
const attendance = school + '/attendance?' + query;
const corrections = school + '/attendance/corrections?' + query;
const control = 'http://127.0.0.1:8024/health/attendance-corrections';
async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}
async function requestCorrection(page: Page, status: string, text: string) {
  await page.goto(corrections);
  await page.getByRole('link', { name: 'Request correction for Synthetic Learner' }).click();
  const before = await page.request.get(control);
  expect(before.ok()).toBeTruthy();
  const originalMark = await before.json();
  const form = page.getByRole('form', { name: 'Request attendance correction' });
  await expect(form.getByLabel('Proposed attendance status')).toBeEnabled();
  await form.getByLabel('Proposed attendance status').selectOption(status);
  await form.getByLabel('Request reason').fill(text);
  await form.getByRole('button', { name: 'Submit correction request' }).click();
  // Revalidation can replace the request form and its transient action message.
  // The stored pending request and unchanged official mark are the durable evidence.
  await expect(page.getByText('A correction for this student on this date is already awaiting review.', { exact: false })).toBeVisible();
  const saved = page.getByRole('listitem').filter({ has: page.getByText(text, { exact: true }) });
  await expect(saved.getByText('Awaiting review', { exact: true })).toBeVisible();
  await expect(form).toHaveCount(0);
  const after = await page.request.get(control);
  expect(after.ok()).toBeTruthy();
  expect(await after.json()).toEqual(originalMark);
}
async function decide(page: Page, decision: string, reason: string) {
  const form = page.getByRole('form', { name: 'Decide correction for Synthetic Learner' });
  await expect(form.getByRole('combobox', { name: 'Decision', exact: true })).toBeEnabled();
  await form.getByRole('combobox', { name: 'Decision', exact: true }).selectOption(decision);
  await form.getByLabel('Decision reason').fill(reason);
  await form.getByRole('checkbox').check();
  await form.getByRole('button', { name: 'Save decision' }).click();
}
test('existing marks follow independent correction review; request and reject leave the mark untouched', async ({ page, browser, baseURL, request }) => {
  expect((await request.post(control, { data: { reset: true } })).ok()).toBeTruthy();
  await login(page);
  await page.goto(attendance);
  await expect(page.getByText('Existing marks require an approved correction.', { exact: false })).toBeVisible();
  const marked = page.getByRole('listitem').filter({ hasText: 'Synthetic Learner' });
  await expect(marked.getByRole('form')).toHaveCount(0);
  await expect(page.getByRole('listitem').filter({ hasText: 'Fixture Roster Member 01' }).getByRole('form')).toHaveCount(1);
  await page.getByRole('link', { name: 'Attendance corrections' }).click();
  await expect(page.getByRole('heading', { name: 'Attendance corrections' })).toBeVisible();
  await expect(page.getByRole('link', { name: 'Request correction for Fixture Roster Member 01' })).toHaveCount(0);
  expect((await page.goto(corrections + '&student=03f72457-534a-4a78-9173-aa975debdaff'))?.status()).toBe(404);
  expect((await page.goto(corrections.replace(date, '2027-07-10')))?.status()).toBe(404);

  const reviewerContext = await browser.newContext({ baseURL });
  try {
    await reviewerContext.addCookies([{ name: 'fixture-correction-reviewer', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const reviewer = await reviewerContext.newPage();
    await login(reviewer);
    await requestCorrection(page, 'PRESENT', '<em>Roster clarification</em>');
    await expect(page.getByRole('form', { name: 'Decide correction for Synthetic Learner' })).toHaveCount(0);
    await expect(page.getByText('Another authorized staff member must review this request.')).toBeVisible();
    expect(await (await request.get(control)).json()).toMatchObject({ status: 'ABSENT', revision: 1 });
    await reviewer.goto(corrections);
    await expect(reviewer.getByRole('heading', { name: 'Request a correction' })).toHaveCount(0);
    expect((await reviewer.goto(corrections + '&student=' + studentId))?.status()).toBe(404);
    await reviewer.goto(corrections);
    await expect(reviewer.getByText('<em>Roster clarification</em>', { exact: true })).toBeVisible();
    await expect(reviewer.locator('em', { hasText: 'Roster clarification' })).toHaveCount(0);
    await decide(reviewer, 'REJECT', 'Original mark verified.');
    await expect(reviewer.getByRole('status').filter({ hasText: 'Correction rejected.' })).toBeVisible();
    expect(await (await request.get(control)).json()).toMatchObject({ status: 'ABSENT', revision: 1 });

    await requestCorrection(page, 'PRESENT', 'New evidence reviewed.');
    await reviewer.reload();
    await decide(reviewer, 'APPROVE', 'Attendance check independently confirmed.');
    await expect(reviewer.getByRole('status').filter({ hasText: 'applied to the official attendance mark.' })).toBeVisible();
    expect(await (await request.get(control)).json()).toMatchObject({ status: 'PRESENT', revision: 2 });
    await reviewer.setViewportSize({ width: 320, height: 780 });
    expect(await reviewer.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  } finally { await reviewerContext.close(); }
});
test('approval cannot overwrite a newer official mark; stale decision offers a reload', async ({ page, browser, baseURL, request }) => {
  expect((await request.post(control, { data: { reset: true } })).ok()).toBeTruthy();
  await login(page);
  await requestCorrection(page, 'EXCUSED', 'Review candidate before replacement.');
  const reviewerContext = await browser.newContext({ baseURL });
  try {
    await reviewerContext.addCookies([{ name: 'fixture-correction-reviewer', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const reviewer = await reviewerContext.newPage();
    await login(reviewer);
    await reviewer.goto(corrections);
    expect((await request.post(control, { data: { status: 'LATE' } })).ok()).toBeTruthy();
    await decide(reviewer, 'APPROVE', 'I reviewed the initial mark.');
    await expect(reviewer.getByRole('alert').filter({ hasText: 'The mark or request changed' })).toBeVisible();
    await expect(reviewer.getByRole('button', { name: 'Save decision' })).toBeDisabled();
    await expect(reviewer.getByRole('button', { name: 'Reload current attendance' })).toBeVisible();
    expect(await (await request.get(control)).json()).toMatchObject({ status: 'LATE', revision: 2 });
  } finally { await reviewerContext.close(); }
});


test('a committed decision with an incomplete receipt is checked read-only without resending', async ({ page, browser, baseURL, request }) => {
  expect((await request.post(control, { data: { reset: true } })).ok()).toBeTruthy();
  const reviewerContext = await browser.newContext({ baseURL });
  try {
    await login(page);
    await requestCorrection(page, 'EXCUSED', 'Synthetic reason for exact recovery.');
    await reviewerContext.addCookies([{ name: 'fixture-correction-reviewer', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const reviewer = await reviewerContext.newPage();
    await login(reviewer);
    await reviewer.goto(corrections);
    expect((await request.post(control, { data: { decisionEnvelope: 'partial' } })).ok()).toBeTruthy();
    await decide(reviewer, 'APPROVE', 'Synthetic independently reviewed evidence.');
    await expect(reviewer.getByRole('alert').filter({ hasText: 'without resending the decision' })).toBeVisible();
    await expect(reviewer.getByText('Correction approved and applied to the official attendance mark.')).toHaveCount(0);
    await expect(reviewer.getByRole('button', { name: 'Save decision' })).toBeDisabled();
    const recovery = reviewer.getByRole('link', { name: 'Check this exact saved correction', exact: true });
    const href = await recovery.getAttribute('href');
    expect(href).toMatch(new RegExp('^'+school+'/attendance/corrections/[a-f0-9-]+[?]'));
    expect(Object.fromEntries(new URL(href!, 'http://fixture.local').searchParams)).toEqual({ year, class: group, date });
    await recovery.click();
    await expect(reviewer.getByRole('heading', { name: 'Saved attendance correction' })).toBeVisible();
    await expect(reviewer.getByText('Approved', { exact: true })).toBeVisible();
    await expect(reviewer.getByText('The correction is approved. We couldn’t verify the current official mark.')).toBeVisible();

    // The requester independently has the existing attendance read. No role
    // is added to the correction-only reviewer to prove the current mark.
    await page.goto(href!);
    await expect(page.getByText('The current official mark matches this approval: Excused.')).toBeVisible();
    expect(await (await request.get(control)).json()).toMatchObject({ status: 'EXCUSED', revision: 2 });
    expect(await (await request.get(control + '?decisionAttempts=1')).json()).toEqual({ decisionAttempts: 1 });
  } finally {
    await reviewerContext.close();
    expect((await request.post(control, { data: { reset: true } })).ok()).toBeTruthy();
  }
});

test('a correction-only reviewer can select a school date without loading the class roster or carrying a prior page', async ({ browser, baseURL }) => {
  const reviewerContext = await browser.newContext({ baseURL });
  try {
    await reviewerContext.addCookies([{ name: 'fixture-correction-reviewer', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const reviewer = await reviewerContext.newPage();
    await login(reviewer);
    await reviewer.goto(corrections + '&after=266ec2d9-d684-49d8-8c9b-ab8410aff407');
    const datePicker = reviewer.getByRole('form', { name: 'Choose date for correction history', exact: true });
    await expect(datePicker.getByLabel('Correction history date', { exact: true })).toHaveValue(date);
    await expect(reviewer.getByRole('link', { name: 'Back to school workspace', exact: true })).toBeVisible();
    await expect(reviewer.getByRole('heading', { name: 'Request a correction' })).toHaveCount(0);
    await datePicker.getByRole('button', { name: 'Show corrections for this date', exact: true }).click();
    expect(Object.fromEntries(new URL(reviewer.url()).searchParams)).toEqual({ year, class: group, date });
    await expect(reviewer.getByRole('heading', { name: 'Correction requests in this class', exact: true })).toBeVisible();
    const unauthorizedDate = '2027-07-10';
    await datePicker.getByLabel('Correction history date', { exact: true }).fill(unauthorizedDate);
    const denied = reviewer.waitForResponse(response => response.request().isNavigationRequest() &&
      new URL(response.url()).searchParams.get('date') === unauthorizedDate);
    await datePicker.getByRole('button', { name: 'Show corrections for this date', exact: true }).click();
    expect((await denied).status()).toBe(404);
    expect(Object.fromEntries(new URL(reviewer.url()).searchParams)).toEqual({ year, class: group, date: unauthorizedDate });
  } finally { await reviewerContext.close(); }
});


test('temporary correction history or mark outages preserve both selected pages for one manual read', async ({ page, request }) => {
  expect((await request.post(control, { data: { reset: true } })).ok()).toBeTruthy();
  const initialMark = await (await request.get(control)).json();
  await login(page);
  const selected = {
    year, class: group, date,
    after: '266ec2d9-d684-49d8-8c9b-ab8410aff407',
    markAfter: '266ec2d9-d684-49d8-8c9b-ab8410aff408',
    student: studentId,
  };
  const exact = school + '/attendance/corrections?' + new URLSearchParams(selected);
  try {
    for (const readFault of ['history', 'marks']) {
      expect((await request.post(control, { data: { readFault } })).ok()).toBeTruthy();
      await page.goto(exact);
      await expect(page.getByRole('heading', { name: 'Attendance corrections could not be checked' })).toBeVisible();
      await expect(page.getByText('Synthetic Learner', { exact: false })).toHaveCount(0);
      await expect(page.getByText('No correction requests are available on this page.')).toHaveCount(0);
      await expect(page.getByRole('form', { name: 'Request attendance correction' })).toHaveCount(0);
      await expect(page.getByRole('form', { name: /^Decide correction for/ })).toHaveCount(0);
      const retry = page.getByRole('link', { name: 'Reload these attendance corrections' });
      await expect(retry).toHaveAttribute('href', exact);
      expect((await request.post(control, { data: { readFault: null } })).ok()).toBeTruthy();
      // Recovery is an explicit new navigation, not an automatic request or submit.
      await expect(retry).toBeVisible();
      await retry.click();
      await expect(page.getByRole('form', { name: 'Request attendance correction' })).toBeVisible();
      await expect(page.getByText('Synthetic Learner · Recorded as Absent · Revision 1')).toBeVisible();
      expect(Object.fromEntries(new URL(page.url()).searchParams)).toEqual(selected);
      expect(await (await request.get(control)).json()).toEqual(initialMark);
    }
  } finally {
    await request.post(control, { data: { readFault: null } });
  }
});
