import { expect as standardExpect, test } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 120_000 });
const school = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const id = (n: number) => '3aac953d-f0d0-4d26-b7f4-' + String(n).padStart(12, '0');
const course = id(40);
const base = '/workspace/' + school + '/my-learning';
const selectedCourse = base + '?' + new URLSearchParams({ view: 'self', course });
const selectedSchedule = base + '/courses/' + course + '/published-exams';
const controls = 'http://127.0.0.1:8024/health/own-course-published-exams';
const learningControls = 'http://127.0.0.1:8024/health/member-learning';
const checkLabel = 'Check published exams for this class and subject';
const exactRead = (status: number, selected = course) => ({ school, course: selected, method: 'GET', hasQuery: false, own: true, status });

test('learner opens published class and subject exams from an exact selected course and only retries that schedule', async ({ page, context, request }) => {
  const set = async (mode: string | null) => {
    expect((await request.post(controls, { data: { mode, reset: true } })).ok()).toBe(true);
  };
  const trace = async () => {
    const response = await request.get(controls);
    expect(response.ok()).toBe(true);
    return response.json();
  };
  const exam = page.getByRole('heading', { name: 'Fictional microscope exam', exact: true });
  const unverified = page.getByRole('heading', { name: 'Published schedule unavailable', exact: true });
  const retry = page.getByRole('link', { name: 'Check this schedule again', exact: true });
  const empty = page.getByText('No published exams are listed for this class and subject in this date range.', { exact: true });
  const badTitle = 'Unverified synthetic exam must not appear';

  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  try {
    expect((await request.post(learningControls, { data: { mode: 'normal' } })).ok()).toBe(true);
    await set('whole');
    await page.goto(base);
    await page.getByRole('link', { name: 'View my courses' }).click();
    const open = page.getByRole('link', { name: 'Read course Own synthetic course' });
    await expect(open).toBeVisible();
    await expect(page.getByRole('link', { name: checkLabel })).toHaveCount(0);
    await open.click();
    await expect(page).toHaveURL(selectedCourse);
    await expect(page.getByRole('heading', { name: 'Own synthetic course' })).toBeVisible();
    const check = page.getByRole('link', { name: checkLabel, exact: true });
    await expect(check).toHaveAttribute('href', selectedSchedule);
    await check.focus();
    expect(await trace()).toEqual([]);
    await check.press('Enter');
    await expect(page).toHaveURL(selectedSchedule);
    await expect(page.getByRole('heading', { name: 'Published exams for this class and subject', exact: true })).toBeVisible();
    await expect(exam).toBeVisible();
    const row = page.getByRole('listitem').filter({ has: exam });
    await expect(row.getByText('Fixture science', { exact: true })).toBeVisible();
    await expect(row.locator('time')).toHaveText(['2090-06-02', '09:05', '09:45']);
    await expect(row.locator('time').first()).toHaveAttribute('datetime', '2090-06-02');
    expect(await trace()).toEqual([exactRead(200)]);

    const back = page.getByRole('link', { name: 'Back to my course', exact: true });
    await expect(back).toHaveAttribute('href', selectedCourse);
    await back.click();
    await expect(page).toHaveURL(selectedCourse);
    await expect(page.getByRole('heading', { name: 'Own synthetic course' })).toBeVisible();
    expect(await trace()).toEqual([exactRead(200)]);

    for (const [mode, status] of [['partial', 206], ['ranged', 200], ['wrong-course', 200]] as const) {
      await set(mode);
      await page.goto(selectedSchedule);
      await expect(unverified).toBeVisible();
      await expect(exam).toHaveCount(0);
      await expect(empty).toHaveCount(0);
      await expect(page.getByText(badTitle, { exact: true })).toHaveCount(0);
      expect(await page.content()).not.toContain(badTitle);
      await expect(retry).toHaveAttribute('href', selectedSchedule);
      expect(await trace()).toEqual([exactRead(status)]);
      await set('whole');
      await retry.click();
      await expect(page).toHaveURL(selectedSchedule);
      await expect(exam).toBeVisible();
      expect(await trace()).toEqual([exactRead(200)]);
    }

    await set('empty');
    await page.goto(selectedSchedule);
    await expect(empty).toBeVisible();
    await expect(unverified).toHaveCount(0);
    await expect(exam).toHaveCount(0);
    expect(await trace()).toEqual([exactRead(200)]);

    await set('whole');
    const other = id(41);
    expect((await page.goto(base + '/courses/' + other + '/published-exams'))?.status()).toBe(404);
    await expect(exam).toHaveCount(0);
    await expect(retry).toHaveCount(0);
    expect(await trace()).toEqual([exactRead(404, other)]);

    await set('revoked');
    expect((await page.goto(selectedSchedule))?.status()).toBe(404);
    await expect(exam).toHaveCount(0);
    await expect(empty).toHaveCount(0);
    await expect(retry).toHaveCount(0);
    expect(await trace()).toEqual([exactRead(404)]);
  } finally {
    await request.post(controls, { data: { mode: null, reset: true } });
    await request.post(learningControls, { data: { mode: null } });
  }
});

test('learner checks one published exam, sees a neutral missing selection, then rechecks only that exam', async ({ page, context, request }) => {
  const set = async (mode: string | null) => {
    expect((await request.post(controls, { data: { mode, reset: true } })).ok()).toBe(true);
  };
  const trace = async () => (await (await request.get(controls)).json());
  const examId = 'ab04f9a2-4c27-4580-af50-000000000001';
  const point = selectedSchedule + '?exam=' + examId;
  const exam = page.getByRole('heading', { name: 'Fictional microscope exam', exact: true });
  const retry = page.getByRole('link', { name: 'Check this exact exam again', exact: true });
  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  try {
    await set('whole');
    await page.goto(selectedSchedule);
    const check = page.getByRole('link', { name: 'Check this published exam: Fictional microscope exam', exact: true });
    await expect(check).toHaveAttribute('href', point);
    await check.focus();
    expect(await trace()).toEqual([exactRead(200)]);
    await check.press('Enter');
    await expect(page).toHaveURL(point);
    await expect(exam).toBeVisible();
    await expect(page.getByText('This exam is shown in the current published schedule.', { exact: false })).toBeVisible();
    expect(await trace()).toEqual([exactRead(200), exactRead(200)]);
    await expect(page.getByRole('link', { name: 'Back to this course’s published exams' })).toHaveAttribute('href', selectedSchedule);

    await set('empty');
    await retry.click();
    await expect(page).toHaveURL(point);
    await expect(exam).toHaveCount(0);
    await expect(page.getByText('Not finding this exam does not confirm cancellation.', { exact: true })).toBeVisible();
    expect(await trace()).toEqual([exactRead(200)]);

    await set('ranged');
    await retry.click();
    await expect(page.getByRole('status')).toContainText('The selected exam could not be verified.');
    await expect(exam).toHaveCount(0);
    expect(await page.content()).not.toContain('Unverified synthetic exam must not appear');
    expect(await trace()).toEqual([exactRead(200)]);

    await set('revoked');
    expect((await page.goto(point))?.status()).toBe(404);
    await expect(exam).toHaveCount(0);
    await expect(retry).toHaveCount(0);
    expect(await trace()).toEqual([exactRead(404)]);
  } finally { await set(null); }
});

test('the exact own course exam deliberately checks one current release and never displays a stale or uncertain grade', async ({ page, context, request }) => {
  const set = async (mode: string | null) => {
    expect((await request.post(controls, { data: { mode, reset: true } })).ok()).toBe(true);
  };
  const trace = async () => (await (await request.get(controls)).json());
  const exam = 'ab04f9a2-4c27-4580-af50-000000000001';
  const point = selectedSchedule + '?exam=' + exam;
  const target = point + '&check=result';
  const resultRead = (status: number) => ({ school, exam, method: 'GET', hasQuery: false, own: true, status });
  const check = page.getByRole('link', { name: 'Check my released result for this exam', exact: true });
  const retry = page.getByRole('link', { name: 'Check this exact result again', exact: true });
  const score = page.getByText('34.25 out of 40.00', { exact: true });

  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  try {
    await set('result-released');
    await page.goto(point);
    await expect(check).toHaveAttribute('href', target);
    await check.focus();
    expect(await trace()).toEqual([exactRead(200)]);
    await check.press('Enter');
    await expect(page).toHaveURL(target);
    await expect(score).toBeVisible();
    await expect(page.getByText('Synthetic released grade', { exact: true })).toBeVisible();
    await expect(page.getByRole('link', { name: /print|download/i })).toHaveCount(0);
    const back = page.getByRole('link', { name: 'Back to the selected exam schedule' });
    await expect(back).toHaveAttribute('href', point);
    expect(await trace()).toEqual([exactRead(200), exactRead(200), resultRead(200), exactRead(200)]);

    for (const [mode, status, message, readAfter] of [
      ['result-missing', 404, 'No released result was available when checked.', true],
      ['result-outage', 503, 'The released result could not be verified. No result is shown.', false],
      ['result-partial', 206, 'The released result could not be verified. No result is shown.', false],
      ['result-stale', 200, 'The released result could not be verified. No result is shown.', true],
    ] as const) {
      await set(mode);
      await retry.click();
      await expect(page.getByRole('status')).toHaveText(message);
      await expect(score).toHaveCount(0);
      await expect(page.getByText('Synthetic released grade', { exact: true })).toHaveCount(0);
      expect(await trace()).toEqual([exactRead(200), resultRead(status), ...(readAfter ? [exactRead(200)] : [])]);
    }
    await set('result-released');
    await back.click();
    await expect(page).toHaveURL(point);
    await expect(check).toBeVisible(); // normal schedule affordance remains after the result check
    await set('result-released');
    await page.goto(selectedSchedule + '?exam=ab04f9a2-4c27-4580-af50-000000000009&check=result');
    await expect(page.getByRole('status')).toHaveText('This exam was not verified in the current course schedule. No result was read.');
    expect(await trace()).toEqual([exactRead(200)]);
    await set('wrong-course');
    await page.goto(target);
    await expect(page.getByRole('status')).toHaveText('The released result could not be verified. No result is shown.');
    expect(await trace()).toEqual([exactRead(200)]);
    await set('result-late-denied');
    expect((await page.goto(target))?.status()).toBe(404);
    await expect(score).toHaveCount(0);
    expect(await trace()).toEqual([exactRead(200), resultRead(200), exactRead(404)]);
    await set('revoked');
    expect((await page.goto(target))?.status()).toBe(404);
    await expect(score).toHaveCount(0);
    expect(await trace()).toEqual([exactRead(404)]);
  } finally { await set(null); }
});
