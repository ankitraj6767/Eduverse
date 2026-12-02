import { expect, test, type APIRequestContext, type Page } from '@playwright/test';

const school = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const otherSchool = 'c39b7dea-600e-4094-93e4-1be402f6bba9';
const year = 'dc8631a2-0982-43d0-aa14-5c945dbfb16b', cls = '6f58fcb6-086d-4bb1-884a-f7f39e5f8f76';
const assignment = 'c2af2936-e58e-4583-905b-aae9727564ea', learner = '10814656-0bd8-4a7d-9b76-64a4c694ab78';
const scope = new URLSearchParams({ year, class: cls });
const roster = '/workspace/' + school + '/homework/' + assignment + '/submissions?' + scope;
const exact = roster + '&student=' + learner;
const observer = 'http://127.0.0.1:8024/health/homework-draft-readback';
const feedback = `/api/v1/schools/${school}/academic-years/${year}/classes/${cls}/homework/${assignment}/submissions/${learner}/feedback`;
const get = { method: 'GET', publication: false };
const put = { method: 'PUT', publication: false };
const saved = { revision: 1, submissionRevision: 1, published: false };

async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school', exact: true })).toBeVisible();
}
async function update(request: APIRequestContext, command: 'arm' | 'reply' | 'off', mode = command === 'reply' ? 'replied' : command) {
  const response = await request.post(observer, { data: { command } });
  expect(response.ok()).toBe(true);
  expect(await response.json()).toEqual({ mode });
}
async function observations(request: APIRequestContext) {
  const response = await request.get(observer);
  expect(response.ok()).toBe(true);
  return response.json();
}

test('teacher checks one committed draft after the reply is unavailable without resending or releasing it', async ({ page, browser, baseURL, request }) => {
  await update(request, 'arm');
  try {
    await login(page);
    await page.goto(roster);
    await page.getByRole('link', { name: 'Review submission for Synthetic Draft Readback Learner', exact: true }).click();
    await expect(page).toHaveURL(url => url.pathname + url.search === exact);
    const grade = page.getByRole('form', { name: 'Save feedback draft', exact: true });
    const release = page.getByRole('form', { name: 'Feedback visibility', exact: true });
    const check = page.getByRole('button', { name: 'Check saved draft feedback', exact: true });
    const note = 'Compare evidence with one more example.';
    await expect(page.getByText('No feedback saved.', { exact: true })).toBeVisible();
    await expect(check).toHaveCount(0);
    expect(await observations(request)).toEqual({ mode: 'arm', calls: [get], writes: [], saved: null });
    await grade.getByLabel('Score', { exact: true }).fill('8');
    await grade.getByLabel('Maximum score').fill('10');
    await grade.getByLabel('Comment (optional)').fill(note);
    await grade.getByRole('button', { name: 'Save draft feedback', exact: true }).click();

    await expect(grade.getByRole('button', { name: 'Saving…', exact: true })).toBeDisabled();
    await expect(check).toHaveCount(0);
    await expect(release).toHaveCount(0);
    const writes = [{ method: 'PUT', path: feedback }];
    await expect.poll(() => observations(request)).toEqual({ mode: 'pending', calls: [get, get, put], writes, saved });
    await update(request, 'reply');

    await expect(page.getByText('The draft save was not confirmed. Check the exact saved feedback before making another change.', { exact: true })).toBeVisible();
    await expect(grade.getByRole('button', { name: 'Save draft feedback', exact: true })).toBeDisabled();
    await expect(grade.getByLabel('Comment (optional)')).toHaveValue(note);
    await expect(release).toHaveCount(0);
    expect(await observations(request)).toEqual({ mode: 'replied', calls: [get, get, put], writes, saved });

    await check.click();
    await expect(page.getByText('The saved feedback matches the reviewed draft for that answer version. No change was sent by this check.', { exact: true })).toBeVisible();
    await expect(check).toHaveCount(0);
    await expect(grade.getByRole('button', { name: 'Save draft feedback', exact: true })).toBeDisabled();
    await expect(release).toHaveCount(0);
    await expect(page).toHaveURL(url => url.pathname + url.search === exact);
    const observed = { mode: 'replied', calls: [get, get, put, get], writes, saved };
    expect(await observations(request)).toEqual(observed);

    const studentContext = await browser.newContext({ baseURL });
    try {
      await studentContext.addCookies([{ name: 'fixture-student', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
      const studentPage = await studentContext.newPage();
      await login(studentPage);
      expect((await studentPage.goto(exact))?.status()).toBe(404);
      await expect(studentPage.getByRole('button', { name: 'Check saved draft feedback', exact: true })).toHaveCount(0);
      await expect(studentPage.getByText(note, { exact: true })).toHaveCount(0);
    } finally { await studentContext.close(); }
    expect(await observations(request)).toEqual(observed);

    expect((await page.goto(exact.replace('/workspace/' + school + '/', '/workspace/' + otherSchool + '/')))?.status()).toBe(404);
    await expect(page.getByText(note, { exact: true })).toHaveCount(0);
    expect(await observations(request)).toEqual(observed);
  } finally { await update(request, 'off'); }
});
