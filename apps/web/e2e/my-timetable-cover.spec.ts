import { expect as standardExpect,test,type Page } from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:120_000});
test.use({timezoneId:'America/Los_Angeles'});
const school='/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const root=school+'/my-timetable-substitutions';
const trace='http://127.0.0.1:8024/health/my-timetable-cover';
async function login(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('staff reviews own opt-in, deliberately chooses bounded dates and sees only confirmed original school times',async({page,request})=>{
  await login(page);
  await request.post(trace,{data:{mode:'on',enabled:false,reset:true}});
  try{
    await page.goto(school);
    const enter=page.getByRole('link',{name:'My timetable cover',exact:true});
    await enter.focus();
    expect(await(await request.get(trace)).json()).toEqual([]);
    await enter.press('Enter');
    const preference=page.getByRole('region',{name:'Cover preference'});
    await expect(preference.getByText('Not opted in for consideration.')).toBeVisible();
    await expect(page.getByRole('button',{name:'Show my confirmed cover'})).toHaveCount(0);
    await preference.getByRole('link',{name:'Review opting in'}).click();
    const review=page.getByRole('region',{name:'Review cover opt-in'});
    await expect(review.getByRole('button',{name:'Confirm opt-in'})).toBeDisabled();
    expect((await(await request.get(trace)).json()).filter(({action}:{action:string})=>action==='write')).toEqual([]);
    await review.getByRole('checkbox').check();
    await review.getByRole('button',{name:'Confirm opt-in'}).click();
    await expect(review.getByRole('status')).toContainText('Your cover preference is on.');
    await review.getByRole('link',{name:'View current preference'}).click();
    const date=page.getByRole('region',{name:'Choose cover dates'});
    await expect(date.getByLabel('First date')).toHaveAttribute('min','2026-10-28');
    await expect(date.getByLabel('Last date')).toHaveAttribute('max','2026-12-27');
    expect((await(await request.get(trace)).json()).filter(({action}:{action:string})=>action==='overlay')).toEqual([]);
    await date.getByLabel('First date').fill('2026-11-27');
    await date.getByLabel('Last date').fill('2026-11-27');
    await date.getByRole('button',{name:'Show my confirmed cover'}).click();
    const result=page.getByRole('region',{name:'My confirmed cover'});
    await expect(result.getByRole('listitem')).toHaveCount(24);
    await expect(result.getByText('08:35',{exact:true}).first()).toBeVisible();
    await expect(result.getByText('(Asia/Kolkata)',{exact:false}).first()).toBeVisible();
    await expect(result.getByText('Synthetic mathematics 01')).toBeVisible();
    await expect(result.getByRole('link',{name:/Attendance|Learner|Exam/})).toHaveCount(0);
    expect(await page.content()).not.toContain('fixture-cover-private-reason');
    expect(await page.content()).not.toContain('fixture-cover-profile-person');
    await result.getByRole('link',{name:'Next page'}).click();
    await expect(result.getByRole('listitem')).toHaveCount(1);
    await page.setViewportSize({width:320,height:760});
    expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(320);
  }finally{await request.post(trace,{data:{mode:null}});}
});
test('stale consent is rechecked, opt-out does not cancel assignments, and no cover grant fails closed',async({page,request})=>{
  await login(page);
  await request.post(trace,{data:{mode:'on',enabled:true,reset:true}});
  try{
    await page.goto(root);
    await expect(page.getByText('it does not cancel an existing confirmed assignment.',{exact:false})).toBeVisible();
    await page.getByRole('link',{name:'Review opting out'}).click();
    const review=page.getByRole('region',{name:'Review cover opt-out'});
    await review.getByRole('checkbox').check();
    await request.post(trace,{data:{mode:'on',enabled:false}});
    await review.getByRole('button',{name:'Confirm opt-out'}).click();
    await expect(review.getByRole('alert')).toContainText('Your preference changed after this review.');
    expect((await(await request.get(trace)).json()).filter(({action}:{action:string})=>action==='write')).toEqual([]);
    await request.post(trace,{data:{mode:'on',enabled:true}});
    await review.getByRole('link',{name:'View current preference'}).click();
    await page.getByRole('link',{name:'Review opting out'}).click();
    await review.getByRole('checkbox').check();
    await review.getByRole('button',{name:'Confirm opt-out'}).click();
    await expect(review.getByRole('status')).toContainText('Your cover preference is off.');
    await page.goto(root+'?from=2026-11-27&to=2026-11-27');
    await expect(page.getByText('The confirmed cover overlay is not shown',{exact:false})).toBeVisible();
    expect((await(await request.get(trace)).json()).filter(({action}:{action:string})=>action!=='profile'))
      .toEqual([{action:'write',input:{enabled:false}}]);
    await request.post(trace,{data:{mode:'staff-only'}});
    expect((await page.goto(root))?.status()).toBe(404);
    await page.goto(school);
    await expect(page.getByRole('link',{name:'My timetable cover',exact:true})).toHaveCount(0);
  }finally{await request.post(trace,{data:{mode:null}});}
});
