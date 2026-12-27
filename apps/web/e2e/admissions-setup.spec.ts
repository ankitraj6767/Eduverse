import {expect,test} from '@playwright/test';

const school='a3570000-0000-4000-8000-000000000001',
  peer='a3570000-0000-4000-8000-000000000002',foreign='a3570000-0000-4000-8000-000000000099';
const prefix='/api/v1/schools/'+school,setup=(id:string)=>'/workspace/'+id+'/setup-review';
const health='http://127.0.0.1:8024/health/admissions-setup';
type Event={method:string;path:string;query:string;status:number};
const expected=[
  {method:'GET',path:prefix+'/admission-forms',query:'',status:200},
  {method:'GET',path:prefix+'/admission-pipelines',query:'',status:200},
];

test('school setup shows only exact authorized admissions configuration counts across isolated schools',async({page,request})=>{
  test.setTimeout(240_000);
  const set=async(mode:string)=>{expect((await request.post(health,{data:{mode,reset:true}})).ok()).toBe(true);};
  const trace=async()=>{const response=await request.get(health);expect(response.ok()).toBe(true);
    return ((await response.json()) as {events:Event[]}).events.sort((a,b)=>a.path.localeCompare(b.path));};
  const panel=page.getByRole('region',{name:'Admissions configuration',exact:true});
  const link=page.getByRole('link',{name:'Open admissions form configuration',exact:true});
  const guide=page.getByRole('heading',{name:'Review school setup',exact:true});
  async function verify(){
    await expect(guide).toBeVisible();
    await expect(panel.getByText('1 admissions pipeline recorded on the checked page.',{exact:true})).toBeVisible();
    await expect(panel.getByText('2 configured admissions forms recorded on the checked page.',{exact:true})).toBeVisible();
    await expect(panel.getByText('Intake enabled on 1 of the 2 returned forms.',{exact:true})).toBeVisible();
    await expect(link).toHaveAttribute('href','/workspace/'+school+'/admissions/forms');
    await expect(panel.getByRole('button')).toHaveCount(0);
    await expect(page.getByText(/Hidden setup|hidden-setup-form|hidden-setup-second/)).toHaveCount(0);
    expect(await trace()).toEqual(expected);
  }
  await set('active');
  try{
    await page.goto('/workspace');
    await page.getByRole('button',{name:'Continue to school sign-in'}).click();
    await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
    const response=await page.goto(setup(school));
    expect(response?.status()).toBe(200);
    expect(response?.headers()['cache-control']).toContain('no-store');
    await expect(page.locator('meta[name="referrer"]')).toHaveAttribute('content','no-referrer');
    await expect(page.getByRole('navigation',{name:'Breadcrumb'}).getByRole('link',{name:'Synthetic Admissions Setup School',exact:true}))
      .toHaveAttribute('href','/workspace/'+school);
    await verify();
    await set('active');
    expect((await page.goto(setup(peer)))?.status()).toBe(200);
    await expect(guide).toBeVisible();
    await expect(page.getByRole('navigation',{name:'Breadcrumb'}).getByRole('link',{name:'Synthetic Admissions Setup Peer',exact:true}))
      .toHaveAttribute('href','/workspace/'+peer);
    await expect(panel).toHaveCount(0);await expect(link).toHaveCount(0);
    expect(await trace()).toEqual([]);
    await page.goto(setup(foreign));
    await expect(page.getByRole('heading',{name:'This page isn’t available.',exact:true})).toBeVisible();
    await expect(guide).toHaveCount(0);await expect(panel).toHaveCount(0);
    expect(await trace()).toEqual([]);
    await page.goto(setup(school));await verify();
  }finally{await set('absent');}
});

test('school setup withholds admissions counts when private response or current configure scope is unavailable',async({page,request})=>{
  test.setTimeout(240_000);
  const set=async(mode:string)=>{expect((await request.post(health,{data:{mode,reset:true}})).ok()).toBe(true);};
  const trace=async()=>{const response=await request.get(health);expect(response.ok()).toBe(true);
    return ((await response.json()) as {events:Event[]}).events.sort((a,b)=>a.path.localeCompare(b.path));};
  const panel=page.getByRole('region',{name:'Admissions configuration',exact:true});
  const link=page.getByRole('link',{name:'Open admissions form configuration',exact:true});
  const guide=page.getByRole('heading',{name:'Review school setup',exact:true});
  const counts=page.getByText(/admissions pipeline recorded|configured admissions forms recorded|Intake enabled on/);
  await set('active');
  try{
    await page.goto('/workspace');
    await page.getByRole('button',{name:'Continue to school sign-in'}).click();
    await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
    await page.goto(setup(school));
    await expect(link).toBeVisible();expect(await trace()).toEqual(expected);
    for(const mode of ['uncached-form','malformed-form']){
      await set(mode);expect((await page.goto(setup(school)))?.status()).toBe(200);
      await expect(guide).toBeVisible();
      await expect(panel.getByText('Could not verify the saved settings. No status was inferred.',{exact:true})).toBeVisible();
      await expect(counts).toHaveCount(0);await expect(link).toHaveCount(0);
      await expect(page.getByText(/Hidden setup|hidden-setup-form|hidden-setup-second/)).toHaveCount(0);
      expect(await trace()).toEqual(expected);
    }
    await set('late-grant');expect((await page.goto(setup(school)))?.status()).toBe(200);
    await expect(guide).toBeVisible();await expect(panel).toHaveCount(0);
    await expect(counts).toHaveCount(0);await expect(link).toHaveCount(0);
    expect(await trace()).toEqual(expected);
    await set('no-configure');expect((await page.goto(setup(school)))?.status()).toBe(200);
    await expect(guide).toBeVisible();await expect(panel).toHaveCount(0);await expect(link).toHaveCount(0);
    expect(await trace()).toEqual([]);
  }finally{await set('absent');}
});
