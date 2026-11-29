import { expect, test, type Page } from '@playwright/test';

const application = '/schools/synthetic-submission-focus/apply/synthetic-cycle';
const fixture = 'http://127.0.0.1:8024/health/applicant-submission-focus';
const receipt = 'APP-1234567890ABCDEF1234567890ABCDEF';

test.beforeEach(async ({ request }) => expect((await request.put(fixture)).ok()).toBe(true));
test.afterEach(async ({ request }) => expect((await request.delete(fixture)).ok()).toBe(true));

async function reviewedForm(page: Page) {
  await page.goto(application);
  await page.getByRole('button', { name: 'Sign in to apply', exact: true }).click();
  await expect(page).toHaveURL(new RegExp(application + '$'));
  const form = page.getByRole('form', { name: 'Application details', exact: true });
  const name = form.getByLabel('Applicant name', { exact: true });
  await expect(name).toBeEnabled();
  await name.fill('Synthetic Focus Applicant');
  await form.getByRole('checkbox', { name: /reviewed these details/ }).check();
  await name.focus();
  return { form, name };
}

test('Enter hands focus to exact application status when creation is not confirmed', async ({ page, request }) => {
  const { form, name } = await reviewedForm(page);
  await name.press('Enter');
  const status = form.getByRole('link', { name: 'Check application status', exact: true });
  await expect(status).toBeFocused();
  await expect(status).toHaveAccessibleDescription(/We could not confirm submission/);
  await expect(status).toHaveAttribute('href', application);
  await expect(form.getByRole('button', { name: 'Submit application', exact: true })).toBeDisabled();

  // Keyboard activation reads the exact existing receipt; it must not resend the application.
  await page.keyboard.press('Enter');
  await expect(page.getByRole('heading', { name: 'Application status', exact: true })).toBeVisible();
  await expect(page.getByText(receipt, { exact: true })).toBeVisible();
  expect(await (await request.get(fixture)).json()).toEqual({ attempts: 1, committed: true });
});

test('unconfirmed keyboard submission preserves focus already moved outside the form', async ({ page, request }) => {
  const { form, name } = await reviewedForm(page);
  const release = Promise.withResolvers<void>();
  const arrived = Promise.withResolvers<void>();
  await page.route('**' + application, async (route) => {
    if (route.request().method() !== 'POST' || !(await route.request().headerValue('next-action'))) {
      return route.continue();
    }
    // Hold the real Next server-action response on its way back to the browser,
    // not the upstream API, so its 503 has been processed before focus changes.
    const response = await route.fetch({ maxRetries: 0 });
    arrived.resolve();
    await release.promise;
    await route.fulfill({ response });
  });

  const outside = page.getByRole('button', { name: 'Sign out', exact: true });
  try {
    await name.press('Enter');
    await arrived.promise;
    await expect(form.getByRole('button', { name: 'Submitting…', exact: true })).toBeDisabled();
    await outside.focus();
    await expect(outside).toBeFocused();
  } finally {
    release.resolve();
  }
  const status = form.getByRole('link', { name: 'Check application status', exact: true });
  await expect(status).toBeVisible();
  await expect(status).toHaveAccessibleDescription(/We could not confirm submission/);
  // Allow the post-commit focus effect to run before testing that it did not steal focus.
  await page.evaluate(() => new Promise<void>((resolve) =>
    requestAnimationFrame(() => requestAnimationFrame(() => resolve()))));
  await expect(outside).toBeFocused();
  expect(await (await request.get(fixture)).json()).toEqual({ attempts: 1, committed: true });
});
