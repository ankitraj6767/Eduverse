import {expect as standardExpect,test,type APIRequestContext,type Page} from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:120_000,mode:'serial'});
const school='e6817667-bafa-4124-86ac-000000000001',student='e6817667-bafa-4124-86ac-000000000002';
const year='e6817667-bafa-4124-86ac-000000000003', cls='e6817667-bafa-4124-86ac-000000000004';
const record='e6817667-bafa-4124-86ac-000000000005';
const profile='/workspace/'+school+'/students/'+student;
const root=profile+'/graduation';
const fixture='http://127.0.0.1:8024/health/graduation';
const date='2026-11-27';
const set=(request:APIRequestContext,data:object)=>request.post(fixture,{data});
const events=async(request:APIRequestContext)=>(await(await request.get(fixture)).json()).events;
const writes=async(request:APIRequestContext)=>(await events(request)).filter((entry:{method:string})=>entry.method==='POST');
async function login(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
async function selectPlacement(page:Page){
  const placement=page.getByRole('link',{name:'Review Synthetic academic year · Synthetic class · A'});
  const path=await placement.getAttribute('href');
  expect(path).not.toContain(year);expect(path).not.toContain(cls);
  await placement.click();
  await expect(page.getByRole('heading',{name:'Review exact placement'})).toBeVisible();
}
async function confirm(page:Page,operation:'Draft'|'Release'|'Cancel draft'){
  const form=page.getByRole('form',{name:'Confirm private graduation change'});
  const submit=form.getByRole('button',{name:operation,exact:true});
  await expect(submit).toBeDisabled();
  await form.getByRole('checkbox',{name:'Confirm this reviewed change'}).check();
  await submit.click();
}

test('reviewed exact placement draft and independent release use immutable school day/zone and no repeated identity',async({page,request})=>{
  await set(request,{mode:'author',reset:true});await login(page);
  try{
    await page.setViewportSize({width:360,height:780});
    await page.goto(profile);
    await page.getByRole('link',{name:'Graduation record'}).click();
    await expect(page.getByRole('heading',{name:'Graduation record',exact:true})).toBeVisible();
    await expect(page.getByText('DO NOT REPEAT SYNTHETIC LEARNER')).toHaveCount(0);
    await expect(page.getByText('NO-NUMBER-EXPORT')).toHaveCount(0);
    await expect(page.getByText('Old synthetic year')).toHaveCount(0);
    await selectPlacement(page);
    await page.getByRole('button',{name:'Review draft',exact:true}).click();
    expect(await writes(request)).toEqual([]);
    await confirm(page,'Draft');
    const opened=page.getByRole('link',{name:'Open exact graduation record'});
    await expect(opened).toBeVisible();
    expect(await opened.getAttribute('href')).not.toContain(record);
    await opened.click();
    await expect(page.getByRole('button',{name:'Review release'})).toHaveCount(0);
    expect((await writes(request))[0].body).toEqual({academicYearId:year,classId:cls,expectedSchoolDay:date,expectedTimezone:'Asia/Kolkata'});

    await set(request,{mode:'releaser'});
    await page.reload();
    await page.getByRole('button',{name:'Review release'}).click();
    await set(request,{changeZone:true});
    await confirm(page,'Release');
    await expect(page.getByRole('main').getByRole('alert')).toContainText('authority changed');
    expect((await writes(request)).length).toBe(1);
    await page.getByRole('link',{name:'Reload graduation view'}).click();
    await page.getByRole('button',{name:'Review release'}).click();
    await expect(page.getByText(/Asia\/Singapore/)).toBeVisible();
    await confirm(page,'Release');
    await page.getByRole('link',{name:'Open exact graduation record'}).click();
    await expect(page.getByText('Released internally',{exact:true})).toBeVisible();
    await expect(page.getByText('This record is terminal and read-only.')).toBeVisible();
    expect((await writes(request))[1].body).toEqual({expectedRevision:1,expectedSchoolDay:date,expectedTimezone:'Asia/Singapore'});
    expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(360);
  }finally{await set(request,{mode:'off',reset:true});}
});

test('draft-only role cannot read records, stale draft context is not written, and cancel uses revision only',async({page,request})=>{
  await set(request,{mode:'drafter-only',reset:true});await login(page);
  try{
    await page.goto(root);
    await expect(page.getByText('Your account does not have permission to read graduation records.')).toBeVisible();
    expect((await events(request)).some((entry:{target:string})=>entry.target==='current')).toBe(false);
    await selectPlacement(page);
    await page.getByRole('button',{name:'Review draft',exact:true}).click();
    await set(request,{nextDay:true});
    await confirm(page,'Draft');
    await expect(page.getByRole('main').getByRole('alert')).toContainText('authority changed');
    expect(await writes(request)).toEqual([]);

    await set(request,{mode:'author'});
    await page.goto(root);
    await selectPlacement(page);
    await page.getByRole('button',{name:'Review draft',exact:true}).click();
    await confirm(page,'Draft');
    await page.getByRole('link',{name:'Open exact graduation record'}).click();
    await page.getByRole('button',{name:'Review cancel draft'}).click();
    await confirm(page,'Cancel draft');
    await page.getByRole('link',{name:'Open exact graduation record'}).click();
    await expect(page.getByText('Cancelled',{exact:true})).toBeVisible();
    expect((await writes(request)).at(-1).body).toEqual({expectedRevision:1});
    await page.getByRole('link',{name:'Graduation overview'}).click();
    await expect(page.getByText('No current draft or released record is available.')).toBeVisible();
    await set(request,{mode:'disabled'});
    expect((await page.goto(root))?.status()).toBe(404);
  }finally{await set(request,{mode:'off',reset:true});}
});
