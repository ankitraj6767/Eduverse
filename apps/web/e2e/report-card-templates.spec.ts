import { expect, test } from '@playwright/test';

const orchardSchool = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const readerSchool = '/workspace/aedaaa5e-cb2c-47e0-9c6c-c343b3f74d79';
const orchard = orchardSchool + '/report-card-templates';
const reader = readerSchool + '/report-card-templates';
const summit = '/workspace/18fb5383-c059-4782-b33f-052a73d8f850/report-card-templates';
const seedVersion = '3a2bb9ea-cce1-49d2-aa2e-050935ee0b37';
const pinned = orchard + '?version=' + seedVersion;

test('staff append an ordered immutable version, and stale editors cannot overwrite it', async ({ page, context }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  await page.goto(orchardSchool);
  await page.getByRole('link', { name: 'Report card templates' }).click();
  await page.getByRole('link', { name: 'View Fixture midyear version 1' }).click();
  const preview = page.getByRole('list', { name: 'Exact saved section order' });
  await expect(preview.getByRole('listitem').first()).toContainText('Original exam summary');
  const stale = await context.newPage();
  await stale.goto(pinned);
  const editor = page.getByRole('form', { name: 'Create a new version' });
  await editor.getByRole('button', { name: 'Add Attendance summary' }).click();
  await editor.getByRole('button', { name: 'Move Attendance summary up' }).click();
  await editor.getByRole('textbox', { name: 'Attendance summary heading' }).fill('<em>School attendance</em>');
  await editor.getByRole('button', { name: 'Save new version' }).click();
  await expect(editor.getByRole('status')).toHaveText('The new immutable version was saved.');
  await editor.getByRole('link', { name: 'View saved version 2' }).click();
  await expect(preview.getByRole('listitem').first()).toContainText('<em>School attendance</em>');
  await expect(preview.locator('em')).toHaveCount(0);
  await expect(preview.getByRole('listitem').nth(1)).toContainText('Original exam summary');
  await expect(page.getByText('Version 2 · midyear · Read-only')).toBeVisible();

  const oldEditor = stale.getByRole('form', { name: 'Create a new version' });
  await oldEditor.getByRole('textbox', { name: 'Template name' }).fill('Stale private draft');
  await oldEditor.getByRole('button', { name: 'Save new version' }).click();
  await expect(oldEditor.getByRole('alert')).toContainText('A newer version already exists');
  await expect(oldEditor.getByRole('textbox', { name: 'Template name' })).toHaveValue('Stale private draft');
  await expect(oldEditor.getByRole('button', { name: 'Save new version' })).toBeDisabled();
  await oldEditor.getByRole('link', { name: 'Open latest templates' }).click();
  await expect(stale.getByRole('link', { name: 'View Fixture midyear version 2' })).toBeVisible();
  await expect(stale.getByRole('link', { name: 'View Fixture midyear version 1' })).toHaveCount(0);
  await stale.goto(pinned);
  const oldPreview = stale.getByRole('list', { name: 'Exact saved section order' });
  await expect(oldPreview.getByRole('listitem')).toHaveCount(1);
  await expect(oldPreview.getByRole('listitem').first()).toContainText('Original exam summary');
});

test('draft-only staff can read exact templates while configurators can create another key', async ({ page }) => {
  await page.goto('/workspace');
  await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
  expect((await page.goto(summit))?.status()).toBe(404);
  await page.goto(readerSchool);
  await page.getByRole('link', { name: 'Report card templates' }).click();
  await page.getByRole('link', { name: 'View Fixture draft-only template version 1' }).click();
  await expect(page.getByRole('list', { name: 'Exact saved section order' })).toBeVisible();
  await expect(page.getByRole('form', { name: 'Create a new version' })).toHaveCount(0);
  expect((await page.goto(reader + '?version=' + seedVersion))?.status()).toBe(404);

  await page.goto(orchard);
  const editor = page.getByRole('form', { name: 'Create a template' });
  await editor.getByRole('textbox', { name: 'Template key' }).fill('midyear');
  await editor.getByRole('textbox', { name: 'Template name' }).fill('New template');
  await editor.getByRole('button', { name: 'Create template' }).click();
  await expect(editor.getByRole('alert')).toContainText('This template key already exists');
  await editor.getByRole('textbox', { name: 'Template key' }).fill('annual-report');
  await editor.getByRole('button', { name: 'Create template' }).click();
  await expect(editor.getByRole('status')).toHaveText('The new immutable version was saved.');
  await editor.getByRole('link', { name: 'View saved version 1' }).click();
  await expect(page.getByRole('heading', { name: 'New template' })).toBeVisible();
  await expect(page.getByText('Version 1 · annual-report · Read-only')).toBeVisible();
});

test('an authorized configurator copies an exact saved version as an independent key and version 1', async ({page})=>{
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
  await page.goto(reader);
  await page.getByRole('link',{name:'View Fixture draft-only template version 1'}).click();
  await expect(page.getByRole('link',{name:'Copy as a separate template',exact:true})).toHaveCount(0);
  const readOnlySource=page.url();
  expect((await page.goto(readOnlySource+'&copy=1'))?.status()).toBe(404);

  await page.goto(pinned);
  await page.getByRole('link',{name:'Copy as a separate template',exact:true}).click();
  await expect(page).toHaveURL(/&copy=1$/);
  const editor=page.getByRole('form',{name:'Create a separate template',exact:true});
  const create=editor.getByRole('button',{name:'Create separate template',exact:true});
  const confirm=editor.getByRole('checkbox');
  const key=editor.getByRole('textbox',{name:'New template key',exact:true});
  await expect(editor.getByRole('textbox',{name:'Exam results heading'})).toHaveValue('Original exam summary');
  await expect(key).toHaveValue('');
  await key.fill('midyear');
  await confirm.check();
  await expect(create).toBeDisabled();
  await key.fill('copy-for-conference');
  await expect(confirm).not.toBeChecked();
  await editor.getByRole('textbox',{name:'Template name'}).fill('Fictional conference report');
  await confirm.check();
  await create.click();
  await expect(editor.getByRole('status')).toHaveText('Separate template created as version 1. The source was not changed.');
  await editor.getByRole('link',{name:'View saved version 1'}).click();
  await expect(page.getByRole('heading',{name:'Fictional conference report'})).toBeVisible();
  await expect(page.getByText('Version 1 · copy-for-conference · Read-only')).toBeVisible();
  await expect(page.getByRole('list',{name:'Exact saved section order'}).getByRole('listitem').first())
    .toContainText('Original exam summary');

  await page.goto(pinned);
  await expect(page.getByText('Version 1 · midyear · Read-only')).toBeVisible();
  await expect(page.getByRole('list',{name:'Exact saved section order'}).getByRole('listitem').first())
    .toContainText('Original exam summary');
});
