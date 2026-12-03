import {expect as standardExpect,test,type APIRequestContext,type Page} from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:120_000,mode:'serial'});
test.use({timezoneId:'America/Los_Angeles'});
const school='18fb5383-c059-4782-b33f-052a73d8f850';
const path='/workspace/'+school+'/operational-checklists';
const today='2026-11-27';
const trace='http://127.0.0.1:8024/health/operational-checklist-day';
const state=async(request:APIRequestContext)=>await(await request.get(trace)).json();
const mode=(request:APIRequestContext,value:string)=>request.post(trace,{data:{mode:value,reset:true}});
const writes=async(request:APIRequestContext)=>(await state(request)).events.filter((entry:{method:string})=>entry.method!=='GET');
async function login(page:Page) {
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
async function confirm(page:Page) {
  const submit=page.getByRole('button',{name:'Apply reviewed change'});
  await expect(submit).toBeDisabled();
  await page.getByRole('checkbox',{name:'Confirm this change'}).check();
  await submit.click();
}

test('worker deliberately starts, checks and undoes exact school-date frozen items',async({page,request})=>{
  await mode(request,'worker');await login(page);
  try{
    await page.setViewportSize({width:360,height:800});
    const res=await page.goto(path);
    expect(res?.headers()['cache-control']).toContain('no-store');
    await expect(page.getByText(today,{exact:true})).toBeVisible();
    await page.getByRole('link',{name:'Open Opening for today'}).click();
    await expect(page.getByText('No routine was opened for this exact school date.')).toBeVisible();
    await page.getByRole('button',{name:'Review start of Opening'}).click();
    await expect(page.getByText('Open Opening for '+today,{exact:false})).toBeVisible();
    expect(await writes(request)).toEqual([]);
    await confirm(page);
    await expect(page.getByText('The daily routine is open.',{exact:false})).toBeVisible();
    await page.getByRole('button',{name:'Reload checklist'}).click();
    const routineStatus=page.getByRole('region',{name:'Routine status',exact:true});
    await expect(routineStatus.getByText(/^Open · Frozen template version 1 · Revision 1\.$/)).toBeVisible();
    await request.post(trace,{data:{advance:true}});
    await page.reload();
    await expect(page.getByText('Workspace tidied',{exact:true})).toHaveCount(0);
    await expect(page.getByText('Shared areas ready',{exact:true})).toBeVisible();
    await page.getByRole('button',{name:'Review: Check Shared areas ready',exact:true}).click();
    await confirm(page);
    await expect(page.getByText('Check recorded.',{exact:false})).toBeVisible();
    await page.getByRole('button',{name:'Reload checklist'}).click();
    await page.getByRole('button',{name:'Review: Undo check for Shared areas ready',exact:true}).click();
    await confirm(page);
    await expect(page.getByText('Check undone.',{exact:false})).toBeVisible();
    const logged=await writes(request);
    expect(logged.map((entry:{target:string})=>entry.target)).toEqual(['start','items/SHARED_AREAS_READY','items/SHARED_AREAS_READY']);
    expect(logged.map((entry:{input:{expectedRevision:number}})=>entry.input.expectedRevision)).toEqual([1,1,2]);
    expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(360);
  }finally{await mode(request,'off');}
});

test('write-only receives no data; historical views and stale reviews cannot change marks',async({page,request})=>{
  await mode(request,'writer');await login(page);
  try{
    await page.goto(path);
    await expect(page.getByRole('heading',{name:'Checklist read access required'})).toBeVisible();
    expect((await page.goto(path+'/OPENING/'+today))?.status()).toBe(404);
    expect((await state(request)).events).toEqual([]);
    await mode(request,'reader');
    await page.goto(path);
    await page.getByRole('form',{name:'Choose a dated checklist',exact:true}).getByRole('combobox').selectOption('OPENING');
    await page.getByLabel('School date').fill('2026-11-26');
    await page.getByRole('button',{name:'Open selected checklist'}).click();
    await expect(page.getByText('Its checklist is read-only.',{exact:false})).toBeVisible();
    await expect(page.getByRole('button',{name:/Review:/})).toHaveCount(0);
    expect(await writes(request)).toEqual([]);

    await mode(request,'worker');
    await page.goto(path+'/OPENING/'+today);
    await page.getByRole('button',{name:'Review start of Opening'}).click();
    await confirm(page);
    await expect(page.getByRole('button',{name:'Reload checklist'})).toBeVisible();
    await page.getByRole('button',{name:'Reload checklist'}).click();
    await page.getByRole('button',{name:'Review: Check Shared areas ready',exact:true}).click();
    await request.post(trace,{data:{external:true}});
    await confirm(page);
    await expect(page.getByRole('main').getByRole('alert')).toContainText('revision changed');
    expect((await writes(request)).map((entry:{target:string})=>entry.target)).toEqual(['start']);
  }finally{await mode(request,'off');}
});
