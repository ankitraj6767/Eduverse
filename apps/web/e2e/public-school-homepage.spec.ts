import { expect as standardExpect, test } from '@playwright/test';

const expect = standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:120_000,mode:'serial'});
const root = '/schools/homepage-example';
const fixture = 'http://127.0.0.1:8024/health/public-school-homepage';

test('anonymous published homepage preserves reviewed block order and only includes exact live admission links', async ({page,request}) => {
  const set = (mode:string) => request.post(fixture,{data:{mode}});
  expect((await set('published')).ok()).toBe(true);
  try {
    await page.setViewportSize({width:360,height:800});
    const response=await page.goto(root+'?preview=draft');
    expect(response?.status()).toBe(200);
    expect(response?.headers()['cache-control']).toContain('no-store');
    const canonical = 'https://schools.example.test' + root;
    await expect(page.locator('link[rel="canonical"]')).toHaveAttribute('href', canonical);
    const sitemap = await request.get('/schools/sitemap.xml?school=homepage-example');
    expect(sitemap.ok()).toBe(true);
    expect(await sitemap.text()).toContain('<loc>' + canonical + '</loc>');
    const main=page.getByRole('main');
    await expect(main.getByRole('heading',{level:1})).toHaveText('Homepage Example School');
    await expect(main.getByRole('heading',{level:2})).toHaveText([
      'Questions from families','Our learning community','Joining this school','Local details',
    ]);
    const sections=main.getByRole('navigation',{name:'On this page',exact:true});
    await expect(sections.getByRole('link')).toHaveText(['Frequently asked questions','About','Admissions']);
    await expect(sections.getByRole('link',{name:'Frequently asked questions',exact:true})).toHaveAttribute('href','#school-section-FAQ');
    await expect(sections.getByRole('link',{name:'About',exact:true})).toHaveAttribute('href','#school-section-ABOUT');
    await expect(sections.getByRole('link',{name:'Admissions',exact:true})).toHaveAttribute('href','#school-section-ADMISSIONS');
    await sections.getByRole('link',{name:'Frequently asked questions',exact:true}).focus();
    await page.keyboard.press('Enter');
    await expect(page).toHaveURL(/#school-section-FAQ$/);
    const faq=main.getByRole('region',{name:'Questions from families'});
    await expect(faq).toBeFocused();
    await expect(faq.getByText('When can we visit?',{exact:true})).toBeVisible();
    await expect(faq.getByText('Visitors can request an appointment after classes.',{exact:true})).toBeVisible();
    const about=main.getByRole('region',{name:'Our learning community'});
    await expect.poll(()=>about.evaluate(section=>getComputedStyle(section).gridTemplateColumns.split(' ').length)).toBe(1);
    await expect(main.getByRole('button',{name:'Phone-width preview',exact:true})).toHaveCount(0);
    await expect(about.getByText('Practice **curiosity** every day & learn together.',{exact:true})).toBeVisible();
    await expect(about.getByRole('link')).toHaveCount(0);
    await expect(about.locator('strong')).toHaveCount(0);
    const link=page.getByRole('link',{name:'Primary school application'});
    await expect(link).toHaveCount(1);
    await expect(link).toHaveAttribute('href',root+'/apply/primary-intake');
    const shortcut=main.getByRole('link',{name:'View open applications',exact:true});
    await expect(shortcut).toHaveAttribute('href','#school-open-applications');
    await shortcut.focus();
    await page.keyboard.press('Enter');
    await expect(page).toHaveURL(/#school-open-applications$/);
    const applicationList=main.getByRole('list',{name:'Open applications',exact:true});
    await expect(applicationList).toBeFocused();
    await expect(applicationList.getByRole('link',{name:'Primary school application'})).toHaveCount(1);
    expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(360);
    const calls: {resource:string,credential:boolean}[] = await (await request.get(fixture)).json();
    expect(calls).toContainEqual({resource:'homepage',credential:false});
    expect(calls.every((call)=>!call.credential)).toBe(true);

    expect((await set('closed')).ok()).toBe(true);
    await page.reload();
    await expect(page.getByRole('region',{name:'Joining this school'})).toContainText('No online application forms are currently open.');
    await expect(link).toHaveCount(0);
    await expect(shortcut).toHaveCount(0);
    await expect(applicationList).toHaveCount(0);

    expect((await set('withdrawn')).ok()).toBe(true);
    await page.reload();
    await expect(main.getByRole('heading',{name:'Questions from families'})).toHaveCount(0);
    await expect(sections).toHaveCount(0);
    await expect(main.getByRole('heading',{name:'Open applications'})).toBeVisible();
    await expect(shortcut).toHaveCount(1);
    await expect(applicationList).toHaveCount(1);
    await expect(link).toHaveCount(1);
  } finally {
    await set('published');
  }
});

test('unlisted branding is not bypassable and failed CMS reads do not pretend content was withdrawn', async ({page,request}) => {
  const set = (mode:string) => request.post(fixture,{data:{mode}});
  try {
    expect((await set('unlisted')).ok()).toBe(true);
    expect((await page.goto(root))?.status()).toBe(404);
    await expect(page.locator('link[rel="canonical"]')).toHaveCount(0);
    expect((await request.get('/schools/sitemap.xml?school=homepage-example')).status()).toBe(404);
    expect(await (await request.get(fixture)).json()).not.toContainEqual({resource:'homepage',credential:false});
    expect((await set('failure')).ok()).toBe(true);
    await page.goto(root);
    await expect(page.getByRole('heading',{name:'Homepage Example School'})).toBeVisible();
    await expect(page.getByText('School website content is temporarily unavailable.',{exact:true})).toBeVisible();
    await expect(page.getByRole('link',{name:'Primary school application'})).toHaveCount(1);
    await expect(page.getByRole('heading',{name:'Joining this school'})).toHaveCount(0);
    await expect(page.getByRole('navigation',{name:'On this page',exact:true})).toHaveCount(0);
  } finally {
    await set('published');
  }
});
