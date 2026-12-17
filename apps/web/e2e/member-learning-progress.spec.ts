import { expect as standardExpect, test, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 120_000 });
const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const child = 'f4140406-c255-4030-832e-9e09760a5dbc';
const base = school + '/my-learning';
const course = (n: number) => '3aac953d-f0d0-4d26-b7f4-' + String(n).padStart(12, '0');
const own = base + '?view=self&course=' + course(40);
const chosen = base + '?view=children&child=' + child + '&course=' + course(1);
const controls = 'http://127.0.0.1:8024/health/learning-completion';
const learning = 'http://127.0.0.1:8024/health/member-learning';
async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

test('student does not see optimistic completion and can safely retry an unconfirmed commit', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await request.post(learning, { data: { mode: 'normal' } });
  await request.post(controls, { data: { mode: 'commit-lost', reset: true } });
  try {
    await page.goto(own);
    const row = page.getByRole('listitem').filter({ has: page.getByRole('heading', { name: 'First synthetic lesson' }) });
    const mark = row.getByRole('button', { name: 'Mark First synthetic lesson complete' });
    await expect(page.getByText('0 of 2 lessons completed.')).toBeVisible();
    await mark.click();
    await expect(row.getByRole('alert')).toContainText('Completion could not be confirmed');
    await expect(page.getByText('0 of 2 lessons completed.')).toBeVisible();
    expect((await (await request.get(controls)).json()).saved).toHaveLength(1);
    await request.post(controls, { data: { mode: 'hold' } });
    await mark.click();
    await expect(mark).toBeDisabled();
    await expect(mark).toHaveText('Saving…');
    await expect(page.getByText('0 of 2 lessons completed.')).toBeVisible();
    await expect.poll(async () => (await (await request.get(controls)).json()).waiting).toBe(true);
    await request.post(controls, { data: { mode: 'normal', release: true } });
    await expect(row.getByRole('status')).toHaveText('Lesson completion saved.');
    await expect(row.locator('time')).toHaveAttribute('datetime', '2026-11-26');
    await expect(page.getByText('1 of 2 lessons completed.')).toBeVisible();
    await expect(mark).toHaveCount(0);
    const trace = await (await request.get(controls)).json();
    expect(trace.calls).toEqual([{ lessonId: course(96), courseId: course(40) }, { lessonId: course(96), courseId: course(40) }]);
    expect(trace.saved).toEqual([{ lessonId: course(96), completedOn: '2026-11-26' }]);
    await page.reload();
    await expect(row.locator('time')).toHaveText('2026-11-26');
    await expect(page.getByText('1 of 2 lessons completed.')).toBeVisible();

    const other = page.getByRole('button', { name: 'Mark Second synthetic lesson complete' });
    await request.post(controls, { data: { mode: 'denied-put' } });
    await other.click();
    await expect(page.getByRole('main').getByRole('alert')).toContainText('This lesson is no longer available');
    await expect(page.getByText('2 of 2 lessons completed.')).toHaveCount(0);
  } finally {
    await request.post(controls, { data: { mode: 'normal', reset: true, release: true } });
    await request.post(learning, { data: { mode: null } });
  }
});

test('guardian sees exact child history read-only; unavailable or invalid progress never looks like zero', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await request.post(learning, { data: { mode: 'normal' } });
  await request.post(controls, { data: { mode: 'normal', reset: true } });
  try {
    await page.goto(chosen);
    await expect(page.getByText('1 of 2 lessons completed.')).toBeVisible();
    await expect(page.locator('time[datetime="2026-11-25"]')).toHaveCount(1);
    await expect(page.getByRole('button', { name: /^Mark .* complete$/ })).toHaveCount(0);
    expect((await page.goto(own))?.status()).toBe(404);
    for (const mode of ['unavailable', 'wrong-lesson']) {
      await request.post(controls, { data: { mode } });
      await page.goto(chosen);
      await expect(page.getByText('Lesson completion is unavailable right now.', { exact: false })).toBeVisible();
      await expect(page.getByText(/of 2 lessons completed/)).toHaveCount(0);
      await expect(page.getByRole('button', { name: /^Mark .* complete$/ })).toHaveCount(0);
    }
    await request.post(controls, { data: { mode: 'revoked' } });
    expect((await page.reload())?.status()).toBe(404);
    await expect(page.getByText('First synthetic lesson')).toHaveCount(0);
    expect((await (await request.get(controls)).json()).calls).toEqual([]);
  } finally {
    await request.post(controls, { data: { mode: 'normal', reset: true } });
    await request.post(learning, { data: { mode: null } });
  }
});

test('an open course checks live own progress before continuing, with no completion caused by navigation', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await request.post(learning, { data: { mode: 'normal' } });
  await request.post(controls, { data: { mode: 'normal', reset: true } });
  const writer = await context.newPage();
  try {
    await page.goto(own);
    await writer.goto(own);
    await expect(page.getByText('0 of 2 lessons completed.')).toBeVisible();
    await expect(page.getByRole('link', { name: 'Check first lesson not marked complete' })).toBeVisible();
    await writer.getByRole('button', { name: 'Mark First synthetic lesson complete' }).click();
    await expect(writer.getByText('1 of 2 lessons completed.')).toBeVisible();
    await expect(page.getByText('0 of 2 lessons completed.')).toBeVisible(); // intentionally leave this tab stale

    await page.getByRole('link', { name: 'Check first lesson not marked complete' }).click();
    await expect(page.getByRole('heading', { name: 'First lesson not marked complete' })).toBeVisible();
    await expect(page.getByText('Lesson 2: Second synthetic lesson')).toBeVisible();
    const focus = page.getByRole('link', { name: 'Open this focused lesson' });
    await expect(focus).toHaveAttribute('href', base + '/courses/' + course(40) + '/lessons/' + course(97));
    await expect(page.getByRole('link', { name: 'Go to this lesson in my course' }))
      .toHaveAttribute('href', own + '#course-lesson-2');
    await expect(page.getByRole('button', { name: /^Mark .* complete$/ })).toHaveCount(0);
    await focus.click();
    await expect(page.getByRole('heading', { name: 'Second synthetic lesson' })).toBeVisible();
    await expect(page.getByText('Plain material.')).toBeVisible();
    await expect(page.getByText('First synthetic lesson', { exact: true })).toHaveCount(0);
    await page.goBack();
    await expect(page.getByRole('heading', { name: 'First lesson not marked complete' })).toBeVisible();

    await writer.getByRole('button', { name: 'Mark Second synthetic lesson complete' }).click();
    await expect(writer.getByText('2 of 2 lessons completed.')).toBeVisible();
    await page.getByRole('link', { name: 'Check this course again' }).click();
    await expect(page.getByText('Every currently published lesson in this course is marked complete.')).toBeVisible();
    await expect(focus).toHaveCount(0);
    await request.post(controls, { data: { mode: 'unavailable' } });
    await page.getByRole('link', { name: 'Check this course again' }).click();
    await expect(page.getByText('The next lesson could not be verified.', { exact: false })).toBeVisible();
    await expect(page.getByText('Every currently published lesson', { exact: false })).toHaveCount(0);
    await expect(focus).toHaveCount(0);
    const trace = await (await request.get(controls)).json();
    expect(trace.calls).toEqual([
      { lessonId: course(96), courseId: course(40) },
      { lessonId: course(97), courseId: course(40) },
    ]);
  } finally {
    await writer.close();
    await request.post(controls, { data: { mode: 'normal', reset: true, release: true } });
    await request.post(learning, { data: { mode: null } });
  }
});

test('focused student can explicitly review and complete only the exact lesson, then continue', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await request.post(learning, { data: { mode: 'normal' } });
  await request.post(controls, { data: { mode: 'normal', reset: true } });
  const focused = base + '/courses/' + course(40) + '/lessons/' + course(96);
  const primary = focused + '?after=' + course(39);
  const review = focused + '/completion?after=' + course(39);
  const trace = async () => (await request.get(controls)).json();
  const mark = page.getByRole('button', { name: 'Mark First synthetic lesson complete' });
  try {
    await page.goto(primary);
    await expect(page.getByRole('article', { name: 'First synthetic lesson' })).toBeVisible();
    await expect(mark).toHaveCount(0);
    const reviewLink = page.getByRole('link', { name: 'Review completion for this lesson' });
    await expect(reviewLink).toHaveAttribute('href', review);
    await request.post(controls, { data: { mode: 'wrong-lesson' } });
    await reviewLink.click();
    await expect(page).toHaveURL(review);
    await expect(page.getByRole('heading', { name: 'Lesson completion unavailable' })).toBeVisible();
    await expect(mark).toHaveCount(0);
    expect((await trace()).calls).toEqual([]);

    await request.post(controls, { data: { mode: 'normal' } });
    await page.getByRole('link', { name: 'Check completion again' }).click();
    await expect(mark).toBeEnabled();
    await expect(page.getByRole('link', { name: 'Back to the focused lesson' })).toHaveAttribute('href', primary);
    await expect(page.getByText(/Second synthetic lesson|Plain literal|Plain material/)).toHaveCount(0);
    await expect(page.getByText(/of 1 lessons completed/)).toHaveCount(0);
    expect((await trace()).calls).toEqual([]);
    await mark.click();
    await expect(page.getByRole('status').filter({ hasText: 'Lesson completion saved.' })).toBeVisible();
    await expect(page.locator('time[datetime="2026-11-26"]')).toHaveCount(1);
    await expect(mark).toHaveCount(0);
    await page.getByRole('link', { name: 'Check first lesson not marked complete' }).click();
    await expect(page.getByText('Lesson 2: Second synthetic lesson')).toBeVisible();
    expect((await trace()).calls).toEqual([{ lessonId: course(96), courseId: course(40) }]);
  } finally {
    await request.post(controls, { data: { mode: 'normal', reset: true, release: true } });
    await request.post(learning, { data: { mode: null } });
  }
});
