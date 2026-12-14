import {expect as standardExpect,test,type APIRequestContext,type Page} from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:120_000,mode:'serial'});
const status='/schools/synthetic-cancellation/apply/synthetic-cycle',cancel=status+'/cancel';
const fixture='http://127.0.0.1:8024/health/applicant-cancellation';
const set=(request:APIRequestContext,data:object)=>request.post(fixture,{data});
const get=async(request:APIRequestContext)=>(await(await request.get(fixture)).json());
async function signIn(page:Page,other=false){
  if(other)await page.context().addCookies([{name:'fixture-student',value:'enabled',url:'http://127.0.0.1:8024'}]);
  await page.goto(status);
  await page.getByRole('button',{name:'Sign in to check application status',exact:true}).click();
  await expect(page).toHaveURL(new RegExp(status+'$'));
  await expect(page.getByRole('button',{name:'Sign out',exact:true})).toBeVisible();
}
async function openReview(page:Page){
  await page.getByRole('link',{name:'Review application cancellation',exact:true}).click();
  await expect(page.getByRole('heading',{name:'Review application cancellation',exact:true})).toBeVisible();
}
const confirmation=(page:Page)=>page.getByRole('button',{name:'Confirm application cancellation',exact:true});
const mutations=async(request:APIRequestContext)=>(await get(request)).events.filter((event:{method:string})=>event.method==='PUT');

test('anonymous and other authenticated account cannot enter exact cancellation review',async({page,request})=>{
  await set(request,{mode:'closed',reset:true});
  try{
    expect((await page.goto(cancel))?.status()).toBe(404);
    expect((await get(request)).events).toEqual([]);
    await signIn(page,true);
    await expect(page.getByText('This form is not currently accepting applications.',{exact:false})).toBeVisible();
    await expect(page.getByRole('link',{name:'Review application cancellation'})).toHaveCount(0);
    expect((await page.goto(cancel))?.status()).toBe(404);
    expect(await mutations(request)).toEqual([]);
  }finally{await set(request,{mode:'off',reset:true});}
});

test('confirmed keyboard cancellation focuses the exact retained-receipt status link',async({page,request})=>{
  await set(request,{mode:'closed',reset:true});
  try{
    await signIn(page);
    await expect(page.getByText('Under review',{exact:true})).toBeVisible();
    await expect(page.getByRole('button',{name:'Submit application',exact:true})).toHaveCount(0);
    await openReview(page);
    await expect(page.getByText('It does not withdraw a learner or change enrollment.',{exact:false})).toBeVisible();
    await expect(page.getByText('APP-ABCDEF0123456789ABCDEF0123456789')).toHaveCount(0);
    expect(await mutations(request)).toEqual([]);
    await page.getByRole('checkbox',{name:'I want to cancel only this application.',exact:true}).check();
    const confirm=confirmation(page);
    await expect(confirm).toBeEnabled();
    await confirm.focus();
    await expect(confirm).toBeFocused();
    await page.keyboard.press('Enter');
    const result='Application cancelled. The retained receipt is available from application status.';
    await expect(page.getByRole('main').getByRole('status')).toHaveText(result);
    await expect(confirm).toHaveCount(0);
    const retained=page.getByRole('link',{name:'Return to application status',exact:true});
    await expect(retained).toHaveCount(1);
    await expect(retained).toHaveAttribute('href',status);
    await expect(retained).toHaveAccessibleDescription(result);
    await expect(retained).toBeFocused();
    const onlyWrite=[{resource:'cancellation',method:'PUT',original:true,input:{expectedRevision:2}}];
    expect(await mutations(request)).toEqual(onlyWrite);
    // The next keyboard activation must open the exact status, not repeat cancellation.
    await page.keyboard.press('Enter');
    await expect(page).toHaveURL(new RegExp(status+'$'));
    expect(await mutations(request)).toEqual(onlyWrite);
    await expect(page.getByText('Withdrawn',{exact:true})).toBeVisible();
    await expect(page.getByText('APP-ABCDEF0123456789ABCDEF0123456789')).toBeVisible();
    await expect(page.getByRole('link',{name:'Review application cancellation'})).toHaveCount(0);
  }finally{await set(request,{mode:'off',reset:true});}
});

test('default off keeps receipt; stale and unknown writes require exact status refresh, not replay',async({page,request})=>{
  await set(request,{mode:'disabled',reset:true});
  try{
    await signIn(page);
    await expect(page.getByText('Under review',{exact:true})).toBeVisible();
    await expect(page.getByRole('link',{name:'Review application cancellation'})).toHaveCount(0);
    await set(request,{mode:'closed'});
    await page.reload();
    await openReview(page);
    await set(request,{advance:true});
    await page.getByRole('checkbox',{name:'I want to cancel only this application.',exact:true}).check();
    await confirmation(page).click();
    await expect(page.getByRole('main').getByRole('alert')).toContainText('Cancellation was not confirmed');
    expect(await mutations(request)).toEqual([]);
    await expect(confirmation(page)).toHaveCount(0);
    await page.getByRole('link',{name:'Return to application status'}).click();
    await openReview(page);
    await set(request,{mode:'unknown'});
    await page.getByRole('checkbox',{name:'I want to cancel only this application.',exact:true}).check();
    await confirmation(page).click();
    await expect(page.getByRole('main').getByRole('alert')).toContainText('Could not confirm cancellation');
    await expect(confirmation(page)).toHaveCount(0);
    expect((await mutations(request)).length).toBe(1);
    await page.getByRole('link',{name:'Return to application status'}).click();
    await expect(page.getByText('Withdrawn',{exact:true})).toBeVisible();
  }finally{await set(request,{mode:'off',reset:true});}
});

test('conflicting signed receipt outcome stays neutral until an exact manual status retry',async({page,request})=>{
  await set(request,{mode:'closed',reset:true});
  try{
    await signIn(page);
    await expect(page.getByText('Under review',{exact:true})).toBeVisible();
    const refresh=page.getByRole('link',{name:'Refresh application status',exact:true});
    await expect(refresh).toHaveAttribute('href',status);
    expect((await set(request,{reset:true,changeAfterReceipt:true})).ok()).toBeTruthy();
    await refresh.click();

    const panel=page.getByRole('region',{name:'Application status',exact:true});
    const alert=panel.getByRole('alert');
    const message='We couldn’t verify the current application outcome. The receipt below is still your submission record.';
    const reference='APP-ABCDEF0123456789ABCDEF0123456789';
    await expect(alert).toHaveText(message);
    await expect(panel.getByText(reference,{exact:true})).toBeVisible();
    await expect(panel.locator('time')).toHaveAttribute('datetime','2026-11-27T08:15:00Z');
    for(const outcome of ['Under review','Withdrawn','Approved','Not approved']){
      await expect(panel.getByText(outcome,{exact:true})).toHaveCount(0);
    }
    await expect(page.getByRole('link',{name:'Review application cancellation',exact:true})).toHaveCount(0);
    await expect(page.getByRole('button',{name:'Submit application',exact:true})).toHaveCount(0);
    const retry=panel.getByRole('link',{name:'Check application status again',exact:true});
    await expect(retry).toHaveAttribute('href',status+'/status');
    await expect(retry).toHaveAccessibleDescription(message);
    const originalRead={resource:'receipt',method:'GET',original:true};
    const exactContext={resource:'cancellation',method:'GET',original:true};
    expect((await get(request)).events).toEqual([originalRead,exactContext]);

    const exactStatus={resource:'verified-status',method:'GET',original:true};
    expect((await set(request,{watchStatus:true})).ok()).toBeTruthy();
    await retry.click();
    await expect(page).toHaveURL(new RegExp(status+'/status$'));
    const verified=page.getByRole('region',{name:'Application status details'});
    await expect(verified.getByText('Withdrawn',{exact:true})).toBeVisible();
    await expect(verified.getByText(reference,{exact:true})).toHaveCount(0);
    await expect(verified.locator('time')).toHaveAttribute('datetime','2026-11-27T08:15:00Z');
    await expect(alert).toHaveCount(0);
    await expect(retry).toHaveCount(0);
    await expect(page.getByRole('button',{name:'Submit application',exact:true})).toHaveCount(0);
    await expect(page.getByRole('link',{name:'Review application cancellation',exact:true})).toHaveCount(0);
    expect((await get(request)).events).toEqual([originalRead,exactContext]);
    expect((await get(request)).statusReads).toEqual([exactStatus]);

    await set(request,{watchStatus:true,verifiedReply:404});
    expect((await page.goto(status+'/status'))?.status()).toBe(404);
    await expect(page.getByText(reference,{exact:true})).toHaveCount(0);
    await expect(page.getByRole('button',{name:'Submit application',exact:true})).toHaveCount(0);
    expect((await get(request)).statusReads).toEqual([exactStatus]);

    await set(request,{watchStatus:true,verifiedReply:401});
    await page.goto(status+'/status');
    await expect(page.getByText('Withdrawn',{exact:true})).toHaveCount(0);
    await expect(page.getByRole('button',{name:'Submit application',exact:true})).toHaveCount(0);
    await page.getByRole('button',{name:'Sign in with your verified account',exact:true}).click();
    await expect(page).toHaveURL(new RegExp(status+'/status$'));
    await expect(verified.getByText('Withdrawn',{exact:true})).toBeVisible();
    await expect(page.getByText(reference,{exact:true})).toHaveCount(0);
    expect((await get(request)).events).toEqual([originalRead,exactContext]);
    expect((await get(request)).statusReads).toEqual([exactStatus,exactStatus]);
  }finally{await set(request,{mode:'off',reset:true});}
});

test('late cancellation context denial is unsent and focuses the exact receipt return',async({page,request})=>{
  await set(request,{mode:'closed',reset:true});
  try{
    await signIn(page);
    await openReview(page);
    const checkbox=page.getByRole('checkbox',{name:'I want to cancel only this application.',exact:true});
    await checkbox.check();
    const confirm=confirmation(page);
    await expect(confirm).toBeEnabled();
    const prior=(await get(request)).events;
    // The form was authorized when rendered. This now makes the real exact
    // cancellation-context GET return 403 while keeping the owner's receipt.
    expect((await set(request,{mode:'disabled'})).ok()).toBeTruthy();
    await confirm.focus();
    await expect(confirm).toBeFocused();
    await page.keyboard.press('Enter');

    const message='This attempt did not send a cancellation request. Return to application status to check the current outcome.';
    await expect(page.getByRole('main').getByRole('alert')).toHaveText(message);
    await expect(confirm).toHaveCount(0);
    await expect(checkbox).toHaveCount(0);
    const retained=page.getByRole('link',{name:'Return to application status',exact:true});
    await expect(retained).toHaveCount(1);
    await expect(retained).toHaveAttribute('href',status);
    await expect(retained).toHaveAccessibleDescription(message);
    await expect(retained).toBeFocused();
    const contextRead={resource:'cancellation',method:'GET',original:true};
    expect((await get(request)).events).toEqual([...prior,contextRead]);
    expect(await mutations(request)).toEqual([]);

    await page.keyboard.press('Enter');
    await expect(page).toHaveURL(new RegExp(status+'$'));
    await expect(page.getByRole('heading',{name:'Application status',exact:true})).toBeVisible();
    await expect(page.getByText('Under review',{exact:true})).toBeVisible();
    await expect(page.getByText('APP-ABCDEF0123456789ABCDEF0123456789',{exact:true})).toBeVisible();
    await expect(page.getByRole('link',{name:'Review application cancellation',exact:true})).toHaveCount(0);
    await expect(page.getByRole('button',{name:'Submit application',exact:true})).toHaveCount(0);
    expect((await get(request)).events).toEqual([...prior,contextRead,{resource:'receipt',method:'GET',original:true},contextRead]);
    expect(await mutations(request)).toEqual([]);
  }finally{await set(request,{mode:'off',reset:true});}
});
