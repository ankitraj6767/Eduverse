import {test,expect as standardExpect} from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
const school='0ebc1000-0000-4000-8000-000000000001',year='0ebc1000-0000-4000-8000-000000000002',
  classId='0ebc1000-0000-4000-8000-000000000003',target='0ebc1000-0000-4000-8000-000000000124';
const root='/workspace/'+school+'/my-classes',query='?year='+year+'&class='+classId;
const health='http://127.0.0.1:8024/health/class-participation';
const cls='/api/v1/schools/'+school+'/academic-years/'+year+'/classes/'+classId;
type Event={method:string;path:string;after:string|null;limit:string|null};

test('same-day read-only participation selects exactly one assigned learner from the original paginated roster',async({page,request})=>{
  test.setTimeout(240_000);
  const set=(mode:string,reset=false)=>request.post(health,{data:{mode,reset}});
  const snapshot=async()=>await (await request.get(health)).json() as {today:string;events:Event[]};
  await set('enabled',true);
  try{
    const {today}=await snapshot(),day=root+'/activity-log'+query+'&date='+today;
    const marker=cls+'/activity-log/'+today+'/ART/students/'+target+'/participation';
    await page.goto(root);await page.getByRole('button',{name:'Continue to school sign-in'}).click();
    await page.goto(day);
    await expect(page.getByRole('link',{name:'View exact Art participation'})).toBeVisible();
    await page.getByRole('link',{name:'View exact Art participation'}).click();
    await expect(page.getByRole('heading',{name:'Select one learner from this assigned roster page'})).toBeVisible();
    await expect(page.getByRole('list',{name:'Assigned learner choices'}).getByRole('link')).toHaveCount(24);
    await expect(page.getByRole('link',{name:/Synthetic participation learner 25/})).toHaveCount(0);
    expect((await snapshot()).events.filter(e=>e.path.endsWith('/participation'))).toHaveLength(0);
    await page.getByRole('link',{name:'Next roster page'}).click();
    const chosen=page.getByRole('link',{name:'Check participation for Synthetic participation learner 25 (P-25)'});
    await expect(chosen).toBeVisible();
    expect(await chosen.getAttribute('href')).not.toContain(target);
    expect((await snapshot()).events.filter(e=>e.path.endsWith('/participation'))).toHaveLength(0);
    await set('enabled',true);
    await chosen.click();
    await expect(page.getByRole('status').filter({hasText:'No participation marker is recorded.'})).toContainText('This does not mean the learner did not participate.');
    expect(page.url()).not.toContain(target);
    await expect(page.locator('meta[name="referrer"]')).toHaveAttribute('content','no-referrer');
    await expect(page.getByRole('list',{name:'Assigned learner choices'})).toHaveCount(0);
    await expect(page.getByRole('button',{name:/record|save|confirm/i})).toHaveCount(0);
    const events=(await snapshot()).events;
    expect(events.filter(e=>e.path.endsWith('/participation'))).toEqual([{method:'GET',path:marker,after:null,limit:null}]);
    expect(events.filter(e=>e.path===cls+'/students')).toEqual([
      {method:'GET',path:cls+'/students',after:'P-24',limit:'25'},
      {method:'GET',path:cls+'/students',after:'P-24',limit:'25'},
    ]);
    expect(events.every(e=>e.method==='GET')).toBe(true);
    await set('recorded',true);
    await page.reload();
    await expect(page.getByRole('status').filter({hasText:'A positive participation marker is recorded.'})).toBeVisible();
    expect((await snapshot()).events.filter(e=>e.path.endsWith('/participation'))).toHaveLength(1);
  }finally{await set('absent',true);}
});

test('same-day participation hides marker evidence on malformed native data and late scope loss without mutation',async({page,request})=>{
  test.setTimeout(240_000);
  const set=(mode:string,reset=false)=>request.post(health,{data:{mode,reset}});
  const snapshot=async()=>await (await request.get(health)).json() as {today:string;events:Event[]};
  await set('enabled',true);
  try{
    const {today}=await snapshot(),day=root+'/activity-log'+query+'&date='+today;
    const old=new Date(new Date(today+'T00:00:00Z').getTime()-86_400_000).toISOString().slice(0,10);
    await page.goto(root);await page.getByRole('button',{name:'Continue to school sign-in'}).click();
    await page.goto(root+'/activity-log'+query+'&date='+old);
    await expect(page.getByRole('list',{name:'Recorded group activities'})).toBeVisible();
    await expect(page.getByRole('link',{name:'View exact Art participation'})).toHaveCount(0);
    await page.goto(day);
    await page.getByRole('link',{name:'View exact Art participation'}).click();
    await page.getByRole('link',{name:'Next roster page'}).click();
    await page.getByRole('link',{name:'Check participation for Synthetic participation learner 25 (P-25)'}).click();
    await expect(page.getByRole('status').filter({hasText:'No participation marker is recorded.'})).toBeVisible();
    const readUrl=page.url();
    await set('malformed-marker',true);
    expect((await page.goto(readUrl))?.status()).toBe(404);
    await expect(page.getByText('Synthetic participation learner 25')).toHaveCount(0);
    expect((await snapshot()).events.filter(e=>e.path.endsWith('/participation'))).toHaveLength(1);
    await set('late-grant',true);
    expect((await page.goto(readUrl))?.status()).toBe(404);
    await expect(page.getByText('No participation marker is recorded.')).toHaveCount(0);
    expect((await snapshot()).events.filter(e=>e.path.endsWith('/participation'))).toHaveLength(1);
    expect((await snapshot()).events.every(e=>e.method==='GET')).toBe(true);
    await set('no-grant',true);
    await page.goto(day);
    await expect(page.getByRole('link',{name:'View exact Art participation'})).toHaveCount(0);
    expect((await page.goto(readUrl))?.status()).toBe(404);
    expect((await snapshot()).events.filter(e=>e.path.endsWith('/participation'))).toHaveLength(0);
  }finally{await set('absent',true);}
});
