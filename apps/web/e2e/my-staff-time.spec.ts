import {expect as standardExpect,test,type APIRequestContext,type Page} from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:120_000,mode:'serial'});
test.use({timezoneId:'America/Los_Angeles'});
const workspace='/workspace/f410e65c-ac9c-47a8-b6b2-000000000001';
const root=workspace+'/my-staff-time';
const trace='http://127.0.0.1:8024/health/my-staff-time';
const schoolDay='2026-11-27';
const recentDay='2026-11-26';
const scenario=(request:APIRequestContext,mode:string)=>request.post(trace,{data:{mode,reset:true}});
const state=async(request:APIRequestContext)=>await(await request.get(trace)).json();
const punches=async(request:APIRequestContext)=>(await state(request)).events.filter((entry:{method:string})=>entry.method==='PUT');
async function login(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
async function confirm(page:Page,action:'check-in'|'check-out'){
  await page.getByRole('button',{name:'Review '+action,exact:true}).click();
  const form=page.getByRole('form',{name:'Confirm staff time action'});
  await expect(form.getByRole('button',{name:'Confirm '+action,exact:true})).toBeDisabled();
  await form.getByRole('checkbox',{name:'Confirm this '+action}).check();
  await form.getByRole('button',{name:'Confirm '+action,exact:true}).click();
}
async function exactRetry(page:Page){
  await page.getByRole('button',{name:'Review exact check-in retry'}).click();
  const form=page.getByRole('form',{name:'Confirm exact time retry'});
  await expect(form.getByRole('button',{name:'Retry exact check-in'})).toBeDisabled();
  await form.getByRole('checkbox',{name:'Confirm the same action and original review'}).check();
  await form.getByRole('button',{name:'Retry exact check-in'}).click();
}

test('own current check-in and checkout require review and show the original school clock',async({page,request})=>{
  await scenario(request,'enabled');await login(page);
  try{
    await page.setViewportSize({width:360,height:800});
    await page.goto(workspace);
    await page.getByRole('link',{name:'My staff time'}).click();
    await expect(page.getByRole('heading',{name:'My staff time'})).toBeVisible();
    await expect(page.getByLabel('School date',{exact:true})).toHaveAttribute('max',schoolDay);
    await expect(page.getByLabel('School date',{exact:true})).toHaveAttribute('min','2026-10-28');
    expect(await punches(request)).toEqual([]);
    await confirm(page,'check-in');
    await expect(page.getByText('Check-in recorded at 08:45:00 GMT+5:30 (Asia/Kolkata).',{exact:false})).toBeVisible();
    await page.getByRole('button',{name:'Reload my current record'}).click();
    const record=page.getByRole('region',{name:'My record for '+schoolDay});
    await expect(record.getByText('08:45:00 GMT+5:30')).toBeVisible();
    await confirm(page,'check-out');
    await expect(page.getByText('Check-out recorded at 16:00:00 GMT+5:30 (Asia/Kolkata).',{exact:false})).toBeVisible();
    await page.getByRole('button',{name:'Reload my current record'}).click();
    await expect(record.getByText('16:00:00 GMT+5:30')).toBeVisible();
    await expect(page.getByRole('button',{name:/Review check/})).toHaveCount(0);
    expect((await punches(request)).map((entry:{action:string})=>entry.action)).toEqual(['CHECK_IN','CHECK_OUT']);
    expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(360);
    expect(await page.evaluate(()=>[localStorage.length,sessionStorage.length])).toEqual([0,0]);
  }finally{await scenario(request,'off');}
});

test('an ambiguous response does not replay until separately reviewed; it reuses the exact operation',async({page,request})=>{
  await scenario(request,'commit-uncertain');await login(page);
  try{
    const res=await page.goto(root);
    expect(res?.headers()['cache-control']).toContain('no-store');
    await confirm(page,'check-in');
    await expect(page.getByRole('main').getByRole('alert')).toContainText('couldn’t confirm this action');
    expect((await punches(request)).length).toBe(1);
    await expect(page.getByRole('button',{name:'Review check-in',exact:true})).toHaveCount(0);
    await exactRetry(page);
    await expect(page.getByText('Check-in was already recorded at 08:45:00 GMT+5:30',{exact:false})).toBeVisible();
    const [original,retry]=await punches(request);
    expect(retry).toEqual(original);
    expect((await state(request)).records.filter((record:{day:string})=>record.day===schoolDay)).toHaveLength(1);
  }finally{await scenario(request,'off');}
});

test('day rollover stops ambiguous retries and exact past days remain read-only',async({page,request})=>{
  await scenario(request,'commit-uncertain');await login(page);
  try{
    await page.goto(root);await confirm(page,'check-in');
    await expect(page.getByRole('main').getByRole('alert')).toContainText('couldn’t confirm this action');
    await request.post(trace,{data:{rollover:true}});
    await exactRetry(page);
    await expect(page.getByRole('main').getByRole('alert')).toContainText('The school date or timezone changed');
    expect((await punches(request)).length).toBe(1);
    await page.goto(root+'?day='+schoolDay);
    await expect(page.getByText('Past days are read-only.',{exact:false})).toBeVisible();
    await expect(page.getByText('08:45:00 GMT+5:30')).toBeVisible();
    await expect(page.getByRole('button',{name:/Review check/})).toHaveCount(0);
    await page.getByLabel('School date',{exact:true}).fill(recentDay);
    await page.getByRole('button',{name:'Show my record'}).click();
    await expect(page.getByText('08:30:00 GMT+5:30')).toBeVisible();
    const reads=(await state(request)).events.length;
    await page.goto(root+'?day=2026-10-20');
    await expect(page.getByRole('main').getByRole('alert')).toContainText('30-day history window');
    expect((await state(request)).events.length).toBe(reads);
    await scenario(request,'disabled');
    expect((await page.goto(root))?.status()).toBe(404);
    expect((await state(request)).events).toEqual([]);
  }finally{await scenario(request,'off');}
});
