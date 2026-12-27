import {test,expect as standardExpect,type Page,type APIRequestContext} from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
const school='0ebc1100-0000-4000-8000-000000000001',year='0ebc1100-0000-4000-8000-000000000002',
  classId='0ebc1100-0000-4000-8000-000000000003',target='0ebc1100-0000-4000-8000-000000000004';
const root='/workspace/'+school+'/my-classes',query='?year='+year+'&class='+classId;
const health='http://127.0.0.1:8024/health/class-participation-record';
const cls='/api/v1/schools/'+school+'/academic-years/'+year+'/classes/'+classId;
type Event={method:string;path:string};
async function set(request:APIRequestContext,mode:string,reset=false){
  expect((await request.post(health,{data:{mode,reset}})).ok()).toBe(true);
}
async function snapshot(request:APIRequestContext){
  return await (await request.get(health)).json() as {today:string;events:Event[];recorded:boolean};
}
async function choose(page:Page,request:APIRequestContext){
  const {today}=await snapshot(request);
  await page.goto(root);await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await page.goto(root+'/activity-log'+query+'&date='+today);
  await page.getByRole('link',{name:'View exact Art participation'}).click();
  await page.getByRole('link',{name:'Check participation for Synthetic record learner (R-01)'}).click();
  await expect(page.getByRole('heading',{name:'Synthetic record learner (R-01)'})).toBeVisible();
  expect(page.url()).not.toContain(target);
  return cls+'/activity-log/'+today+'/ART/students/'+target+'/participation';
}
async function preview(page:Page){
  await page.getByRole('button',{name:'Review positive participation marker'}).click();
  const form=page.getByRole('form',{name:'Record reviewed participation'});
  await expect(form).toBeVisible();
  await expect(form.getByRole('button',{name:'Record reviewed positive marker'})).toBeDisabled();
  await form.getByRole('checkbox').check();
  return form.getByRole('button',{name:'Record reviewed positive marker'});
}
async function puts(request:APIRequestContext){
  return (await snapshot(request)).events.filter(e=>e.method==='PUT');
}

test('explicit reviewed participation records one exact positive marker and reload shows no second operation',async({page,request})=>{
  test.setTimeout(240_000);
  await set(request,'enabled',true);
  try{
    const marker=await choose(page,request),confirm=await preview(page);
    expect(await puts(request)).toEqual([]);
    await confirm.click();
    await expect(page.getByRole('status').filter({hasText:'The exact positive marker is recorded and verified.'})).toBeVisible();
    expect(await puts(request)).toEqual([{method:'PUT',path:marker}]);
    await expect(confirm).toBeDisabled();
    await page.reload();
    await expect(page.getByRole('status').filter({hasText:'A positive participation marker is recorded.'})).toBeVisible();
    await expect(page.getByRole('button',{name:'Review positive participation marker'})).toHaveCount(0);
    expect(await puts(request)).toEqual([{method:'PUT',path:marker}]);
  }finally{await set(request,'absent',true);}
});

test('uncertain participation recording permits only deliberate exact read-only observation without causal claim',async({page,request})=>{
  test.setTimeout(240_000);
  await set(request,'lost',true);
  try{
    const marker=await choose(page,request),confirm=await preview(page);
    await confirm.click();
    await expect(page.getByRole('alert').filter({hasText:'Do not repeat the record request.'})).toBeVisible();
    await expect(confirm).toBeDisabled();
    expect(await puts(request)).toEqual([{method:'PUT',path:marker}]);
    const before=(await snapshot(request)).events.filter(e=>e.path===marker&&e.method==='GET').length;
    await page.getByRole('button',{name:'Check exact marker without recording'}).click();
    await expect(page.getByRole('status').filter({hasText:'This does not establish which request recorded it.'})).toBeVisible();
    expect((await snapshot(request)).events.filter(e=>e.path===marker&&e.method==='GET')).toHaveLength(before+1);
    expect(await puts(request)).toEqual([{method:'PUT',path:marker}]);
    await expect(page.getByRole('button',{name:'Check exact marker without recording'})).toHaveCount(0);
  }finally{await set(request,'absent',true);}
});

test('read-only and revoked record grants withhold record controls or positive confirmation',async({page,request})=>{
  test.setTimeout(240_000);
  await set(request,'read-only',true);
  try{
    const marker=await choose(page,request);
    await expect(page.getByRole('status').filter({hasText:'No participation marker is recorded.'})).toBeVisible();
    await expect(page.getByRole('button',{name:'Review positive participation marker'})).toHaveCount(0);
    expect(await puts(request)).toEqual([]);
    const url=page.url();
    await set(request,'enabled',true);await page.goto(url);
    let confirm=await preview(page);
    await set(request,'read-only');
    await confirm.click();
    await expect(page.getByRole('alert').filter({hasText:'No change was confirmed.'})).toBeVisible();
    expect(await puts(request)).toEqual([]);
    await set(request,'late-record-grant',true);await page.goto(url);
    confirm=await preview(page);await confirm.click();
    await expect(page.getByRole('alert').filter({hasText:'Do not repeat the record request.'})).toBeVisible();
    await expect(page.getByRole('status').filter({hasText:'recorded and verified'})).toHaveCount(0);
    expect(await puts(request)).toEqual([{method:'PUT',path:marker}]);
    await expect(confirm).toBeDisabled();
    await page.getByRole('button',{name:'Check exact marker without recording'}).click();
    await expect(page.getByRole('alert').filter({hasText:'Do not repeat the record request.'})).toBeVisible();
    expect(await puts(request)).toEqual([{method:'PUT',path:marker}]);
  }finally{await set(request,'absent',true);}
});
