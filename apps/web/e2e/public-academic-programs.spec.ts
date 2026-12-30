import { expect as standardExpect, test } from '@playwright/test';

const expect = standardExpect.configure({timeout:20_000});
const hindi = '/schools/programs-hindi';
const english = '/schools/programs-english';
const path = (root:string) => root+'/academic-programs';
const fixture = 'http://127.0.0.1:8024/health/public-school-homepage?scope=programs';

test('anonymous published programs keep authored text and locale scoped to the exact school', async ({page,context,request}) => {
  test.setTimeout(150_000);
  const set = (mode:string,reset=false) => request.post(fixture,{data:{mode,reset}});
  expect((await set('published',true)).ok()).toBe(true);
  try {
    await context.addCookies([{name:'synthetic-local-browser',value:'present',domain:'127.0.0.1',path:'/'}]);
    await page.goto(hindi);
    const link = page.getByRole('link',{name:'शैक्षणिक कार्यक्रम',exact:true});
    await expect(link).toHaveAttribute('href',path(hindi));
    await link.click();
    await expect(page).toHaveURL(path(hindi));
    await expect(page.locator('main')).toHaveAttribute('lang','hi');
    await expect(page.getByRole('heading',{level:1})).toHaveText('River Learning');
    await expect(page.getByRole('heading',{level:1})).toHaveAttribute('lang','');
    await expect(page.getByRole('heading',{level:2})).toHaveText(['Learning first','Program choices']);
    await expect(page.getByRole('heading',{level:3})).toHaveText(['First authored program','Second authored program']);
    await expect(page.getByText('Fictional **plain** description https://school.example.test/program',{exact:true})).toBeVisible();
    await expect(page.locator('a[href^="http"]')).toHaveCount(0);
    const switchEnglish = page.getByRole('link',{name:'English',exact:true});
    const switchHindi = page.getByRole('link',{name:'हिन्दी',exact:true});
    await expect(switchHindi).toHaveAttribute('aria-current','true');
    await expect(switchHindi).toHaveAttribute('lang','hi');
    await expect(switchEnglish).toHaveAttribute('href',path(hindi)+'?language=en');
    await expect(switchEnglish).toHaveAttribute('lang','en');
    await switchEnglish.click();
    await expect(page).toHaveURL(path(hindi)+'?language=en');
    await expect(page.locator('main')).toHaveAttribute('lang','en');
    await expect(switchEnglish).toHaveAttribute('aria-current','true');
    await expect(page.getByRole('heading',{level:1})).toHaveText('River Learning');
    await expect(page.getByRole('heading',{level:1})).toHaveAttribute('lang','');
    await expect(page.getByRole('heading',{level:2})).toHaveText(['Learning first','Program choices']);
    await expect(switchHindi).toHaveAttribute('href',path(hindi));
    await switchHindi.click();
    await expect(page).toHaveURL(path(hindi));
    await expect(page.locator('main')).toHaveAttribute('lang','hi');

    await page.goto(hindi+'/admission-forms?language=en');
    await expect(page.getByRole('heading',{level:1})).toHaveText('Published admission forms');
    const englishLink = page.getByRole('link',{name:'Academic programs',exact:true});
    await expect(englishLink).toHaveAttribute('href',path(hindi)+'?language=en');
    await englishLink.click();
    await expect(page.locator('main')).toHaveAttribute('lang','en');
    await expect(page.getByRole('heading',{level:1})).toHaveText('River Learning');
    await expect(page.getByRole('link',{name:'Back to school home',exact:true})).toHaveAttribute('href',hindi+'?language=en');
    await page.goto(path(hindi)+'?language=en&language=en');
    await expect(page.locator('main')).toHaveAttribute('lang','hi');
    expect((await set('updated')).ok()).toBe(true);
    const fresh = await page.reload();
    expect(fresh?.status()).toBe(200);
    expect(fresh?.headers()['cache-control']).toContain('no-store');
    await expect(page.getByRole('heading',{level:1})).toHaveText('River Learning Revised');

    await page.goto(english+'?language=en');
    await expect(englishLink).toHaveAttribute('href',path(english));
    await englishLink.click();
    await expect(page.getByRole('heading',{level:1})).toHaveText('Sky Learning');
    await expect(switchEnglish).toHaveCount(0);
    await expect(switchHindi).toHaveCount(0);
    await expect(page.getByRole('heading',{name:'River Learning Revised',exact:true})).toHaveCount(0);
    await expect(page.getByRole('link',{name:'Back to school home',exact:true})).toHaveAttribute('href',english);
    const calls = (await (await request.get(fixture)).json()) as {slug:string;query:string;credential:boolean}[];
    expect(new Set(calls.map(call=>call.slug))).toEqual(new Set(['programs-hindi','programs-english']));
    expect(calls.every(call=>!call.credential&&call.query==='')).toBe(true);
  } finally { await set('published',true); }
});

test('unavailable or unverified programs never supply navigation or stale content', async ({page,request}) => {
  test.setTimeout(150_000);
  const set = (mode:string) => request.post(fixture,{data:{mode,reset:true}});
  expect((await set('published')).ok()).toBe(true);
  try {
    expect((await page.goto(path(hindi)))?.status()).toBe(200);
    await expect(page.getByRole('heading',{name:'River Learning',exact:true})).toBeVisible();
    for (const mode of ['withdrawn','outage','mismatch','extra','partial','cacheable','oversized']) {
      expect((await set(mode)).ok()).toBe(true);
      expect((await page.goto(hindi))?.status()).toBe(200);
      await expect(page.getByRole('heading',{name:'Synthetic Hindi Programs School',exact:true})).toBeVisible();
      await expect(page.getByRole('link',{name:'शैक्षणिक कार्यक्रम',exact:true})).toHaveCount(0);
      if (mode === 'withdrawn') {
        expect((await page.goto(hindi+'/admission-forms'))?.status()).toBe(200);
        await expect(page.getByRole('heading',{name:'प्रकाशित प्रवेश फ़ॉर्म',exact:true})).toBeVisible();
        await expect(page.getByRole('link',{name:'शैक्षणिक कार्यक्रम',exact:true})).toHaveCount(0);
      }
      expect((await page.goto(path(hindi)))?.status()).toBe(404);
      await expect(page.getByText(/River Learning|Foreign scope marker|Unpublished metadata marker|Unpublished diagnostic marker/)).toHaveCount(0);
    }
    expect((await page.goto(path(english)))?.status()).toBe(200);
    await expect(page.getByRole('heading',{name:'Sky Learning',exact:true})).toBeVisible();
  } finally { await set('published'); }
});

test('catalogue and programs skip links move keyboard focus to content', async ({page,request}) => {
  test.setTimeout(150_000);
  const set = () => request.post(fixture,{data:{mode:'published',reset:true}});
  expect((await set()).ok()).toBe(true);
  try {
    await page.setViewportSize({width:320,height:780});
    for (const [url,heading] of [
      [hindi+'/admission-forms?language=en','Published admission forms'],
      [path(hindi)+'?language=en','River Learning'],
    ]) {
      expect((await page.goto(url))?.status()).toBe(200);
      await expect(page.getByRole('heading',{level:1})).toHaveText(heading);
      const main = page.getByRole('main');
      await expect(main).toHaveAttribute('id','content');
      await expect(main).toHaveAttribute('tabindex','-1');
      await page.keyboard.press('Tab');
      await expect(page.getByRole('link',{name:'Skip to content',exact:true})).toBeFocused();
      await page.keyboard.press('Enter');
      await expect(main).toBeFocused();
      await page.keyboard.press('Tab');
      await expect(main.getByRole('link',{name:'Back to school home',exact:true})).toBeFocused();
    }
  } finally { await set(); }
});
