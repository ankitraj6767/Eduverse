import { expect as standardExpect, test } from '@playwright/test';

const expect = standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:120_000});

const school = '/schools/catalogue-keyset';
const catalogue = school + '/admission-forms';
const second = catalogue + '?after=form-100';
const detail = school + '/apply/form-101';
const fixture = 'http://127.0.0.1:8024/health/public-school-homepage?scope=keyset';

test('a saturated public catalogue reaches the exact later form and retries only its cursor', async ({page,request}) => {
  const configure = async (fail:boolean, reset = false) => {
    expect((await request.post(fixture,{data:{fail,reset}})).ok()).toBe(true);
  };
  const trace = async () => (await (await request.get(fixture)).json()) as
    {resource:string;query:string;credential:boolean}[];
  const listQueries = async () => (await trace()).filter(call=>call.resource==='/admission-forms').map(call=>call.query);
  const next = page.getByRole('link',{name:'Next page of published forms',exact:true});
  const first = page.getByRole('link',{name:'Fictional public form 1',exact:true});
  const later = page.getByRole('link',{name:'Fictional public form 101',exact:true});
  const failure = page.getByText('This page of published forms could not be verified.',{exact:true});
  const retry = page.getByRole('link',{name:'Retry this page',exact:true});
  const initialQuery = '?pagination=keyset';
  const laterQuery = initialQuery + '&after=form-100';

  await configure(true,true);
  try {
    expect((await page.goto(school))?.status()).toBe(200);
    const browse = page.getByRole('link',{name:'Browse all published forms',exact:true});
    await expect(browse).toHaveAttribute('href',catalogue);
    await browse.click();
    await expect(page).toHaveURL(new RegExp(catalogue + '$'));
    await expect(page.getByRole('heading',{level:1})).toHaveText('Published admission forms');
    await expect(page.getByRole('list',{name:'Open applications'}).getByRole('link')).toHaveCount(100);
    await expect(first).toBeVisible();
    await expect(later).toHaveCount(0);
    await expect(next).toHaveAttribute('href',second);
    expect(await listQueries()).toEqual(['',initialQuery]);

    await next.click();
    await expect(page).toHaveURL(new RegExp(catalogue + '\\?after=form-100$'));
    await expect(failure).toBeVisible();
    await expect(retry).toHaveAttribute('href',second);
    await expect(first).toHaveCount(0);
    await expect(later).toHaveCount(0);
    await expect(next).toHaveCount(0);
    await expect(page.getByText('No more published forms.',{exact:true})).toHaveCount(0);
    await expect(page.getByText('Synthetic downstream error text must not be shown.',{exact:true})).toHaveCount(0);
    expect(await listQueries()).toEqual(['',initialQuery,laterQuery]);

    await configure(false);
    await retry.click();
    await expect(later).toHaveAttribute('href',detail);
    await expect(page.getByRole('list',{name:'Open applications'}).getByRole('link')).toHaveCount(1);
    await expect(next).toHaveCount(0);
    await expect(failure).toHaveCount(0);
    expect(await listQueries()).toEqual(['',initialQuery,laterQuery,laterQuery]);

    await later.click();
    await expect(page).toHaveURL(new RegExp(detail + '$'));
    await expect(page.getByRole('heading',{level:1})).toHaveText('Fictional public form 101');
    await expect(page.getByText('Guidance for the exact later application.',{exact:true})).toBeVisible();
    await page.goBack();
    await expect(page).toHaveURL(new RegExp(catalogue + '\\?after=form-100$'));
    await expect(later).toHaveAttribute('href',detail);
    await expect(first).toHaveCount(0);
    const calls = await trace();
    expect(calls.some(call=>call.resource==='/admission-forms/form-101' && call.query==='')).toBe(true);
    expect(calls.every(call=>!call.credential)).toBe(true);
    // A real history restore may reuse the second page or revalidate its
    // cursor. Neither is allowed to replay the legacy array/initial page.
    expect((await listQueries()).slice(4).every(query=>query===laterQuery)).toBe(true);
  } finally {
    await configure(false,true);
  }
});
