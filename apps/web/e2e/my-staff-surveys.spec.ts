import { expect as standardExpect,test,type Page } from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:130_000});
const school='/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const root=school+'/my-staff-surveys';
const trace='http://127.0.0.1:8024/health/my-staff-surveys';
const survey='9466c052-ec4a-435e-90a3-000000000001';
async function login(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
async function firstOpen(page:Page){
  await page.goto(root);
  await page.getByRole('link',{name:'View open surveys'}).click();
  const list=page.getByRole('region',{name:'Open staff surveys'});
  await expect(list.getByRole('listitem')).toHaveCount(24);
  return list.getByRole('link',{name:'Synthetic staff survey 01'});
}
test('staff explicitly confirms a confidential choice-only ballot, retries exact choices across close, and sees no answers after receipt',async({page,request})=>{
  await login(page);
  await request.post(trace,{data:{mode:'ambiguous',reset:true}});
  try{
    await page.goto(school);
    const entry=page.getByRole('link',{name:/^(My staff surveys|Respond to staff surveys)$/});
    await entry.focus();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await entry.press('Enter');
    const notice=page.getByRole('region',{name:'Confidential, not anonymous'});
    await expect(notice.getByText('Do not add names',{exact:false})).toBeVisible();
    expect(await (await request.get(trace)).json()).toEqual([]);
    const chosen=await firstOpen(page);
    await chosen.focus();
    expect((await (await request.get(trace)).json()).some(({action}:{action:string})=>action==='ballot')).toBe(false);
    const href=(await chosen.getAttribute('href'))!;
    expect(href).not.toContain(survey);
    expect((await page.goto(href))?.headers()['cache-control']).toContain('no-store');
    const ballot=page.getByRole('region',{name:'Synthetic staff survey 01'});
    const reviewButton=ballot.getByRole('button',{name:'Review responses'});
    await expect(reviewButton).toBeDisabled();
    await ballot.getByRole('radio',{name:'Longer review'}).check();
    await expect(reviewButton).toBeDisabled();
    await ballot.getByRole('radio',{name:'Shorter meeting'}).check();
    await reviewButton.click();
    const review=ballot.getByRole('region',{name:'Review confidential choices'});
    await expect(review.getByRole('heading')).toBeFocused();
    await expect(review.getByText('Longer review',{exact:true})).toBeVisible();
    await expect(review.getByRole('button',{name:'Submit confidential response'})).toBeDisabled();
    expect((await (await request.get(trace)).json()).filter(({action}:{action:string})=>action==='submit')).toEqual([]);
    await review.getByRole('checkbox').check();
    await review.getByRole('button',{name:'Submit confidential response'}).click();
    await expect(review.getByRole('alert')).toContainText('We could not verify the receipt.');
    await expect(review.getByText('Longer review',{exact:true})).toHaveCount(0);
    await review.getByRole('button',{name:'Retry same response'}).click();
    await expect(ballot.getByRole('status')).toContainText('Response submitted.');
    await expect(ballot.getByRole('radio')).toHaveCount(0);
    await expect(ballot.getByText('Longer review',{exact:true})).toHaveCount(0);
    await ballot.getByRole('link',{name:'View submission status'}).click();
    await expect(ballot.getByRole('status')).toContainText('Your selections are not displayed.');
    await expect(ballot.getByText('This survey is closed.')).toBeVisible();
    expect(await page.content()).not.toContain('confidential-fixture-staff-identity');
    const writes=(await (await request.get(trace)).json()).filter(({action}:{action:string})=>action==='submit');
    expect(writes).toHaveLength(2);
    expect(writes[0]).toEqual(writes[1]);
    expect(writes[0]).toMatchObject({action:'submit',input:{picks:[1,0],operationId:expect.stringMatching(/^[a-f0-9-]{36}$/)}});
  }finally{await request.post(trace,{data:{mode:null}});}
});
test('a manage-only staff member or another signed-in learner cannot read an exact respondent ballot',async({page,request,browser,baseURL})=>{
  await login(page);
  const other=await browser.newContext({baseURL});
  await request.post(trace,{data:{mode:'open',reset:true}});
  try{
    const chosen=await firstOpen(page);
    await page.getByRole('link',{name:'Next page'}).click();
    await expect(page.getByRole('region',{name:'Open staff surveys'}).getByRole('listitem')).toHaveCount(1);
    await page.getByRole('link',{name:'First page'}).click();
    const href=(await chosen.getAttribute('href'))!;
    await page.goto(href);
    await expect(page.getByRole('radio')).toHaveCount(4);
    await page.setViewportSize({width:320,height:760});
    expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(320);
    expect((await page.goto(root+'?survey='+survey))?.status()).toBe(404);
    await other.addCookies([{name:'fixture-student',value:'enabled',domain:'127.0.0.1',path:'/authorize'}]);
    const stranger=await other.newPage();await login(stranger);
    expect((await stranger.goto(href))?.status()).toBe(404);
    await request.post(trace,{data:{mode:'manage-only'}});
    expect((await page.goto(href))?.status()).toBe(404);
    await page.goto(school);
    await expect(page.getByRole('link',{name:/^(My staff surveys|Respond to staff surveys)$/})).toHaveCount(0);
  }finally{await other.close();await request.post(trace,{data:{mode:null}});}
});
