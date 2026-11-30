import { expect, test } from '@playwright/test';

const school = '9ae40675-e6bd-4fb5-a38e-e69230ebd6c2';
const item = '/workspace/' + school + '/admissions/1df96e2b-a44e-4ab2-8f89-e4a143f43d01';
const fixture = 'http://127.0.0.1:8024/health/staff-admission-decision';

test.beforeEach(async ({request}) => expect((await request.put(fixture)).ok()).toBe(true));
test.afterEach(async ({request}) => expect((await request.delete(fixture)).ok()).toBe(true));

test('same-named admission decisions show different consequences and submit one exact transition', async ({page,request}) => {
  await page.goto('/workspace');
  await page.getByRole('button', {name:'Continue to school sign-in',exact:true}).click();
  await expect(page.getByRole('heading', {name:'Choose a school',exact:true})).toBeVisible();
  await page.goto(item);
  await expect(page.getByRole('heading', {name:'Synthetic decision applicant',exact:true})).toBeVisible();
  const form = page.getByRole('form', {name:'Move case',exact:true});
  const chooser = form.getByRole('combobox', {name:'Next stage',exact:true});
  await expect(chooser).toBeEnabled();
  const approved = 'Decision (final decision: Approved)';
  const rejected = 'Decision (final decision: Rejected)';
  await expect(chooser.getByRole('option', {name:approved,exact:true})).toHaveAttribute('value','accept');
  await expect(chooser.getByRole('option', {name:rejected,exact:true})).toHaveAttribute('value','decline');
  expect(await chooser.selectOption({label:rejected})).toEqual(['decline']);
  expect(await (await request.get(fixture)).json()).toEqual({moves:[]});
  await form.getByRole('button', {name:'Move case',exact:true}).click();
  await expect(page.getByRole('region', {name:'Current stage',exact:true})).toContainText('Rejected');
  await expect(form).toHaveCount(0);
  await expect(page.getByRole('heading', {name:'Enroll student',exact:true})).toHaveCount(0);
  expect(await (await request.get(fixture)).json()).toEqual({moves:[{targetStage:'decline',expectedRevision:7}]});
});
