import { expect, test, type Page } from '@playwright/test';

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const teacher = '/workspace/8554818c-eb0d-41af-8c34-e89ed704ac82';
const policyOnly = '/workspace/391634b0-0598-4316-a43e-972ff3f4d12e';
const sample = '067e1c3c-0c26-4f2f-ab6a-31512ba99ce4';
const teacherExam = '41ed0bf3-6956-405d-be79-138c5986262d';
const siblingClass = '1295fb55-831f-4e85-81e0-a595e593ddbe';
const managerExam = 'b1acc723-1f1d-4c4f-bda8-3082b2db5711';
const mainStudent = 'a7861884-6d87-4300-a29e-0909701a3ee0';
const foreignStudent = 'ed2ced45-8a8d-4ccf-9697-88075702b4e3';
const name = 'Fixture Marks Learner';
const marksUrl = (workspace: string, exam?: string, student?: string) => workspace + '/exam-marks' +
  (exam ? '?' + new URLSearchParams({ exam, ...(student ? { student } : {}) }) : '');
async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}
async function setPolicy(page: Page, value: string) {
  const form = page.getByRole('form', { name: 'Set permanent mark maximum' });
  await expect(form.getByLabel('Maximum points')).toBeEnabled();
  await form.getByLabel('Maximum points').fill(value);
  await form.getByRole('button', { name: 'Set permanent maximum' }).click();
  await expect(form).toBeVisible();
  await form.getByRole('checkbox').check();
  await form.getByRole('button', { name: 'Set permanent maximum' }).click();
  await expect(page.getByRole('status').filter({ hasText: 'permanent mark maximum was set' })).toBeVisible();
  await expect(page.getByText('Permanent maximum: ' + Number(value) + ' points.')).toBeVisible();
}
async function apply(page: Page, action: string, label: string) {
  const form = page.getByRole('form', { name: 'Approve, release or withdraw exam mark' });
  await form.getByLabel('Mark action').selectOption(action);
  await form.getByRole('checkbox').check();
  await form.getByRole('button', { name: 'Apply mark action' }).click();
  await expect(page.getByRole('status').filter({ hasText: label })).toBeVisible();
}

test('exam markers see only assigned exams and exact roster; policy managers do not inherit marks', async ({ page }) => {
  await login(page);
  await page.goto(teacher);
  await expect(page.getByRole('link', { name: 'School exam calendar', exact: true })).toHaveCount(0);
  await page.getByRole('link', { name: 'Exam marks', exact: true }).click();
  await expect(page.getByRole('link', { name: 'Open marks for Fixture Assigned Marking' })).toBeVisible();
  await expect(page.getByRole('link', { name: 'Open marks for Fixture Other Class' })).toHaveCount(0);
  expect((await page.goto(marksUrl(teacher, siblingClass)))?.status()).toBe(404);
  expect((await page.goto(marksUrl(teacher, sample)))?.status()).toBe(404);
  expect((await page.goto(marksUrl(teacher, teacherExam, foreignStudent)))?.status()).toBe(404);
  await page.goto(marksUrl(teacher, teacherExam));
  await expect(page.getByRole('heading', { name: 'Students in this exam’s class' })).toBeVisible();
  await expect(page.getByText('Fixture Sensitive Roster Field')).toHaveCount(0);
  await page.getByRole('link', { name: 'Review mark for ' + name }).click();
  const form = page.getByRole('form', { name: 'Record private exam mark' });
  await expect(form).toBeVisible();
  await expect(page.getByRole('form', { name: 'Approve, release or withdraw exam mark' })).toHaveCount(0);
  const status = form.getByLabel('Mark status');
  const points = form.getByLabel('Points');
  await expect(status).toBeEnabled();
  const priorStatus = await status.inputValue();
  const priorPoints = priorStatus === 'SCORED' ? await points.inputValue() : null;
  await status.selectOption('SCORED');
  const draftPoints = priorPoints === '6.25' ? '6.20' : '6.25';
  await points.fill(draftPoints);
  const leave = page.getByRole('link', { name: 'Choose another exam' });
  const dismissed = page.waitForEvent('dialog').then(async dialog => {
    const text = dialog.message();
    await dialog.dismiss();
    expect(text).toBe('Leave this mark without saving your changes?');
  });
  await Promise.all([dismissed, leave.click()]);
  await expect(page).toHaveURL(marksUrl(teacher, teacherExam, mainStudent));
  await expect(points).toHaveValue(draftPoints);
  const accepted = page.waitForEvent('dialog').then(async dialog => {
    const text = dialog.message();
    await dialog.accept();
    expect(text).toBe('Leave this mark without saving your changes?');
  });
  await Promise.all([accepted, leave.click()]);
  await expect(page).toHaveURL(marksUrl(teacher));
  await page.getByRole('link', { name: 'Open marks for Fixture Assigned Marking' }).click();
  await page.getByRole('link', { name: 'Review mark for ' + name }).click();
  await expect(status).toHaveValue(priorStatus);
  if (priorPoints !== null) await expect(points).toHaveValue(priorPoints);
  else await expect(points).toHaveCount(0);
  await status.selectOption('ABSENT');
  await expect(form.getByLabel('Points')).toHaveCount(0);
  await form.getByRole('button', { name: 'Save private mark' }).click();
  await expect(page.getByText('Current version 1:', { exact: true })).toBeVisible();
  await expect(page.getByRole('form', { name: 'Approve, release or withdraw exam mark' })).toHaveCount(0);

  await page.goto(marksUrl(policyOnly, managerExam));
  await expect(page.getByText('Your account can manage exam policies but cannot read student marks.')).toBeVisible();
  await setPolicy(page, '20.50');
  await expect(page.getByRole('heading', { name: 'Students in this exam’s class' })).toHaveCount(0);
  expect((await page.goto(marksUrl(policyOnly, managerExam, mainStudent)))?.status()).toBe(404);
});

test('mark entry, approval, release and withdrawal preserve exact versions and previous release', async ({ page, context }) => {
  await login(page);
  await page.goto(marksUrl(orchard, sample));
  await expect(page.getByRole('heading', { name: 'Students in this exam’s class' })).toHaveCount(0);
  await setPolicy(page, '30.25');
  await page.getByRole('link', { name: 'Review mark for ' + name }).click();
  const target = marksUrl(orchard, sample, mainStudent);
  await expect(page).toHaveURL(target);
  await expect(page.getByText('No mark recorded for this student.')).toBeVisible();
  const stalePage = await context.newPage();
  await stalePage.goto(target);
  const field = page.getByRole('form', { name: 'Record private exam mark' });
  const staleField = stalePage.getByRole('form', { name: 'Record private exam mark' });
  await field.getByLabel('Mark status').selectOption('SCORED');
  await field.getByLabel('Points').fill('22.15');
  await field.getByRole('button', { name: 'Save private mark' }).click();
  await expect(page.getByText('Current version 1:', { exact: true })).toBeVisible();
  await expect(page.getByText('22.15 / 30.25 points', { exact: false })).toBeVisible();
  await expect(page.getByText('No version is released.')).toBeVisible();
  await expect(page.getByRole('option', { name: 'Release approved version (version 1)' })).toHaveCount(0);

  await staleField.getByLabel('Mark status').selectOption('SCORED');
  await staleField.getByLabel('Points').fill('23');
  await staleField.getByRole('button', { name: 'Save private mark' }).click();
  await expect(stalePage.getByRole('alert').filter({ hasText: 'The policy or mark changed' })).toBeVisible();
  await stalePage.getByRole('button', { name: 'Reload current marks' }).click();
  await expect(stalePage.getByText('Current version 1:', { exact: true })).toBeVisible();
  await stalePage.close();

  await apply(page, 'APPROVE', 'This version was approved. It was not released.');
  await expect(page.getByText('The current version is approved.')).toBeVisible();
  await apply(page, 'RELEASE', 'This version was released to authorized linked viewers.');
  await expect(page.getByText('The current version is released.')).toBeVisible();
  await field.getByLabel('Points').fill('24.05');
  await field.getByRole('button', { name: 'Save private mark' }).click();
  await expect(page.getByText('Version 1 remains released. The current version is private.')).toBeVisible();
  await expect(page.getByText('Current version 2:', { exact: true })).toBeVisible();
  const ctl = page.getByRole('form', { name: 'Approve, release or withdraw exam mark' });
  await expect(ctl.getByRole('option', { name: 'Withdraw released version (version 1)' })).toHaveCount(1);
  await apply(page, 'WITHDRAW', 'The previously released version was withdrawn.');
  await expect(page.getByText('No version is released.')).toBeVisible();
  await page.setViewportSize({ width: 320, height: 800 });
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
});


test('assigned teacher does not confirm or replay an accepted private mark recording', async ({ page, request, baseURL }) => {
  const control = 'http://127.0.0.1:8024/health/exam-mark-recording-receipt';
  const mode = (value: string) => request.post(control, { data: { mode: value } });
  expect((await mode('accepted')).ok()).toBeTruthy();
  try {
    await login(page);
    await page.goto(teacher);
    await page.getByRole('link', { name: 'Exam marks', exact: true }).click();
    await page.getByRole('link', { name: 'Open marks for Fixture Assigned Marking' }).click();
    await page.getByRole('link', { name: 'Review mark for ' + name }).click();
    const target = new URL(marksUrl(teacher, teacherExam, mainStudent), baseURL);
    await expect(page).toHaveURL(target.href);
    await expect(page.getByText('Current version 1:', { exact: true })).toBeVisible();
    const entry = page.getByRole('form', { name: 'Record private exam mark' });
    const score = entry.getByLabel('Points');
    await expect(score).toHaveValue('8.25');
    await score.fill('6.25');
    await entry.getByRole('button', { name: 'Save private mark' }).click();
    const feedback = page.getByText(/We could not confirm whether the private mark was saved|A new private mark version was saved/);
    await expect(feedback).toContainText('We could not confirm whether the private mark was saved');
    await expect(page.getByText('Current version 2:', { exact: true })).toHaveCount(0);
    await expect(page.getByRole('form', { name: 'Approve, release or withdraw exam mark' })).toHaveCount(0);
    await expect(entry.getByRole('button', { name: 'Save private mark' })).toBeDisabled();
    await expect(score).toBeDisabled();
    await expect(score).toHaveValue('6.25');
    await entry.evaluate((node) => (node as HTMLFormElement).requestSubmit());
    const beforeReload = await (await request.get(control)).json();
    expect(beforeReload).toEqual({ revision: 1, transitions: 0,
      writes: [{status:'SCORED',points:6.25,expectedRevision:1}] });

    await page.getByRole('button', { name: 'Reload current marks' }).click();
    await expect(page).toHaveURL(target.href);
    await expect(page.getByText('Current version 1:', { exact: true })).toBeVisible();
    await expect(score).toHaveValue('8.25');
    await expect(page.getByText('Current version 2:', { exact: true })).toHaveCount(0);
    expect(await (await request.get(control)).json()).toEqual(beforeReload);
  } finally {
    await mode('off');
  }
});

test('staff can verify a committed exact mark release without repeating the unconfirmed transition', async ({ page, request }) => {
  const control = 'http://127.0.0.1:8024/health/exam-mark-decision-check';
  const setMode = (mode: 'arm' | 'off') => request.post(control, { data: { mode } });
  const trace = async () => (await request.get(control)).json();
  const target = marksUrl(orchard, '11d00961-77cd-478a-9b65-75d60b387261', mainStudent);
  expect((await setMode('arm')).ok()).toBeTruthy();
  try {
    await login(page);
    await page.goto(target);
    await expect(page.getByText('No version is released.')).toBeVisible();
    const decision = page.getByRole('form', { name: 'Approve, release or withdraw exam mark' });
    await expect(decision.getByLabel('Mark action')).toBeEnabled();
    await decision.getByLabel('Mark action').selectOption('RELEASE');
    await decision.getByRole('checkbox').check();
    await decision.getByRole('button', { name: 'Apply mark action' }).click();

    const check = page.getByRole('link', { name: 'Check this exact decision' });
    await expect(check).toBeVisible();
    await expect(decision.getByRole('button', { name: 'Apply mark action' })).toBeDisabled();
    await expect(page.getByText('No version is released.')).toBeVisible();
    const before = await trace();
    const transition = { action: 'RELEASE', version: 1, expectedRevision: 2 };
    expect(before.transitions).toEqual([transition]);
    await check.click();
    await expect(page.getByRole('status').filter({ hasText: 'Reviewed mark version 1 is currently recorded as released.' })).toBeVisible();
    await expect(page.getByText(/This does not establish who made the decision/)).toBeVisible();
    await expect(page.getByText('This is a read-only check. It did not retry the change or verify notification delivery.')).toBeVisible();
    await expect(page.getByText(/9\.75|30\.25|Fixture Marks Learner/)).toHaveCount(0);
    expect(await trace()).toEqual({ exactReads: before.exactReads + 1, transitions: [transition] });
    const back = page.getByRole('link', { name: 'Back to the selected mark' });
    await expect(back).toHaveAttribute('href', target);
    await back.click();
    await expect(page.getByText('The current version is released.')).toBeVisible();
    expect(await trace()).toEqual({ exactReads: before.exactReads + 2, transitions: [transition] });
  } finally {
    expect((await setMode('off')).ok()).toBeTruthy();
  }
});
