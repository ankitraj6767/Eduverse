import { expect, test } from '@playwright/test';

test('verified applicant submits a configured private application without school membership', async ({ page }) => {
  const password=process.env.EDUVERSE_SMOKE_INVITE_PASSWORD;
  test.skip(!password || process.env.EDUVERSE_SMOKE_ACADEMICS!=='1','Optional synthetic applicant fixture not enabled');
  await page.goto('/schools/cedar-school');
  await page.getByRole('link',{name:'Grade 5 synthetic applications'}).click();
  await expect(page.getByRole('heading',{name:'Grade 5 synthetic applications'})).toBeVisible();
  await expect(page.getByLabel('Applicant name',{exact:true})).toHaveCount(0);
  await page.getByRole('button',{name:'Sign in to apply'}).click();
  await page.locator('#username').fill('synthetic-new-member');
  await page.locator('#password').fill(password!);
  await page.locator('#kc-login').click();
  const name=page.getByLabel('Applicant name',{exact:true});
  await expect(name).toBeEnabled();
  await name.fill('Synthetic Public Applicant');
  await page.getByLabel('Preferred program (required)',{exact:true}).selectOption('Day');
  await page.getByRole('checkbox',{name:/reviewed these details/}).check();
  await page.getByRole('button',{name:'Submit application'}).click();
  await expect(page.getByRole('heading',{name:'Application status'})).toBeVisible();
  const ref=page.getByText(/^APP-[0-9A-F]{32}$/);
  await expect(ref).toBeVisible();
  const reference=await ref.textContent();
  const refreshed=await page.reload();
  expect(refreshed?.headers()['cache-control']).toContain('no-store');
  await expect(page.getByText(reference!,{exact:true})).toBeVisible();
  expect((await page.goto('/workspace/ab100000-0000-4000-8000-000000000001'))?.status()).toBe(404);
});
