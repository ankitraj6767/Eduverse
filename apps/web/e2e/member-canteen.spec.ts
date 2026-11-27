import { expect as standardExpect,test,type Page } from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:120_000});
test.use({timezoneId:'America/Los_Angeles'});
const school='/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const root=school+'/my-canteen';
const trace='http://127.0.0.1:8024/health/member-canteen';
const menu='8ba7ff52-97db-49dc-abdb-000000000001';
async function login(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('member browses deliberately bounded school dates, and exact detail preserves serving wall times and disclaimer',async({page,request})=>{
  await login(page);
  await request.post(trace,{data:{mode:'on',reset:true}});
  try{
    await page.goto(school);
    const entry=page.getByRole('link',{name:'School canteen menus',exact:true});
    await entry.focus();
    expect(await(await request.get(trace)).json()).toEqual([]);
    await entry.press('Enter');
    const bounds=page.getByRole('region',{name:'Choose serving dates'});
    await expect(bounds.getByLabel('First serving date')).toHaveAttribute('min','2026-10-28');
    await expect(bounds.getByLabel('Last serving date')).toHaveAttribute('max','2027-02-25');
    await expect(bounds.getByLabel('First serving date')).toHaveValue('');
    expect(await(await request.get(trace)).json()).toEqual([]);
    await page.goto(root+'?from=2026-10-28&to=2026-11-28');
    await expect(bounds.getByRole('alert')).toContainText('31 days inclusive');
    expect(await(await request.get(trace)).json()).toEqual([]);
    await bounds.getByLabel('First serving date').fill('2026-11-27');
    await bounds.getByLabel('Last serving date').fill('2026-11-27');
    await bounds.getByRole('button',{name:'Show published menus'}).click();
    const results=page.getByRole('region',{name:'Published canteen menus'});
    await expect(results.getByRole('listitem')).toHaveCount(24);
    await expect(page.getByText('Steamed rice <b>fixture</b>',{exact:true})).toHaveCount(0);
    await results.getByRole('link',{name:'Next page'}).click();
    await expect(results.getByRole('listitem')).toHaveCount(1);
    await results.getByRole('link',{name:'First page'}).click();
    const first=results.getByRole('link',{name:'Synthetic lunch 01 · 2026-11-27',exact:true});
    await first.focus();
    expect((await(await request.get(trace)).json()).some(({action}:{action:string})=>action==='detail')).toBe(false);
    const href=(await first.getAttribute('href'))!;
    expect(href).not.toContain(menu);
    expect((await page.goto(href))?.headers()['cache-control']).toContain('no-store');
    const exact=page.getByRole('region',{name:'Synthetic lunch 01 menu'});
    await expect(exact.getByText('11:05',{exact:true})).toBeVisible();
    await expect(exact.getByText('12:35',{exact:true})).toBeVisible();
    await expect(exact.getByText('(Asia/Kolkata)',{exact:false})).toBeVisible();
    await expect(exact.getByText('Steamed rice <b>fixture</b>',{exact:true})).toBeVisible();
    await expect(exact.locator('b')).toHaveCount(0);
    await expect(page.getByRole('region',{name:'Menu information only'}).getByText('This is not allergy, dietary or health guidance.',{exact:false})).toBeVisible();
    await expect(exact.getByRole('button')).toHaveCount(0);
    expect(await page.content()).not.toContain('fixture-price-private');
    await page.setViewportSize({width:320,height:760});
    expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(320);
  }finally{await request.post(trace,{data:{mode:null}});}
});
test('inactive module, withdrawn menu and cross-session selection all fail closed',async({page,request,browser,baseURL})=>{
  await login(page);
  const other=await browser.newContext({baseURL});
  await request.post(trace,{data:{mode:'on',reset:true}});
  try{
    await page.goto(root+'?from=2026-11-27&to=2026-11-27');
    const href=(await page.getByRole('link',{name:'Synthetic lunch 01 · 2026-11-27'}).getAttribute('href'))!;
    await page.goto(href);
    await other.addCookies([{name:'fixture-student',value:'enabled',domain:'127.0.0.1',path:'/authorize'}]);
    const stranger=await other.newPage();await login(stranger);
    expect((await stranger.goto(href))?.status()).toBe(404);
    expect((await page.goto(root+'?menu='+menu))?.status()).toBe(404);
    await request.post(trace,{data:{mode:'withdrawn'}});
    expect((await page.goto(href))?.status()).toBe(404);
    await request.post(trace,{data:{mode:'off'}});
    await page.goto(school);
    await expect(page.getByRole('link',{name:'School canteen menus',exact:true})).toHaveCount(0);
    expect((await page.goto(root))?.status()).toBe(404);
  }finally{await other.close();await request.post(trace,{data:{mode:null}});}
});
