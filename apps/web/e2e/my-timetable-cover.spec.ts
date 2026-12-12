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

test('an opted-in recipient deliberately verifies one exact confirmed cover without revealing a private locator',async({page,request})=>{
  await login(page);
  await request.post(trace,{data:{mode:'on',enabled:true,reset:true,strict:true}});
  try{
    const list=root+'?from=2026-11-27&to=2026-11-27';
    await page.goto(list);
    const overlay=page.getByRole('region',{name:'My confirmed cover'});
    const row=overlay.getByRole('listitem').filter({hasText:'Synthetic mathematics 02'});
    const verify=row.getByRole('link',{name:'Verify this cover'});
    await expect(verify).toBeVisible();
    await verify.focus();
    expect((await(await request.get(trace)).json()).filter(({action}:{action:string})=>action==='point')).toEqual([]);
    const ticket=await verify.getAttribute('href');
    expect(ticket).toMatch(/^\/workspace\/[0-9a-f-]+\/my-timetable-substitutions\?selection=[\w.-]+$/);
    expect(ticket).not.toContain('770d154f');
    await verify.press('Enter');
    const result=page.getByRole('region',{name:'Selected cover'});
    await expect(result.getByText('Synthetic mathematics 02',{exact:true})).toBeVisible();
    await expect(result.getByText('08:35',{exact:true})).toBeVisible();
    await expect(page.getByRole('region',{name:'My confirmed cover'})).toHaveCount(0);
    expect(await page.content()).not.toContain('fixture-cover-profile-person');
    for(const pointMode of ['range','partial','mismatch','absent']){
      await request.post(trace,{data:{mode:'on',pointMode}});
      await page.goto(ticket!);
      await expect(result.getByRole('status')).toHaveText('This exact assignment could not be verified. No change has been made.');
      await expect(result.getByText('Synthetic mathematics 02',{exact:true})).toHaveCount(0);
    }
    type Call={action:string;id?:string;yearId?:string;classId?:string;termId?:string;periodId?:string;coverOn?:string};
    const before=(await(await request.get(trace)).json()) as Call[];
    const exactId=(n:number)=>'770d154f-abbc-4fd5-b908-'+String(n).padStart(12,'0');
    expect(before.filter(({action})=>action==='point')).toEqual(Array.from({length:5},()=>({
      action:'point',id:exactId(2),yearId:exactId(51),classId:exactId(52),termId:exactId(53),periodId:exactId(54),coverOn:'2026-11-27',
    })));
    expect(before.filter(({action})=>action==='overlay')).toHaveLength(1);
    expect(before.filter(({action})=>action==='write')).toEqual([]);
    await request.post(trace,{data:{mode:'on',enabled:false,pointMode:'ok'}});
    await page.goto(ticket!);
    await expect(result.getByRole('status')).toBeVisible();
    expect(((await(await request.get(trace)).json()) as Call[]).filter(({action})=>action==='point')).toHaveLength(5);
    await request.post(trace,{data:{mode:'on',enabled:true,pointMode:'legacy'}});
    await page.goto(list);
    await expect(overlay.getByText('Synthetic mathematics 02',{exact:true})).toBeVisible();
    await expect(overlay.getByRole('link',{name:'Verify this cover'})).toHaveCount(0);
    await request.post(trace,{data:{mode:'staff-only'}});
    await page.goto(ticket!);
    await expect(result.getByText('Synthetic mathematics 02',{exact:true})).toHaveCount(0);
    expect(((await(await request.get(trace)).json()) as Call[]).filter(({action})=>action==='point')).toHaveLength(5);
  }finally{await request.post(trace,{data:{mode:null}});}
});

test('staff reviews one school date and returns from exact verification to the same results page',async({page,request})=>{
  await login(page);
  await request.post(trace,{data:{mode:'on',enabled:true,reset:true,strict:true}});
  try{
    await page.goto(root+'?on=2026-10-27');
    await expect(page.getByRole('alert').and(page.locator('#cover-date-error'))).toHaveText('Choose one school date within the allowed window.');
    expect((await(await request.get(trace)).json()).filter(({action}:{action:string})=>action==='overlay')).toEqual([]);
    const results=page.getByRole('region',{name:'My confirmed cover'});
    await page.getByLabel('School date',{exact:true}).fill('2026-11-26');
    await page.getByRole('button',{name:'Show cover for this date'}).click();
    await expect(results.getByText('No confirmed cover is available for this window.')).toBeVisible();
    await page.getByLabel('School date',{exact:true}).fill('2026-11-27');
    await page.getByRole('button',{name:'Show cover for this date'}).click();
    await expect(results.getByRole('listitem')).toHaveCount(24);
    await results.getByRole('link',{name:'Next page'}).click();
    const last=results.getByRole('listitem');
    await expect(last).toHaveCount(1);
    await expect(last).toContainText('Synthetic mathematics 25');
    await last.getByRole('link',{name:'Verify this cover'}).click();
    const exact=page.getByRole('region',{name:'Selected cover'});
    await expect(exact).toContainText('Synthetic mathematics 25');
    const back=exact.getByRole('link',{name:'Back to the chosen cover dates'});
    const href=await back.getAttribute('href');
    expect(href).toMatch(/\?selection=[\w.-]+$/);
    expect(href).not.toContain('2026-11-27');
    const before=(await(await request.get(trace)).json());
    expect(before.filter(({action}:{action:string})=>action==='overlay')).toHaveLength(3);
    await back.click();
    await expect(page.getByLabel('School date',{exact:true})).toHaveValue('2026-11-27');
    await expect(last).toContainText('Synthetic mathematics 25');
    const after=(await(await request.get(trace)).json());
    const overlays=after.filter(({action}:{action:string})=>action==='overlay');
    expect(overlays).toHaveLength(4);
    expect(overlays[0]).toMatchObject({from:'2026-11-26',to:'2026-11-26'});
    expect(overlays[3]).toEqual(overlays[2]);
    expect(after.filter(({action}:{action:string})=>action==='write')).toEqual([]);
  }finally{await request.post(trace,{data:{mode:null}});}
});

test('incomplete own cover keeps the approved date and page for deliberate read-only retry',async({page,request})=>{
  await login(page);
  await request.post(trace,{data:{mode:'on',enabled:true,reset:true,strict:true}});
  try{
    const day='2026-11-27';
    const selected='/my-timetable-substitutions?selection=';
    const allCalls=async()=>(await(await request.get(trace)).json()) as Array<{action:string;from?:string;to?:string;after?:string}>;
    const overlays=async()=>(await allCalls()).filter(({action})=>action==='overlay');
    const results=page.getByRole('region',{name:'My confirmed cover'});
    const recovery=page.getByRole('region',{name:'Confirmed cover could not be checked'});
    await page.goto(root+'?on='+day);
    const next=results.getByRole('link',{name:'Next page'});
    await expect(next).toBeVisible();
    const pageTwo=(await next.getAttribute('href'))!;
    expect(pageTwo).toContain(selected);
    const expected={action:'overlay',from:day,to:day,after:'770d154f-abbc-4fd5-b908-000000000024'};
    const firstPage=await overlays();
    expect(firstPage).toEqual([{action:'overlay',from:day,to:day,after:''}]);
    for(const nextOverlay of ['partial','ranged','unavailable']){
      await request.post(trace,{data:{mode:'on',nextOverlay}});
      const before=(await overlays()).length;
      await page.goto(pageTwo);
      await expect(recovery).toBeVisible();
      await expect(page.getByLabel('School date',{exact:true})).toHaveValue(day);
      await expect(results).toHaveCount(0);
      await expect(page.getByRole('link',{name:'Verify this cover'})).toHaveCount(0);
      expect((await overlays()).slice(before)).toEqual([expected]);
      const retry=recovery.getByRole('link',{name:'Check these cover results again'});
      const href=(await retry.getAttribute('href'))!;
      expect(href).toContain(selected);
      expect(href).not.toContain(day);
      expect(href).not.toContain(expected.after);
      await retry.click();
      await expect(results.getByText('Synthetic mathematics 25',{exact:true})).toBeVisible();
      await expect(recovery).toHaveCount(0);
      expect((await overlays()).slice(before)).toEqual([expected,expected]);
    }
    await page.goto(root+'?on=2026-11-26');
    await expect(results.getByText('No confirmed cover is available for this window.')).toBeVisible();
    await expect(recovery).toHaveCount(0);
    await request.post(trace,{data:{mode:'on',nextOverlay:'denied'}});
    await page.goto(pageTwo);
    await expect(recovery).toHaveCount(0);
    await expect(results).toHaveCount(0);
    await expect(page.getByText('Synthetic mathematics 25',{exact:true})).toHaveCount(0);
    expect((await allCalls()).filter(({action})=>action==='write'||action==='point')).toEqual([]);
  }finally{await request.post(trace,{data:{mode:null}});}
});
