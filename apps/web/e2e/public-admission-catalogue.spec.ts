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

test('Hindi catalogue localizes chrome and keeps explicit English within one school', async ({page,request}) => {
  test.setTimeout(220_000);
  const home = '/schools/catalogue-keyset-hi';
  const listing = home + '/admission-forms';
  const hindiFixture = fixture.replace('scope=keyset','scope=keyset-hi');
  const configure = async(fail:boolean,reset=false) => {
    expect((await request.post(hindiFixture,{data:{fail,reset}})).ok()).toBe(true);
  };
  await configure(true,true);
  try {
    await page.goto(home);
    const hindiBrowse = page.getByRole('link',{name:'सभी प्रकाशित फ़ॉर्म देखें',exact:true});
    await expect(hindiBrowse).toHaveAttribute('href',listing);
    await hindiBrowse.click();
    await expect(page.getByRole('heading',{name:'प्रकाशित प्रवेश फ़ॉर्म',exact:true})).toBeVisible();
    await expect(page.locator('main.page-shell')).toHaveAttribute('lang','hi');
    const authored = page.getByRole('link',{name:'Fictional public form 1',exact:true});
    await expect(authored.locator('span')).toHaveAttribute('lang','');
    await expect(authored).toHaveAttribute('href',home+'/apply/form-001');
    await expect(page.getByRole('link',{name:'प्रकाशित फ़ॉर्म का अगला पृष्ठ',exact:true}))
      .toHaveAttribute('href',listing+'?after=form-100');
    await expect(page.getByRole('link',{name:'स्कूल के मुखपृष्ठ पर लौटें',exact:true})).toHaveAttribute('href',home);

    await page.goto(home+'?language=en');
    const englishBrowse = page.getByRole('link',{name:'Browse all published forms',exact:true});
    await expect(englishBrowse).toHaveAttribute('href',listing+'?language=en');
    await englishBrowse.click();
    await expect(page.locator('main.page-shell')).toHaveAttribute('lang','en');
    await expect(page.getByRole('heading',{name:'Published admission forms',exact:true})).toBeVisible();
    await expect(page.getByRole('link',{name:'Back to school home',exact:true})).toHaveAttribute('href',home+'?language=en');
    const next = page.getByRole('link',{name:'Next page of published forms',exact:true});
    const later = listing+'?after=form-100&language=en';
    await expect(next).toHaveAttribute('href',later);
    await next.click();
    await expect(page.getByRole('status')).toHaveText('This page of published forms could not be verified.');
    const retry = page.getByRole('link',{name:'Retry this page',exact:true});
    await expect(retry).toHaveAttribute('href',later);
    await configure(false);
    await retry.click();
    await expect(page.getByRole('link',{name:'Fictional public form 101',exact:true})).toHaveAttribute('href',home+'/apply/form-101');
    await expect(page.getByRole('link',{name:'First page of published forms',exact:true})).toHaveAttribute('href',listing+'?language=en');
    const seen = (await (await request.get(hindiFixture)).json()) as {query:string;credential:boolean}[];
    expect(seen.length).toBeGreaterThan(0);
    expect(seen.every(({query,credential})=>!query.includes('language')&&!credential)).toBe(true);

    for (const language of ['language=en&language=en','language=unknown']) {
      await page.goto(listing+'?'+language);
      await expect(page.locator('main.page-shell')).toHaveAttribute('lang','hi');
      await expect(page.getByRole('link',{name:'स्कूल के मुखपृष्ठ पर लौटें',exact:true})).toHaveAttribute('href',home);
    }
    await page.goto(catalogue+'?language=en');
    await expect(page.locator('main.page-shell')).toHaveAttribute('lang','en');
    await expect(page.getByRole('link',{name:'Back to school home',exact:true})).toHaveAttribute('href',school);
    await expect(page.getByRole('link',{name:'Next page of published forms',exact:true})).toHaveAttribute('href',second);
  } finally { await configure(false,true); }
});
