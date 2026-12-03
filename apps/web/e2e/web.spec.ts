import { expect, test } from '@playwright/test';

test('public school finder renders distinct branded websites and rejects missing schools', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto('/');
  await page.getByLabel('School website code').fill('orchard');
  await page.getByRole('button', { name: 'Find school' }).click();
  await expect(page.getByRole('heading', { name: 'Orchard Learning School' })).toBeVisible();
  await expect(page).toHaveTitle('Orchard Learning School · Eduverse');
  await expect(page.getByText('Asia/Kolkata')).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(390);
  await page.goto('/schools/summit');
  await expect(page.getByRole('heading', { name: 'Summit Academy' })).toBeVisible();
  await expect(page.getByText('America/New York')).toBeVisible();
  expect((await page.goto('/schools/missing'))?.status()).toBe(404);
});
test('unauthenticated private routes redirect and forged sign-in posts are rejected', async ({ page, request }) => {
  await page.goto('/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6');
  await expect(page).toHaveURL(/\/workspace$/);
  await expect(page.getByRole('heading', { name: 'Sign in to Eduverse' })).toBeVisible();
  const forged = await request.post('/auth/login', { headers: { Origin: 'https://other-school.example' }, maxRedirects: 0 });
  expect(forged.status()).toBe(403);
});
test('OIDC callback establishes an HttpOnly session and honors school permissions', async ({ page, context }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  const cookie = (await context.cookies()).find((item) => item.name === 'eduverse-session');
  expect(cookie?.httpOnly).toBe(true);
  expect(cookie?.sameSite).toBe('Lax');
  expect(cookie?.value).not.toContain('synthetic-fixture-bearer');
  await page.getByRole('link', { name: /Orchard Learning School/ }).click();
  await expect(page.getByRole('heading', { name: 'Student directory', level: 1, exact: true })).toBeVisible();
  await expect(page).toHaveTitle('School workspace · Eduverse');
  await expect(page.getByRole('cell', { name: 'Synthetic Learner' })).toBeVisible();
  await page.getByText('Add student', { exact: true }).click();
  await page.getByLabel('Student number').fill('CASE-2');
  await page.getByLabel('Display name').fill('Second Synthetic Learner');
  await page.getByRole('button', { name: 'Create student record' }).click();
  await expect(page.getByRole('cell', { name: 'Second Synthetic Learner' })).toBeVisible();
  await page.getByRole('link', { name: 'School workspaces' }).click();
  await page.getByRole('link', { name: /Summit Academy/ }).click();
  await expect(page.getByRole('heading', { name: 'School workspace', level: 1, exact: true })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Student directory', level: 1, exact: true })).toHaveCount(0);
  await expect(page).toHaveTitle('School workspace · Eduverse');
  await expect(page.getByRole('table')).toHaveCount(0);
  await expect(page.getByText('Directory access isn’t enabled for your account')).toBeVisible();
  await expect(page.getByText('Add student', { exact: true })).toHaveCount(0);
  await expect(page.getByText('Synthetic Learner')).toHaveCount(0);
  await page.getByRole('button', { name: 'Sign out' }).click();
  await expect(page.getByRole('heading', { name: 'Sign in to Eduverse' })).toBeVisible();
});
test('school administrator can revise or unpublish branding but cannot overwrite another editor', async ({ page, context }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  await page.getByRole('link', { name: /Summit Academy/ }).click();
  await expect(page.getByRole('link', { name: 'Branding settings' })).toHaveCount(0);
  expect((await page.goto('/workspace/18fb5383-c059-4782-b33f-052a73d8f850/branding'))?.status()).toBe(404);

  await page.goto('/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6');
  await page.getByRole('link', { name: 'Branding settings' }).click();
  await expect(page.getByRole('heading', { name: 'Branding settings' })).toBeVisible();
  await page.setViewportSize({ width: 390, height: 844 });
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(390);
  const second = await context.newPage();
  await second.goto(page.url());
  await expect(second.getByLabel('School display name')).toHaveValue('Orchard Learning School');

  await page.getByLabel('School display name').fill('Orchard Academy');
  await page.getByLabel('Brand color').fill('#384962');
  await page.getByRole('textbox', { name: 'Timezone', exact: true }).fill('Not/A_Timezone');
  await page.getByLabel('Language tag').fill('en-GB');
  await page.getByText('Preview draft branding', { exact:true }).click();
  const preview = page.locator('details').filter({hasText:'Preview draft branding'});
  await expect(preview.getByRole('heading', { name:'Orchard Academy' })).toBeVisible();
  await expect(preview.getByText('en-GB', { exact:true })).toBeVisible();
  await expect(preview.getByRole('link')).toHaveCount(0);
  const publicPage = await context.newPage();
  expect((await publicPage.goto('/schools/orchard'))?.status()).toBe(200);
  await expect(publicPage.getByRole('heading', { name:'Orchard Learning School' })).toBeVisible();
  const timezoneReview = page.getByRole('region', { name: 'Review the school timezone change' });
  const confirmTimezone = timezoneReview.getByRole('checkbox', { name: 'Confirm this school timezone change' });
  const saveBranding = page.getByRole('button', { name: 'Save branding' });
  await expect(timezoneReview).toContainText('Saved timezone: Asia/Kolkata');
  await expect(timezoneReview).toContainText('Proposed timezone: Not/A_Timezone');
  await expect(saveBranding).toBeDisabled();
  await confirmTimezone.check();
  await saveBranding.click();
  await expect(page.getByRole('form', { name: 'School branding' }).getByRole('alert')).toContainText('timezone and language tag');
  await expect(page.getByLabel('School display name')).toHaveValue('Orchard Academy');
  await page.getByRole('textbox', { name: 'Timezone', exact: true }).fill('Europe/London');
  await expect(timezoneReview).toContainText('Proposed timezone: Europe/London');
  await expect(confirmTimezone).not.toBeChecked();
  await expect(saveBranding).toBeDisabled();
  await confirmTimezone.check();
  await saveBranding.click();
  await expect(page.getByRole('status')).toHaveText('Branding settings saved.');
  await expect(timezoneReview).toHaveCount(0);
  expect((await publicPage.goto('/schools/orchard'))?.status()).toBe(200);
  await expect(publicPage.getByRole('heading', { name: 'Orchard Academy' })).toBeVisible();
  await expect(publicPage.getByText('Europe/London')).toBeVisible();
  await expect(publicPage.getByText('en-GB')).toBeVisible();

  await second.getByLabel('School display name').fill('Stale local name');
  await second.getByRole('button', { name: 'Save branding' }).click();
  await expect(second.getByRole('form', { name: 'School branding' }).getByRole('alert')).toContainText('Your changes were not saved.');
  await expect(second.getByLabel('School display name')).toHaveValue('Stale local name');
  await expect(second.getByRole('button', { name: 'Save branding' })).toBeDisabled();
  await second.getByRole('button', { name: 'Reload latest settings' }).click();
  await expect(second.getByLabel('School display name')).toHaveValue('Orchard Academy');

  await page.getByLabel('Publish public school page').uncheck();
  await expect(preview.getByText('This visibility change is not yet saved.')).toBeVisible();
  await expect(page.getByRole('link', { name:'View public page' })).toBeVisible();
  await page.getByRole('button', { name: 'Save branding' }).click();
  await expect(page.getByRole('status')).toHaveText('Branding settings saved.');
  await expect(page.getByRole('link', { name: 'View public page' })).toHaveCount(0);
  expect((await publicPage.goto('/schools/orchard'))?.status()).toBe(404);
});
test('role catalog restricts management, supports revision-safe edits and handles duplicate names', async ({ page, context }) => {
  const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
  const summit = '/workspace/18fb5383-c059-4782-b33f-052a73d8f850';
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();

  await page.goto(summit);
  await expect(page.getByRole('link', { name: 'School roles' })).toHaveCount(0);
  expect((await page.goto(summit + '/roles'))?.status()).toBe(404);
  await page.goto('/workspace/343b14d5-3481-46e7-9c0c-3b00ec53d29c/roles');
  await expect(page.getByLabel('View school student records')).toBeVisible();
  await expect(page.getByLabel('Register students')).toHaveCount(0);
  await expect(page.getByLabel('Configure school branding')).toHaveCount(0);

  await page.goto(orchard);
  await page.getByRole('link', { name: 'School roles' }).click();
  await expect(page.getByText('Protected administrator role')).toBeVisible();
  await expect(page.getByRole('link', { name: 'Edit Administrator' })).toHaveCount(0);
  await expect(page.getByLabel('Manage school roles')).toHaveCount(0);
  expect((await page.goto(orchard + '/roles?edit=9759de50-def7-4033-96e7-a07655b789f9'))?.status()).toBe(404);

  await page.goto(orchard + '/roles');
  await page.setViewportSize({ width: 390, height: 844 });
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(390);
  const create = page.getByRole('form', { name: 'Create a role' });
  await create.getByLabel('Role name').fill('Registrar');
  await create.getByRole('button', { name: 'Create role' }).click();
  await expect(create.getByRole('alert')).toContainText('already exists');
  await create.getByLabel('Role name').fill('Directory Assistant');
  await create.getByLabel('View school student records').check();
  await create.getByRole('button', { name: 'Create role' }).click();
  await expect(create.getByRole('status')).toHaveText('Role created.');
  await page.getByRole('link', { name: 'Edit Directory Assistant' }).click();
  const editor = page.getByRole('form', { name: 'Role details' });
  await expect(editor.getByLabel('View school student records')).toBeChecked();
  const second = await context.newPage();
  await second.goto(page.url());
  const staleEditor = second.getByRole('form', { name: 'Role details' });
  await expect(staleEditor.getByLabel('Role name')).toHaveValue('Directory Assistant');
  await editor.getByLabel('Role name').fill('Registrar');
  await editor.getByRole('button', { name: 'Save role' }).click();
  await expect(editor.getByRole('alert')).toContainText('already exists');
  await editor.getByLabel('Role name').fill('Trusted Directory Assistant');
  await editor.getByLabel('Register students').check();
  await editor.getByRole('button', { name: 'Save role' }).click();
  await expect(editor.getByRole('status')).toHaveText('Role updated.');

  await staleEditor.getByLabel('Role name').fill('Unsaved alternate');
  await staleEditor.getByRole('button', { name: 'Save role' }).click();
  await expect(staleEditor.getByRole('alert')).toContainText('Your changes were not saved.');
  await expect(staleEditor.getByLabel('Role name')).toHaveValue('Unsaved alternate');
  await expect(staleEditor.getByRole('button', { name: 'Save role' })).toBeDisabled();
  await staleEditor.getByRole('button', { name: 'Reload latest role' }).click();
  await expect(staleEditor.getByLabel('Role name')).toHaveValue('Trusted Directory Assistant');
  await expect(staleEditor.getByLabel('Register students')).toBeChecked();
  await second.getByRole('link', { name: 'School roles', exact: true }).click();
  await expect(second.getByRole('link', { name: 'Edit Trusted Directory Assistant' })).toBeVisible();
});
test('active member picker paginates and scopes subjects before granting or revoking roles', async ({ page, request }) => {
  const base = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6/roles';
  const foreign = '/workspace/18fb5383-c059-4782-b33f-052a73d8f850/roles';
  const roleId = '22a2bc75-3b94-4427-bde4-cc46b70cfd58';
  const stats = 'http://127.0.0.1:8024/health/role-assignments';
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();

  const requestsBefore = (await (await request.get(stats)).json()).memberRequests.length;
  expect((await page.goto(foreign + '?edit=' + roleId + '&memberAfter=candidate-01'))?.status()).toBe(404);
  expect((await page.goto(base + '?edit=9759de50-def7-4033-96e7-a07655b789f9'))?.status()).toBe(404);
  await expect(page.getByRole('form', { name: 'Change role access' })).toHaveCount(0);
  expect((await (await request.get(stats)).json()).memberRequests).toHaveLength(requestsBefore);

  await page.goto(base + '?edit=' + roleId);
  const form = page.getByRole('form', { name: 'Change role access' });
  const subject = form.getByLabel('Member identity subject');
  await expect(form).toBeVisible();
  await page.setViewportSize({ width: 390, height: 844 });
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(390);
  await expect(subject.locator('option')).toHaveCount(25);
  await expect(subject.getByRole('option', { name: 'synthetic-member', exact: true })).toHaveCount(0);
  await expect(subject.getByRole('option', { name: 'maple-only-member' })).toHaveCount(0);
  await page.getByRole('link', { name: 'Next member page' }).click();
  await expect(page).toHaveURL(/memberAfter=candidate-24/);
  await expect(subject.locator('option')).toHaveCount(3);
  await expect(subject.getByRole('option', { name: 'candidate-24', exact: true })).toHaveCount(0);

  await subject.selectOption('synthetic-stale-member');
  await expect(form.getByText('synthetic-stale-member', { exact: true }).last()).toBeVisible();
  await form.getByRole('radio', { name: 'Grant this role' }).check();
  await form.getByRole('button', { name: 'Update role access' }).click();
  await expect(form.getByRole('alert')).toContainText('existing school membership was not found');
  await expect(subject).toHaveValue('synthetic-stale-member');
  for (const operation of ['Grant', 'Grant', 'Revoke', 'Revoke']) {
    await subject.selectOption('synthetic-member');
    await form.getByRole('radio', { name: operation + ' this role' }).check();
    await form.getByRole('button', { name: 'Update role access' }).click();
    await expect(form.getByRole('status')).toHaveText(operation === 'Grant' ? 'The member now has this role.' : 'The member no longer has this role.');
    await expect(subject).toHaveValue('');
    await expect(page).toHaveURL(/memberAfter=candidate-24/);
    const snapshot = await (await request.get(stats)).json();
    expect(snapshot.active).toEqual(operation === 'Grant' ? [roleId + ':synthetic-member'] : []);
  }
  const snapshot = await (await request.get(stats)).json();
  expect(snapshot.requests).toEqual(['PUT', 'PUT', 'DELETE', 'DELETE']);
  expect(snapshot.memberRequests).toContainEqual({ tenant: '4b015a56-bceb-48ae-bdcd-536e529ee9e6', after: 'candidate-24', limit: 25 });
  await page.getByRole('link', { name: 'First member page' }).click();
  await expect(subject.locator('option')).toHaveCount(25);
  await expect(page).not.toHaveURL(/memberAfter=/);
});
test('role access controls require hydration before choosing or submitting a change', async ({ page, browser, context, request }) => {
  const role = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6/roles?edit=22a2bc75-3b94-4427-bde4-cc46b70cfd58';
  const stats = 'http://127.0.0.1:8024/health/role-assignments';
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  const existing = (await (await request.get(stats)).json()).requests;
  const unhydrated = await browser.newContext({ javaScriptEnabled: false, storageState: await context.storageState() });
  try {
    const cold = await unhydrated.newPage();
    expect((await cold.goto(new URL(role, page.url()).toString()))?.status()).toBe(200);
    const form = cold.getByRole('form', { name: 'Change role access' });
    await expect(form).toBeVisible();
    await expect(form.getByLabel('Member identity subject')).toBeDisabled();
    await expect(form.getByRole('radio', { name: 'Grant this role' })).toBeDisabled();
    await expect(form.getByRole('radio', { name: 'Revoke this role' })).toBeDisabled();
    await expect(form.getByRole('button', { name: 'Update role access' })).toBeDisabled();
    expect((await (await request.get(stats)).json()).requests).toEqual(existing);
  } finally {
    await unhydrated.close();
  }

  await page.goto(role);
  const ready = page.getByRole('form', { name: 'Change role access' });
  await expect(ready.getByLabel('Member identity subject')).toBeEnabled();
  await expect(ready.getByRole('radio', { name: 'Grant this role' })).toBeEnabled();
  await expect(ready.getByRole('radio', { name: 'Revoke this role' })).toBeEnabled();
  await expect(ready.getByRole('button', { name: 'Update role access' })).toBeEnabled();
});
test('academic setup respects permissions and prevents placement conflicts', async ({ page }) => {
  const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
  const summit = '/workspace/18fb5383-c059-4782-b33f-052a73d8f850';
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();

  await page.goto(summit);
  await expect(page.getByRole('link', { name: 'Academic setup' })).toHaveCount(0);
  expect((await page.goto(summit + '/academics'))?.status()).toBe(404);
  await page.goto('/workspace/343b14d5-3481-46e7-9c0c-3b00ec53d29c/academics');
  await expect(page.getByRole('heading', { name: 'Academic years' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Create year' })).toHaveCount(0);

  await page.goto(orchard);
  await page.getByRole('link', { name: 'Academic setup' }).click();
  await expect(page.getByRole('link', { name: 'View classes for 2025–26' })).toBeVisible();
  await page.setViewportSize({ width: 390, height: 844 });
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(390);
  const yearForm = page.getByRole('form', { name: 'New academic year' });
  const fillYear = async (label: string, start: string, end: string) => {
    await yearForm.getByLabel('Year name').fill(label);
    await yearForm.getByLabel('Start date').fill(start);
    await yearForm.getByLabel('End date').fill(end);
    await yearForm.getByRole('button', { name: 'Create year' }).click();
  };
  await fillYear('2026–27', '2026-09-01', '2026-08-31');
  await expect(yearForm.getByRole('alert')).toContainText('end cannot be before the start');
  await fillYear('2026–27', '2026-06-01', '2027-05-31');
  await expect(yearForm.getByRole('status')).toHaveText('Academic year created.');
  await page.getByRole('link', { name: 'View classes for 2026–27' }).click();
  const classForm = page.getByRole('form', { name: 'New class' });
  for (const section of ['A', 'B']) {
    await classForm.getByLabel('Class name').fill('Grade 2');
    await classForm.getByLabel('Section').fill(section);
    await classForm.getByRole('button', { name: 'Create class' }).click();
    await expect(page.getByRole('link', { name: 'View roster for Grade 2 section ' + section })).toBeVisible();
  }
  await page.getByRole('link', { name: 'View roster for Grade 2 section A' }).click();
  const placement = page.getByRole('form', { name: 'Place a student' });
  const person = 'CASE-1 · Synthetic Learner';
  await placement.getByLabel('Student', { exact: true }).selectOption({ label: person });
  await placement.getByRole('button', { name: 'Confirm placement' }).click();
  await expect(placement.getByRole('status')).toHaveText('Student placed in this class.');
  await expect(page.getByRole('cell', { name: 'Synthetic Learner' })).toBeVisible();
  await page.getByRole('link', { name: '2026–27' }).click();
  await page.getByRole('link', { name: 'View roster for Grade 2 section B' }).click();
  await placement.getByLabel('Student', { exact: true }).selectOption({ label: person });
  await placement.getByRole('button', { name: 'Confirm placement' }).click();
  await expect(placement.getByRole('alert')).toContainText('already placed in a different class');
  await expect(page.getByRole('cell', { name: 'Synthetic Learner' })).toHaveCount(0);
});
test('class attendance is date-bound and keeps concurrent marks revision-safe', async ({ page, context }) => {
  const base = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
  const classParams = 'year=dc8631a2-0982-43d0-aa14-5c945dbfb16b&class=77ffbbe7-bd89-4554-802e-ea34ea4715fa';
  const noAccess = '/workspace/343b14d5-3481-46e7-9c0c-3b00ec53d29c/attendance?' + classParams;
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  expect((await page.goto(noAccess))?.status()).toBe(404);

  await page.goto(base + '/academics?' + classParams);
  await page.getByRole('link', { name: 'Class attendance' }).click();
  await expect(page.getByRole('heading', { name: 'Class attendance' })).toBeVisible();
  await page.setViewportSize({ width: 390, height: 844 });
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(390);
  await page.goto(base + '/attendance?' + classParams + '&date=2025-05-31');
  await expect(page.getByRole('form', { name: 'Choose attendance date' }).getByRole('alert')).toContainText('within this academic year');

  await page.getByLabel('Attendance date', { exact: true }).fill('2025-07-02');
  await page.getByRole('button', { name: 'View attendance' }).click();
  await expect(page.getByText('Not marked', { exact: true })).toHaveCount(24);
  await expect(page.getByText('Fixture Roster Member 24', { exact: true })).toHaveCount(0);
  await page.getByRole('link', { name: 'Next roster page' }).click();
  await expect(page).toHaveURL(/after=PAGE-23/);
  await expect(page.getByText('Fixture Roster Member 24', { exact: true })).toBeVisible();
  await expect(page.getByText('Synthetic Learner', { exact: true })).toHaveCount(0);
  await page.getByRole('link', { name: 'First roster page' }).click();
  const editor = page.getByRole('form', { name: /Mark attendance for Synthetic Learner/ });
  await expect(editor).toBeVisible();
  const second = await context.newPage();
  await second.goto(page.url());
  const stale = second.getByRole('form', { name: /Mark attendance for Synthetic Learner/ });
  await expect(stale.getByRole('combobox')).toHaveValue('');

  await editor.getByRole('combobox').selectOption('PRESENT');
  await editor.getByRole('button', { name: 'Save mark' }).click();
  await expect(editor.getByRole('status')).toHaveText('Attendance saved.');
  await page.reload();
  await expect(editor.getByRole('combobox')).toHaveValue('PRESENT');
  await stale.getByRole('combobox').selectOption('ABSENT');
  await stale.getByRole('button', { name: 'Save mark' }).click();
  await expect(stale.getByRole('alert')).toContainText('Another editor changed this mark');
  await expect(stale.getByRole('combobox')).toHaveValue('ABSENT');
  await expect(stale.getByRole('button', { name: 'Save mark' })).toBeDisabled();
  await stale.getByRole('button', { name: 'Reload marks' }).click();
  await expect(stale.getByRole('combobox')).toHaveValue('PRESENT');
  await stale.getByRole('combobox').selectOption('LATE');
  await stale.getByRole('button', { name: 'Save mark' }).click();
  await expect(stale.getByRole('status')).toHaveText('Attendance saved.');
  await page.reload();
  await expect(editor.getByRole('combobox')).toHaveValue('LATE');

  // This date is in the fixture's academic year but after its school-local marking cutoff.
  await page.goto(base + '/attendance?' + classParams + '&date=2026-12-01');
  await expect(page.getByRole('heading', { name: 'Attendance for 2026-12-01' })).toBeVisible();
  await expect(page.getByText('Synthetic Learner', { exact: true })).toBeVisible();
  await expect(page.getByRole('status').filter({ hasText: 'Attendance marking availability could not be verified.' }))
    .toContainText('The roster is read-only.');
  await expect(page.getByRole('form', { name: /Mark attendance for/ })).toHaveCount(0);
});
