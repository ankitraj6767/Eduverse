import {expect as standardExpect,test,type APIRequestContext,type BrowserContext,type Page} from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:130_000});
const school='c1a3fe00-7201-4000-8000-000000000001',root='/workspace/'+school+'/institution-profile';
const health='http://127.0.0.1:8024/health/institution-profile-observation';
const exactWrite={method:'PUT',body:{expectedRevision:0,expectedInstitutionCategory:null,expectedCurriculumFramework:null,institutionCategory:'INTERNATIONAL',curriculumFramework:'IB'}};
const read={method:'GET'};
async function control(request:APIRequestContext,operation:string){
  const response=await request.post(health,{data:{operation}});expect(response.ok()).toBe(true);
}
async function state(request:APIRequestContext){return (await request.get(health)).json();}
const panel=(page:Page)=>page.getByRole('region',{name:'Private institution profile'});
const observe=(page:Page)=>panel(page).getByRole('button',{name:'Check exact reviewed state (read only)'});
const matched=(page:Page)=>panel(page).getByText('Current recorded metadata matches the reviewed next revision 1. This does not establish which request changed it.',{exact:true});
const busy=(page:Page)=>panel(page).getByText('Checking the exact private profile. No automatic retry.',{exact:true});
async function login(page:Page,context:BrowserContext){
  await context.addCookies([{name:'fixture-institution-profile-observation',value:'enabled',domain:'127.0.0.1',path:'/authorize'}]);
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
async function uncertain(page:Page,context:BrowserContext,request:APIRequestContext){
  await control(request,'reset');await login(page,context);
  expect((await page.goto(root))?.status()).toBe(200);
  const area=panel(page);
  await expect(area.getByLabel('Primary institution category')).toBeEnabled();
  await area.getByLabel('Primary institution category').selectOption('INTERNATIONAL');
  await area.getByLabel('Primary curriculum framework').selectOption('IB');
  await area.getByRole('button',{name:'Review exact change'}).click();
  await expect(area.getByRole('heading',{name:'Confirm exact reviewed metadata'})).toBeVisible();
  const confirm=area.getByRole('button',{name:'Confirm reviewed profile change'});
  await expect(confirm).toBeDisabled();await area.getByRole('checkbox').check();await expect(confirm).toBeEnabled();await confirm.click();
  await expect(observe(page)).toBeEnabled();await expect(confirm).toHaveCount(0);
  await expect(area.getByRole('alert')).toContainText('Do not resubmit');
  await expect(area.getByRole('link',{name:'Check current recorded metadata only'})).toHaveAttribute('href',root);
  const before=await state(request);
  expect(before.revision).toBe(1);expect(before.trace).toEqual([read,read,read,exactWrite]);
  return before.trace;
}
test('mounted exact observation after lost CAS receipt is one current GET, not a resend or causal claim',async({page,context,request})=>{
  const before=await uncertain(page,context,request);
  await observe(page).click();
  await expect(matched(page)).toBeVisible();
  await expect(panel(page).getByText('INTERNATIONAL',{exact:true})).toBeVisible();
  await expect(panel(page).getByText('IB',{exact:true})).toBeVisible();
  await expect(observe(page)).toHaveCount(0);
  await expect(panel(page).getByRole('button',{name:'Confirm reviewed profile change'})).toHaveCount(0);
  expect((await state(request)).trace).toEqual([...before,read]);
});
for(const operation of ['revoke','default-off'] as const){
  test('mounted observation with '+operation+' yields only neutral denial',async({page,context,request})=>{
    const before=await uncertain(page,context,request);await control(request,operation);
    await observe(page).click();
    await expect(panel(page).getByText('The exact reviewed state could not be established. Do not resubmit.',{exact:true})).toBeVisible();
    await expect(matched(page)).toHaveCount(0);await expect(observe(page)).toHaveCount(0);
    await expect(panel(page).getByText('INTERNATIONAL',{exact:true})).toHaveCount(0);
    expect((await state(request)).trace).toEqual(operation==='revoke'?before:[...before,read]);
    await expect(panel(page).getByRole('link',{name:'Check current recorded metadata only'})).toHaveAttribute('href',root);
  });
}
for(const condition of ['hidden','pagehide','expiry'] as const){
  test('mounted '+condition+' retires delayed exact observation and suppresses late matching response',async({page,context,request})=>{
    if(condition==='expiry')await page.clock.install();
    const before=await uncertain(page,context,request);
    await control(request,'pause');
    const actionResponse=page.waitForResponse(response=>response.request().method()==='POST'&&new URL(response.url()).pathname===root);
    try{
      await observe(page).click();
      await expect.poll(async()=>(await state(request)).pending).toBe(true);
      await expect(observe(page)).toHaveCount(0);
      if(condition==='hidden'){
        // Chromium headless has no reliable real background-tab visibility transition.
        // Drive the actual mounted document visibility handler deterministically.
        await page.evaluate(()=>{Object.defineProperty(document,'visibilityState',{configurable:true,value:'hidden'});document.dispatchEvent(new Event('visibilitychange'));});
      }else if(condition==='pagehide'){
        await page.evaluate(()=>window.dispatchEvent(new PageTransitionEvent('pagehide')));
      }else await page.clock.fastForward(600001);
      if(condition==='hidden')await page.evaluate(()=>{Object.defineProperty(document,'visibilityState',{configurable:true,value:'visible'});document.dispatchEvent(new Event('visibilitychange'));});
    }finally{
      if((await state(request)).pending)await control(request,'release');
    }
    await expect.poll(async()=>(await state(request)).delivered).toBe(1);
    expect((await actionResponse).ok()).toBe(true);
    await expect(busy(page)).toHaveCount(0);
    await expect(matched(page)).toHaveCount(0);
    await expect(observe(page)).toHaveCount(0);
    await expect(panel(page).getByText('INTERNATIONAL',{exact:true})).toHaveCount(0);
    await expect(panel(page).getByRole('link',{name:'Check current recorded metadata only'})).toHaveAttribute('href',root);
    expect((await state(request)).trace).toEqual([...before,read]);
  });
}
test('foreign ordinary actor cannot open the dedicated private fixture profile',async({page,request})=>{
  await control(request,'reset');await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
  expect((await page.goto(root))?.status()).toBe(404);
  await expect(panel(page)).toHaveCount(0);expect((await state(request)).trace).toEqual([]);
});
