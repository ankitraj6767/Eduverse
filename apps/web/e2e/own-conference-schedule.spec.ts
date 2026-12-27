import {test,expect as standardExpect,type Page,type APIRequestContext} from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
const uid=(n:number)=>'b9fd1900-0000-4000-8000-'+String(n).padStart(12,'0'),
  school=uid(1),peer=uid(2),year=uid(3),cls=uid(4);
const home=(id=school)=>'/workspace/'+id+'/my-classes',schedule=(id=school)=>home(id)+'/conference-schedule?year='+year+'&class='+cls;
const api='/api/v1/schools/'+school,own=api+'/academic-years/'+year+'/classes/'+cls+'/my-conference-slots';
const health='http://127.0.0.1:8024/health/own-conference-schedule';
type Event={method:string;path:string;query:string;status:number};
async function set(request:APIRequestContext,mode:string){
  expect((await request.post(health,{data:{mode,reset:true}})).ok()).toBe(true);
}
async function trace(request:APIRequestContext){
  const response=await request.get(health);expect(response.ok()).toBe(true);
  return (await response.json() as {events:Event[]}).events;
}
const get=(path:string,query='',status=200)=>({method:'GET',path,query,status});
const before=[get(api+'/my-classes'),get(api+'/conference-capabilities')];
const complete=(after=false)=>[...before,get(own,'?limit=21'+(after?'&after='+uid(119):'')),...before];
async function login(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
async function denied(page:Page){
  await expect(page.getByRole('heading',{name:'This page isn’t available.',exact:true})).toBeVisible();
  await expect(page.getByRole('heading',{name:'My recorded conference slots',exact:true})).toHaveCount(0);
  await expect(page.getByRole('list',{name:'Recorded slots',exact:true})).toHaveCount(0);
  await expect(page.getByText('No own conference slots were returned on this checked page.',{exact:true})).toHaveCount(0);
  await expect(page.getByText(/Hidden synthetic|Recorded timezone: Asia\/Kolkata/)).toHaveCount(0);
}

test('own conference assigned dual-grant staff see only minimized recorded slots and exact next page',async({page,request})=>{
  test.setTimeout(240_000);
  await set(request,'active');
  try{
    await login(page);
    await page.goto(home());
    const link=page.getByRole('link',{name:'My conference schedule for Synthetic own conference class section A, Synthetic conference year',exact:true});
    await expect(link).toHaveAttribute('href',schedule());
    expect(await trace(request)).toEqual([get(api+'/my-classes')]);
    await set(request,'active');
    await link.click();
    await expect(page.getByRole('heading',{name:'My recorded conference slots',exact:true})).toBeVisible();
    await expect(page.locator('meta[name="referrer"]')).toHaveAttribute('content','no-referrer');
    const region=page.getByRole('region',{name:'Synthetic own conference class · A · Synthetic conference year',exact:true});
    const rows=region.getByRole('list',{name:'Recorded slots',exact:true}).getByRole('listitem');
    await expect(rows).toHaveCount(20);
    await expect(rows.first()).toContainText('2028-02-29 04:30 UTC');
    await expect(rows.first()).toContainText('2028-02-29 04:50 UTC');
    await expect(rows.first()).toContainText('Recorded timezone: Asia/Kolkata');
    await expect(rows.nth(1)).toContainText('Recorded reserved');
    await expect(rows.nth(2)).toContainText('Cancelled');
    await expect(rows.last()).toContainText('2028-02-29 14:00 UTC');
    await expect(region.getByRole('button')).toHaveCount(0);
    await expect(region.locator('form')).toHaveCount(0);
    await expect(page.getByText(/Hidden synthetic/)).toHaveCount(0);
    expect(await trace(request)).toEqual(complete());
    const next=region.getByRole('link',{name:'Next page',exact:true});
    await expect(next).toHaveAttribute('href',schedule()+'&after='+uid(119));
    await set(request,'active');await next.click();
    await expect(rows).toHaveCount(1);
    await expect(rows.first()).toContainText('2028-02-29 14:30 UTC');
    await expect(region.getByRole('link',{name:'First page',exact:true})).toHaveAttribute('href',schedule());
    await expect(region.getByRole('link',{name:'Next page',exact:true})).toHaveCount(0);
    expect(await trace(request)).toEqual(complete(true));
  }finally{await set(request,'absent');}
});

test('own conference schedule denies manager-only peer, missing assignment, disabled module and late literal grant loss',async({page,request})=>{
  test.setTimeout(240_000);
  await set(request,'active');
  try{
    await login(page);
    await page.goto(schedule(peer));await denied(page);expect(await trace(request)).toEqual([]);
    await set(request,'manager-only');
    await page.goto(home());
    await expect(page.getByRole('link',{name:/My conference schedule/})).toHaveCount(0);
    expect(await trace(request)).toEqual([get(api+'/my-classes')]);
    await set(request,'manager-only');
    await page.goto(schedule());await denied(page);expect(await trace(request)).toEqual([]);
    await set(request,'no-assignment');
    await page.goto(schedule());await denied(page);expect(await trace(request)).toEqual([get(api+'/my-classes')]);
    await set(request,'module-off');
    await page.goto(schedule());await denied(page);
    expect(await trace(request)).toEqual([get(api+'/my-classes'),get(api+'/conference-capabilities','',403)]);
    await set(request,'late-grant');
    await page.goto(schedule());await denied(page);
    expect(await trace(request)).toEqual([...before,get(own,'?limit=21')]);
  }finally{await set(request,'absent');}
});

test('own conference schedule rejects malformed or uncached results and distinguishes verified empty',async({page,request})=>{
  test.setTimeout(240_000);
  await set(request,'active');
  try{
    await login(page);
    for(const mode of ['malformed','uncached']){
      await set(request,mode);
      await page.goto(schedule());await denied(page);
      expect(await trace(request)).toEqual([...before,get(own,'?limit=21')]);
    }
    await set(request,'empty');
    const response=await page.goto(schedule());
    expect(response?.status()).toBe(200);
    expect(response?.headers()['cache-control']).toContain('no-store');
    await expect(page.getByRole('heading',{name:'My recorded conference slots',exact:true})).toBeVisible();
    await expect(page.getByText('No own conference slots were returned on this checked page.',{exact:true})).toBeVisible();
    await expect(page.getByRole('list',{name:'Recorded slots',exact:true})).toHaveCount(0);
    expect(await trace(request)).toEqual(complete());
  }finally{await set(request,'absent');}
});
