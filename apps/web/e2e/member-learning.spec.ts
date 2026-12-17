import { expect as standardExpect, test, type Page } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 120_000 });
const school = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const foreign = '/workspace/9fcae20e-72b9-49aa-8a9f-df6d53ff84c8';
const base = school + '/my-learning';
const child = 'f4140406-c255-4030-832e-9e09760a5dbc';
const unlinked = '2ba72bdc-f2dc-4756-9d57-0c5853f7e849';
const trace = 'http://127.0.0.1:8024/health/member-learning';
const id = (n: number) => '3aac953d-f0d0-4d26-b7f4-' + String(n).padStart(12, '0');
const exact = (student: string, course?: string) => base + '?view=children&child=' + student + (course ? '&course=' + course : '');
async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
}

test('a guardian chooses an exact child and an exact published course, with safe paging and plain-text ordered lessons', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  await request.post(trace, { data: { mode: 'normal', reset: true } });
  try {
    await page.goto(school);
    await page.getByRole('link', { name: 'School learning' }).press('Enter');
    await expect(page.getByRole('heading', { name: 'School learning' })).toBeVisible();
    await expect(page.getByText('Synthetic Learner', { exact: true })).toHaveCount(0);
    await page.getByRole('link', { name: 'Choose a linked child' }).click();
    await expect(page.getByRole('heading', { name: 'Choose a linked child' })).toBeVisible();
    expect((await page.goto(exact(unlinked, id(1))))?.status()).toBe(404);
    expect((await page.goto(base + '?view=self&course=' + id(1)))?.status()).toBe(404);
    expect((await page.goto(foreign + '/my-learning?view=children&child=' + child))?.status()).toBe(404);
    expect(await (await request.get(trace)).json()).toEqual([]);

    await page.goto(base + '?view=children');
    await page.getByRole('link', { name: 'View courses for Synthetic Learner' }).click();
    const courses = page.getByRole('region', { name: 'Courses for Synthetic Learner' });
    await expect(courses.getByRole('listitem')).toHaveCount(24);
    await page.getByRole('navigation', { name: 'Course pages' }).getByRole('link', { name: 'Next page' }).click();
    await expect(courses.getByRole('listitem')).toHaveCount(1);
    await expect(courses.getByRole('heading', { name: 'Guardian course 25' })).toBeVisible();
    const open = courses.getByRole('link', { name: 'Read course Guardian course 25' });
    await open.focus();
    expect(await (await request.get(trace)).json()).toEqual([
      { child, course: null, after: '', limit: 25 }, { child, course: null, after: id(24), limit: 25 },
    ]);
    await open.press('Enter');
    await expect(page.getByRole('heading', { name: 'Guardian course 25' })).toBeVisible();
    const lessons = page.getByRole('list', { name: 'Ordered lessons' });
    await expect(lessons.getByRole('heading')).toHaveText(['First synthetic lesson', 'Second synthetic lesson']);
    await expect(lessons.getByText('<em>Plain literal</em>', { exact: false })).toBeVisible();
    await expect(lessons.locator('em, img, iframe, a')).toHaveCount(0);
    expect(await page.content()).not.toContain('private-staff-only-fixture-learning');
    await page.setViewportSize({ width: 320, height: 760 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
    expect((await page.goto(exact(child, id(25))))?.headers()['cache-control']).toContain('no-store');
    await request.post(trace, { data: { mode: 'revoked' } });
    expect((await page.reload())?.status()).toBe(404);
    await expect(page.getByRole('heading', { name: 'Guardian course 25' })).toHaveCount(0);
  } finally { await request.post(trace, { data: { mode: null } }); }
});

test('a student sees only the current placement; disabled, archived, malformed and unrelated routes fail closed', async ({ page, context, request }) => {
  await page.goto(base + '?view=self');
  await expect(page).toHaveURL(/\/workspace$/);
  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  try {
    await request.post(trace, { data: { mode: 'inactive' } });
    await page.goto(school);
    await expect(page.getByRole('link', { name: 'School learning' })).toHaveCount(0);
    expect((await page.goto(base + '?view=self'))?.status()).toBe(404);
    await request.post(trace, { data: { mode: 'unplaced' } });
    await page.goto(base);
    await expect(page.getByRole('link', { name: 'Choose a linked child' })).toHaveCount(0);
    await page.getByRole('link', { name: 'View my courses' }).click();
    await expect(page.getByText('No published courses are available for the current class placement.')).toBeVisible();
    expect((await page.goto(base + '?view=self&course=' + id(40)))?.status()).toBe(404);
    await request.post(trace, { data: { mode: 'normal' } });
    await page.goto(base + '?view=self');
    await expect(page.getByRole('heading', { name: 'Own synthetic course' })).toBeVisible();
    await expect(page.getByText('Guardian course', { exact: false })).toHaveCount(0);
    expect((await page.goto(exact(child, id(1))))?.status()).toBe(404);
    expect((await page.goto(base + '?view=self&course=' + id(41)))?.status()).toBe(404);
    await request.post(trace, { data: { mode: 'broken' } });
    await page.goto(base + '?view=self&course=' + id(40));
    await expect(page.getByRole('heading', { name: 'School learning could not load.' })).toBeVisible();
    await expect(page.getByRole('heading', { name: 'Own synthetic course' })).toHaveCount(0);
    await request.post(trace, { data: { mode: 'normal' } });
    await page.getByRole('button', { name: 'Try again' }).click();
    await expect(page.getByRole('heading', { name: 'Own synthetic course' })).toBeVisible();
  } finally { await request.post(trace, { data: { mode: null } }); }
});

test('student opens just the selected published lesson, then deliberately moves to another without carrying its body', async ({ page, context, request, browser, baseURL }) => {
  const course = id(40), first = id(96), second = id(97);
  const focus = (lesson: string) => base + '/courses/' + course + '/lessons/' + lesson;
  const catalog = base + '?' + new URLSearchParams({ view: 'self', after: id(39), course });
  const read = () => request.get(trace).then(r => r.json());
  await context.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await login(page);
  const guardian = await browser.newContext({ baseURL });
  try {
    await request.post(trace, { data: { mode: 'normal', reset: true } });
    await page.goto(catalog);
    const open = page.getByRole('link', { name: 'Open focused lesson 1: First synthetic lesson' });
    await expect(open).toBeVisible();
    await open.focus();
    expect(await read()).toEqual([{ child: null, course, after: '', limit: 30 }]);
    await open.press('Enter');
    await expect(page).toHaveURL(focus(first) + '?after=' + id(39));
    const article = page.getByRole('article', { name: 'First synthetic lesson' });
    await expect(article.getByText('<em>Plain literal</em>', { exact: false })).toBeVisible();
    await expect(article.locator('em, iframe, img')).toHaveCount(0);
    expect(await page.content()).not.toMatch(/Plain material\.|Second synthetic lesson|private-staff-only-fixture-learning/);
    await expect(page.getByRole('link', { name: 'Back to my course' })).toHaveAttribute('href', catalog + '#course-lesson-1');
    expect(await read()).toEqual(Array(2).fill({ child: null, course, after: '', limit: 30 }));
    await page.getByRole('link', { name: 'Next lesson' }).click();
    await expect(page.getByRole('article', { name: 'Second synthetic lesson' }).getByText('Plain material.')).toBeVisible();
    await expect(page.getByText('First synthetic lesson', { exact: true })).toHaveCount(0);
    expect(await page.content()).not.toContain('Next line with https://example.test/');
    await expect(page.getByRole('button', { name: /mark.*complete/i })).toHaveCount(0);
    const backToLesson = page.getByRole('link', { name: 'Back to my course' });
    await expect(backToLesson).toHaveAttribute('href', catalog + '#course-lesson-2');
    await backToLesson.click();
    await expect(page).toHaveURL(catalog + '#course-lesson-2');
    await expect(page.locator(':target')).toHaveText('Second synthetic lesson');
    expect((await page.goto(focus(second)))?.headers()['cache-control']).toContain('no-store');
    await request.post(trace, { data: { mode: 'broken' } });
    await page.goto(focus(second) + '?after=' + id(39));
    await expect(page.getByRole('region', { name: 'Lesson unavailable' })).toBeVisible();
    await expect(page.getByRole('link', { name: 'Back to my course' })).toHaveAttribute('href', catalog);
    await expect(page.getByRole('article')).toHaveCount(0);
    await request.post(trace, { data: { mode: 'normal' } });
    expect((await page.goto(focus(id(999))))?.status()).toBe(404);
    const noChild = await read();
    expect((await page.goto(focus(first) + '?child=' + child))?.status()).toBe(404);
    expect(await read()).toEqual(noChild);
    await guardian.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const family = await guardian.newPage();
    await login(family);
    expect((await family.goto(focus(first)))?.status()).toBe(404);
    expect((await family.goto(focus(first) + '/completion'))?.status()).toBe(404);
    expect(await read()).toEqual(noChild);
    await request.post(trace, { data: { mode: 'inactive' } });
    expect((await page.goto(focus(first) + '/completion'))?.status()).toBe(404);
    expect(await read()).toEqual(noChild);
    await request.post(trace, { data: { mode: 'revoked' } });
    expect((await page.goto(focus(first)))?.status()).toBe(404);
    await expect(page.getByRole('article')).toHaveCount(0);
  } finally {
    await request.post(trace, { data: { mode: null } });
    await guardian.close();
  }
});
