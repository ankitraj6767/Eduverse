import {test,expect as standardExpect} from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});

const school='cab10000-0000-4000-8000-000000000001',year='cab10000-0000-4000-8000-000000000002';
const classId='cab10000-0000-4000-8000-000000000003';
const root='/workspace/'+school+'/my-classes';
const query='?year='+year+'&class='+classId;
const picker=root+'/activity-log'+query;
const day=picker+'&date=2025-07-04';
const health='http://127.0.0.1:8024/health/class-activity';
test('authorized assigned class uses an explicit date and a confirmed category with fresh readback',async({page,request})=>{
  test.setTimeout(240_000);
  const set=(mode:string,reset=false)=>request.post(health,{data:{mode,reset}});
  await set('enabled',true);
  try {
    await page.goto(root);
    await page.getByRole('button',{name:'Continue to school sign-in'}).click();
    await page.goto(root+query);
    await page.getByRole('link',{name:'Class activity log'}).click();
    await expect(page).toHaveURL(picker);
    await expect(page.getByText('No group activity categories are recorded for this date.')).toHaveCount(0);
    await page.getByLabel('School activity date',{exact:true}).fill('2025-07-04');
    await page.getByRole('button',{name:'View activity log'}).click();
    await expect(page).toHaveURL(day);
    await expect(page.getByText('No group activity categories are recorded for this date.')).toBeVisible();
    await page.getByRole('link',{name:'Review Art',exact:true}).click();
    await expect(page.getByText(/Record Art for Synthetic group/)).toBeVisible();
    await expect(page.getByRole('button',{name:'Confirm group activity'})).toBeVisible();
    expect((await (await request.get(health)).json()).events.filter((item:{method:string})=>item.method==='PUT')).toHaveLength(0);
    await set('lost-write');
    await page.getByRole('button',{name:'Confirm group activity'}).click();
    await expect(page.getByRole('status').filter({hasText:'Art is recorded for this date.'})).toBeVisible();
    const events=(await (await request.get(health)).json()).events;
    expect(events.filter((item:{method:string})=>item.method==='PUT')).toEqual([{method:'PUT',day:'2025-07-04',category:'ART'}]);
    expect(events.at(-1)).toEqual({method:'GET',day:'2025-07-04',category:null});

    await set('enabled');
    await page.goto(day+'&review=MUSIC');
    await expect(page.getByRole('button',{name:'Confirm group activity'})).toBeVisible();
    await set('read-only');
    await page.getByRole('button',{name:'Confirm group activity'}).click();
    await expect(page.getByRole('button',{name:'Confirm group activity'})).toHaveCount(0);
    expect((await (await request.get(health)).json()).events.filter((item:{method:string})=>item.method==='PUT')).toHaveLength(1);
    await page.goto(day);
    await expect(page.getByRole('list',{name:'Recorded group activities'})).toHaveText('Art');
    await expect(page.getByRole('link',{name:'Review Music'})).toHaveCount(0);
    await set('malformed');
    await page.reload();
    await expect(page.getByRole('alert').filter({hasText:'The activity log could not be verified.'})).toHaveText('The activity log could not be verified. No categories are shown or editable.');
    await expect(page.getByRole('list',{name:'Recorded group activities'})).toHaveCount(0);

    await set('off');
    await page.goto(root+query);
    await expect(page.getByRole('link',{name:'Class activity log'})).toHaveCount(0);
    expect((await page.goto(day))?.status()).toBe(404);
    await expect(page.getByRole('list',{name:'Recorded group activities'})).toHaveCount(0);
    await set('assignment-revoked');
    expect((await page.goto(day))?.status()).toBe(404);
  } finally {await set('absent',true);}
});
