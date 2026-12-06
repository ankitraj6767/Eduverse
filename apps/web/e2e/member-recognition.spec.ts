import { expect as standardExpect,test,type BrowserContext,type Page } from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:120_000});
const school='/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const root=school+'/my-recognition';
const trace='http://127.0.0.1:8024/health/member-recognition';
const record='fdaa2f4c-1464-4c38-b356-000000000001';
const child='f4140406-c255-4030-832e-9e09760a5dbc';
async function login(page:Page,context:BrowserContext,identity:'student'|'family'){
  await context.addCookies([{name:'fixture-'+identity,value:'enabled',domain:'127.0.0.1',path:'/authorize'}]);
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('student sees exact released recognition only after deliberate selection and withdrawal removes it',async({page,context,request})=>{
  await login(page,context,'student');
  await request.post(trace,{data:{mode:'on',reset:true}});
  try{
    await page.goto(school);
    const entry=page.getByRole('link',{name:'Positive recognition',exact:true});
    await entry.focus();
    expect(await(await request.get(trace)).json()).toEqual([]);
    await entry.press('Enter');
    await expect(page.getByRole('heading',{name:'Positive recognition'})).toBeVisible();
    expect(await(await request.get(trace)).json()).toEqual([]);
    await page.getByRole('link',{name:'View my recognition'}).click();
    const list=page.getByRole('region',{name:'My released recognition'});
    await expect(list.getByRole('listitem')).toHaveCount(24);
    await list.getByRole('link',{name:'Next page'}).click();
    await expect(list.getByRole('listitem')).toHaveCount(1);
    await list.getByRole('link',{name:'First page'}).click();
    const selected=list.getByRole('link',{name:'Project contribution <strong>fixture</strong>',exact:true});
    await selected.focus();
    expect((await(await request.get(trace)).json()).some(({action}:{action:string})=>action==='detail')).toBe(false);
    const href=(await selected.getAttribute('href'))!;
    expect(href).not.toContain(record);
    expect((await page.goto(href))?.headers()['cache-control']).toContain('no-store');
    const details=page.getByRole('region',{name:'Recognition details'});
    await expect(details.getByRole('heading',{name:'Project contribution <strong>fixture</strong>',exact:true})).toBeVisible();
    await expect(details.locator('strong')).toHaveCount(0);
    await expect(details.getByText('2026-11-26',{exact:true})).toBeVisible();
    await expect(details.getByText('2026-11-27',{exact:true})).toBeVisible();
    await expect(details.getByRole('button')).toHaveCount(0);
    expect(await page.content()).not.toContain('fixture-recognition-author');
    await request.post(trace,{data:{mode:'withdrawn'}});
    expect((await page.reload())?.status()).toBe(404);
    await request.post(trace,{data:{mode:'off'}});
    expect((await page.goto(root))?.status()).toBe(404);
  }finally{await request.post(trace,{data:{mode:null}});}
});
test('an incomplete own synthetic sports award stays hidden and can be checked again without changing the selection',async({page,context,request})=>{
  await login(page,context,'student');
  await request.post(trace,{data:{mode:'partial-own-sport',reset:true}});
  const title='Synthetic relay personal-best award';
  try{
    await page.goto(root);
    await page.getByRole('link',{name:'View my recognition'}).click();
    const list=page.getByRole('region',{name:'My released recognition'});
    const selected=list.getByRole('link',{name:title,exact:true});
    const href=(await selected.getAttribute('href'))!;
    expect(href).not.toContain('fdaa2f4c-1464-4c38-b356-000000000002');
    await selected.click();
    const unavailable=page.getByRole('region',{name:'Recognition details unavailable'});
    await expect(unavailable.getByRole('status')).toContainText('could not be checked right now');
    await expect(page.getByText(title,{exact:true})).toHaveCount(0);
    await expect(page.getByRole('region',{name:'Recognition details',exact:true})).toHaveCount(0);
    const retry=unavailable.getByRole('link',{name:'Check this recognition again'});
    await expect(retry).toHaveAttribute('href',href);
    expect(await(await request.get(trace)).json()).toEqual([
      {action:'list',linked:false,after:''},{action:'detail',linked:false},
    ]);
    await request.post(trace,{data:{mode:'on'}});
    await retry.click();
    const details=page.getByRole('region',{name:'Recognition details',exact:true});
    await expect(details.getByRole('heading',{name:title,exact:true})).toBeVisible();
    await expect(details.getByText('Sport',{exact:true})).toBeVisible();
    expect(await(await request.get(trace)).json()).toEqual([
      {action:'list',linked:false,after:''},{action:'detail',linked:false},{action:'detail',linked:false},
    ]);
  }finally{await request.post(trace,{data:{mode:null}});}
});
test('a guardian links from the verified child row and gets no new identity exposure or access after revocation',async({page,context,request,browser,baseURL})=>{
  await login(page,context,'family');
  const strangerContext=await browser.newContext({baseURL});
  await request.post(trace,{data:{mode:'on',reset:true}});
  try{
    await page.goto(root);
    await expect(page.getByRole('link',{name:'View my recognition'})).toHaveCount(0);
    expect(await(await request.get(trace)).json()).toEqual([]);
    await page.getByRole('link',{name:'Choose a linked child'}).click();
    const linked=page.getByRole('region',{name:'Linked students'});
    await expect(linked.getByText('Synthetic Learner',{exact:true})).toBeVisible();
    const exact=(await linked.getByRole('link',{name:'View positive recognition for Synthetic Learner',exact:true}).getAttribute('href'))!;
    expect(exact).not.toContain(child);
    await page.goto(exact);
    const list=page.getByRole('region',{name:'Linked child recognition'});
    await expect(list.getByRole('listitem')).toHaveCount(24);
    expect(await page.content()).not.toContain('Synthetic Learner');
    expect(await page.content()).not.toContain(child);
    await page.setViewportSize({width:320,height:760});
    expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(320);
    expect((await page.goto(root+'?child='+child+'&record='+record))?.status()).toBe(404);
    const stranger=await strangerContext.newPage();await login(stranger,strangerContext,'student');
    expect((await stranger.goto(exact))?.status()).toBe(404);
    await request.post(trace,{data:{mode:'revoked'}});
    expect((await page.goto(exact))?.status()).toBe(404);
    expect(await(await request.get(trace)).json()).toEqual([{action:'list',linked:true,after:''}]);
  }finally{await strangerContext.close();await request.post(trace,{data:{mode:null}});}
});
