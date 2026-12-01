import { expect, test } from '@playwright/test';

const orchard = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6/report-cards';
const instructor = '/workspace/8554818c-eb0d-41af-8c34-e89ed704ac82/report-cards';
const draftReader = '/workspace/aedaaa5e-cb2c-47e0-9c6c-c343b3f74d79/report-cards';
const foreign = '/workspace/18fb5383-c059-4782-b33f-052a73d8f850/report-cards';
const examTerm = '49a2ba43-f560-472a-a6e3-87d6c9e1cb29';
const otherClass = '77ffbbe7-bd89-4554-802e-ea34ea4715fa';
const stats = 'http://127.0.0.1:8024/health/report-card-discovery';

test('administrator selects an exact cohort, pages a minimal roster and opens the private composer', async ({ page }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await page.goto(orchard.replace('/report-cards', ''));
  await page.getByRole('link', { name: 'Report card drafts' }).click();
  await expect(page.getByRole('heading', { name: 'Report card drafts' })).toBeVisible();
  const cohorts = page.getByRole('navigation', { name: 'Report-card class and term pages' });
  await cohorts.getByRole('link', { name: 'Next page' }).click();
  await expect(page.getByText('Synthetic cohort 24 · Section A', { exact: true })).toBeVisible();
  await cohorts.getByRole('link', { name: 'First page' }).click();
  await page.getByRole('link', { name: 'View class roster: Grade 1, Section A, Fixture report term, Fixture report year', exact: true }).click();

  await expect(page.getByText('Hidden student number')).toHaveCount(0);
  await expect(page.getByText('Hidden student contact')).toHaveCount(0);
  await expect(page.getByRole('link', { name: 'Open report draft for Synthetic scoped learner' })).toHaveCount(0);
  await page.getByRole('navigation', { name: 'Report-card roster pages' }).getByRole('link', { name: 'Next page' }).click();
  await page.getByRole('link', { name: 'Open report draft for Synthetic scoped learner' }).click();
  await expect(page.getByRole('heading', { name: 'Report card draft', exact: true })).toBeVisible();
  await expect(page.getByText('Synthetic scoped learner')).toBeVisible();
});

test('assigned drafter can navigate only assigned cohorts and cannot query a forged cohort roster', async ({ page, request }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
  expect((await page.goto(foreign))?.status()).toBe(404);
  await page.goto(instructor);
  await expect(page.getByText('Write Class · Section A', { exact: true })).toBeVisible();
  await expect(page.getByText('Grade 1 · Section A', { exact: true })).toHaveCount(0);
  const before = await (await request.get(stats)).json();
  expect((await page.goto(instructor + '?' + new URLSearchParams({ cohort: examTerm + '~' + otherClass })))?.status()).toBe(404);
  expect(await (await request.get(stats)).json()).toEqual(before);
  await page.goto(instructor);
  await page.getByRole('link', { name: 'View class roster: Write Class, Section A, Fixture report term, Fixture report year', exact: true }).click();
  await page.getByRole('link', { name: 'Open report draft for Synthetic assigned learner' }).click();
  await expect(page.getByRole('heading', { name: 'Report card draft', exact: true })).toBeVisible();
  await expect(page.getByText('Protected principal note', { exact: true })).toBeVisible();
  // A school grant with no manageable or assigned classes yields an empty view, not a broad lookup.
  await page.goto(draftReader);
  await expect(page.getByText('No available classes and terms are listed on this page.')).toBeVisible();
});
