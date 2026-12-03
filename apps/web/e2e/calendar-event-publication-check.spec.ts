import {expect,test} from '@playwright/test';

const school='343b14d5-3481-46e7-9c0c-3b00ec53d29c';
const otherSchool='4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const event='cc4a9913-00c8-4eb4-9800-d72258d39ea7',day='2025-11-05';
const calendar=(id:string)=>'/workspace/'+id+'/calendar-events';
const exact=(id:string,rev:number)=>calendar(id)+'/'+event+'/publication?on='+day+'&revision='+rev;
const calls='http://127.0.0.1:8024/health/calendar-events';

test('calendar reader verifies one published revision without a capacity grant or a calendar write',async({page,request})=>{
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
  const before=await(await request.get(calls)).json();
  await page.goto(calendar(school)+'?from='+day+'&to='+day);
  const link=page.getByRole('link',{name:'Check publication for Fixture read-only event',exact:true});
  await expect(link).toHaveAttribute('href',exact(school,1));
  const [navigation]=await Promise.all([
    page.waitForResponse(res=>new URL(res.url()).pathname===calendar(school)+'/'+event+'/publication'),link.click(),
  ]);
  expect(navigation.headers()['cache-control'].toLowerCase()).toContain('no-store');
  const detail=page.getByRole('region',{name:'Fixture read-only event',exact:true});
  await expect(detail.getByRole('status')).toHaveText('Published at revision 1');
  await expect(detail.getByText('School-wide',{exact:true})).toBeVisible();
  await expect(detail.getByText('2025–26',{exact:true})).toBeVisible();
  await expect(detail.getByText(day,{exact:true})).toBeVisible();
  await expect(detail.getByRole('button')).toHaveCount(0);
  await detail.getByRole('link',{name:'Check this event again'}).click();
  await expect(detail.getByText('Published at revision 1')).toBeVisible();
  await page.goto(exact(school,2));
  await expect(page.getByRole('region',{name:'The selected event publication has changed'})).toBeVisible();
  await expect(detail).toHaveCount(0);
  expect((await page.goto(exact(otherSchool,1)))?.status()).toBe(404);
  const after=await(await request.get(calls)).json();
  expect(after.states).toEqual(before.states);
  expect(after.creates).toEqual(before.creates);
});
