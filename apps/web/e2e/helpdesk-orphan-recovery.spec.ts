import {expect as standardExpect,test,type APIRequestContext,type Page} from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:120_000,mode:'serial'});
const school='f89a0000-0000-4000-8000-000000000001',ticket='f89a0000-0000-4000-8000-000000000002';
const source='/workspace/'+school+'/helpdesk/queue/'+ticket;
const fixture='http://127.0.0.1:8024/health/helpdesk-orphan-recovery';
const set=(request:APIRequestContext,data:object)=>request.post(fixture,{data});
const state=async(request:APIRequestContext)=>await(await request.get(fixture)).json();
const writes=async(request:APIRequestContext)=>(await state(request)).events.filter((entry:{method:string})=>entry.method==='PUT');
async function login(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
async function openReview(page:Page){
  await page.goto(source);
  await page.getByRole('link',{name:'Review return to open queue',exact:true}).click();
  await expect(page.getByRole('heading',{name:'Review return to open queue',exact:true})).toBeVisible();
}
async function confirm(page:Page){
  const form=page.getByRole('form',{name:'Confirm exact helpdesk return'});
  const button=form.getByRole('button',{name:'Return to open queue',exact:true});
  await expect(button).toBeDisabled();
  await form.getByRole('checkbox',{name:'Confirm return of this exact ticket',exact:true}).check();
  await button.click();
}

test('known ticket exact review uses only metadata and one confirmed expected-revision mutation',async({page,request})=>{
  await set(request,{mode:'eligible',reset:true});await login(page);
  try{
    await page.setViewportSize({width:360,height:780});
    await openReview(page);
    await expect(page.getByText('DO NOT REPEAT PRIVATE TICKET BODY')).toHaveCount(0);
    await expect(page.getByText('DO NOT REPEAT TICKET TITLE')).toHaveCount(0);
    await expect(page.getByText('The member’s messages and ticket history stay unchanged.',{exact:false})).toBeVisible();
    await expect(page.getByText('Reviewed revision 5.')).toBeVisible();
    expect((await state(request)).events).toEqual([{resource:'source',method:'GET'},{resource:'recovery',method:'GET'},{resource:'recovery',method:'GET'}]);
    await confirm(page);
    await expect(page.getByText('Ticket returned to the open queue without an assignee. No message was sent.')).toBeVisible();
    expect(await writes(request)).toEqual([{resource:'recovery',method:'PUT',body:{expectedRevision:5}}]);
    expect((await state(request)).revision).toBe(6);
    await page.getByRole('link',{name:'Reopen exact ticket',exact:true}).click();
    await expect(page.getByText('Synthetic category · Open',{exact:true})).toBeVisible();
    await expect(page.getByRole('link',{name:'View follow-up notes'})).toBeVisible();
    await expect(page.getByRole('link',{name:'Review return to open queue',exact:true})).toHaveCount(0);
    expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(360);
  }finally{await set(request,{mode:'off',reset:true});}
});

test('lost eligibility, changed revision and missing source read never show an action or retry',async({page,request})=>{
  await set(request,{mode:'eligible',reset:true});await login(page);
  try{
    await openReview(page);
    const review=page.url();
    await set(request,{external:true});
    await confirm(page);
    await expect(page.getByRole('main').getByRole('alert')).toContainText('revision or eligibility changed');
    expect(await writes(request)).toEqual([]);
    await page.goto(review);
    await expect(page.getByRole('main').getByRole('alert')).toContainText('This exact revision or eligibility changed');
    await expect(page.getByRole('button',{name:'Return to open queue',exact:true})).toHaveCount(0);

    for(const mode of ['ineligible','denied','read-only']){
      await set(request,{mode});
      await page.goto(source);
      await expect(page.getByRole('link',{name:'View follow-up notes'})).toBeVisible();
      await expect(page.getByRole('link',{name:'Review return to open queue',exact:true})).toHaveCount(0);
    }
    await set(request,{mode:'denied'});
    expect((await page.goto(review))?.status()).toBe(404);
    await set(request,{mode:'recover-only'});
    expect((await page.goto(review))?.status()).toBe(404);
    expect(await writes(request)).toEqual([]);
  }finally{await set(request,{mode:'off',reset:true});}
});
