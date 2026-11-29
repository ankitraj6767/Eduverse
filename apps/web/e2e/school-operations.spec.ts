import {expect,test,type Page} from '@playwright/test';
const full='45d73f45-42dc-4344-98c8-2d0a084c90df',limited='d4f9f256-af12-4d9d-9d29-2b7b83544f91',
  empty='a212503c-c7e1-405f-ae3b-551a434d1294',off='f07d74e1-489b-4fdb-bcb5-3851db6cae63',denied='3a24c6d8-32dc-42d0-b18b-d85e23aa367e';
const space=(id:string)=>'/workspace/'+id;
const overview=(id:string)=>space(id)+'/operations';
const stats='http://127.0.0.1:8024/health/school-operations';
const years={today:'2026-11-28',min:'2026-10-29',historical:'2026-10-30'};
const title='School operations overview';
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('optional operations link checks only capability, and redacted cards never show zero',async({page,request})=>{
  const operationsTrace=async()=>(await(await request.get(stats)).json()) as {tenant:string;operation:string;day:string|null}[];
  // The fixture log is shared with the ordinary CSV test for these schools.
  const baseline=(await operationsTrace()).length;
  await signIn(page);
  for(const id of [off,denied]){
    await page.goto(space(id));
    await expect(page.getByRole('link',{name:title,exact:true})).toHaveCount(0);
    expect((await page.goto(overview(id)))?.status()).toBe(404);
  }
  await page.goto(space(limited));
  await expect(page.getByRole('link',{name:title,exact:true})).toBeVisible();
  const calls=(await operationsTrace()).slice(baseline);
  expect(calls.filter(({tenant})=>tenant===limited).map(({operation})=>operation)).toEqual(['capabilities']);
  expect(calls.filter(({tenant})=>tenant===denied)).toEqual([]);
  await page.getByRole('link',{name:title,exact:true}).click();
  await expect(page.getByRole('region',{name:'Admissions'}).getByText('0',{exact:true})).toBeVisible();
  for(const section of ['Attendance','Learners','Library inventory','Library circulation','Transport','Hostel inventory'])
    await expect(page.getByRole('region',{name:section,exact:true})).toHaveCount(0);
  await expect(page.getByRole('form',{name:'Choose attendance date'})).toHaveCount(0);
  await page.goto(overview(empty));
  await expect(page.getByRole('heading',{name:'No summaries available'})).toBeVisible();
  await expect(page.getByText('0',{exact:true})).toHaveCount(0);
});
test('mobile view uses server school date and only valid attendance day changes attendance',async({page,request})=>{
  await signIn(page);
  await page.setViewportSize({width:320,height:850});
  expect((await page.goto(overview(full)))?.headers()['cache-control']).toContain('no-store');
  await expect(page.getByRole('heading',{name:title})).toBeVisible();
  expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(320);
  const input=page.getByLabel('School-local attendance day');
  await expect(input).toHaveAttribute('min',years.min);
  await expect(input).toHaveAttribute('max',years.today);
  await expect(input).toHaveValue(years.today);
  await expect(page.getByText('Asia/Kolkata',{exact:false})).toBeVisible();
  const attendance=page.getByRole('region',{name:'Attendance',exact:true});
  const counts=(region:typeof attendance)=>region.locator('dd');
  await expect(counts(attendance)).toHaveText(['6','3','1','1','1']);
  await expect(counts(page.getByRole('region',{name:'Learners'}))).toHaveText(['110','80']);
  await input.fill(years.historical);
  await page.getByRole('button',{name:'Show attendance'}).click();
  await expect(input).toHaveValue(years.historical);
  await expect(counts(attendance)).toHaveText(['0','0','0','0','0']);
  await expect(counts(page.getByRole('region',{name:'Learners'}))).toHaveText(['110','80']);
  await page.getByRole('link',{name:'Use school today'}).click();
  await expect(counts(attendance)).toHaveText(['6','3','1','1','1']);
  const before=(await(await request.get(stats)).json()).filter(({tenant}:{tenant:string})=>tenant===full).length;
  await page.goto(overview(full)+'?day=fake&day=2026-11-28');
  await expect(page.getByRole('main').getByRole('alert')).toContainText('No totals are shown');
  await expect(attendance).toHaveCount(0);
  const malformed=(await(await request.get(stats)).json()).filter(({tenant}:{tenant:string})=>tenant===full).slice(before);
  expect(malformed.map(({operation}:{operation:string})=>operation)).toEqual(['capabilities']);
  await page.goto(overview(full)+'?day=2026-11-29');
  await expect(page.getByRole('main').getByRole('alert')).toContainText('requested attendance date is unavailable');
  await expect(attendance).toHaveCount(0);
  await page.getByRole('link',{name:'Reset dashboard date'}).click();
  await expect(input).toHaveValue(years.today);
  await expect(counts(attendance)).toHaveText(['6','3','1','1','1']);
});
