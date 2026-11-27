import {expect as standardExpect,test,type Page,type APIRequestContext} from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:120_000,mode:'serial'});

const school='4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const year='dc8631a2-0982-43d0-aa14-5c945dbfb16b';
const group='77ffbbe7-bd89-4554-802e-ea34ea4715fa';
const query='?'+new URLSearchParams({year,class:group,date:'2025-07-09',view:'school'});
const classic='/workspace/'+school+'/attendance/batch';
const route=classic+'/reviewed'+query;
const backend='http://127.0.0.1:8024/health';
const mode=(request:APIRequestContext,value:string)=>request.post(backend+'/reviewed-attendance',{data:{mode:value,reset:true}});
async function reset(request:APIRequestContext){
  await request.post(backend+'/attendance-batch',{data:{reset:true}});
  await mode(request,'off');
}
async function login(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
async function reviewOne(page:Page) {
  const row=page.getByRole('combobox',{name:/Batch learner 01/});
  await expect(row).toBeEnabled();
  await row.selectOption('PRESENT');
  await page.getByRole('button',{name:'Review selected marks'}).click();
  await expect(page.getByRole('heading',{name:'Review 1 attendance change'})).toBeVisible();
  await expect(page.getByText(/Batch learner 01.*Present/)).toBeVisible();
}
const events=async(request:APIRequestContext)=>(await(await request.get(backend+'/reviewed-attendance')).json()).events;
const legacy=async(request:APIRequestContext)=>(await(await request.get(backend+'/attendance-batch')).json());

test('receipt-enabled lane requires affirmative exact discovery and classic is separately accessible',async({page,request})=>{
  await reset(request);
  await login(page);
  try{
    await page.goto(classic+query);
    await expect(page.getByRole('heading',{name:'Batch attendance',exact:true})).toBeVisible();
    await expect(page.getByRole('link',{name:'Receipt-enabled batch attendance'})).toHaveCount(0);
    expect((await page.goto(route))?.status()).toBe(404);
    await mode(request,'malformed-capability');
    await page.goto(classic+query);
    await expect(page.getByRole('link',{name:'Receipt-enabled batch attendance'})).toHaveCount(0);
    await mode(request,'on');
    await page.reload();
    await page.getByRole('link',{name:'Receipt-enabled batch attendance'}).click();
    await expect(page.getByRole('heading',{name:'Receipt-enabled batch attendance'})).toBeVisible();
    expect(await events(request)).toEqual([]);
    await page.getByRole('link',{name:'Classic batch attendance'}).click();
    await expect(page.getByRole('heading',{name:'Batch attendance',exact:true})).toBeVisible();
  }finally{await reset(request);}
});

test('an uncertain saved batch requires an explicit read-only exact check and no roster update until reload',async({page,request})=>{
  await reset(request);
  await mode(request,'committed-uncertain');
  await login(page);
  try{
    await page.setViewportSize({width:320,height:760});
    const response=await page.goto(route);
    expect(response?.headers()['cache-control']).toContain('no-store');
    await reviewOne(page);
    expect(await events(request)).toEqual([]);
    const save=page.getByRole('button',{name:'Save reviewed marks'});
    await expect(save).toBeDisabled();
    await page.getByRole('checkbox',{name:/Confirm exactly 1 attendance change/}).check();
    await save.click();
    await expect(page.getByRole('main').getByRole('alert')).toContainText('couldn’t confirm whether this batch saved');
    await expect(save).toHaveCount(0);
    await expect(page.getByRole('combobox')).toHaveCount(0);
    expect((await events(request)).map((entry:{type:string})=>entry.type)).toEqual(['save']);
    expect((await legacy(request)).calls).toEqual([]);
    await page.getByRole('button',{name:'Check this batch'}).click();
    await expect(page.getByText('Receipt confirms this batch applied 1 attendance mark. This is not a view of current marks.')).toBeVisible();
    await expect(page.getByText('Current: Present',{exact:true})).toHaveCount(0);
    const [submitted,observed]=await events(request);
    expect(observed).toEqual({...submitted,type:'verify'});
    expect((await events(request)).length).toBe(2);
    await page.getByRole('button',{name:'Reload current marks'}).click();
    await expect(page.getByText('Current: Present',{exact:true})).toBeVisible();
    await expect(page.getByRole('button',{name:'Check this batch'})).toHaveCount(0);
    expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(320);
    expect(await page.evaluate(()=>[localStorage.length,sessionStorage.length])).toEqual([0,0]);
    expect((await legacy(request)).calls).toEqual([]);
  }finally{await reset(request);}
});

test('no observed receipt stays unconfirmed; separate sign-in invalidates same-token attempt',async({page,context,request})=>{
  await reset(request);
  await mode(request,'unobserved');
  await login(page);
  try{
    await page.goto(route);
    await reviewOne(page);
    await page.getByRole('checkbox',{name:/Confirm exactly 1 attendance change/}).check();
    await page.getByRole('button',{name:'Save reviewed marks'}).click();
    await page.getByRole('button',{name:'Check this batch'}).click();
    await expect(page.getByRole('main').getByRole('alert')).toContainText('No matching receipt was observed');
    await expect(page.getByRole('button',{name:'Save reviewed marks'})).toHaveCount(0);
    expect((await legacy(request)).marks).toEqual([]);
    const second=await context.newPage();
    await second.goto('/workspace');
    await second.getByRole('button',{name:'Sign out'}).click();
    await expect(second.getByRole('heading',{name:'Sign in to Eduverse'})).toBeVisible();
    await login(second);
    await second.close();
    await page.getByRole('button',{name:'Check this batch'}).click();
    await expect(page.getByRole('main').getByRole('alert')).toContainText('couldn’t verify this batch in the current session or scope');
    expect((await events(request)).map((entry:{type:string})=>entry.type)).toEqual(['save','verify']);
    expect((await legacy(request)).calls).toEqual([]);
    const reload=page.waitForEvent('framenavigated');
    await page.evaluate(()=>{window.dispatchEvent(new PageTransitionEvent('pageshow',{persisted:true}));});
    await reload;
    await expect(page.getByRole('button',{name:'Review selected marks'})).toBeVisible();
    await expect(page.getByRole('button',{name:'Check this batch'})).toHaveCount(0);
  }finally{await reset(request);}
});
