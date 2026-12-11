import {expect, test, type Page} from '@playwright/test';

const manager = '/workspace/836fe27e-a88d-4222-9ecf-fa8e8f5a450d';
const reader = '/workspace/19d46c90-bb7c-44d2-b15d-af6353df77e1';
const disabled = '/workspace/bcf4eb4e-923c-41d5-a8ce-aab3a09e4dbe';
const unprivileged = '/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const seeded = '/f4201db5-1766-4504-8348-93dfd8349f56';
const base = '/library';

async function login(page: Page) {
  await page.goto('/workspace');
  await page.getByRole('button', {name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading', {name:'Choose a school'})).toBeVisible();
}
test('staff read and manage are separate; module-disabled and unprivileged users have no staff inventory', async ({page}) => {
  await login(page);
  for (const id of [disabled, unprivileged]) {
    await page.goto(id);
    await expect(page.getByRole('link', {name:'Staff library'})).toHaveCount(0);
    expect((await page.goto(id + base))?.status()).toBe(404);
    expect((await page.goto(id + base + seeded))?.status()).toBe(404);
  }
  await page.goto(reader);
  await page.getByRole('link', {name:'Staff library'}).click();
  await expect(page.getByRole('link', {name:'Create a book draft'})).toHaveCount(0);
  await expect(page.getByText('STAFF.SEED-01')).toHaveCount(0);
  await page.getByRole('link', {name:'Seeded reading title'}).click();
  await expect(page.getByRole('heading', {name:'STAFF.SEED-01'})).toBeVisible();
  await expect(page.getByRole('form', {name:'Change book state'})).toHaveCount(0);
  await expect(page.getByText('Retire this copy')).toHaveCount(0);
  expect((await page.goto(reader + base + '/new'))?.status()).toBe(404);
});

test('manager creates canonical draft, publishes explicitly, refuses stale changes, and retires an exact copy', async ({page, context}) => {
  await login(page);
  await page.setViewportSize({width:320, height:820});
  await page.goto(manager + base);
  await page.getByRole('link', {name:'Create a book draft'}).click();
  await page.getByLabel('Book title').fill('Fictional shelf guide');
  await page.getByLabel('ISBN (optional)').fill('9780306406158');
  await page.getByRole('button', {name:'Create private draft'}).click();
  const draft = page.getByRole('form', {name:'Create a book draft'});
  await expect(draft.getByRole('alert')).toContainText('valid ISBN-10 or ISBN-13');
  await page.getByLabel('ISBN (optional)').fill('0-306-40615-2');
  await page.getByRole('button', {name:'Create private draft'}).click();
  await page.getByRole('link', {name:'Open new book draft'}).click();
  await expect(page.getByRole('heading', {name:'Fictional shelf guide'})).toBeVisible();
  const bookUrl = page.url();
  const summary = page.getByRole('region', {name:'Book record'});
  await expect(summary.getByText('9780306406157')).toBeVisible();
  await expect(summary.getByText('Private draft', {exact:false})).toBeVisible();
  await page.getByLabel('Accession code').fill('shelf-a.01');
  await page.getByRole('button', {name:'Add physical copy'}).click();
  await expect(page.getByRole('heading', {name:'SHELF-A.01'})).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  expect(await page.content()).not.toContain('must-not-expose-hidden-value');

  const stale = await context.newPage();
  await stale.goto(bookUrl);
  await stale.getByLabel('Book action').selectOption('ARCHIVED');
  await stale.getByLabel('I confirm permanently archiving this book').check();
  const form = page.getByRole('form', {name:'Change book state'});
  await form.getByLabel('Book action').selectOption('PUBLISHED');
  await expect(form.getByRole('button', {name:'Publish book'})).toBeDisabled();
  await form.getByLabel('I confirm publishing this book to the school catalogue.').check();
  await form.getByRole('button', {name:'Publish book'}).click();
  await expect(summary.getByText('Published', {exact:false}).first()).toBeVisible();
  await stale.getByRole('button', {name:'Archive permanently'}).click();
  await expect(stale.getByRole('form', {name:'Change book state'}).getByRole('alert')).toContainText('record changed');
  await stale.close();

  await page.getByText('Retire this copy', {exact:true}).click();
  const retire = page.getByRole('form', {name:'Retire copy SHELF-A.01'});
  await retire.getByRole('button', {name:'Confirm retirement'}).click();
  await expect(page.getByRole('region', {name:'Physical copies'}).getByText('Retired permanently')).toHaveCount(0);
  await retire.getByLabel('I confirm permanent retirement of this exact copy.').check();
  await retire.getByRole('button', {name:'Confirm retirement'}).click();
  await expect(page.getByRole('region', {name:'Physical copies'}).getByText('Retired permanently')).toBeVisible();
  await expect(summary.getByText('Active physical copies: 0', {exact:false})).toBeVisible();

  await form.getByLabel('Book action').selectOption('ARCHIVED');
  await form.getByLabel('I confirm permanently archiving this book').check();
  await form.getByRole('button', {name:'Archive permanently'}).click();
  await expect(summary.getByText('This book cannot be republished')).toBeVisible();
  await expect(form).toHaveCount(0);
  await expect(page.getByRole('form', {name:'Add a physical copy'})).toHaveCount(0);
  await page.getByRole('link', {name:'Back to staff library'}).click();
  await page.getByLabel('Title, author, or ISBN starts with').fill('0-306-40615-2');
  await page.getByRole('button', {name:'Search books'}).click();
  await expect(page.getByRole('link', {name:'Fictional shelf guide'})).toBeVisible();
  await expect(page.getByRole('link', {name:'Seeded reading title'})).toHaveCount(0);
});

test('ambiguous committed staff retirement requires an exact read-only reload and never repeats the PUT', async ({page, request}) => {
  const accession = 'STAFF.AMBIGUOUS.RETIRE.01';
  const fixtureAttempts = async () => {
    const reply = await request.get('http://127.0.0.1:8024/health/staff-library-retirement');
    expect(reply.ok()).toBeTruthy();
    return (await reply.json()).attempts;
  };
  const bookUrl = manager + base + seeded;
  await login(page);
  await page.goto(bookUrl);
  await page.getByLabel('Accession code').fill(accession);
  await page.getByRole('button', {name:'Add physical copy'}).click();
  const row = page.getByRole('region', {name:'Physical copies'}).getByRole('listitem')
    .filter({has:page.getByRole('heading', {name:accession,exact:true})});
  await expect(row.getByText('Active',{exact:true})).toBeVisible();
  expect(await fixtureAttempts()).toBe(0);

  await row.getByText('Retire this copy', {exact:true}).click();
  const retire = row.getByRole('form', {name:'Retire copy '+accession});
  await retire.getByLabel('I confirm permanent retirement of this exact copy.').check();
  await retire.getByRole('button', {name:'Confirm retirement'}).click();
  await expect(retire.getByRole('alert')).toContainText('The server did not confirm the change.');
  await expect(retire.getByRole('status')).toHaveCount(0);
  await expect(retire.getByRole('button', {name:'Confirm retirement'})).toBeDisabled();
  expect(await fixtureAttempts()).toBe(1);

  const reload = retire.getByRole('link',{name:'Reload current book'});
  await expect(reload).toHaveAttribute('href',bookUrl);
  await reload.click();
  await expect(row.getByText('Retired permanently',{exact:true})).toBeVisible();
  await expect(row.getByText('Retire this copy',{exact:true})).toHaveCount(0);
  expect(await fixtureAttempts()).toBe(1);
});
