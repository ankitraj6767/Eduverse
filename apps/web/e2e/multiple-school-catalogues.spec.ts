import { expect as standardExpect, test } from '@playwright/test';

const expect = standardExpect.configure({timeout:20_000});
const fixture = 'http://127.0.0.1:8024/health/public-school-homepage?scope=catalogue';
const river = '/schools/catalogue-river';
const sky = '/schools/catalogue-sky';
const grove = '/schools/catalogue-grove';
const englishApply = 'Sign in to apply';
const hindiApply = 'आवेदन करने के लिए साइन इन करें';
const signInAction=(root:string,form='new-intake')=>'/auth/login?'+new URLSearchParams({applySchool:root.split('/').pop()!,applyForm:form});

test('three anonymous school catalogues keep branding and exact forms separate as one school changes', async ({page,request}) => {
  test.setTimeout(120_000);
  const set=(state:string)=>request.post(fixture,{data:{state}});
  expect((await set('open')).ok()).toBe(true);
  try {
    const cases = [
      [river,'River Example School','#245EA8','hi-IN','Primary intake','River intake guidance for the blue school.'],
      [sky,'Sky Example School','#613879','en-US','Primary intake (form code new-intake)','Sky West Campus intake guidance.'],
      [grove,'Grove Example Preschool','#2B674A','en-GB','Preschool intake','Grove early years intake guidance.'],
    ] as const;

    // Visit through the same page/context to exercise reuse across school changes.
    for (const [root,name,color,locale,linkName,guidance] of cases) {
      const observed=await page.goto(root);
      expect(observed?.status()).toBe(200);
      expect(observed?.headers()['cache-control']).toContain('no-store');
      await expect(page.getByRole('heading',{level:1})).toHaveText(name);
      await expect(page.locator('.page-shell')).toHaveCSS('--school-color',color);
      await expect(page.getByText(locale,{exact:true})).toBeVisible();
      const hindi = root === river;
      await expect(page.locator('.page-shell')).toHaveAttribute('lang', hindi ? 'hi' : 'en');
      await expect(page.getByText(hindi ? 'स्कूल का आधिकारिक पृष्ठ' : 'Official school page',{exact:true})).toBeVisible();
      await expect(page.getByText(hindi ? 'Official school page' : 'स्कूल का आधिकारिक पृष्ठ',{exact:true})).toHaveCount(0);
      const list=page.getByRole('list',{name:hindi ? 'खुले आवेदन' : 'Open applications',exact:true});
      await expect(list.getByRole('link')).toHaveCount(root===sky ? 2 : 1);
      for (const link of await list.getByRole('link').all())
        expect(await link.getAttribute('href')).toMatch(new RegExp('^'+root+'/apply/[a-z0-9-]+$'));
      const exact=list.getByRole('link',{name:linkName,exact:true});
      await expect(exact).toHaveAttribute('href',root+'/apply/new-intake');
      await exact.click();
      await expect(page).toHaveURL(root+'/apply/new-intake');
      await expect(page.getByText(guidance,{exact:true})).toBeVisible();
      await expect(page.locator('.page-shell')).toHaveAttribute('lang',hindi?'hi':'en');
      const apply=page.getByRole('button',{name:hindi?hindiApply:englishApply,exact:true});
      await expect(apply).toBeEnabled();
      await expect(page.locator('form').filter({has:apply})).toHaveAttribute('action',signInAction(root));
      await expect(page.getByRole('button',{name:hindi?englishApply:hindiApply,exact:true})).toHaveCount(0);
      await expect(page.getByRole('link',{name:'English',exact:true})).toHaveCount(hindi?1:0);
      await expect(page.getByRole('link',{name:'हिन्दी',exact:true})).toHaveCount(hindi?1:0);
      for (const other of cases.filter(candidate=>candidate[0]!==root))
        await expect(page.getByText(other[5],{exact:true})).toHaveCount(0);
    }
    for (const root of [river,grove]) {
      await page.goto(root+'/apply/east-intake');
      await expect(page.getByRole('button',{name:new RegExp('^(?:'+englishApply+'|'+hindiApply+')$')})).toHaveCount(0);
      await expect(page.getByText('Sky East Campus intake guidance.',{exact:true})).toHaveCount(0);
    }
    const calls: {slug:string;resource:string;formKey:string|null;credential:boolean}[] = await (await request.get(fixture)).json();
    for (const [root] of cases) {
      const slug=root.split('/').pop();
      expect(calls).toEqual(expect.arrayContaining([
        {slug,resource:'branding',formKey:null,credential:false},
        {slug,resource:'admission-forms',formKey:null,credential:false},
        {slug,resource:'admission-forms',formKey:'new-intake',credential:false},
      ]));
    }
    expect(calls.every(call=>!call.credential)).toBe(true);

    await page.goto(sky);
    const east=page.getByRole('link',{name:'Primary intake (form code east-intake)',exact:true});
    await expect(east).toHaveAttribute('href',sky+'/apply/east-intake');
    const stale=await east.getAttribute('href');
    expect(stale).toBe(sky+'/apply/east-intake');
    await east.click();
    await expect(page.getByText('Sky East Campus intake guidance.',{exact:true})).toBeVisible();
    expect((await set('closed')).ok()).toBe(true);
    await page.goto(stale!);
    await expect(page.getByText('This form is not currently accepting applications.',{exact:false})).toBeVisible();
    await expect(page.getByRole('button',{name:new RegExp('^(?:'+englishApply+'|'+hindiApply+')$')})).toHaveCount(0);
    await expect(page.getByText('Sky East Campus intake guidance.',{exact:true})).toHaveCount(0);
    await page.goto(sky);
    await expect(page.getByRole('list',{name:'Open applications'}).getByRole('link')).toHaveCount(1);
    await expect(page.getByRole('link',{name:'Primary intake',exact:true})).toHaveAttribute('href',sky+'/apply/new-intake');

    expect((await set('partial')).ok()).toBe(true);
    await page.reload();
    await expect(page.getByRole('heading',{level:1})).toHaveText('Sky Example School');
    await expect(page.getByText('Online applications are temporarily unavailable.',{exact:true})).toBeVisible();
    await expect(page.getByText('No online application forms are currently open.',{exact:true})).toHaveCount(0);
    await expect(page.getByRole('list',{name:'Open applications'})).toHaveCount(0);

    expect((await set('unlisted')).ok()).toBe(true);
    expect((await page.reload())?.status()).toBe(404);
    await expect(page.getByText('Sky Example School',{exact:true})).toHaveCount(0);
    const deniedCalls = await (await request.get(fixture)).json();
    expect(deniedCalls).toEqual(expect.arrayContaining([{slug:'catalogue-sky',resource:'branding',formKey:null,credential:false}]));
    expect(deniedCalls.every((call:{resource:string})=>call.resource==='branding')).toBe(true);
    await page.goto(sky+'/apply/new-intake');
    await expect(page.getByRole('button',{name:new RegExp('^(?:'+englishApply+'|'+hindiApply+')$')})).toHaveCount(0);
    await expect(page.getByText('Sky West Campus intake guidance.',{exact:true})).toHaveCount(0);
    for (const [root,name,,,linkName] of [cases[0],cases[2]]) {
      await page.goto(root);
      await expect(page.getByRole('heading',{level:1})).toHaveText(name);
      await expect(page.getByRole('link',{name:linkName,exact:true})).toHaveAttribute('href',root+'/apply/new-intake');
    }
  } finally {
    await set('open');
  }
});

test('Hindi homepage visitors can switch locale without changing school routes or canonical URL', async ({page,request}) => {
  test.setTimeout(120_000);
  expect((await request.post(fixture,{data:{state:'open'}})).ok()).toBe(true);
  try {
    await page.goto(river + '?preview=unused');
    const shell = page.locator('.page-shell');
    const canonical = page.locator('link[rel="canonical"]');
    const canonicalUrl = 'https://schools.example.test' + river;
    const english = page.getByRole('link',{name:'English',exact:true});
    const hindi = page.getByRole('link',{name:'हिन्दी',exact:true});
    await expect(shell).toHaveAttribute('lang','hi');
    await expect(canonical).toHaveAttribute('href',canonicalUrl);
    await expect(hindi).toHaveAttribute('aria-current','true');
    await expect(english).toHaveAttribute('lang','en');
    await expect(english).toHaveAttribute('href',river+'?language=en');
    await english.click();
    await expect(page).toHaveURL(river+'?language=en');
    await expect(shell).toHaveAttribute('lang','en');
    await expect(english).toHaveAttribute('aria-current','true');
    await expect(hindi).toHaveAttribute('lang','hi');
    await expect(canonical).toHaveAttribute('href',canonicalUrl);
    const detail=page.getByRole('link',{name:'Primary intake',exact:true});
    const englishDetail=river+'/apply/new-intake?language=en';
    await expect(detail).toHaveAttribute('href',englishDetail);
    await detail.click();
    await expect(page).toHaveURL(englishDetail);
    await expect(shell).toHaveAttribute('lang','en');
    await expect(page.getByText('River intake guidance for the blue school.',{exact:true})).toBeVisible();
    const apply=page.getByRole('button',{name:englishApply,exact:true});
    await expect(apply).toBeEnabled();
    await expect(page.locator('form').filter({has:apply})).toHaveAttribute('action',signInAction(river));
    await expect(page.getByRole('button',{name:hindiApply,exact:true})).toHaveCount(0);
    // The anonymous published form itself can switch without leaving the exact form.
    await expect(english).toHaveAttribute('aria-current','true');
    await expect(hindi).toHaveAttribute('href',river+'/apply/new-intake');
    await hindi.click();
    await expect(page).toHaveURL(river+'/apply/new-intake');
    await expect(shell).toHaveAttribute('lang','hi');
    await expect(hindi).toHaveAttribute('aria-current','true');
    const hindiButton=page.getByRole('button',{name:hindiApply,exact:true});
    await expect(page.locator('form').filter({has:hindiButton})).toHaveAttribute('action',signInAction(river));
    await expect(page.getByText('River intake guidance for the blue school.',{exact:true})).toBeVisible();
    await expect(english).toHaveAttribute('href',englishDetail);
    await english.click();
    await expect(page).toHaveURL(englishDetail);
    await expect(shell).toHaveAttribute('lang','en');
    await expect(page.locator('form').filter({has:apply})).toHaveAttribute('action',signInAction(river));
    await expect(page.getByText('River intake guidance for the blue school.',{exact:true})).toBeVisible();
    const home=page.getByRole('link',{name:'School home',exact:true});
    await expect(home).toHaveAttribute('href',river+'?language=en');
    await home.click();
    await expect(canonical).toHaveAttribute('href',canonicalUrl);
    await hindi.click();
    await expect(page).toHaveURL(river);
    await expect(shell).toHaveAttribute('lang','hi');
    await page.goto(river+'?language=en&language=en');
    await expect(shell).toHaveAttribute('lang','hi');

    const cursorPage = river+'/admission-forms?after=new-intake';
    await page.goto(cursorPage+'&preview=unused');
    await expect(page.getByRole('heading',{level:1})).toHaveText('प्रकाशित प्रवेश फ़ॉर्म');
    await expect(hindi).toHaveAttribute('href',cursorPage);
    await expect(hindi).toHaveAttribute('aria-current','true');
    await expect(english).toHaveAttribute('href',cursorPage+'&language=en');
    await expect(english).toHaveAttribute('lang','en');
    await english.click();
    await expect(page).toHaveURL(cursorPage+'&language=en');
    await expect(shell).toHaveAttribute('lang','en');
    await expect(page.getByRole('heading',{level:1})).toHaveText('Published admission forms');
    await expect(english).toHaveAttribute('aria-current','true');
    await expect(page.getByRole('link',{name:'First page of published forms',exact:true})).toHaveAttribute('href',river+'/admission-forms?language=en');
    await hindi.click();
    await expect(page).toHaveURL(cursorPage);
    await expect(shell).toHaveAttribute('lang','hi');
    await expect(hindi).toHaveAttribute('aria-current','true');
    await page.goto(sky+'/admission-forms?language=en');
    await expect(page.getByRole('heading',{level:1})).toHaveText('Published admission forms');
    await expect(english).toHaveCount(0);
    await expect(hindi).toHaveCount(0);
    await page.goto(sky+'?language=en');
    await expect(shell).toHaveAttribute('lang','en');
    await expect(english).toHaveCount(0);
    await expect(hindi).toHaveCount(0);
    expect((await request.post(fixture,{data:{state:'unlisted'}})).ok()).toBe(true);
    expect((await page.goto(sky+'?language=en'))?.status()).toBe(404);
    await expect(canonical).toHaveCount(0);
  } finally {
    await request.post(fixture,{data:{state:'open'}});
  }
});
