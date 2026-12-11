import {expect as standardExpect,test,type APIRequestContext,type Page} from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:120_000,mode:'serial'});
const school='f83a0000-0000-4000-8000-000000000001',year='f83a0000-0000-4000-8000-000000000002';
const cls='f83a0000-0000-4000-8000-000000000003',term='f83a0000-0000-4000-8000-000000000004';
const period='f83a0000-0000-4000-8000-000000000005',date='2026-11-27';
const timetable='/workspace/'+school+'/timetable?'+new URLSearchParams({year,class:cls,term});
const fixture='http://127.0.0.1:8024/health/dated-lesson-plan';
const set=(request:APIRequestContext,data:object)=>request.post(fixture,{data});
const state=async(request:APIRequestContext)=>await(await request.get(fixture)).json();
const writes=async(request:APIRequestContext)=>(await state(request)).events.filter((entry:{method:string})=>entry.method==='PUT');
async function login(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
async function openPicker(page:Page){
  await page.goto(timetable);
  const link=page.getByRole('link',{name:'Choose a lesson plan date for Geometry at 09:00'});
  await expect(link).toBeVisible();
  expect(await link.getAttribute('href')).not.toContain(period);
  await link.click();
  await expect(page.getByRole('heading',{name:'Choose an exact school date'})).toBeVisible();
}
async function choose(page:Page,on:string){
  await page.getByLabel('School date',{exact:true}).fill(on);
  await page.getByRole('button',{name:'Open dated plan'}).click();
}
async function revise(page:Page){
  await page.getByLabel('Objective',{exact:true}).fill('Compare shapes of equal area');
  await page.getByLabel('Activity 1',{exact:true}).fill('Sketch two rectangles');
  await page.getByRole('button',{name:'Add activity',exact:true}).click();
  await page.getByLabel('Activity 2',{exact:true}).fill('Compare the drawings');
  await page.getByRole('button',{name:'Move activity 2 up',exact:true}).click();
  await page.getByRole('button',{name:'Review exact draft',exact:true}).click();
}
async function confirm(page:Page){
  const form=page.getByRole('form',{name:'Confirm exact lesson draft'});
  const save=form.getByRole('button',{name:'Save reviewed draft'});
  await expect(save).toBeDisabled();
  await form.getByRole('checkbox',{name:'Confirm this exact draft'}).check();
  await save.click();
}

test('exact timetable entry makes no plan query before a matching date, then confirms ordered immutable draft',async({page,request})=>{
  await set(request,{mode:'writer',reset:true});await login(page);
  try{
    await page.setViewportSize({width:360,height:800});
    await openPicker(page);
    expect((await state(request)).events).toEqual([]);
    const picker=new URL(page.url());
    const wrongDay='2026-11-26';
    const dateInput=page.getByLabel('School date',{exact:true});
    await dateInput.fill(wrongDay);
    expect(await dateInput.evaluate((element:HTMLInputElement)=>element.validity.stepMismatch)).toBe(true);
    await dateInput.evaluate((element:HTMLInputElement)=>{
      element.addEventListener('invalid',()=>{element.dataset.nativeInvalid='true';},{once:true});
    });
    await page.getByRole('button',{name:'Open dated plan'}).click();
    await expect(dateInput).toHaveAttribute('data-native-invalid','true');
    await expect(page).toHaveURL(picker.href);
    expect((await state(request)).events).toEqual([]);

    // Also exercise the server guard independently of native form validation.
    const rejected=new URL(picker);
    expect(rejected.searchParams.has('selection')).toBe(true);
    rejected.searchParams.set('date',wrongDay);
    await page.goto(rejected.href);
    await expect(page.getByRole('main').getByRole('alert')).toContainText('does not match the selected period');
    expect((await state(request)).events).toEqual([]);
    await choose(page,date);
    await expect(page.getByText('No saved draft is available',{exact:false})).toBeVisible();
    await revise(page);
    const form=page.getByRole('form',{name:'Confirm exact lesson draft'});
    await expect(form.getByRole('listitem')).toHaveText(['Compare the drawings','Sketch two rectangles']);
    expect(await writes(request)).toEqual([]);
    await confirm(page);
    await expect(page.getByText('Draft revision 1 saved',{exact:false})).toBeVisible();
    expect((await writes(request))[0].body).toEqual({expectedRevision:0,expectedSchoolDay:date,expectedTimezone:'Asia/Kolkata',
      objective:'Compare shapes of equal area',activities:['Compare the drawings','Sketch two rectangles'],wrapUp:null});
    await page.getByRole('link',{name:'Reload exact plan'}).click();
    await expect(page.getByRole('heading',{name:'Latest saved draft · Revision 1'})).toBeVisible();
    expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(360);
  }finally{await set(request,{mode:'off',reset:true});}
});

test('reviewed timezone change stops before write; reader, closure and outside assignment cannot edit',async({page,request})=>{
  await set(request,{mode:'writer',reset:true});await login(page);
  try{
    await openPicker(page);await choose(page,date);await revise(page);
    await set(request,{changeZone:true});
    await confirm(page);
    await expect(page.getByRole('main').getByRole('alert')).toContainText('timezone or date eligibility changed');
    expect(await writes(request)).toEqual([]);
    await page.getByRole('link',{name:'Reload exact plan'}).click();
    await revise(page);await confirm(page);
    await expect(page.getByText('Draft revision 1 saved',{exact:false})).toBeVisible();
    const exact=page.url();
    await set(request,{mode:'reader',closed:true});
    await page.goto(exact);
    await expect(page.getByText('The school calendar closes this period. The plan is read-only.')).toBeVisible();
    await expect(page.getByRole('heading',{name:'Latest saved draft · Revision 1'})).toBeVisible();
    await expect(page.getByRole('button',{name:'Review exact draft'})).toHaveCount(0);
    await set(request,{mode:'outside-period'});
    expect((await page.goto(exact))?.status()).toBe(404);
    await set(request,{mode:'wrong-grant'});
    await page.goto(timetable);
    await expect(page.getByRole('link',{name:/Choose a lesson plan date/})).toHaveCount(0);
    expect((await writes(request)).length).toBe(1);
  }finally{await set(request,{mode:'off',reset:true});}
});

test('a first timetable context outage retains the exact dated lesson for manual checking',async({page,request})=>{
  expect((await set(request,{mode:'writer',reset:true})).ok()).toBeTruthy();
  await login(page);
  try{
    await openPicker(page);
    const exact=new URL(page.url());
    expect(exact.searchParams.has('selection')).toBe(true);
    exact.searchParams.set('date',date);
    expect((await set(request,{nextContextUnavailable:true})).ok()).toBeTruthy();
    await page.goto(exact.href);
    await expect(page.getByRole('heading',{name:'Could not verify the selected dated period',exact:true})).toBeVisible();
    const dateInput=page.getByLabel('School date',{exact:true});
    await expect(dateInput).toHaveValue(date);
    const retry=page.getByRole('link',{name:'Retry this dated plan',exact:true});
    await expect(retry).toHaveAttribute('href',exact.pathname+exact.search);
    await expect(page.getByRole('link',{name:'Back to selected timetable',exact:true})).toHaveAttribute('href',timetable);
    await expect(page.getByText('No saved draft is available',{exact:false})).toHaveCount(0);
    await expect(page.getByRole('button',{name:'Review exact draft',exact:true})).toHaveCount(0);
    expect(await state(request)).toMatchObject({events:[{method:'GET',target:'context'}],nextContextUnavailable:false});

    await expect(page.locator('meta[name="referrer"]')).toHaveAttribute('content','no-referrer');
    const explicit=page.waitForRequest(req=>req.isNavigationRequest()&&req.frame()===page.mainFrame()&&req.url()===exact.href);
    await retry.click();
    expect((await (await explicit).allHeaders()).referer).toBeUndefined();
    await expect(page).toHaveURL(exact.href);
    await expect(page.getByText('No saved draft is available',{exact:false})).toBeVisible();
    await expect(page.getByRole('button',{name:'Review exact draft',exact:true})).toBeVisible();
    expect((await state(request)).events).toEqual([
      {method:'GET',target:'context'},{method:'GET',target:'context'},
      {method:'GET',target:'record'},{method:'GET',target:'context'},
    ]);

    expect((await set(request,{mode:'outside-period',nextContextUnavailable:true})).ok()).toBeTruthy();
    expect((await page.goto(exact.href))?.status()).toBe(404);
    await expect(page.getByRole('link',{name:'Retry this dated plan',exact:true})).toHaveCount(0);
    expect(await state(request)).toMatchObject({nextContextUnavailable:true,events:[
      {method:'GET',target:'context'},{method:'GET',target:'context'},
      {method:'GET',target:'record'},{method:'GET',target:'context'},{method:'GET',target:'context'},
    ]});
    expect(await writes(request)).toEqual([]);
  }finally{await set(request,{mode:'off',reset:true});}
});
