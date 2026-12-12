import { expect as standardExpect,test,type BrowserContext,type Page } from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:130_000});
const school='/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const calendar=school+'/my-calendar';
const root=calendar+'/registration';
const trace='http://127.0.0.1:8024/health/member-event-registration';
const event='b88ac8bf-6223-4fcf-87ce-000000000001';
const child='f4140406-c255-4030-832e-9e09760a5dbc';
async function login(page:Page,context:BrowserContext,person:'student'|'family') {
  await context.addCookies([{name:'fixture-'+person,value:'enabled',domain:'127.0.0.1',path:'/authorize'}]);
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
async function eventLink(page:Page) {
  await page.goto(calendar+'?from=2025-09-01&to=2025-09-07');
  const chosen=page.getByRole('link',{name:'View registration for School safety day',exact:true});
  await expect(chosen).toBeVisible();
  return chosen;
}
test('exact published event, reviewed same-op replay and own revision cancellation without hidden seat reads',async({page,context,request})=>{
  await login(page,context,'student');
  await request.post(trace,{data:{mode:'ambiguous',reset:true}});
  try{
    const chosen=await eventLink(page);
    await chosen.focus();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await expect(page.getByRole('link',{name:'View registration for Linked class closure'})).toHaveCount(0);
    await expect(page.getByRole('link',{name:'View registration for Private draft title'})).toHaveCount(0);
    expect(await chosen.getAttribute('href')).not.toContain(event);
    await chosen.press('Enter');
    await expect(page.getByRole('heading',{name:'School safety day'})).toBeVisible();
    expect(await (await request.get(trace)).json()).toEqual([]);
    await page.getByRole('link',{name:'View my seat'}).click();
    const seat=page.getByRole('region',{name:'My seat',exact:true});
    await expect(seat.getByText('Seats available now')).toBeVisible();
    await seat.getByRole('link',{name:'Review registration'}).click();
    const review=page.getByRole('region',{name:'Review registration',exact:true});
    await expect(review.getByRole('button',{name:'Confirm registration'})).toBeDisabled();
    expect((await (await request.get(trace)).json()).filter(({action}:{action:string})=>action!=='read')).toEqual([]);
    await review.getByRole('checkbox').check();
    await review.getByRole('button',{name:'Confirm registration'}).click();
    await expect(review.getByRole('alert')).toContainText('We could not verify registration.');
    await review.getByRole('button',{name:'Retry same registration'}).click();
    await expect(review.getByRole('status')).toContainText('Original registration receipt confirmed.');
    await review.getByRole('link',{name:'View current seat status'}).click();
    await expect(seat.getByText('Registered',{exact:true})).toBeVisible();
    await request.post(trace,{data:{mode:'intake-off'}});
    await page.reload();
    await expect(seat.getByText('Not enabled for this event')).toBeVisible();
    await seat.getByRole('link',{name:'Review cancellation'}).click();
    const cancel=page.getByRole('region',{name:'Review cancellation',exact:true});
    await expect(cancel.getByRole('button',{name:'Confirm cancellation'})).toBeDisabled();
    await cancel.getByRole('checkbox').check();
    await cancel.getByRole('button',{name:'Confirm cancellation'}).click();
    await expect(cancel.getByRole('status')).toContainText('Seat registration cancelled.');
    await cancel.getByRole('link',{name:'View current seat status'}).click();
    await expect(seat.getByText('Cancelled',{exact:true})).toBeVisible();
    const writes=(await (await request.get(trace)).json()).filter(({action}:{action:string})=>action!=='read');
    expect(writes).toHaveLength(3);
    expect(writes[0]).toEqual(writes[1]);
    expect(writes[0]).toMatchObject({action:'register',input:{operationId:expect.stringMatching(/^[a-f0-9-]{36}$/)}});
    expect(writes[2]).toEqual({action:'cancel',input:{expectedRevision:0}});
  }finally{await request.post(trace,{data:{mode:null}});}
});
test('guardian can choose and read only an exactly linked child and loses access on revocation',async({page,context,request,browser,baseURL})=>{
  await login(page,context,'family');
  const other=await browser.newContext({baseURL});
  await request.post(trace,{data:{mode:'guardian',reset:true}});
  try{
    await (await eventLink(page)).click();
    await expect(page.getByRole('link',{name:'View my seat'})).toHaveCount(0);
    await page.getByRole('link',{name:'Choose a linked child'}).click();
    expect(await (await request.get(trace)).json()).toEqual([]);
    const link=page.getByRole('link',{name:'View seat for Synthetic Learner'});
    const href=(await link.getAttribute('href'))!;
    expect(href).not.toContain(child);
    expect((await page.goto(href))?.headers()['cache-control']).toContain('no-store');
    const seat=page.getByRole('region',{name:'Linked child seat'});
    await expect(seat.getByText('Registered',{exact:true})).toBeVisible();
    await expect(seat.getByText('Read-only.',{exact:false})).toBeVisible();
    await expect(seat.getByRole('button')).toHaveCount(0);
    expect(await page.content()).not.toContain('fixture-seat-private-attendee');
    expect(await page.content()).not.toContain('Synthetic Learner');
    await page.setViewportSize({width:320,height:760});
    expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(320);
    expect((await page.goto(root+'?event='+event+'&child='+child))?.status()).toBe(404);
    const stranger=await other.newPage();await login(stranger,other,'student');
    expect((await stranger.goto(href))?.status()).toBe(404);
    await request.post(trace,{data:{mode:'revoked'}});
    expect((await page.goto(href))?.status()).toBe(404);
    expect((await (await request.get(trace)).json())).toEqual([{action:'read',linked:true}]);
  }finally{await other.close();await request.post(trace,{data:{mode:null}});}
});

test('an incomplete own seat review remains read-only until the same review is explicitly checked',async({page,context,request})=>{
  const localOrigins=new Set(['http://127.0.0.1:3024','http://127.0.0.1:8024']);
  const otherOrigins:string[]=[];
  await page.route(/^https?:/,(route)=>{
    const origin=new URL(route.request().url()).origin;
    if(localOrigins.has(origin))return route.continue();
    otherOrigins.push(origin);
    return route.abort();
  });
  await login(page,context,'student');
  const mode=(value:string|null,reset=false)=>request.post(trace,{data:{mode:value,reset}});
  const calls=async()=>(await request.get(trace)).json();
  expect((await mode('own-ready',true)).ok()).toBeTruthy();
  try{
    await (await eventLink(page)).click();
    await page.getByRole('link',{name:'View my seat'}).click();
    const href=await page.getByRole('link',{name:'Review registration'}).getAttribute('href');
    expect(href).toBeTruthy();
    expect(href).not.toContain(event);
    expect((await mode('own-partial',true)).ok()).toBeTruthy();
    await page.goto(href!);
    // On stock the fully formed but partial wire payload made this control visible.
    const submit=page.getByRole('button',{name:'Confirm registration'});
    await expect(submit).toHaveCount(0,{timeout:3_000});
    await expect(page.getByRole('heading',{name:'Your seat could not be verified for this review'})).toBeVisible();
    await expect(page.getByRole('heading',{name:'School safety day'})).toHaveCount(0);
    const retry=page.getByRole('link',{name:'Check this same seat review'});
    await expect(retry).toHaveAttribute('href',href!);
    await expect(page.getByRole('link',{name:'Back to school calendar'})).toHaveAttribute('href',calendar+'?from=2025-09-01&to=2025-09-07');
    expect(await calls()).toEqual([{action:'read',linked:false}]);
    expect((await mode('own-ready')).ok()).toBeTruthy();
    await retry.click();
    await expect(page.getByRole('heading',{name:'School safety day'})).toBeVisible();
    await expect(submit).toBeDisabled();
    expect(await calls()).toEqual([{action:'read',linked:false},{action:'read',linked:false}]);
    expect(otherOrigins).toEqual([]);
  }finally{await mode(null);}
});
