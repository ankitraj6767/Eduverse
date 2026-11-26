import { expect, test } from '@playwright/test';

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const summit = '/workspace/18fb5383-c059-4782-b33f-052a73d8f850';
const route = orchard + '/my-exams';
const control = 'http://127.0.0.1:8024/health/personal-exams';

for (const account of ['family', 'student']) {
  test(`verified ${account} can see only linked published exam dates and paginated local times`, async ({ page, context }) => {
    await context.addCookies([{ name: 'fixture-' + account, value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    await page.goto('/workspace');
    await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
    await page.goto(orchard);
    await page.getByRole('link', { name: 'Exam calendar', exact: true }).click();
    await expect(page.getByRole('heading', { name: 'Exam calendar', exact: true })).toBeVisible();
    const science = page.getByRole('listitem').filter({ has: page.getByRole('heading', { name: 'Linked science exam' }) });
    await expect(science).toBeVisible();
    await expect(science.getByText('09:00 to 10:30', { exact: true })).toBeVisible();
    await expect(science.getByText('Room: Lab 2', { exact: true })).toBeVisible();
    await expect(page.getByText('Do not show this mark')).toHaveCount(0);
    await expect(page.getByText('Do not show this identifier')).toHaveCount(0);
    await expect(page.getByText('Draft exam', { exact: true })).toHaveCount(0);
    await expect(page.getByText('Cancelled exam', { exact: true })).toHaveCount(0);
    await expect(page.getByText('Unlinked exam', { exact: true })).toHaveCount(0);
    await page.getByRole('link', { name: 'Next page' }).click();
    await expect(page.getByRole('heading', { name: 'Last listed exam' })).toBeVisible();
    await expect(page.getByRole('link', { name: 'Next page' })).toHaveCount(0);
    await page.getByRole('link', { name: 'First page' }).click();
    await expect(page.getByRole('heading', { name: 'Linked science exam' })).toBeVisible();
    expect((await page.goto(summit + '/my-exams'))?.status()).toBe(404);
  });
}

test('unlinked staff and families in schools with calendar disabled cannot open it', async ({ page, browser, baseURL, request }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await page.goto(orchard);
  await expect(page.getByRole('link', { name: 'Exam calendar', exact: true })).toHaveCount(0);
  expect((await page.goto(route))?.status()).toBe(404);

  // Sign-in fixture only: model a linked account at a school that disabled the module.
  const family = await browser.newContext({ baseURL });
  try {
    await family.addCookies([{ name: 'fixture-family', value: 'enabled', domain: '127.0.0.1', path: '/authorize' }]);
    const linked = await family.newPage();
    await linked.goto('/workspace');
    await linked.getByRole('button', { name: 'Continue to school sign-in' }).click();
    expect((await request.post(control, { data: { enabled: false } })).ok()).toBeTruthy();
    await linked.goto(orchard);
    await expect(linked.getByRole('link', { name: 'My children' })).toBeVisible();
    await expect(linked.getByRole('link', { name: 'Exam calendar', exact: true })).toHaveCount(0);
    expect((await linked.goto(route))?.status()).toBe(404);
  } finally {
    await request.post(control, { data: { enabled: true } });
    await family.close();
  }
});
