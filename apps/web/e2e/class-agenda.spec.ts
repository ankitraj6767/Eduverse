import {expect as standardExpect,test,type APIRequestContext,type Page} from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:120_000,mode:'serial'});
test.use({timezoneId:'America/Los_Angeles'});
const school='f84a0000-0000-4000-8000-000000000001',year='f84a0000-0000-4000-8000-000000000002';
const cls='f84a0000-0000-4000-8000-000000000003';
const root='/workspace/'+school+'/academics';
const fixture='http://127.0.0.1:8024/health/class-agenda';
const set=(request:APIRequestContext,data:object)=>request.post(fixture,{data});
const calls=async(request:APIRequestContext)=>(await(await request.get(fixture)).json()).events;
async function login(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
async function openFromAcademicClass(page:Page){
  await page.goto(root+'?year='+year);
  await expect(page.getByRole('link',{name:/View roster/})).toHaveCount(0);
  const link=page.getByRole('link',{name:'Class agenda for Synthetic agenda class section A'});
  expect(await link.getAttribute('href')).not.toContain(cls);
  await link.click();
  await expect(page.getByRole('heading',{name:'Staff class agenda'})).toBeVisible();
}
async function dates(page:Page,from:string,to:string){
  await page.getByLabel('First school date',{exact:true}).fill(from);
  await page.getByLabel('Last school date',{exact:true}).fill(to);
  await page.getByRole('button',{name:'Show class agenda'}).click();
}

test('academic browse without roster permission opens exact range and keeps same identity/title in separate agenda sources',async({page,request})=>{
  await set(request,{mode:'visible',reset:true});await login(page);
  try{
    await page.setViewportSize({width:360,height:780});
    await openFromAcademicClass(page);
    expect(await calls(request)).toEqual([]);
    await expect(page.getByRole('heading',{name:'Published calendar'})).toHaveCount(0);
    await expect(page.getByLabel('First school date',{exact:true})).toHaveValue('');
    await expect(page.getByLabel('Last school date',{exact:true})).toHaveAttribute('max','2026-12-31');
    await dates(page,'2026-10-01','2026-11-01');
    await expect(page.getByRole('main').getByRole('alert')).toContainText('31 days inclusive');
    expect(await calls(request)).toEqual([]);
    await dates(page,'2026-11-27','2026-11-27');
    const calendar=page.getByRole('region',{name:'Published calendar'});
    const exams=page.getByRole('region',{name:'Published exams'});
    await expect(calendar.getByRole('heading',{name:'Assessment briefing'})).toBeVisible();
    await expect(exams.getByRole('heading',{name:'Assessment briefing'})).toBeVisible();
    await expect(calendar.getByText('2026-11-20',{exact:true})).toBeVisible();
    await expect(calendar.getByText('2026-11-29',{exact:true})).toBeVisible();
    await expect(exams.getByText('09:05',{exact:true})).toBeVisible();
    await expect(exams.getByText('10:20',{exact:true})).toBeVisible();
    await expect(page.getByText(/school timezone Asia\/Kolkata/)).toBeVisible();
    expect(await calls(request)).toEqual([{method:'GET',from:'2026-11-27',to:'2026-11-27'}]);
    expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(360);
  }finally{await set(request,{mode:'off',reset:true});}
});

test('unavailable differs from visible empty, 50 rows are independently capped, and malformed content fails closed',async({page,request})=>{
  await set(request,{mode:'partial',reset:true});await login(page);
  try{
    await openFromAcademicClass(page);
    await dates(page,'2026-11-27','2026-11-27');
    await expect(page.getByText('Calendar information is unavailable.')).toBeVisible();
    await expect(page.getByText('No published exams for these dates.')).toBeVisible();
    const url=page.url();
    await set(request,{mode:'truncated'});
    const resp=await page.reload();
    expect(resp?.headers()['cache-control']).toContain('no-store');
    await expect(page.getByRole('region',{name:'Published calendar'}).getByRole('listitem')).toHaveCount(50);
    await expect(page.getByText(/Only the first 50 calendar entries/)).toBeVisible();
    await expect(page.getByText(/Only the first 50 exams/)).toHaveCount(0);
    await set(request,{mode:'invalid'});
    await page.reload();
    await expect(page.getByRole('main').getByRole('alert')).toContainText('No source results are shown');
    await expect(page.getByText('DO NOT DISPLAY SYNTHETIC ROOM')).toHaveCount(0);
    await expect(page.getByRole('region',{name:'Published calendar'})).toHaveCount(0);
    await expect(page.getByRole('region',{name:'Published exams'})).toHaveCount(0);
    const before=(await calls(request)).length;
    const foreign=url.replace(school,'4b015a56-bceb-48ae-bdcd-536e529ee9e6');
    expect((await page.goto(foreign))?.status()).toBe(404);
    expect((await calls(request)).length).toBe(before);
    await set(request,{mode:'wrong-grant'});
    expect((await page.goto(url))?.status()).toBe(404);
    expect((await calls(request)).length).toBe(before);
  }finally{await set(request,{mode:'off',reset:true});}
});
