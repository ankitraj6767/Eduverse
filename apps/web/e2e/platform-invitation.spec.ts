import { expect, test } from '@playwright/test';

const route = '/platform/schools/owner-invites';
const pendingSchool = 'a939faa8-5756-438d-906b-74bf3fc2160e';
const claimedSchool = '177ccd97-bbb6-4e59-8545-bc1fa392ad70';
const missingSchool = '25c2d727-62af-4819-8c51-ade90f40a603';
const code = 'R'.repeat(43);
const stats = 'http://127.0.0.1:8024/health/platform-invitation';

test('pending owner-code rotation requires confirmation and cannot replace a claimed owner', async ({ page, context, request }) => {
  await context.addCookies([{ name: 'fixture-operator', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByText('No schools are linked yet')).toBeVisible();
  await page.goto('/platform/schools');
  await page.getByRole('link', { name: 'Replace a pending owner code' }).click();
  await expect(page).toHaveURL(new RegExp(route + '$'));
  const form = page.getByRole('form', { name: 'Replace pending owner code' });
  const id = form.getByLabel('School ID', { exact: true });
  await id.fill(missingSchool);
  await form.getByLabel('Owner’s verified email').fill('owner.fixture@example.test');
  const button = form.getByRole('button', { name: 'Replace owner code', exact: true });
  await button.click();
  await expect(form.getByRole('alert')).toHaveCount(0);
  expect(await (await request.get(stats)).json()).toEqual({ previousUnusedCodeActive: true, requests: 0 });
  await form.getByLabel('I confirm that this invalidates any earlier unused owner code.').check();
  await button.click();
  await expect(form.getByRole('alert')).toContainText('could not be found');
  await id.fill(claimedSchool);
  await button.click();
  await expect(form.getByRole('alert')).toContainText('already been claimed. No owner was replaced.');
  expect((await (await request.get(stats)).json()).previousUnusedCodeActive).toBe(true);
  await id.fill(pendingSchool);
  await button.click();
  await expect(page.getByRole('heading', { name: 'New owner code created' })).toBeFocused();
  await expect(page.getByText('Any earlier unused owner code is now invalid.', { exact: false })).toBeVisible();
  expect(await (await request.get(stats)).json()).toEqual({ previousUnusedCodeActive: false, requests: 3 });
  expect(await page.content()).not.toContain(code);
  await expect(page.getByRole('link',{name:'Join link for this exact school'}))
    .toHaveAttribute('href','/join-school?school='+pendingSchool);
  const credential = page.getByLabel('Private replacement owner code');
  await expect(credential).toHaveCount(0);
  await page.getByRole('button', { name: 'Reveal replacement code once' }).click();
  await expect(credential).toHaveValue(code);
  await expect(credential).toBeFocused();
  expect(page.url()).not.toContain(code);
  await page.getByRole('button', { name: 'Hide replacement code permanently' }).click();
  await expect(credential).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Reveal replacement code once' })).toHaveCount(0);
  await page.reload();
  await expect(credential).toHaveCount(0);
});

test('private rotation route is not available to an ordinary school member', async ({ page }) => {
  await page.goto(route);
  await expect(page).toHaveURL(/\/workspace$/);
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  expect((await page.goto(route))?.status()).toBe(404);
  await expect(page.getByRole('form', { name: 'Replace pending owner code' })).toHaveCount(0);
});

for (const selected of [false, true]) {
  test(`school invitation uses the browser's normal sign-in form (${selected ? 'exact' : 'manual'} school)`, async ({ page }) => {
    const landing = selected ? '/join-school?school=' + pendingSchool : '/join-school';
    await page.goto(landing);
    const signIn = page.waitForResponse(response =>
      new URL(response.url()).pathname === '/auth/login' && response.request().method() === 'POST');
    await page.getByRole('button', { name: 'Sign in to use an invitation' }).click();
    expect((await signIn).status()).toBe(303);
    await expect(page).toHaveURL(url => url.pathname + url.search === landing);
    await expect(page.getByRole('heading', { name: 'Join a school' })).toBeVisible();
    const school = page.getByLabel('School ID', { exact: true });
    await expect(school).toHaveValue(selected ? pendingSchool : '');
    if (selected) await expect(school).not.toBeEditable();
    else await expect(school).toBeEditable();
    await expect(page.getByLabel('Invitation code')).toHaveValue('');
  });
}
