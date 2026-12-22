import { expect, test } from '@playwright/test';

const configure = '/workspace/7dca3aac-9850-4a0f-a905-623427775c4c/admissions';
const reader = '/workspace/9ae40675-e6bd-4fb5-a38e-e69230ebd6c2/admissions';

test('configure-only staff create a closed structured form and resolve publication conflicts', async ({ page, context }) => {
  await page.goto(configure + '/forms');
  await expect(page).toHaveURL(/\/workspace$/);
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  await page.goto(reader);
  await expect(page.getByRole('link', { name: 'Admissions forms' })).toHaveCount(0);
  expect((await page.goto(reader + '/forms'))?.status()).toBe(404);

  await page.goto(configure);
  await expect(page.getByRole('heading', { name: 'Admission cases' })).toHaveCount(0);
  await page.getByRole('link', { name: 'Admissions forms' }).click();
  await expect(page.getByText('Both open intake and public school branding', { exact: false })).toBeVisible();
  const draft = page.getByRole('form', { name: 'Create admissions form' });
  await draft.getByLabel('Form title', { exact: true }).fill('Fixture Intake Form');
  await draft.getByLabel('Form key', { exact: true }).fill('fixture-intake');
  await draft.getByLabel('Admissions pipeline', { exact: true }).selectOption({ label: 'Fixture Intake Pipeline' });
  await draft.getByLabel('Applicant instructions (optional)').fill('Choose the intake cycle.');
  await draft.getByRole('button', { name: 'Add question' }).click();
  const question = draft.getByRole('group', { name: 'Question 1', exact: true });
  await expect(question.getByLabel('Question wording')).toBeFocused();
  await question.getByLabel('Question wording').fill('Which cycle?');
  await question.getByLabel('Question key').fill('cycle');
  await question.getByLabel('Answer required').check();
  await question.getByLabel('Option 1', { exact: true }).fill('Autumn');
  await question.getByLabel('Option 2', { exact: true }).fill('Autumn ');
  await draft.getByRole('button', { name: 'Create closed form' }).click();
  await expect(draft.getByRole('alert')).toContainText('distinct options');
  await question.getByLabel('Option 2', { exact: true }).fill('Spring');
  await draft.getByRole('button', { name: 'Add question' }).click();
  const second = draft.getByRole('group', { name: 'Question 2', exact: true });
  await second.getByLabel('Question wording').fill('Which cycle?');
  await second.getByLabel('Question key').fill('backup-cycle');
  await second.getByLabel('Option 1', { exact: true }).fill('Winter');
  await second.getByLabel('Option 2', { exact: true }).fill('Summer');
  await draft.getByRole('button', { name: 'Create closed form' }).click();
  await expect(draft.getByRole('status')).toContainText('Application intake is closed');
  await expect(page.getByText('Intake closed', { exact: true })).toBeVisible();
  await page.getByText('Review form definition', { exact: true }).click();
  await expect(page.getByText('Which cycle?', { exact: true })).toHaveCount(2);
  await page.setViewportSize({ width: 320, height: 780 });
  const preview=page.getByRole('region',{name:'Fixture Intake Form: private applicant preview'});
  await expect(preview).toBeHidden();
  const previewRequests:string[]=[];
  const recordPreviewRequest=(request:import('@playwright/test').Request)=>{
    if(request.isNavigationRequest()||request.method()!=='GET'||new URL(request.url()).pathname.startsWith('/api/'))
      previewRequests.push(request.method()+' '+request.url());
  };
  page.on('request',recordPreviewRequest);
  await page.getByText('Preview applicant layout',{exact:true}).click();
  await expect(preview.getByText('Choose the intake cycle.',{exact:true})).toBeVisible();
  await expect(preview.getByText(/Intake is closed/)).toBeVisible();
  await expect(preview.getByLabel('Applicant name',{exact:true})).toBeDisabled();
  const labels=['Question 1: Which cycle? (required)','Question 2: Which cycle?'];
  await expect(preview.locator('select')).toHaveCount(2);
  for(const [index,options] of [['Autumn','Spring'],['Winter','Summer']].entries()){
    const field=preview.getByLabel(labels[index],{exact:true});
    await expect(field).toBeDisabled();
    expect(await field.evaluate((node)=>node.id)).toBe(await preview.locator('select').nth(index).evaluate((node)=>node.id));
    await expect(field.locator('option')).toHaveText(['Select an option',...options]);
    await expect(preview.getByRole('list',{name:'Choices for '+labels[index],exact:true}).getByRole('listitem')).toHaveText(options);
  }
  await expect(preview.getByRole('form')).toHaveCount(0);
  await expect(preview.getByRole('link')).toHaveCount(0);
  await expect(preview.getByRole('button')).toHaveCount(0);
  expect(await preview.evaluate(node=>node.closest('form'))).toBeNull();
  expect(previewRequests).toEqual([]);
  page.off('request',recordPreviewRequest);
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);

  const other = await context.newPage();
  await other.goto(page.url());
  const publication = page.getByRole('form', { name: 'Publication for Fixture Intake Form' });
  const stale = other.getByRole('form', { name: 'Publication for Fixture Intake Form' });
  await publication.getByRole('button', { name: 'Open intake' }).click();
  await expect(page.getByText('Intake closed', { exact: true })).toBeVisible();
  await publication.getByLabel('I confirm this form can accept new applications when the school website is public.').check();
  await publication.getByRole('button', { name: 'Open intake' }).click();
  await expect(publication.getByRole('status')).toContainText('Application intake opened.');
  await stale.getByLabel('I confirm this form can accept new applications when the school website is public.').check();
  await stale.getByRole('button', { name: 'Open intake' }).click();
  await expect(stale.getByRole('alert')).toContainText('Your change was not saved');
  await expect(stale.getByRole('button', { name: 'Open intake' })).toBeDisabled();
  await stale.getByRole('button', { name: 'Reload publication state' }).click();
  await stale.getByLabel('I confirm new applications should stop for this form.').check();
  await stale.getByRole('button', { name: 'Close intake' }).click();
  await expect(stale.getByRole('status')).toContainText('Application intake closed.');
});

test('admissions staff can read only question and choice and older staff-created cases remain available', async ({ page }) => {
  const publicCase = '81f931ce-003c-4bb5-9f87-315b4d732859';
  const staffCase = '9ceb6851-81f8-4cf5-8cb7-68cdac854ea1';
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  expect((await page.goto(configure + '/' + publicCase))?.status()).toBe(404);
  await page.goto(reader + '/' + publicCase);
  const responses = page.getByRole('region', { name: 'Application form answers' });
  await expect(responses.getByText('Which cycle?')).toBeVisible();
  await expect(responses.getByText('Autumn')).toBeVisible();
  expect(await page.content()).not.toContain('must-not-appear');
  expect((await page.goto(reader + '/' + staffCase))?.status()).toBe(200);
  await expect(responses.getByText('No public form submission is linked to this case.')).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Fixture Staff-Entry Applicant' })).toBeVisible();
});
