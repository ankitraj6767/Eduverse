import { expect, test } from '@playwright/test';

const workspace = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const originalName = 'Orchard Learning School';
const draftName = 'Śānti Learning School';
const draftColor = '#215099';

for (const field of ['name', 'color'] as const) {
  test('school manager does not confirm a different saved school ' + field, async ({ page, request, browser, baseURL }) => {
    const control = 'http://127.0.0.1:8024/health/branding-receipt';
    const mode = (value: string) => request.post(control, { data: { mode: value } });
    const anonymous = await browser.newContext({ baseURL });
    try {
      expect((await mode('wrong-' + field)).ok()).toBeTruthy();
      await page.goto('/workspace');
      await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
      await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible();
      await page.goto(workspace);
      await page.getByRole('link', { name: 'Branding settings' }).click();
      await expect(page.getByRole('heading', { name: 'Branding settings' })).toBeVisible();
      const form = page.getByRole('form', { name: 'School branding' });
      const name = form.getByLabel('School display name');
      const color = form.getByLabel('Brand color');
      const save = form.getByRole('button', { name: 'Save branding' });
      const preview = page.locator('details').filter({ hasText: 'Preview draft branding' });
      const publicPage = await anonymous.newPage();
      const anotherSchool = await anonymous.newPage();
      const checkOtherSchool = async () => {
        expect((await anotherSchool.goto('/schools/summit'))?.status()).toBe(200);
        await expect(anotherSchool.getByRole('heading', { name: 'Summit Academy' })).toBeVisible();
        await expect(anotherSchool.locator('.page-shell')).toHaveAttribute('style', /--school-color:#efe8aa/i);
      };
      const checkPublic = async (school: string, hex: string) => {
        expect((await publicPage.goto('/schools/orchard'))?.status()).toBe(200);
        await expect(publicPage.getByRole('heading', { name: school, exact: true })).toBeVisible();
        expect((await publicPage.locator('.page-shell').evaluate(node =>
          (node as HTMLElement).style.getPropertyValue('--school-color'))).trim().toLowerCase()).toBe(hex);
      };
      const prepareDraft = async () => {
        await name.fill('  ' + draftName + '  ');
        await color.fill(draftColor);
      };
      const openPreview = async () => {
        await page.getByText('Preview draft branding', { exact: true }).click();
        await expect(preview.getByRole('heading', { name: draftName, exact: true })).toBeVisible();
      };
      await expect(name).toHaveValue(originalName);
      await checkPublic(originalName, '#2b4c6b');
      await checkOtherSchool();
      await prepareDraft();
      await openPreview();
      await save.click();
      const result = form.getByRole('alert').or(form.getByRole('status'));
      // On the unmodified editor this reaches the real success message, not a missing-element timeout.
      await expect(result).toHaveText('We could not confirm the save. Reload the page to check the current settings.');
      await expect(save).toBeDisabled();
      await expect(form.getByRole('button', { name: 'Reload latest settings' })).toBeVisible();
      await expect(name).toHaveValue('  ' + draftName + '  ');
      await expect(color).toHaveValue(draftColor);
      await expect(preview.getByRole('heading', { name: draftName, exact: true })).toBeVisible();
      await checkPublic(originalName, '#2b4c6b');
      await checkOtherSchool();
      const put = { displayName: draftName, brandColor: draftColor, expectedRevision: 0 };
      expect(await (await request.get(control)).json()).toEqual({ writes: [put], revision: 0 });

      await form.getByRole('button', { name: 'Reload latest settings' }).click();
      await expect(name).toHaveValue(originalName);
      await expect(color).toHaveValue('#2b4c6b');
      expect(await (await request.get(control)).json()).toEqual({ writes: [put], revision: 0 });
      await prepareDraft();
      await save.click();
      await expect(form.getByRole('status')).toHaveText('Branding settings saved.');
      await expect(name).toHaveValue(draftName);
      await expect(color).toHaveValue(draftColor);
      expect(await (await request.get(control)).json()).toEqual({ writes: [put, put], revision: 1 });
      await checkPublic(draftName, draftColor);
      await checkOtherSchool();
    } finally {
      await anonymous.close();
      await mode('off');
    }
  });
}
