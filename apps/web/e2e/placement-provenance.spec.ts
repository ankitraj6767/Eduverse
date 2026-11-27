import {expect as standardExpect,test,type APIRequestContext,type Page} from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:120_000,mode:'serial'});
test.use({timezoneId:'America/Los_Angeles'});
const school='f86a0000-0000-4000-8000-000000000001',year='f86a0000-0000-4000-8000-000000000002';
const cls='f86a0000-0000-4000-8000-000000000003',student='f86a0000-0000-4000-8000-000000000004';
const root='/workspace/'+school+'/academics';
const roster=root+'?'+new URLSearchParams({year,class:cls});
const fixture='http://127.0.0.1:8024/health/placement-provenance';
const set=(request:APIRequestContext,data:object)=>request.post(fixture,{data});
const traces=async(request:APIRequestContext)=>(await(await request.get(fixture)).json()).events;
async function login(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
async function pick(page:Page) {
  await page.goto(roster);
  const link=page.getByRole('link',{name:'View placement provenance',exact:true});
  await expect(link).toBeVisible();
  const target=await link.getAttribute('href');
  expect(target).not.toContain(student);
  expect(target).not.toContain(cls);
  await link.click();
  await expect(page.getByRole('heading',{name:'Placement provenance',exact:true})).toBeVisible();
}

test('known exact visible placement, immutable returned offsets and no repeated identity in read-only view',async({page,request})=>{
  await set(request,{mode:'enabled',reset:true});await login(page);
  try{
    await page.setViewportSize({width:360,height:780});
    await pick(page);
    await expect(page.getByText('SYNTHETIC KNOWN ROSTER ROW')).toHaveCount(0);
    await expect(page.getByText('FIXTURE-ROW-1')).toHaveCount(0);
    await expect(page.getByText('2026-11-27',{exact:true})).toBeVisible();
    await expect(page.getByText(/Asia\/Kolkata/)).toBeVisible();
    await expect(page.getByText('Placement recorded at',{exact:true})).toBeVisible();
    await expect(page.getByText('2026-09-27 13:05:02.123456+05:30',{exact:true}))
      .toHaveAttribute('datetime','2026-09-27T13:05:02.123456+05:30');
    await expect(page.getByText('No outgoing promotion recorded for this placement.',{exact:true})).toBeVisible();
    expect((await traces(request)).sort((a:{resource:string},b:{resource:string})=>a.resource.localeCompare(b.resource)))
      .toEqual([{resource:'candidates'},{resource:'provenance',method:'GET'},{resource:'roster'}]);
    expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(360);
  }finally{await set(request,{mode:'off',reset:true});}
});

test('actual outgoing timestamp preserves offset, revocation and different school deny exact entry without fallback',async({page,request})=>{
  await set(request,{mode:'promoted',reset:true});await login(page);
  try{
    await pick(page);
    const exact=page.url();
    await expect(page.getByText('Outgoing promotion recorded at',{exact:true})).toBeVisible();
    await expect(page.getByText('2026-11-27 08:29:01.001-03:30',{exact:true}))
      .toHaveAttribute('datetime','2026-11-27T08:29:01.001-03:30');
    expect((await page.reload())?.headers()['cache-control']).toContain('no-store');
    let before=(await traces(request)).filter((entry:{resource:string})=>entry.resource==='provenance').length;
    const foreign=exact.replace(school,'4b015a56-bceb-48ae-bdcd-536e529ee9e6');
    expect((await page.goto(foreign))?.status()).toBe(404);
    expect((await traces(request)).filter((entry:{resource:string})=>entry.resource==='provenance').length).toBe(before);
    await set(request,{mode:'missing'});
    expect((await page.goto(exact))?.status()).toBe(404);
    before++;
    await set(request,{mode:'revoked'});
    expect((await page.goto(exact))?.status()).toBe(404);
    expect((await traces(request)).filter((entry:{resource:string})=>entry.resource==='provenance').length).toBe(before);
    await page.goto(roster);
    await expect(page.getByRole('link',{name:'View placement provenance',exact:true})).toHaveCount(0);
  }finally{await set(request,{mode:'off',reset:true});}
});
